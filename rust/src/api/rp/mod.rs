//! Roleplay mode backend: scenes, branches, turns, lore, world state and
//! compaction.
//!
//! The stage keeps only finalized visible text; director notes, prompts and
//! tool output are transient. Storage lives next to private chat
//! (`<app support>/luna_core/rp.sqlite3`) and every write is transactional.

#[cfg_attr(frb_expand, flutter_rust_bridge::frb(ignore))]
mod parse;
#[cfg_attr(frb_expand, flutter_rust_bridge::frb(ignore))]
mod prompt;
#[cfg_attr(frb_expand, flutter_rust_bridge::frb(ignore))]
mod state;
#[cfg_attr(frb_expand, flutter_rust_bridge::frb(ignore))]
mod store;

#[cfg(test)]
mod tests;

use std::path::PathBuf;
use std::sync::{Arc, Mutex};

use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::api::chat_completion::{send_chat_completion, ChatInteractionContextDto, ChatTurnInput};
use crate::background_inbox::unique_id;
use crate::memory::now_ms;

use store::{ExchangeDraft, ExchangeTurns, RevisionDraft, RevisionResult, RpStore, SceneContext};

const DB_FILE: &str = "rp.sqlite3";
const MODE_CHAT: &str = "chat";
const MODE_ROLEPLAY: &str = "roleplay";
const MAX_INPUT_CHARS: usize = 8_000;
const MAX_NOTE_CHARS: usize = 1_000;
const MAX_TITLE_CHARS: usize = 120;
const MAX_WORLD_CHARS: usize = 8_000;
const MAX_LORE_CONTENT_CHARS: usize = 8_000;
const MAX_LORE_KEYS: usize = 20;
const MAX_LORE_KEY_CHARS: usize = 40;
const MAX_SUMMARY_CHARS: usize = 2_000;

/// One roleplay scene: a character card, a world premise and its turn history.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RpSceneDto {
    pub id: String,
    pub card_id: String,
    pub title: String,
    pub world: String,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
    pub turn_count: u32,
}

/// One retrievable setting entry bound to a scene.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RpLoreDto {
    pub id: String,
    pub scene_id: String,
    pub title: String,
    pub keys: Vec<String>,
    pub content: String,
    pub constant: bool,
    pub enabled: bool,
}

/// One immutable turn in a branch. `kind` is `user`, `assistant` or `narration`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RpTurnDto {
    pub id: String,
    pub scene_id: String,
    pub branch_id: String,
    pub kind: String,
    pub text: String,
    pub created_at_ms: i64,
    pub edited: bool,
}

/// One selectable fork offered at the end of a turn.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RpChoiceDto {
    pub id: String,
    pub label: String,
}

/// One character's tracked relationship inside the scene.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct RpCharacterStateDto {
    pub name: String,
    /// -100..100, clamped by the patch writer.
    pub affinity: i32,
    pub status: String,
    pub notes: String,
    /// Current place; empty means "follows the scene".
    pub at: String,
}

/// One scalar scene flag. Stored as a list so the Dart type is a plain class.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct RpFlagDto {
    pub name: String,
    pub value: String,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct RpRosterEntryDto {
    pub name: String,
    /// First time this name entered the scene.
    pub first_seen_at_ms: i64,
}

/// Cumulative cast/places/items/plot threads. Capacity is enforced on write.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct RpRosterDto {
    pub characters: Vec<RpRosterEntryDto>,
    pub places: Vec<RpRosterEntryDto>,
    pub items: Vec<RpRosterEntryDto>,
    pub events: Vec<RpRosterEntryDto>,
}

/// Backstage world state.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct RpStateDto {
    pub time: String,
    pub location: String,
    pub characters: Vec<RpCharacterStateDto>,
    pub inventory: Vec<String>,
    pub flags: Vec<RpFlagDto>,
    pub plot_threads: Vec<String>,
    pub roster: RpRosterDto,
    /// Transient patch warnings; never persisted.
    #[serde(skip)]
    pub warnings: Vec<String>,
}

