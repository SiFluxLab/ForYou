use std::fs;
use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};

use serde_json::{json, Value};

use super::parse::parse_reply;
use super::prompt;
use super::state;
use super::store::{fail_next_write, ExchangeDraft, RevisionDraft, RpStore};
use super::*;

struct Fixture {
    root: PathBuf,
    store: RpStore,
}

impl Fixture {
    fn new() -> Self {
        static NEXT: AtomicUsize = AtomicUsize::new(0);
        let root = std::env::temp_dir().join(format!(
            "luna-rp-{}-{}",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        let store = RpStore::open(&root).unwrap();
        Self { root, store }
    }

    fn scene(&self) -> RpSceneDto {
        let scene = self
            .store
            .create_scene(
                "card-1",
                "雨夜书房",
                "一场没停的雨。\n书房只亮着一盏灯。",
                &RpStateDto {
                    time: "傍晚".to_string(),
                    location: "书房".to_string(),
                    ..RpStateDto::default()
                },
                1_000,
            )
            .unwrap();
        // Production creates scenes through `state::default_state`, which also
        // registers the starting roster; mirror that here.
        self.store
            .patch_state(&scene.id, &json!({"location": "书房"}), 1_000)
            .unwrap();
        scene
    }

    fn branch(&self, scene: &RpSceneDto) -> String {
        self.store.prepare(&scene.id).unwrap().branch_id
    }

    fn exchange(&self, scene: &RpSceneDto, user: &str, narration: Option<&str>, assistant: &str) {
        self.exchange_with(scene, user, narration, assistant, None);
    }

    fn exchange_with(
        &self,
        scene: &RpSceneDto,
        user: &str,
        narration: Option<&str>,
        assistant: &str,
        patch: Option<Value>,
    ) {
        self.store
            .commit_exchange(
                ExchangeDraft {
                    scene_id: scene.id.clone(),
                    branch_id: self.branch(scene),
                    user_text: user.to_string(),
                    assistant_text: assistant.to_string(),
                    narration: narration.map(str::to_string),
                    state_patch: patch,
                },
                2_000,
            )
            .unwrap();
    }

    fn patch(&self, scene: &RpSceneDto, patch: Value) -> RpStateDto {
        self.store.patch_state(&scene.id, &patch, 2_000).unwrap()
    }
}

impl Drop for Fixture {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.root);
    }
}

#[test]
fn mode_defaults_to_chat_and_persists() {
    let fixture = Fixture::new();
    assert_eq!(fixture.store.mode().unwrap(), None);

    fixture.store.set_mode(MODE_ROLEPLAY).unwrap();
    assert_eq!(
        fixture.store.mode().unwrap().as_deref(),
        Some(MODE_ROLEPLAY)
    );

    let reopened = RpStore::open(&fixture.root).unwrap();
    assert_eq!(
        reopened.mode().unwrap().as_deref(),
        Some(MODE_ROLEPLAY),
        "mode must survive a new connection"
    );
}

#[test]
fn scene_and_lore_roundtrip() {
    let fixture = Fixture::new();
    let scene = fixture.scene();

    let scenes = fixture.store.scenes().unwrap();
    assert_eq!(scenes.len(), 1);
    assert_eq!(scenes[0].id, scene.id);
    assert_eq!(scenes[0].card_id, "card-1");
    assert_eq!(scenes[0].title, "雨夜书房");
    assert!(scenes[0].world.contains("没停的雨"));
    assert_eq!(scenes[0].turn_count, 0);
    assert_eq!(fixture.store.scene(&scene.id).unwrap().unwrap(), scene);
    assert_eq!(fixture.store.state(&scene.id).unwrap().time, "傍晚");

    let saved = fixture
        .store
        .save_lore(
            RpLoreDto {
                id: String::new(),
                scene_id: scene.id.clone(),
                title: "旧钥匙".to_string(),
                keys: vec!["钥匙".to_string(), "抽屉".to_string()],
                content: "铜钥匙压在账本下面。".to_string(),
                constant: true,
                enabled: true,
            },
            3_000,
        )
        .unwrap();
    assert!(!saved.id.is_empty());

    let lore = fixture.store.lore(&scene.id).unwrap();
    assert_eq!(lore.len(), 1);
    assert_eq!(lore[0].id, saved.id);
    assert_eq!(lore[0].keys, vec!["钥匙", "抽屉"]);
    assert!(lore[0].constant);

    let hits = fixture.store.lore_search(&scene.id, "抽屉").unwrap();
    assert_eq!(hits.len(), 1);
    assert!(fixture
        .store
        .lore_search(&scene.id, "不存在的词")
        .unwrap()
        .is_empty());

    let updated = fixture
        .store
        .save_lore(
            RpLoreDto {
                id: saved.id.clone(),
                scene_id: scene.id.clone(),
                title: "旧钥匙".to_string(),
                keys: vec!["钥匙".to_string()],
                content: "换了位置。".to_string(),
                constant: false,
                enabled: true,
            },
            4_000,
        )
        .unwrap();
    assert_eq!(updated.id, saved.id);
    let lore = fixture.store.lore(&scene.id).unwrap();
    assert_eq!(lore.len(), 1);
    assert!(!lore[0].constant);
    assert_eq!(lore[0].content, "换了位置。");

    fixture.store.delete_lore(&scene.id, &saved.id).unwrap();
    assert!(fixture.store.lore(&scene.id).unwrap().is_empty());

    let orphan = fixture.store.save_lore(
        RpLoreDto {
            id: String::new(),
            scene_id: "missing-scene".to_string(),
            title: "无主".to_string(),
            keys: Vec::new(),
            content: "x".to_string(),
            constant: false,
            enabled: true,
        },
        5_000,
    );
    assert!(orphan.is_err(), "lore must not attach to a missing scene");
}

