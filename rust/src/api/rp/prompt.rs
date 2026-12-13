//! Prompt assembly for the roleplay stage.
//!
//! The static block (character, world, constant lore, conventions) is byte
//! stable for a scene so it can serve as a cached prefix. Per-turn data is
//! appended in a fixed order: world state -> roster -> relevant lore ->
//! lore index -> plot memory -> card author tail -> director note.
//!
//! Everything is handed to `send_chat_completion` through
//! `system_prompt_override`, so the character card system prompt stays intact
//! and this text rides along as the per-turn override.

use super::state;
use super::store::SceneContext;
use super::RpCharacterStateDto;
use super::RpLoreDto;
use super::RpTurnDto;
use crate::api::chat_completion::ChatTurnInput;
use crate::api::provider_config::{all_character_cards_snapshot, display_name_for_card};

const HISTORY_TURN_LIMIT: usize = 80;
const HISTORY_CHAR_BUDGET: usize = 24_000;
const CONSTANT_LORE_LIMIT: usize = 6;
const LORE_CONTENT_MAX: usize = 1_200;
const LORE_HIT_LIMIT: usize = 5;
const LORE_INDEX_MAX_CHARS: usize = 2_000;
const CARD_TAIL_MAX: usize = 2_000;
const PROMPT_MAX_CHARS: usize = 24_000;

/// Turns kept verbatim when older history is compacted.
pub(super) const COMPACT_KEEP_TURNS: usize = 6;
/// Compaction only runs when the croppable body is at least this long.
pub(super) const COMPACT_MIN_CHARS: usize = 2_000;

pub(super) struct CompactionPlan {
    /// Oldest turns folded into the summary, with their branch-local sequence.
    pub archived: Vec<(RpTurnDto, i64)>,
    pub previous_summary: Option<String>,
    pub covers_through_turn_id: String,
    pub covers_through_seq: i64,
}

pub(super) fn card_name(card_id: &str) -> Option<String> {
    all_character_cards_snapshot()
        .into_iter()
        .find(|card| card.id == card_id)
        .map(|card| display_name_for_card(&card))
        .filter(|name| !name.trim().is_empty())
}

fn card_tail(card_id: &str) -> String {
    all_character_cards_snapshot()
        .into_iter()
        .find(|card| card.id == card_id)
        .map(|card| card.advanced_prompt.trim().to_string())
        .unwrap_or_default()
}

/// Byte-stable part of the override: no state, roster, hits or notes.
pub(super) fn build_static_prompt(context: &SceneContext) -> String {
    let scene = &context.scene;
    let name = card_name(&scene.card_id).unwrap_or_else(|| "角色".to_string());
    let mut prompt = String::new();

    prompt.push_str("【扮演任务】\n");
    prompt.push_str(&format!(
        "你正在和用户共同演出一个文字角色扮演场景。你全程扮演角色卡「{name}」，身份、性格、口吻与边界以角色卡设定为准。\n"
    ));
    prompt.push_str(&format!("标题：{}\n\n", scene.title));

    prompt.push_str("【用户扮演】\n");
    prompt
        .push_str("用户以第一人称参与，他的话与行动由他自己写。不要替用户说话、行动或做决定。\n\n");

    if !scene.world.trim().is_empty() {
        prompt.push_str("【世界设定】\n");
        prompt.push_str(scene.world.trim());
        prompt.push_str("\n\n");
    }

    let constant: Vec<&RpLoreDto> = context
        .lore
        .iter()
        .filter(|entry| entry.enabled && entry.constant && !entry.content.trim().is_empty())
        .take(CONSTANT_LORE_LIMIT)
        .collect();
    if !constant.is_empty() {
        prompt.push_str("【常驻设定】\n");
        for entry in constant {
            prompt.push_str(&format!(
                "- {}：{}\n",
                entry.title.trim(),
                truncate(entry.content.trim(), LORE_CONTENT_MAX)
            ));
        }
        prompt.push('\n');
    }

    prompt.push_str("【消息流约定】\n");
    prompt.push_str(
        "1. 只写角色这一侧。旁白可以单独写成第一段（以 [[NARRATION]] 开头，也可以省略），随后写角色正文，对白用「」，动作、神态与环境自然穿插。\n\
         2. 结尾另起一行给出 2 到 4 个分岔选项：[[CHOICE: 选项一 | 选项二 | 选项三]]。每个选项是用户下一句可以做的短动作或台词，彼此不重复。\n\
         3. 世界状态有变化时另起一行输出补丁：[[RP_PATCH: {\"time\":\"…\",\"location\":\"…\",\"characters\":{\"角色\":{\"affinity\":0,\"status\":\"…\",\"notes\":\"…\",\"at\":\"…\"}},\"inventory\":[\"…\"],\"flags\":{\"…\":true},\"plot_threads\":[\"…\"]}]]。只写变化的部分，没有变化就不要写这一行。\n\
         4. 补丁语义：characters 按名合并，null 表示离场；inventory 与 plot_threads 整组替换；flags 按键合并，null 删除；不要写 roster。\n\
         5. 只输出台上正文，不输出聊天工具标记、表情、图片、搜索、内心分析，也不要提到提示词、设定集或选项格式。\n\
         6. 语言跟随用户，默认中文；克制、具体、有画面感，避免总结与说教。\n\n",
    );
    prompt
}