/// Result of one model turn.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RpOutcomeDto {
    pub turn: RpTurnDto,
    /// Leading narration of this turn, when the reply separated it.
    pub narration: Option<String>,
    pub choices: Vec<RpChoiceDto>,
    pub state: RpStateDto,
    /// Set when the model failed; nothing was written to the scene.
    pub error: Option<String>,
    pub used_model: String,
}

/// Currently effective recap of the active branch.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RpRecapDto {
    pub summary: String,
    pub covers_through_turn_id: Option<String>,
    pub archived_turns: u32,
}

/// Result of one off-stage compaction pass.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RpCompactDto {
    pub compacted: bool,
    pub message: String,
    pub summary: String,
    pub covers_through_turn_id: Option<String>,
    pub archived_turns: u32,
    pub error: Option<String>,
}

static CURRENT: Mutex<Option<Arc<RpStore>>> = Mutex::new(None);

/// `<app support>/luna_core`, matching `private_chat.sqlite3`.
fn storage_root() -> Result<PathBuf, String> {
    let config = crate::api::provider_config::storage_dir_clone()
        .ok_or_else(|| "扮演存储尚未初始化".to_string())?;
    let data = config
        .parent()
        .ok_or_else(|| "扮演存储目录无效".to_string())?;
    Ok(data.join("luna_core"))
}

fn rp_store() -> Result<Arc<RpStore>, String> {
    let root = storage_root()?;
    let path = root.join(DB_FILE);
    let mut current = CURRENT
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    if let Some(store) = current
        .as_ref()
        .filter(|store| store.path() == path.as_path())
    {
        return Ok(Arc::clone(store));
    }
    let opened = Arc::new(RpStore::open(&root).map_err(storage_error)?);
    *current = Some(Arc::clone(&opened));
    Ok(opened)
}

fn storage_error(error: impl std::fmt::Display) -> String {
    format!("无法读写扮演记录：{error}")
}

fn validate_input(raw: &str) -> Result<String, String> {
    let text = raw.trim();
    if text.is_empty() {
        return Err("先写一句话再送入场景".to_string());
    }
    let length = text.chars().count();
    if length > MAX_INPUT_CHARS {
        return Err(format!(
            "这一句太长了（{length} 字），请控制在 {MAX_INPUT_CHARS} 字以内"
        ));
    }
    Ok(text.to_string())
}

fn validate_instruction(raw: &str) -> Result<String, String> {
    let text = raw.trim();
    if text.is_empty() {
        return Err("写一句改稿方向再让角色重演".to_string());
    }
    let length = text.chars().count();
    if length > MAX_NOTE_CHARS {
        return Err(format!(
            "改稿要求太长了（{length} 字），请控制在 {MAX_NOTE_CHARS} 字以内"
        ));
    }
    Ok(text.to_string())
}

fn choice_dtos(turn_id: &str, labels: &[String]) -> Vec<RpChoiceDto> {
    labels
        .iter()
        .enumerate()
        .map(|(index, label)| RpChoiceDto {
            id: format!("{turn_id}:{}", index + 1),
            label: label.clone(),
        })
        .collect()
}

/// A failure is reported in the outcome and never written to the scene, so the
/// stage can retry the exact same request.
fn failure_outcome(context: &SceneContext, message: String, used_model: String) -> RpOutcomeDto {
    RpOutcomeDto {
        turn: RpTurnDto {
            id: unique_id("rp_turn"),
            scene_id: context.scene.id.clone(),
            branch_id: context.branch_id.clone(),
            kind: "assistant".to_string(),
            text: String::new(),
            created_at_ms: now_ms(),
            edited: false,
        },
        narration: None,
        choices: Vec::new(),
        state: context.state.clone(),
        error: Some(message),
        used_model,
    }
}

pub fn rp_mode_get() -> Result<String, String> {
    let store = rp_store()?;
    let mode = store.mode().map_err(storage_error)?;
    if mode.as_deref() == Some(MODE_ROLEPLAY) {
        Ok(MODE_ROLEPLAY.to_string())
    } else {
        Ok(MODE_CHAT.to_string())
    }
}