#[test]
fn state_patch_replaces_merges_and_rejects_unknown_fields() {
    let fixture = Fixture::new();
    let scene = fixture.scene();

    let patched = fixture.patch(
        &scene,
        json!({
            "time": "深夜",
            "location": "书房",
            "inventory": ["铜钥匙", "旧信"],
            "flags": {"雨停": true, "门": "关"},
            "plot_threads": ["谁拿走了信"],
            "characters": {
                "林晚": {"affinity": 12, "status": "警惕", "notes": "旧友", "at": "窗边"}
            }
        }),
    );
    assert_eq!(patched.time, "深夜");
    assert_eq!(patched.location, "书房");
    assert_eq!(patched.inventory, vec!["铜钥匙", "旧信"]);
    assert_eq!(state::flag(&patched, "雨停"), Some("true"));
    assert_eq!(patched.plot_threads, vec!["谁拿走了信"]);
    let lin = state::character(&patched, "林晚").unwrap();
    assert_eq!(lin.affinity, 12);
    assert_eq!(lin.status, "警惕");
    assert_eq!(lin.at, "窗边");

    // Merge keeps untouched fields and adds a new character.
    let patched = fixture.patch(
        &scene,
        json!({"characters": {
            "林晚": {"affinity": -5, "notes": "更信任"},
            "周叙": {"at": "门外"}
        }}),
    );
    let lin = state::character(&patched, "林晚").unwrap();
    assert_eq!(lin.affinity, -5);
    assert_eq!(lin.status, "警惕");
    assert_eq!(lin.notes, "更信任");
    assert_eq!(state::character(&patched, "周叙").unwrap().at, "门外");

    // `null` removes a character and a flag.
    let patched = fixture.patch(&scene, json!({"characters": {"周叙": null}}));
    assert!(state::character(&patched, "周叙").is_none());

    let patched = fixture.patch(
        &scene,
        json!({"flags": {"雨停": null, "门": "开", "线索数": 3}}),
    );
    assert!(state::flag(&patched, "雨停").is_none());
    assert_eq!(state::flag(&patched, "门"), Some("开"));
    assert_eq!(state::flag(&patched, "线索数"), Some("3"));

    // Groups replace as a whole.
    let patched = fixture.patch(&scene, json!({"inventory": ["只剩一封信"]}));
    assert_eq!(patched.inventory, vec!["只剩一封信"]);
    let patched = fixture.patch(&scene, json!({"inventory": []}));
    assert!(patched.inventory.is_empty());

    // Unknown fields and derived roster writes are rejected with warnings.
    let patched = fixture.patch(
        &scene,
        json!({"mood": "紧张", "roster": {"characters": [{"name": "不该写"}]}}),
    );
    assert!(patched.warnings.iter().any(|w| w.contains("mood")));
    assert!(patched.warnings.iter().any(|w| w.contains("roster")));
    let reread = fixture.store.state(&scene.id).unwrap();
    assert!(reread.warnings.is_empty(), "warnings are never persisted");

    // Affinity is clamped.
    let patched = fixture.patch(&scene, json!({"characters": {"林晚": {"affinity": 900}}}));
    assert_eq!(state::character(&patched, "林晚").unwrap().affinity, 100);
    let patched = fixture.patch(&scene, json!({"characters": {"林晚": {"affinity": -900}}}));
    assert_eq!(state::character(&patched, "林晚").unwrap().affinity, -100);
}