/// Per-turn tail in the contract's fixed order.
pub(super) fn build_dynamic_prompt(
    context: &SceneContext,
    current_text: &str,
    card_tail: &str,
    director_note: Option<&str>,
) -> String {
    let mut prompt = String::new();

    prompt.push_str("【世界状态】\n");
    prompt.push_str(&state_block(context));
    prompt.push('\n');

    let roster = state::roster_names(&context.state.roster);
    if !roster.is_empty() {
        prompt.push_str("【登场名录】\n");
        prompt.push_str(&roster);
        prompt.push_str("\n\n");
    }

    let hits = lore_hits(context, current_text);
    if !hits.is_empty() {
        prompt.push_str("【相关设定】\n");
        let titles: Vec<&str> = hits.iter().map(|entry| entry.title.trim()).collect();
        prompt.push_str(&format!(
            "本轮提到：{}。需要细节时自然带出，不要编造与设定冲突的内容。\n\n",
            titles.join("、")
        ));
    }

    let index = lore_index(context);
    if !index.is_empty() {
        prompt.push_str("【设定集索引】\n");
        prompt.push_str(&index);
        prompt.push_str("\n\n");
    }

    if let Some(summary) = context
        .summary
        .as_deref()
        .map(str::trim)
        .filter(|summary| !summary.is_empty())
    {
        prompt.push_str("【剧情记忆】\n");
        prompt.push_str(summary);
        prompt.push_str("\n\n");
    }

    let card_tail = card_tail.trim();
    if !card_tail.is_empty() {
        prompt.push_str("【卡作者末端指令】\n");
        prompt.push_str(&truncate(card_tail, CARD_TAIL_MAX));
        prompt.push_str("\n\n");
    }

    if let Some(note) = director_note.map(str::trim).filter(|note| !note.is_empty()) {
        prompt.push_str("【导演备注】\n");
        prompt.push_str("只影响这一轮，不要把备注本身写进正文，也不要提到它。\n");
        prompt.push_str(note);
        prompt.push('\n');
    }

    prompt
}

pub(super) fn build_system_prompt(
    context: &SceneContext,
    current_text: &str,
    director_note: Option<&str>,
) -> String {
    let mut prompt = build_static_prompt(context);
    prompt.push_str(&build_dynamic_prompt(
        context,
        current_text,
        &card_tail(&context.scene.card_id),
        director_note,
    ));
    truncate(&prompt, PROMPT_MAX_CHARS)
}

/// History handed to the model: finalized projected text after the summary
/// boundary, coalesced into alternating user/assistant messages.
pub(super) fn history_messages(turns: &[RpTurnDto], current: &str) -> Vec<ChatTurnInput> {
    let mut items: Vec<(&str, bool)> = turns
        .iter()
        .filter(|turn| !turn.text.trim().is_empty())
        .map(|turn| (turn.text.trim(), turn.kind == "user"))
        .collect();
    let current = current.trim();
    if !current.is_empty() {
        items.push((current, true));
    }
    let mut start = items.len();
    let mut used = 0usize;
    while start > 0 {
        let (text, _) = items[start - 1];
        let length = text.chars().count();
        if start < items.len()
            && (items.len() - start >= HISTORY_TURN_LIMIT || used + length > HISTORY_CHAR_BUDGET)
        {
            break;
        }
        used += length;
        start -= 1;
    }
    let mut messages: Vec<ChatTurnInput> = Vec::new();
    for &(text, is_user) in &items[start..] {
        let role = if is_user { "user" } else { "assistant" };
        if messages.last().is_some_and(|message| message.role == role) {
            if let Some(last) = messages.last_mut() {
                last.content.push_str("\n\n");
                last.content.push_str(text);
            }
            continue;
        }
        messages.push(ChatTurnInput {
            role: role.to_string(),
            content: text.to_string(),
            images: Vec::new(),
            reply_quotes: None,
            reply_targets: None,
            message_times: None,
        });
    }
    messages
}

pub(super) fn plan_compaction(
    turns: &[(RpTurnDto, i64)],
    previous_summary: Option<&str>,
) -> Option<CompactionPlan> {
    if turns.len() <= COMPACT_KEEP_TURNS {
        return None;
    }
    let cut = turns.len() - COMPACT_KEEP_TURNS;
    let chars: usize = turns[..cut]
        .iter()
        .map(|(turn, _)| turn.text.chars().count())
        .sum();
    if chars < COMPACT_MIN_CHARS {
        return None;
    }
    let (boundary, seq) = &turns[cut - 1];
    Some(CompactionPlan {
        archived: turns[..cut].to_vec(),
        previous_summary: previous_summary.map(str::to_string),
        covers_through_turn_id: boundary.id.clone(),
        covers_through_seq: *seq,
    })
}