pub fn rp_mode_set(mode: String) -> Result<(), String> {
    let normalized = mode.trim().to_ascii_lowercase();
    let target = match normalized.as_str() {
        "chat" | "聊天" => MODE_CHAT,
        "roleplay" | "rp" | "role-play" | "扮演" => MODE_ROLEPLAY,
        other => return Err(format!("不支持的模式：{other}")),
    };
    rp_store()?.set_mode(target).map_err(storage_error)
}

pub fn rp_create_scene(
    card_id: String,
    title: String,
    world: String,
) -> Result<RpSceneDto, String> {
    let card_id = card_id.trim().to_string();
    if card_id.is_empty() {
        return Err("请先选择一张角色卡".to_string());
    }
    let title = prompt::truncate(title.trim(), MAX_TITLE_CHARS);
    let title = if title.is_empty() {
        "未命名场景".to_string()
    } else {
        title
    };
    let world = prompt::truncate(world.trim(), MAX_WORLD_CHARS);
    let card_name = prompt::card_name(&card_id);
    let state = state::default_state(&world, card_name.as_deref(), now_ms());
    rp_store()?
        .create_scene(&card_id, &title, &world, &state, now_ms())
        .map_err(storage_error)
}

pub fn rp_list_scenes() -> Result<Vec<RpSceneDto>, String> {
    rp_store()?.scenes().map_err(storage_error)
}

pub fn rp_scene(scene_id: String) -> Result<Option<RpSceneDto>, String> {
    rp_store()?.scene(&scene_id).map_err(storage_error)
}

pub fn rp_delete_scene(scene_id: String) -> Result<(), String> {
    rp_store()?.delete_scene(&scene_id).map_err(storage_error)
}

pub fn rp_turns(
    scene_id: String,
    branch_id: Option<String>,
    limit: u32,
) -> Result<Vec<RpTurnDto>, String> {
    rp_store()?
        .turns(&scene_id, branch_id.as_deref(), limit)
        .map_err(storage_error)
}

pub async fn rp_send(
    scene_id: String,
    text: String,
    director_note: Option<String>,
    request_id: Option<u32>,
) -> Result<RpOutcomeDto, String> {
    let text = validate_input(&text)?;
    let note = director_note
        .map(|note| prompt::truncate(note.trim(), MAX_NOTE_CHARS))
        .filter(|note| !note.is_empty());
    let store = rp_store()?;
    let context = store.prepare(&scene_id).map_err(storage_error)?;
    let system = prompt::build_system_prompt(&context, &text, note.as_deref());
    let messages: Vec<ChatTurnInput> = prompt::history_messages(&context.turns, &text);
    let reply = send_chat_completion(
        messages,
        None,
        0,
        Some(system),
        None,
        Some(context.scene.card_id.clone()),
        request_id,
        ChatInteractionContextDto::default(),
        None,
        None,
    )
    .await;
    if !reply.ok || reply.reply_text.trim().is_empty() {
        let message = if reply.error_message.trim().is_empty() {
            "模型暂时没有回应，请稍后再试".to_string()
        } else {
            reply.error_message
        };
        return Ok(failure_outcome(&context, message, reply.used_model));
    }
    let parse::ParsedReply {
        body,
        narration,
        choices,
        patch,
    } = parse::parse_reply(&reply.reply_text);
    let narration = narration
        .map(|text| text.trim().to_string())
        .filter(|text| !text.is_empty());
    let body = body.trim().to_string();
    let (body, narration) = if body.is_empty() {
        match narration {
            Some(narration) => (narration, None),
            None => {
                return Ok(failure_outcome(
                    &context,
                    "模型没有返回可展示的正文，请稍后再试".to_string(),
                    reply.used_model,
                ));
            }
        }
    } else {
        (body, narration)
    };
    let committed = store
        .commit_exchange(
            ExchangeDraft {
                scene_id: scene_id.clone(),
                branch_id: context.branch_id,
                user_text: text,
                assistant_text: body,
                narration,
                state_patch: patch,
            },
            now_ms(),
        )
        .map_err(storage_error)?;
    Ok(outcome_from_exchange(committed, choices, reply.used_model))
}