#[test]
fn character_keys_normalize_and_location_change_clears_at() {
    let fixture = Fixture::new();
    let scene = fixture.scene();

    fixture.patch(&scene, json!({"characters": {"Lin": {"status": "calm"}}}));
    let patched = fixture.patch(
        &scene,
        json!({"characters": {"  lin ": {"notes": "同一个人"}}}),
    );
    assert_eq!(patched.characters.len(), 1);
    let lin = state::character(&patched, "Lin").unwrap();
    assert_eq!(lin.notes, "同一个人");
    assert_eq!(lin.status, "calm");
    assert_eq!(lin.affinity, 0);

    fixture.patch(
        &scene,
        json!({"characters": {"林晚": {"at": "窗边"}, "周叙": {"at": "门外"}}}),
    );
    let patched = fixture.patch(
        &scene,
        json!({"location": "庭院", "characters": {
            "林晚": {"status": "跟上来"},
            "周叙": {"at": "门外"}
        }}),
    );
    assert_eq!(patched.location, "庭院");
    assert_eq!(
        state::character(&patched, "林晚").unwrap().at,
        "",
        "a status-only update still follows the scene"
    );
    assert_eq!(
        state::character(&patched, "周叙").unwrap().at,
        "门外",
        "an explicit at keeps the character where the patch placed them"
    );
}

#[test]
fn roster_registers_names_and_drops_the_oldest() {
    let fixture = Fixture::new();
    let scene = fixture.scene();

    let mut characters = serde_json::Map::new();
    for index in 0..105 {
        characters.insert(format!("角色{index}"), json!({"affinity": 1}));
    }
    let patched = fixture.patch(&scene, json!({"characters": Value::Object(characters)}));
    assert_eq!(patched.characters.len(), 105);
    assert_eq!(
        patched.roster.characters.len(),
        state::CHARACTER_CAPACITY,
        "roster is capped"
    );
    assert!(!patched
        .roster
        .characters
        .iter()
        .any(|entry| entry.name == "角色0"));
    assert!(patched
        .roster
        .characters
        .iter()
        .any(|entry| entry.name == "角色104"));
    assert!(patched
        .roster
        .places
        .iter()
        .any(|entry| entry.name == "书房"));

    let first_seen = patched.roster.places[0].first_seen_at_ms;
    let later = fixture.patch(&scene, json!({"time": "午夜"}));
    assert_eq!(
        later.roster.places[0].first_seen_at_ms, first_seen,
        "first appearance is not refreshed"
    );

    let mut probe = RpStateDto::default();
    let long_name = "很长的角色名字".repeat(6);
    probe.roster.characters.push(RpRosterEntryDto {
        name: long_name.clone(),
        first_seen_at_ms: 1,
    });
    assert!(
        state::roster_names(&probe.roster).contains(&long_name),
        "roster index never truncates a name"
    );
}

#[test]
fn turns_are_branch_scoped_and_ordered() {
    let fixture = Fixture::new();
    let scene = fixture.scene();

    fixture.exchange(
        &scene,
        "我推门进来。",
        Some("雨声漏了进来。"),
        "「你来了。」",
    );
    fixture.exchange(&scene, "把伞收起来。", None, "她把灯芯拨亮了一点。");

    let turns = fixture.store.turns(&scene.id, None, 0).unwrap();
    assert_eq!(turns.len(), 5);
    assert_eq!(turns[0].kind, "user");
    assert_eq!(turns[1].kind, "narration");
    assert_eq!(turns[2].kind, "assistant");
    assert_eq!(turns[3].kind, "user");
    assert_eq!(turns[4].kind, "assistant");
    assert!(turns
        .iter()
        .all(|turn| turn.branch_id == turns[0].branch_id));

    let tail = fixture.store.turns(&scene.id, None, 2).unwrap();
    assert_eq!(tail.len(), 2);
    assert_eq!(tail[0].id, turns[3].id);
    assert_eq!(tail[1].id, turns[4].id);

    assert_eq!(
        fixture.store.scene(&scene.id).unwrap().unwrap().turn_count,
        5
    );
    assert_eq!(
        fixture.store.prepare(&scene.id).unwrap().turns.len(),
        5,
        "model history reads the active branch"
    );
}