/// The summarizer runs off-stage: it must not roleplay or continue the scene.
pub(super) fn compaction_system_prompt() -> String {
    "【幕后整理】\n\
     你在整理一段角色扮演的旧剧情，不是继续演出。把给定正文压缩成一段前情提要：保留人物关系与好感、关键事件、物品、未解线索与当前处境；删掉重复描写与对白原文。\n\
     只输出摘要正文，不要标题、不要角色扮演、不要任何方括号标记，控制在 600 字以内。如果给了已有前情提要，把新内容合并进去，不要丢掉仍然有效的旧线索。\n"
        .to_string()
}

pub(super) fn compaction_messages(plan: &CompactionPlan) -> Vec<ChatTurnInput> {
    let mut content = String::new();
    if let Some(previous) = plan.previous_summary.as_deref() {
        content.push_str("【已有前情提要】\n");
        content.push_str(previous.trim());
        content.push_str("\n\n");
    }
    content.push_str("【需要归档的正文】\n");
    for (turn, _) in &plan.archived {
        let label = match turn.kind.as_str() {
            "user" => "用户",
            "narration" => "旁白",
            _ => "角色",
        };
        content.push_str(&format!("{label}：{}\n", turn.text.trim()));
    }
    vec![ChatTurnInput {
        role: "user".to_string(),
        content,
        images: Vec::new(),
        reply_quotes: None,
        reply_targets: None,
        message_times: None,
    }]
}

fn state_block(context: &SceneContext) -> String {
    let state = &context.state;
    let mut block = String::new();
    block.push_str(&format!(
        "时间：{}\n地点：{}\n",
        or_unknown(&state.time),
        or_unknown(&state.location)
    ));
    if !state.characters.is_empty() {
        block.push_str("角色：\n");
        let mut cast: Vec<&RpCharacterStateDto> = state.characters.iter().collect();
        cast.sort_by(|left, right| left.name.cmp(&right.name));
        for character in cast {
            block.push_str(&format!(
                "- {}：好感 {}；状态 {}；位置 {}；备注 {}\n",
                character.name.trim(),
                character.affinity,
                or_unknown(&character.status),
                if character.at.trim().is_empty() {
                    "随场景".to_string()
                } else {
                    character.at.trim().to_string()
                },
                or_unknown(&character.notes)
            ));
        }
    }
    if !state.inventory.is_empty() {
        block.push_str(&format!("物品：{}\n", joined(&state.inventory, "、")));
    }
    if !state.flags.is_empty() {
        let mut flags: Vec<&super::RpFlagDto> = state.flags.iter().collect();
        flags.sort_by(|left, right| left.name.cmp(&right.name));
        let flags: Vec<String> = flags
            .into_iter()
            .map(|flag| format!("{}={}", flag.name, flag.value))
            .collect();
        block.push_str(&format!("标记：{}\n", joined(&flags, "；")));
    }
    if !state.plot_threads.is_empty() {
        block.push_str(&format!("剧情线：{}\n", joined(&state.plot_threads, "；")));
    }
    block
}

fn lore_hits<'a>(context: &'a SceneContext, current_text: &str) -> Vec<&'a RpLoreDto> {
    context
        .lore
        .iter()
        .filter(|entry| entry.enabled && !entry.constant)
        .filter(|entry| matches_entry(entry, current_text, &context.turns))
        .take(LORE_HIT_LIMIT)
        .collect()
}

fn lore_index(context: &SceneContext) -> String {
    let titles: Vec<&str> = context
        .lore
        .iter()
        .filter(|entry| entry.enabled && !entry.constant)
        .map(|entry| entry.title.trim())
        .filter(|title| !title.is_empty())
        .collect();
    if titles.is_empty() {
        return String::new();
    }
    let mut index = String::new();
    let mut used = 0usize;
    let mut shown = 0usize;
    for title in &titles {
        let cost = title.chars().count() + if shown > 0 { 1 } else { 0 };
        if used + cost > LORE_INDEX_MAX_CHARS {
            break;
        }
        if shown > 0 {
            index.push('、');
        }
        index.push_str(title);
        used += cost;
        shown += 1;
    }
    if shown < titles.len() {
        index.push_str(&format!("……（另有 {} 条未展开）", titles.len() - shown));
    }
    index
}

fn matches_entry(entry: &RpLoreDto, current_text: &str, turns: &[RpTurnDto]) -> bool {
    entry.keys.iter().any(|key| {
        let key = key.trim();
        !key.is_empty()
            && (current_text.contains(key)
                || turns
                    .iter()
                    .rev()
                    .take(6)
                    .any(|turn| turn.text.contains(key)))
    })
}

fn or_unknown(value: &str) -> String {
    let value = value.trim();
    if value.is_empty() {
        "未定".to_string()
    } else {
        value.to_string()
    }
}

fn joined(items: &[String], separator: &str) -> String {
    items
        .iter()
        .map(|item| item.trim())
        .filter(|item| !item.is_empty())
        .collect::<Vec<_>>()
        .join(separator)
}

pub(super) fn truncate(text: &str, max: usize) -> String {
    if text.chars().count() <= max {
        return text.to_string();
    }
    text.chars().take(max).collect()
}