pub async fn rp_rewrite(
    scene_id: String,
    turn_id: String,
    instruction: String,
    request_id: Option<u32>,
) -> Result<RpOutcomeDto, String> {
    let instruction = validate_instruction(&instruction)?;
    let store = rp_store()?;
    let context = store
        .rewrite_context(&scene_id, &turn_id)
        .map_err(storage_error)?;
    let mut system = prompt::build_system_prompt(&context, &instruction, None);
    system.push_str("\n【改稿要求】\n");
    system.push_str(&instruction);
    system.push_str(
        "\n只重写这一回合的角色正文：保留之前发生的事件、设定与在场人物，不要推进新剧情，也不要重写旁白。\n",
    );
    let messages: Vec<ChatTurnInput> = prompt::history_messages(&context.turns, "");
    let reply = send_chat_completion(
        messages,
        None,
        0,
        Some(system),
        None,
        Some(context.scene.card_id.clone()),
        request_id,
        ChatInteractionContextDto::default(),
        None,
        None,
    )
    .await;
    if !reply.ok || reply.reply_text.trim().is_empty() {
        let message = if reply.error_message.trim().is_empty() {
            "模型暂时没有回应，请稍后再试".to_string()
        } else {
            reply.error_message
        };
        return Ok(failure_outcome(&context, message, reply.used_model));
    }
    let parsed = parse::parse_reply(&reply.reply_text);
    let body = parsed.body.trim().to_string();
    if body.is_empty() {
        return Ok(failure_outcome(
            &context,
            "模型没有返回可展示的正文，请稍后再试".to_string(),
            reply.used_model,
        ));
    }
    let revised: RevisionResult = store
        .append_revision(
            RevisionDraft {
                scene_id,
                turn_id: turn_id.clone(),
                text: body,
                instruction,
                state_patch: parsed.patch,
            },
            now_ms(),
        )
        .map_err(storage_error)?;
    Ok(RpOutcomeDto {
        turn: revised.turn,
        narration: None,
        choices: choice_dtos(&turn_id, &parsed.choices),
        state: revised.state,
        error: None,
        used_model: reply.used_model,
    })
}

pub fn rp_branch(scene_id: String, from_turn_id: String) -> Result<String, String> {
    rp_store()?
        .create_branch(&scene_id, &from_turn_id, now_ms())
        .map_err(storage_error)
}

pub fn rp_state(scene_id: String) -> Result<RpStateDto, String> {
    rp_store()?.state(&scene_id).map_err(storage_error)
}

/// Applies a model/backstage state patch. `patch_json` must be a JSON object;
/// unknown fields are rejected with a warning instead of being written.
pub fn rp_patch_state(scene_id: String, patch_json: String) -> Result<RpStateDto, String> {
    let patch: Value = serde_json::from_str(patch_json.trim())
        .map_err(|error| format!("状态补丁不是合法 JSON：{error}"))?;
    if !patch.is_object() {
        return Err("状态补丁必须是 JSON 对象".to_string());
    }
    rp_store()?
        .patch_state(&scene_id, &patch, now_ms())
        .map_err(storage_error)
}

/// Current branch recap; `None` when nothing has been compacted yet.
pub fn rp_recap(scene_id: String) -> Result<Option<RpRecapDto>, String> {
    rp_store()?.recap(&scene_id).map_err(storage_error)
}

pub fn rp_lore_list(scene_id: String) -> Result<Vec<RpLoreDto>, String> {
    rp_store()?.lore(&scene_id).map_err(storage_error)
}

/// Full-text lookup used by the backstage panel; the stage prompt only carries
/// hit titles.
pub fn rp_lore_search(scene_id: String, query: String) -> Result<Vec<RpLoreDto>, String> {
    rp_store()?
        .lore_search(&scene_id, &query)
        .map_err(storage_error)
}