#[test]
fn branching_copies_prefix_and_keeps_old_data() {
    let fixture = Fixture::new();
    let scene = fixture.scene();
    fixture.exchange(&scene, "第一句。", Some("灯影晃了晃。"), "「坐吧。」");
    fixture.exchange(&scene, "第二句。", None, "她合上书。");

    let main_branch = fixture.branch(&scene);
    let turns = fixture.store.turns(&scene.id, None, 0).unwrap();
    assert_eq!(turns.len(), 5);

    let branch_id = fixture
        .store
        .create_branch(&scene.id, &turns[2].id, 3_000)
        .unwrap();
    assert_ne!(branch_id, main_branch);

    let copied = fixture.store.turns(&scene.id, Some(&branch_id), 0).unwrap();
    assert_eq!(copied.len(), 3);
    assert!(copied.iter().all(|turn| turn.branch_id == branch_id));
    assert_eq!(copied[2].text, turns[2].text);
    assert_ne!(copied[2].id, turns[2].id, "copies get fresh turn ids");

    let original = fixture
        .store
        .turns(&scene.id, Some(&main_branch), 0)
        .unwrap();
    assert_eq!(original.len(), 5, "old branch is untouched");

    assert_eq!(fixture.branch(&scene), branch_id);
    fixture.exchange(&scene, "从分支里说。", None, "她点头。");
    assert_eq!(
        fixture
            .store
            .turns(&scene.id, Some(&branch_id), 0)
            .unwrap()
            .len(),
        5
    );
    assert_eq!(
        fixture
            .store
            .turns(&scene.id, Some(&main_branch), 0)
            .unwrap()
            .len(),
        5
    );
    assert_eq!(
        fixture.store.scene(&scene.id).unwrap().unwrap().turn_count,
        5
    );

    assert!(fixture
        .store
        .turns(&scene.id, Some("missing-branch"), 0)
        .is_err());
}

#[test]
fn rewrite_projects_the_latest_revision() {
    let fixture = Fixture::new();
    let scene = fixture.scene();
    fixture.exchange(&scene, "我开口。", Some("窗外有车经过。"), "「你说。」");

    let turns = fixture.store.turns(&scene.id, None, 0).unwrap();
    let assistant = turns
        .iter()
        .find(|turn| turn.kind == "assistant")
        .unwrap()
        .clone();
    let original = assistant.text.clone();

    let first = fixture
        .store
        .append_revision(
            RevisionDraft {
                scene_id: scene.id.clone(),
                turn_id: assistant.id.clone(),
                text: "「再等一会儿。」".to_string(),
                instruction: "更克制".to_string(),
                state_patch: None,
            },
            4_000,
        )
        .unwrap();
    assert!(first.turn.edited);
    assert_eq!(first.turn.text, "「再等一会儿。」");

    let projected = fixture.store.turns(&scene.id, None, 0).unwrap();
    assert_eq!(projected.len(), 3, "revisions never add rows");
    let reprinted = projected
        .iter()
        .find(|turn| turn.id == assistant.id)
        .unwrap();
    assert_eq!(reprinted.text, "「再等一会儿。」");
    assert!(reprinted.edited);

    let mut characters = serde_json::Map::new();
    characters.insert("林晚".to_string(), json!({"affinity": 30}));
    fixture
        .store
        .append_revision(
            RevisionDraft {
                scene_id: scene.id.clone(),
                turn_id: assistant.id.clone(),
                text: "「最后一句。」".to_string(),
                instruction: "再短一点".to_string(),
                state_patch: Some(json!({"characters": Value::Object(characters)})),
            },
            5_000,
        )
        .unwrap();
    let latest = fixture.store.turns(&scene.id, None, 0).unwrap();
    let reprinted = latest.iter().find(|turn| turn.id == assistant.id).unwrap();
    assert_eq!(reprinted.text, "「最后一句。」");
    assert_ne!(reprinted.text, original);
    let state = fixture.store.state(&scene.id).unwrap();
    assert_eq!(state::character(&state, "林晚").unwrap().affinity, 30);

    let user_turn = turns.iter().find(|turn| turn.kind == "user").unwrap();
    let rejected = fixture.store.append_revision(
        RevisionDraft {
            scene_id: scene.id.clone(),
            turn_id: user_turn.id.clone(),
            text: "不该改".to_string(),
            instruction: String::new(),
            state_patch: None,
        },
        6_000,
    );
    assert!(rejected.is_err(), "only assistant turns can be rewritten");

    let missing = fixture.store.append_revision(
        RevisionDraft {
            scene_id: scene.id.clone(),
            turn_id: "missing-turn".to_string(),
            text: "x".to_string(),
            instruction: String::new(),
            state_patch: None,
        },
        7_000,
    );
    assert!(missing.is_err());
}

#[test]
fn history_merges_narration_and_skips_revision_metadata() {
    let fixture = Fixture::new();
    let scene = fixture.scene();
    fixture.exchange(
        &scene,
        "我推门进来。",
        Some("雨声漏了进来。"),
        "「你来了。」",
    );

    let turns = fixture.store.turns(&scene.id, None, 0).unwrap();
    let messages = prompt::history_messages(&turns, "我坐下。");
    assert_eq!(messages.len(), 3);
    assert_eq!(messages[0].role, "user");
    assert_eq!(messages[1].role, "assistant");
    assert!(messages[1].content.contains("雨声漏了进来。"));
    assert!(messages[1].content.contains("「你来了。」"));
    assert_eq!(messages[2].role, "user");
    assert_eq!(messages[2].content, "我坐下。");
    assert!(messages
        .iter()
        .all(|message| !message.content.contains("CHOICE")));
}

#[test]
fn exchange_applies_state_patch_and_reports_warnings() {
    let fixture = Fixture::new();
    let scene = fixture.scene();

    let committed = fixture
        .store
        .commit_exchange(
            ExchangeDraft {
                scene_id: scene.id.clone(),
                branch_id: fixture.branch(&scene),
                user_text: "我说。".to_string(),
                assistant_text: "她答。".to_string(),
                narration: None,
                state_patch: Some(json!({"time": "深夜", "mystery": true})),
            },
            2_000,
        )
        .unwrap();
    assert_eq!(committed.state.time, "深夜");
    assert!(committed
        .state
        .warnings
        .iter()
        .any(|warning| warning.contains("mystery")));

    let reread = fixture.store.state(&scene.id).unwrap();
    assert_eq!(reread.time, "深夜");
    assert!(reread.warnings.is_empty());

    assert!(fixture
        .store
        .patch_state(&scene.id, &json!(["not", "an", "object"]), 2_000)
        .unwrap()
        .warnings
        .iter()
        .any(|warning| warning.contains("JSON 对象")));
}

#[test]
fn failed_exchange_rolls_back_every_row() {
    let fixture = Fixture::new();
    let scene = fixture.scene();
    let branch_id = fixture.branch(&scene);

    fail_next_write();
    let result = fixture.store.commit_exchange(
        ExchangeDraft {
            scene_id: scene.id.clone(),
            branch_id,
            user_text: "这一句不该留下。".to_string(),
            assistant_text: "这一句也不该留下。".to_string(),
            narration: Some("旁白也不该留下。".to_string()),
            state_patch: Some(json!({"time": "深夜", "location": "别处"})),
        },
        9_000,
    );
    assert!(result.is_err());
    assert!(
        fixture.store.turns(&scene.id, None, 0).unwrap().is_empty(),
        "turn rows must be rolled back"
    );
    let state = fixture.store.state(&scene.id).unwrap();
    assert_eq!(state.time, "傍晚");
    assert_eq!(state.location, "书房");
    assert_eq!(
        fixture
            .store
            .scene(&scene.id)
            .unwrap()
            .unwrap()
            .updated_at_ms,
        1_000,
        "scene metadata must not move on a failed write"
    );

    fixture.exchange(&scene, "重新来过。", None, "她抬眼看你。");
    assert_eq!(fixture.store.turns(&scene.id, None, 0).unwrap().len(), 2);
}

#[test]
fn deleting_a_scene_cascades_children() {
    let fixture = Fixture::new();
    let scene = fixture.scene();
    fixture.exchange(&scene, "一句话。", Some("旁白。"), "回应。");
    fixture
        .store
        .save_lore(
            RpLoreDto {
                id: String::new(),
                scene_id: scene.id.clone(),
                title: "设定".to_string(),
                keys: Vec::new(),
                content: "内容".to_string(),
                constant: false,
                enabled: true,
            },
            3_000,
        )
        .unwrap();

    fixture.store.delete_scene(&scene.id).unwrap();
    assert!(fixture.store.scene(&scene.id).unwrap().is_none());
    assert!(fixture.store.scenes().unwrap().is_empty());
    assert!(fixture.store.turns(&scene.id, None, 0).is_err());
    assert!(fixture.store.lore(&scene.id).is_err());
}