pub fn rp_lore_save(lore: RpLoreDto) -> Result<RpLoreDto, String> {
    let scene_id = lore.scene_id.trim().to_string();
    if scene_id.is_empty() {
        return Err("设定条目缺少场景".to_string());
    }
    let title = prompt::truncate(lore.title.trim(), MAX_TITLE_CHARS);
    if title.is_empty() {
        return Err("设定条目需要标题".to_string());
    }
    let mut keys: Vec<String> = Vec::new();
    for key in lore.keys.iter().map(|key| key.trim()) {
        let key = prompt::truncate(key, MAX_LORE_KEY_CHARS);
        if key.is_empty() || keys.contains(&key) {
            continue;
        }
        keys.push(key);
        if keys.len() == MAX_LORE_KEYS {
            break;
        }
    }
    let saved = RpLoreDto {
        id: lore.id.trim().to_string(),
        scene_id,
        title,
        keys,
        content: prompt::truncate(lore.content.trim(), MAX_LORE_CONTENT_CHARS),
        constant: lore.constant,
        enabled: lore.enabled,
    };
    rp_store()?
        .save_lore(saved, now_ms())
        .map_err(storage_error)
}

pub fn rp_lore_delete(scene_id: String, lore_id: String) -> Result<(), String> {
    rp_store()?
        .delete_lore(&scene_id, &lore_id)
        .map_err(storage_error)
}

/// Off-stage compaction. Keeps the newest 6 turns verbatim, archives older
/// projected text, and merges it into the branch's rolling summary. The leaf
/// guard discards the result if the branch changed while the model ran.
pub async fn rp_compact(scene_id: String) -> Result<RpCompactDto, String> {
    let store = rp_store()?;
    let context = store.compaction_context(&scene_id).map_err(storage_error)?;
    let branch_id = context.branch_id.clone();
    let previous_summary = context.summary.clone();
    let Some(plan) = prompt::plan_compaction(&context.turns, context.summary.as_deref()) else {
        return Ok(RpCompactDto {
            compacted: false,
            message: "最近 6 拍之外没有足够长的旧正文需要压缩".to_string(),
            summary: previous_summary.unwrap_or_default(),
            covers_through_turn_id: None,
            archived_turns: 0,
            error: None,
        });
    };
    let system = prompt::compaction_system_prompt();
    let messages = prompt::compaction_messages(&plan);
    let reply = send_chat_completion(
        messages,
        None,
        0,
        Some(system),
        None,
        Some(context.scene.card_id.clone()),
        None,
        ChatInteractionContextDto::default(),
        None,
        None,
    )
    .await;
    if !reply.ok || reply.reply_text.trim().is_empty() {
        let message = if reply.error_message.trim().is_empty() {
            "模型暂时没有回应，请稍后再试".to_string()
        } else {
            reply.error_message
        };
        return Ok(RpCompactDto {
            compacted: false,
            message: "压缩没有完成".to_string(),
            summary: previous_summary.unwrap_or_default(),
            covers_through_turn_id: None,
            archived_turns: 0,
            error: Some(message),
        });
    }
    let summary = prompt::truncate(reply.reply_text.trim(), MAX_SUMMARY_CHARS);
    let archived_turns = u32::try_from(plan.archived.len()).unwrap_or(0);
    let active = store.active_branch(&scene_id).map_err(storage_error)?;
    if active.as_deref() != Some(branch_id.as_str()) {
        return Ok(RpCompactDto {
            compacted: false,
            message: "分支已切换，本次压缩已丢弃".to_string(),
            summary: previous_summary.unwrap_or_default(),
            covers_through_turn_id: None,
            archived_turns: 0,
            error: None,
        });
    }
    store
        .commit_compaction(
            &scene_id,
            &branch_id,
            &plan.archived,
            &summary,
            &plan.covers_through_turn_id,
            plan.covers_through_seq,
            now_ms(),
        )
        .map_err(storage_error)?;
    Ok(RpCompactDto {
        compacted: true,
        message: format!("已把 {archived_turns} 条旧正文归档为前情提要"),
        summary,
        covers_through_turn_id: Some(plan.covers_through_turn_id),
        archived_turns,
        error: None,
    })
}

fn outcome_from_exchange(
    committed: ExchangeTurns,
    choices: Vec<String>,
    used_model: String,
) -> RpOutcomeDto {
    let assistant_id = committed.assistant.id.clone();
    RpOutcomeDto {
        turn: committed.assistant,
        narration: committed.narration.map(|turn| turn.text),
        choices: choice_dtos(&assistant_id, &choices),
        state: committed.state,
        error: None,
        used_model,
    }
}