#[test]
fn input_validation_rejects_empty_and_overlong_text() {
    assert!(validate_input("   ").is_err());
    assert_eq!(validate_input("  你好  ").unwrap(), "你好");
    assert!(validate_instruction(" \n ").is_err());

    let longest = "字".repeat(MAX_INPUT_CHARS);
    assert!(validate_input(&longest).is_ok());
    let too_long = "字".repeat(MAX_INPUT_CHARS + 1);
    assert!(validate_input(&too_long).is_err());

    let long_note = "字".repeat(MAX_NOTE_CHARS + 1);
    assert!(validate_instruction(&long_note).is_err());
}

#[test]
fn parses_narration_choices_and_state_patch() {
    let reply = "[[NARRATION]]\n雨停了一拍。\n\n「你来了。」她抬起眼。\n\n\
                 [[CHOICE: 走近 | 问她在等谁 | 把湿伞收起来]]\n\
                 [[RP_PATCH: {\"time\":\"深夜\",\"location\":\"书房\",\"characters\":{\"林晚\":{\"at\":\"窗边\"}}}]]";
    let parsed = parse_reply(reply);
    assert_eq!(parsed.narration.as_deref(), Some("雨停了一拍。"));
    assert!(parsed.body.contains("你来了"));
    assert!(!parsed.body.contains("CHOICE"));
    assert!(!parsed.body.contains("RP_PATCH"));
    assert_eq!(parsed.choices, vec!["走近", "问她在等谁", "把湿伞收起来"]);

    let patch = parsed.patch.unwrap();
    let mut world = RpStateDto::default();
    state::apply_patch(&mut world, &patch, 100);
    assert_eq!(world.time, "深夜");
    assert_eq!(world.location, "书房");
    assert_eq!(state::character(&world, "林晚").unwrap().at, "窗边");
}

#[test]
fn parses_tolerantly_through_format_drift() {
    // Full-width colon and a missing second closing bracket.
    let parsed = parse_reply("正文。\n[[CHOICE：先开口 | 沉默一会]");
    assert_eq!(parsed.choices, vec!["先开口", "沉默一会"]);
    assert_eq!(parsed.body, "正文。");

    // Nested brackets inside a label.
    let parsed = parse_reply("正文。\n[[CHOICE: 拿起[[钥匙]] | 放下]]");
    assert_eq!(parsed.choices, vec!["拿起钥匙", "放下"]);

    // A single choice is not a fork.
    let parsed = parse_reply("正文。\n[[CHOICE: 只有一个]]");
    assert!(parsed.choices.is_empty());

    // At most four choices.
    let parsed = parse_reply("正文。\n[[CHOICE: 一 | 二 | 三 | 四 | 五]]");
    assert_eq!(parsed.choices, vec!["一", "二", "三", "四"]);

    // Full-width brackets and a numbered list.
    let parsed = parse_reply("正文。\n［［CHOICE：1. 靠近 | 2. 后退］］");
    assert_eq!(parsed.choices, vec!["靠近", "后退"]);

    // A malformed patch is stripped but not applied.
    let parsed = parse_reply("正文。\n[[RP_PATCH: not json]]");
    assert!(parsed.patch.is_none());
    assert_eq!(parsed.body, "正文。");

    // Missing the closing bracket still yields text.
    let parsed = parse_reply("正文。\n[[RP_PATCH: {\"time\":\"深夜\"}");
    assert_eq!(parsed.body, "正文。");
}

#[test]
fn detects_plain_narration_without_marker() {
    let parsed = parse_reply("雨敲在窗上，屋里很静。\n\n「坐吧。」她往旁边挪了挪。");
    assert_eq!(parsed.narration.as_deref(), Some("雨敲在窗上，屋里很静。"));
    assert!(parsed.body.starts_with("「坐吧。」"));

    let parsed = parse_reply("「你来了。」她抬起眼。\n\n你走过去。");
    assert!(parsed.narration.is_none());
    assert!(parsed.body.contains("你走过去。"));

    let parsed = parse_reply("雨敲在窗上，屋里很静。");
    assert!(parsed.narration.is_none());
    assert_eq!(parsed.body, "雨敲在窗上，屋里很静。");
}

fn lore_entry(
    scene_id: &str,
    title: &str,
    keys: &[&str],
    content: &str,
    constant: bool,
) -> RpLoreDto {
    RpLoreDto {
        id: String::new(),
        scene_id: scene_id.to_string(),
        title: title.to_string(),
        keys: keys.iter().map(|key| key.to_string()).collect(),
        content: content.to_string(),
        constant,
        enabled: true,
    }
}

#[test]
fn prompt_orders_dynamic_blocks_and_keeps_static_stable() {
    let fixture = Fixture::new();
    let scene = fixture.scene();
    fixture
        .store
        .save_lore(
            lore_entry(
                &scene.id,
                "旧钥匙",
                &["钥匙"],
                "铜钥匙压在账本下面。",
                false,
            ),
            1_000,
        )
        .unwrap();
    fixture
        .store
        .save_lore(
            lore_entry(&scene.id, "雨夜", &[], "雨整夜没停。", true),
            1_000,
        )
        .unwrap();
    fixture.exchange(
        &scene,
        "我摸到一把钥匙。",
        Some("雨声更密了。"),
        "「你在找什么？」",
    );

    let mut context = fixture.store.prepare(&scene.id).unwrap();
    context.summary = Some("前情：你刚回到书房。".to_string());

    let dynamic = prompt::build_dynamic_prompt(&context, "钥匙", "末端指令", Some("放慢节奏"));
    let order = [
        "【世界状态】",
        "【登场名录】",
        "【相关设定】",
        "【设定集索引】",
        "【剧情记忆】",
        "【卡作者末端指令】",
        "【导演备注】",
    ];
    let mut previous = 0;
    for heading in order {
        let index = dynamic
            .find(heading)
            .unwrap_or_else(|| panic!("missing {heading}"));
        assert!(index >= previous, "{heading} is out of order");
        previous = index;
    }
    assert!(dynamic.contains("旧钥匙"), "hit titles are listed");
    assert!(
        !dynamic.contains("铜钥匙压在账本下面。"),
        "hit bodies are fetched on demand, not inlined"
    );

    let static_prompt = prompt::build_static_prompt(&context);
    assert!(
        static_prompt.contains("雨整夜没停。"),
        "constant lore is inline"
    );
    assert!(!static_prompt.contains("【世界状态】"));

    let mut other = fixture.store.prepare(&scene.id).unwrap();
    other.state.time = "午夜".to_string();
    other.state.location = "庭院".to_string();
    assert_eq!(
        prompt::build_static_prompt(&other),
        static_prompt,
        "the static block must not depend on per-turn state"
    );
}

#[test]
fn lore_index_truncates_with_a_remaining_count() {
    let fixture = Fixture::new();
    let scene = fixture.scene();
    fixture
        .store
        .save_lore(
            lore_entry(&scene.id, &"甲".repeat(1_200), &[], "一", false),
            1_000,
        )
        .unwrap();
    fixture
        .store
        .save_lore(
            lore_entry(&scene.id, &"乙".repeat(1_200), &[], "二", false),
            1_000,
        )
        .unwrap();

    let context = fixture.store.prepare(&scene.id).unwrap();
    let dynamic = prompt::build_dynamic_prompt(&context, "", "", None);
    assert!(dynamic.contains("【设定集索引】"));
    assert!(dynamic.contains("另有 1 条未展开"));
}

fn sample_turns(count: usize, chars: usize) -> Vec<(RpTurnDto, i64)> {
    (0..count)
        .map(|index| {
            (
                RpTurnDto {
                    id: format!("turn-{index}"),
                    scene_id: "scene".to_string(),
                    branch_id: "branch".to_string(),
                    kind: "user".to_string(),
                    text: "字".repeat(chars),
                    created_at_ms: index as i64,
                    edited: false,
                },
                index as i64 + 1,
            )
        })
        .collect()
}

#[test]
fn compaction_plan_keeps_six_beats_and_needs_two_thousand_chars() {
    let turns = sample_turns(10, 600);
    let plan = prompt::plan_compaction(&turns, Some("旧摘要")).unwrap();
    assert_eq!(plan.archived.len(), 4);
    assert_eq!(plan.covers_through_turn_id, "turn-3");
    assert_eq!(plan.covers_through_seq, 4);
    assert_eq!(plan.previous_summary.as_deref(), Some("旧摘要"));
    assert_eq!(
        prompt::plan_compaction(&turns, None)
            .unwrap()
            .previous_summary,
        None
    );

    assert!(prompt::plan_compaction(&sample_turns(10, 100), None).is_none());
    assert!(prompt::plan_compaction(&sample_turns(6, 5_000), None).is_none());

    let one_big = prompt::plan_compaction(&sample_turns(7, 2_500), None).unwrap();
    assert_eq!(one_big.archived.len(), 1);
}

#[test]
fn compaction_archives_then_summarizes_and_merges() {
    let fixture = Fixture::new();
    let scene = fixture.scene();
    for index in 0..3 {
        fixture.exchange(
            &scene,
            &format!("第{index}句。"),
            Some("雨声。"),
            "「嗯。」",
        );
    }

    let context = fixture.store.compaction_context(&scene.id).unwrap();
    assert_eq!(context.turns.len(), 9);
    let branch = context.branch_id.clone();
    let archived = context.turns[..2].to_vec();
    let boundary = &context.turns[1];
    fixture
        .store
        .commit_compaction(
            &scene.id,
            &branch,
            &archived,
            "前情提要 v1",
            &boundary.0.id,
            boundary.1,
            5_000,
        )
        .unwrap();
    assert_eq!(fixture.store.archived_count(&scene.id, &branch).unwrap(), 2);

    let context = fixture.store.prepare(&scene.id).unwrap();
    assert_eq!(context.summary.as_deref(), Some("前情提要 v1"));
    assert_eq!(context.turns.len(), 7);
    let messages = prompt::history_messages(&context.turns, "下一句");
    assert!(messages
        .iter()
        .all(|message| !message.content.contains("第0句")));

    // A second pass merges into the same rolling summary.
    let context = fixture.store.compaction_context(&scene.id).unwrap();
    assert_eq!(context.summary.as_deref(), Some("前情提要 v1"));
    let archived = context.turns[..1].to_vec();
    let boundary = &context.turns[0];
    fixture
        .store
        .commit_compaction(
            &scene.id,
            &context.branch_id,
            &archived,
            "合并后的前情",
            &boundary.0.id,
            boundary.1,
            6_000,
        )
        .unwrap();
    let context = fixture.store.prepare(&scene.id).unwrap();
    assert_eq!(context.summary.as_deref(), Some("合并后的前情"));
    assert_eq!(context.turns.len(), 6);
    assert_eq!(
        fixture
            .store
            .archived_count(&scene.id, &context.branch_id)
            .unwrap(),
        3
    );
}

#[test]
fn compaction_discards_when_the_branch_changed() {
    let fixture = Fixture::new();
    let scene = fixture.scene();
    fixture.exchange(&scene, "第一句。", None, "回应。");

    let context = fixture.store.compaction_context(&scene.id).unwrap();
    let old_branch = context.branch_id.clone();
    let turn = context.turns[0].clone();
    let new_branch = fixture
        .store
        .create_branch(&scene.id, &turn.0.id, 3_000)
        .unwrap();

    let result = fixture.store.commit_compaction(
        &scene.id,
        &old_branch,
        &[turn.clone()],
        "不该落盘",
        &turn.0.id,
        turn.1,
        4_000,
    );
    assert!(result.is_err());
    assert_eq!(
        fixture
            .store
            .archived_count(&scene.id, &old_branch)
            .unwrap(),
        0
    );
    let context = fixture.store.prepare(&scene.id).unwrap();
    assert_eq!(context.branch_id, new_branch);
    assert!(context.summary.is_none());
}

#[test]
fn recap_reads_the_active_branch_summary() {
    let fixture = Fixture::new();
    let scene = fixture.scene();
    assert!(fixture.store.recap(&scene.id).unwrap().is_none());

    fixture.exchange(&scene, "第一句。", None, "回应。");
    let context = fixture.store.compaction_context(&scene.id).unwrap();
    let archived = context.turns[..1].to_vec();
    let boundary = context.turns[0].clone();
    fixture
        .store
        .commit_compaction(
            &scene.id,
            &context.branch_id,
            &archived,
            "这里是前情",
            &boundary.0.id,
            boundary.1,
            5_000,
        )
        .unwrap();

    let recap = fixture.store.recap(&scene.id).unwrap().unwrap();
    assert_eq!(recap.summary, "这里是前情");
    assert_eq!(
        recap.covers_through_turn_id.as_deref(),
        Some(boundary.0.id.as_str())
    );
    assert_eq!(recap.archived_turns, 1);

    let branch = fixture
        .store
        .create_branch(&scene.id, &boundary.0.id, 6_000)
        .unwrap();
    assert_ne!(branch, context.branch_id);
    assert!(
        fixture.store.recap(&scene.id).unwrap().is_none(),
        "a fresh branch has no recap of its own"
    );
}
