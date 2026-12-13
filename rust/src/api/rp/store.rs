//! SQLite persistence for roleplay scenes, branches, turns, lore and summaries.
//!
//! One connection is reused behind a mutex. Every logical write runs inside an
//! immediate transaction, so a failure leaves no half-written exchange behind.
//! Reads project the newest turn revision and never mutate the original row.

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::Duration;

use rusqlite::{params, Connection, OptionalExtension, Row, Transaction, TransactionBehavior};
use serde_json::Value;

use super::state;
use super::{RpLoreDto, RpRecapDto, RpSceneDto, RpStateDto, RpTurnDto, DB_FILE};

pub(super) type DbResult<T> = Result<T, Box<dyn std::error::Error + Send + Sync>>;

const SCENE_SELECT: &str =
    "SELECT s.id, s.card_id, s.title, s.world, s.created_at_ms, s.updated_at_ms,
    (SELECT count(*) FROM rp_turns t
     WHERE t.scene_id = s.id AND t.branch_id = s.active_branch_id),
    s.state_json, s.active_branch_id
    FROM rp_scenes s";

const TURN_COLUMNS: &str = "t.id, t.scene_id, t.branch_id, t.kind,
    coalesce((SELECT v.text FROM rp_turn_revisions v
              WHERE v.turn_id = t.id ORDER BY v.revision DESC LIMIT 1), t.text),
    t.created_at_ms, t.edited, t.seq";

const TURN_LIMIT: u32 = 2_000;

pub(super) struct RpStore {
    path: PathBuf,
    connection: Mutex<Connection>,
}

/// A scene plus the state and branch the stage currently reads from.
pub(super) struct SceneRecord {
    pub dto: RpSceneDto,
    pub state: RpStateDto,
    pub active_branch_id: String,
}

pub(super) struct SummaryRow {
    pub covers_through_turn_id: String,
    pub covers_through_seq: i64,
    pub summary: String,
}

/// Everything the prompt builder needs for one model call.
pub(super) struct SceneContext {
    pub scene: RpSceneDto,
    pub branch_id: String,
    pub state: RpStateDto,
    /// Turns after the summary boundary, projected and ordered.
    pub turns: Vec<RpTurnDto>,
    pub lore: Vec<RpLoreDto>,
    pub summary: Option<String>,
}

pub(super) struct CompactionContext {
    pub scene: RpSceneDto,
    pub branch_id: String,
    /// Turns not yet folded into a summary, with branch-local sequence.
    pub turns: Vec<(RpTurnDto, i64)>,
    pub summary: Option<String>,
}

pub(super) struct ExchangeDraft {
    pub scene_id: String,
    pub branch_id: String,
    pub user_text: String,
    pub assistant_text: String,
    pub narration: Option<String>,
    pub state_patch: Option<Value>,
}

pub(super) struct ExchangeTurns {
    pub narration: Option<RpTurnDto>,
    pub assistant: RpTurnDto,
    pub state: RpStateDto,
}

pub(super) struct RevisionDraft {
    pub scene_id: String,
    pub turn_id: String,
    pub text: String,
    pub instruction: String,
    pub state_patch: Option<Value>,
}

pub(super) struct RevisionResult {
    pub turn: RpTurnDto,
    pub state: RpStateDto,
}

#[cfg(test)]
std::thread_local! {
    /// Thread-local so parallel tests cannot steal each other's injected failure.
    static FAIL_NEXT_WRITE: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

#[cfg(test)]
pub(super) fn fail_next_write() {
    FAIL_NEXT_WRITE.with(|flag| flag.set(true));
}

#[cfg(test)]
fn inject_write_failure() -> DbResult<()> {
    FAIL_NEXT_WRITE.with(|flag| {
        if flag.replace(false) {
            Err("测试注入的写入失败".into())
        } else {
            Ok(())
        }
    })
}

#[cfg(not(test))]
fn inject_write_failure() -> DbResult<()> {
    Ok(())
}

impl RpStore {
    pub(super) fn open(root: &Path) -> DbResult<Self> {
        fs::create_dir_all(root)?;
        let path = root.join(DB_FILE);
        let mut connection = Connection::open(&path)?;
        connection.busy_timeout(Duration::from_secs(5))?;
        connection.execute_batch(
            "PRAGMA foreign_keys = ON; PRAGMA journal_mode = WAL; PRAGMA synchronous = FULL;",
        )?;
        migrate(&mut connection)?;
        Ok(Self {
            path,
            connection: Mutex::new(connection),
        })
    }

    pub(super) fn path(&self) -> &Path {
        &self.path
    }

    fn lock(&self) -> std::sync::MutexGuard<'_, Connection> {
        self.connection
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    pub(super) fn mode(&self) -> DbResult<Option<String>> {
        let db = self.lock();
        Ok(db
            .query_row("SELECT value FROM rp_meta WHERE key = 'mode'", [], |row| {
                row.get(0)
            })
            .optional()?)
    }

    pub(super) fn set_mode(&self, mode: &str) -> DbResult<()> {
        let db = self.lock();
        db.execute(
            "INSERT INTO rp_meta(key, value) VALUES ('mode', ?1)
             ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            params![mode],
        )?;
        Ok(())
    }

    pub(super) fn create_scene(
        &self,
        card_id: &str,
        title: &str,
        world: &str,
        state: &RpStateDto,
        now: i64,
    ) -> DbResult<RpSceneDto> {
        let mut db = self.lock();
        let tx = db.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let id = crate::background_inbox::unique_id("rp_scene");
        let branch = crate::background_inbox::unique_id("rp_branch");
        let state_json = state::to_json(state)?;
        tx.execute(
            "INSERT INTO rp_scenes(id, card_id, title, world, state_json, active_branch_id,
                 created_at_ms, updated_at_ms)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?7)",
            params![id, card_id, title, world, state_json, branch, now],
        )?;
        tx.execute(
            "INSERT INTO rp_branches(id, scene_id, parent_branch_id, from_turn_id, created_at_ms)
             VALUES (?1, ?2, NULL, NULL, ?3)",
            params![branch, id, now],
        )?;
        tx.commit()?;
        Ok(RpSceneDto {
            id,
            card_id: card_id.to_string(),
            title: title.to_string(),
            world: world.to_string(),
            created_at_ms: now,
            updated_at_ms: now,
            turn_count: 0,
        })
    }

    pub(super) fn scenes(&self) -> DbResult<Vec<RpSceneDto>> {
        let db = self.lock();
        let sql = format!("{SCENE_SELECT} ORDER BY s.updated_at_ms DESC, s.id");
        let mut stmt = db.prepare(&sql)?;
        let rows = stmt.query_map([], scene_from_row)?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    pub(super) fn scene(&self, scene_id: &str) -> DbResult<Option<RpSceneDto>> {
        let db = self.lock();
        Ok(read_scene_record(&db, scene_id)?.map(|record| record.dto))
    }

    pub(super) fn delete_scene(&self, scene_id: &str) -> DbResult<()> {
        let db = self.lock();
        db.execute("DELETE FROM rp_scenes WHERE id = ?1", params![scene_id])?;
        Ok(())
    }

    pub(super) fn active_branch(&self, scene_id: &str) -> DbResult<Option<String>> {
        let db = self.lock();
        Ok(db
            .query_row(
                "SELECT active_branch_id FROM rp_scenes WHERE id = ?1",
                params![scene_id],
                |row| row.get(0),
            )
            .optional()?)
    }

    pub(super) fn state(&self, scene_id: &str) -> DbResult<RpStateDto> {
        let db = self.lock();
        read_scene_record(&db, scene_id)?
            .map(|record| record.state)
            .ok_or_else(|| "场景不存在".into())
    }

    pub(super) fn turns(
        &self,
        scene_id: &str,
        branch_id: Option<&str>,
        limit: u32,
    ) -> DbResult<Vec<RpTurnDto>> {
        let db = self.lock();
        let record = read_scene_record(&db, scene_id)?.ok_or("场景不存在")?;
        let branch = match branch_id.map(str::trim).filter(|branch| !branch.is_empty()) {
            Some(branch) => branch.to_string(),
            None => record.active_branch_id,
        };
        ensure_branch(&db, scene_id, &branch)?;
        let rows = read_turn_rows(&db, scene_id, &branch, limit, None, None)?;
        Ok(rows.into_iter().map(|(turn, _)| turn).collect())
    }

    pub(super) fn lore(&self, scene_id: &str) -> DbResult<Vec<RpLoreDto>> {
        let db = self.lock();
        if read_scene_record(&db, scene_id)?.is_none() {
            return Err("场景不存在".into());
        }
        read_lore(&db, scene_id)
    }

    /// Full-text search over title, keys and body; used by the backstage panel
    /// when the stage only carries hit titles.
    pub(super) fn lore_search(&self, scene_id: &str, query: &str) -> DbResult<Vec<RpLoreDto>> {
        let db = self.lock();
        if read_scene_record(&db, scene_id)?.is_none() {
            return Err("场景不存在".into());
        }
        let needle = query.trim().to_lowercase();
        let entries = read_lore(&db, scene_id)?;
        Ok(entries
            .into_iter()
            .filter(|entry| entry.enabled)
            .filter(|entry| {
                if needle.is_empty() {
                    return true;
                }
                entry.title.to_lowercase().contains(&needle)
                    || entry
                        .keys
                        .iter()
                        .any(|key| key.to_lowercase().contains(&needle))
                    || entry.content.to_lowercase().contains(&needle)
            })
            .take(50)
            .collect())
    }

    pub(super) fn save_lore(&self, lore: RpLoreDto, now: i64) -> DbResult<RpLoreDto> {
        let mut db = self.lock();
        let tx = db.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let scene_exists: bool = tx.query_row(
            "SELECT EXISTS(SELECT 1 FROM rp_scenes WHERE id = ?1)",
            params![lore.scene_id],
            |row| row.get(0),
        )?;
        if !scene_exists {
            return Err("场景不存在".into());
        }
        let id = if lore.id.trim().is_empty() {
            crate::background_inbox::unique_id("rp_lore")
        } else {
            lore.id.trim().to_string()
        };
        let owner: Option<String> = tx
            .query_row(
                "SELECT scene_id FROM rp_lore WHERE id = ?1",
                params![id],
                |row| row.get(0),
            )
            .optional()?;
        if owner.is_some_and(|owner| owner != lore.scene_id) {
            return Err("设定条目不属于这个场景".into());
        }
        let keys_json = serde_json::to_string(&lore.keys)?;
        tx.execute(
            "INSERT INTO rp_lore(id, scene_id, title, keys_json, content, constant, enabled, position)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7,
                 (SELECT coalesce(max(position), 0) + 1 FROM rp_lore WHERE scene_id = ?2))
             ON CONFLICT(id) DO UPDATE SET title = excluded.title, keys_json = excluded.keys_json,
                 content = excluded.content, constant = excluded.constant, enabled = excluded.enabled",
            params![
                id,
                lore.scene_id,
                lore.title,
                keys_json,
                lore.content,
                lore.constant,
                lore.enabled
            ],
        )?;
        tx.execute(
            "UPDATE rp_scenes SET updated_at_ms = ?2 WHERE id = ?1",
            params![lore.scene_id, now],
        )?;
        tx.commit()?;
        Ok(RpLoreDto {
            id,
            scene_id: lore.scene_id,
            title: lore.title,
            keys: lore.keys,
            content: lore.content,
            constant: lore.constant,
            enabled: lore.enabled,
        })
    }

    pub(super) fn delete_lore(&self, scene_id: &str, lore_id: &str) -> DbResult<()> {
        let db = self.lock();
        db.execute(
            "DELETE FROM rp_lore WHERE scene_id = ?1 AND id = ?2",
            params![scene_id, lore_id],
        )?;
        Ok(())
    }

    /// Applies a state patch transactionally and returns the patched state with
    /// its warnings populated.
    pub(super) fn patch_state(
        &self,
        scene_id: &str,
        patch: &Value,
        now: i64,
    ) -> DbResult<RpStateDto> {
        let mut db = self.lock();
        let tx = db.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let state = next_state(&tx, scene_id, Some(patch), now)?;
        tx.execute(
            "UPDATE rp_scenes SET state_json = ?2, updated_at_ms = ?3 WHERE id = ?1",
            params![scene_id, state::to_json(&state)?, now],
        )?;
        inject_write_failure()?;
        tx.commit()?;
        Ok(state)
    }

    pub(super) fn recap(&self, scene_id: &str) -> DbResult<Option<RpRecapDto>> {
        let db = self.lock();
        let record = read_scene_record(&db, scene_id)?.ok_or("场景不存在")?;
        let Some(summary) = read_summary(&db, scene_id, &record.active_branch_id)? else {
            return Ok(None);
        };
        let archived: i64 = db.query_row(
            "SELECT count(*) FROM rp_archived_turns
             WHERE scene_id = ?1 AND branch_id = ?2 AND seq <= ?3",
            params![
                scene_id,
                record.active_branch_id,
                summary.covers_through_seq
            ],
            |row| row.get(0),
        )?;
        Ok(Some(RpRecapDto {
            summary: summary.summary,
            covers_through_turn_id: Some(summary.covers_through_turn_id),
            archived_turns: u32::try_from(archived).unwrap_or(0),
        }))
    }

    pub(super) fn prepare(&self, scene_id: &str) -> DbResult<SceneContext> {
        let db = self.lock();
        let record = read_scene_record(&db, scene_id)?.ok_or("场景不存在")?;
        let summary = read_summary(&db, scene_id, &record.active_branch_id)?;
        let after = summary.as_ref().map(|row| row.covers_through_seq);
        let rows = read_turn_rows(&db, scene_id, &record.active_branch_id, 0, None, after)?;
        let lore = read_lore(&db, scene_id)?;
        Ok(SceneContext {
            scene: record.dto,
            branch_id: record.active_branch_id,
            state: record.state,
            turns: rows.into_iter().map(|(turn, _)| turn).collect(),
            lore,
            summary: summary.map(|row| row.summary),
        })
    }

    /// Context for rewriting one assistant turn: its branch, only earlier
    /// turns, and the same summary boundary the stage would use.
    pub(super) fn rewrite_context(&self, scene_id: &str, turn_id: &str) -> DbResult<SceneContext> {
        let db = self.lock();
        let (turn, seq) = read_turn_with_seq(&db, scene_id, turn_id)?.ok_or("找不到这个回合")?;
        let record = read_scene_record(&db, scene_id)?.ok_or("场景不存在")?;
        let summary = read_summary(&db, scene_id, &turn.branch_id)?;
        let after = summary.as_ref().map(|row| row.covers_through_seq);
        let rows = read_turn_rows(&db, scene_id, &turn.branch_id, 0, Some(seq), after)?;
        let lore = read_lore(&db, scene_id)?;
        Ok(SceneContext {
            scene: record.dto,
            branch_id: turn.branch_id,
            state: record.state,
            turns: rows.into_iter().map(|(row, _)| row).collect(),
            lore,
            summary: summary.map(|row| row.summary),
        })
    }

    pub(super) fn commit_exchange(
        &self,
        draft: ExchangeDraft,
        now: i64,
    ) -> DbResult<ExchangeTurns> {
        let mut db = self.lock();
        let tx = db.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let state = next_state(&tx, &draft.scene_id, draft.state_patch.as_ref(), now)?;
        let seq: i64 = tx.query_row(
            "SELECT coalesce(max(seq), 0) FROM rp_turns WHERE scene_id = ?1 AND branch_id = ?2",
            params![draft.scene_id, draft.branch_id],
            |row| row.get(0),
        )?;
        let mut next = seq;
        next += 1;
        insert_turn(
            &tx,
            &draft.scene_id,
            &draft.branch_id,
            next,
            "user",
            &draft.user_text,
            now,
        )?;
        let narration = match draft
            .narration
            .as_deref()
            .map(str::trim)
            .filter(|text| !text.is_empty())
        {
            Some(text) => {
                next += 1;
                Some(insert_turn(
                    &tx,
                    &draft.scene_id,
                    &draft.branch_id,
                    next,
                    "narration",
                    text,
                    now + 1,
                )?)
            }
            None => None,
        };
        next += 1;
        let assistant = insert_turn(
            &tx,
            &draft.scene_id,
            &draft.branch_id,
            next,
            "assistant",
            &draft.assistant_text,
            now + 2,
        )?;
        tx.execute(
            "UPDATE rp_scenes SET updated_at_ms = ?2, state_json = ?3 WHERE id = ?1",
            params![draft.scene_id, now, state::to_json(&state)?],
        )?;
        inject_write_failure()?;
        tx.commit()?;
        Ok(ExchangeTurns {
            narration,
            assistant,
            state,
        })
    }

    pub(super) fn append_revision(
        &self,
        draft: RevisionDraft,
        now: i64,
    ) -> DbResult<RevisionResult> {
        let mut db = self.lock();
        let tx = db.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let (turn, _) =
            read_turn_with_seq(&tx, &draft.scene_id, &draft.turn_id)?.ok_or("找不到这个回合")?;
        if turn.kind != "assistant" {
            return Err("只有角色的回合可以改稿".into());
        }
        let revision: i64 = tx.query_row(
            "SELECT coalesce(max(revision), 0) + 1 FROM rp_turn_revisions WHERE turn_id = ?1",
            params![draft.turn_id],
            |row| row.get(0),
        )?;
        tx.execute(
            "INSERT INTO rp_turn_revisions(turn_id, revision, text, instruction, created_at_ms)
             VALUES (?1, ?2, ?3, ?4, ?5)",
            params![draft.turn_id, revision, draft.text, draft.instruction, now],
        )?;
        tx.execute(
            "UPDATE rp_turns SET edited = 1 WHERE id = ?1",
            params![draft.turn_id],
        )?;
        let state = next_state(&tx, &draft.scene_id, draft.state_patch.as_ref(), now)?;
        tx.execute(
            "UPDATE rp_scenes SET updated_at_ms = ?2, state_json = ?3 WHERE id = ?1",
            params![draft.scene_id, now, state::to_json(&state)?],
        )?;
        inject_write_failure()?;
        tx.commit()?;
        let mut edited = turn;
        edited.text = draft.text.trim().to_string();
        edited.edited = true;
        Ok(RevisionResult {
            turn: edited,
            state,
        })
    }

    /// Copies the projected visible prefix of a branch into a new branch and
    /// makes it the scene's active branch.
    pub(super) fn create_branch(
        &self,
        scene_id: &str,
        from_turn_id: &str,
        now: i64,
    ) -> DbResult<String> {
        let mut db = self.lock();
        let tx = db.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let (source, seq) =
            read_turn_with_seq(&tx, scene_id, from_turn_id)?.ok_or("找不到这个回合")?;
        let prefix = read_turn_rows(&tx, scene_id, &source.branch_id, 0, Some(seq + 1), None)?;
        let branch_id = crate::background_inbox::unique_id("rp_branch");
        tx.execute(
            "INSERT INTO rp_branches(id, scene_id, parent_branch_id, from_turn_id, created_at_ms)
             VALUES (?1, ?2, ?3, ?4, ?5)",
            params![branch_id, scene_id, source.branch_id, from_turn_id, now],
        )?;
        {
            let mut insert = tx.prepare(
                "INSERT INTO rp_turns(id, scene_id, branch_id, seq, kind, text, created_at_ms, edited)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
            )?;
            for (turn, turn_seq) in &prefix {
                let copy_id = crate::background_inbox::unique_id("rp_turn");
                insert.execute(params![
                    copy_id,
                    scene_id,
                    branch_id,
                    turn_seq,
                    turn.kind,
                    turn.text,
                    turn.created_at_ms,
                    turn.edited
                ])?;
            }
        }
        tx.execute(
            "UPDATE rp_scenes SET active_branch_id = ?2, updated_at_ms = ?3 WHERE id = ?1",
            params![scene_id, branch_id, now],
        )?;
        inject_write_failure()?;
        tx.commit()?;
        Ok(branch_id)
    }

    #[cfg(test)]
    pub(super) fn archived_count(&self, scene_id: &str, branch_id: &str) -> DbResult<u32> {
        let db = self.lock();
        let count: i64 = db.query_row(
            "SELECT count(*) FROM rp_archived_turns WHERE scene_id = ?1 AND branch_id = ?2",
            params![scene_id, branch_id],
            |row| row.get(0),
        )?;
        Ok(u32::try_from(count).unwrap_or(0))
    }

    pub(super) fn compaction_context(&self, scene_id: &str) -> DbResult<CompactionContext> {
        let db = self.lock();
        let record = read_scene_record(&db, scene_id)?.ok_or("场景不存在")?;
        let summary = read_summary(&db, scene_id, &record.active_branch_id)?;
        let after = summary.as_ref().map(|row| row.covers_through_seq);
        let rows = read_turn_rows(&db, scene_id, &record.active_branch_id, 0, None, after)?;
        Ok(CompactionContext {
            scene: record.dto,
            branch_id: record.active_branch_id,
            turns: rows,
            summary: summary.map(|row| row.summary),
        })
    }

    /// Leaf guard: the summary only lands if the branch captured before the
    /// model call is still the active branch. Archived raw turns are written in
    /// the same transaction, before the summary.
    pub(super) fn commit_compaction(
        &self,
        scene_id: &str,
        branch_id: &str,
        archived: &[(RpTurnDto, i64)],
        summary: &str,
        covers_through_turn_id: &str,
        covers_through_seq: i64,
        now: i64,
    ) -> DbResult<()> {
        let mut db = self.lock();
        let tx = db.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let active: Option<String> = tx
            .query_row(
                "SELECT active_branch_id FROM rp_scenes WHERE id = ?1",
                params![scene_id],
                |row| row.get(0),
            )
            .optional()?;
        let active = active.ok_or("场景不存在")?;
        if active != branch_id {
            return Err("分支已切换，本次压缩已丢弃".into());
        }
        {
            let mut insert = tx.prepare(
                "INSERT INTO rp_archived_turns(turn_id, scene_id, branch_id, seq, kind, text, created_at_ms)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
                 ON CONFLICT(turn_id) DO NOTHING",
            )?;
            for (turn, seq) in archived {
                insert.execute(params![
                    turn.id,
                    scene_id,
                    branch_id,
                    seq,
                    turn.kind,
                    turn.text,
                    turn.created_at_ms
                ])?;
            }
        }
        tx.execute(
            "INSERT INTO rp_summaries(scene_id, branch_id, covers_through_turn_id,
                 covers_through_seq, summary, updated_at_ms)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)
             ON CONFLICT(scene_id, branch_id) DO UPDATE SET
                 covers_through_turn_id = excluded.covers_through_turn_id,
                 covers_through_seq = excluded.covers_through_seq,
                 summary = excluded.summary, updated_at_ms = excluded.updated_at_ms",
            params![
                scene_id,
                branch_id,
                covers_through_turn_id,
                covers_through_seq,
                summary,
                now
            ],
        )?;
        tx.execute(
            "UPDATE rp_scenes SET updated_at_ms = ?2 WHERE id = ?1",
            params![scene_id, now],
        )?;
        inject_write_failure()?;
        tx.commit()?;
        Ok(())
    }
}

fn migrate(connection: &mut Connection) -> DbResult<()> {
    let version: i64 = connection.pragma_query_value(None, "user_version", |row| row.get(0))?;
    match version {
        0 | 1 => {
            let tx = connection.transaction_with_behavior(TransactionBehavior::Immediate)?;
            tx.execute_batch(include_str!("schema.sql"))?;
            tx.commit()?;
        }
        2 => {}
        other => return Err(format!("扮演数据库版本 {other} 不受支持").into()),
    }
    Ok(())
}

fn scene_from_row(row: &Row<'_>) -> rusqlite::Result<RpSceneDto> {
    Ok(RpSceneDto {
        id: row.get(0)?,
        card_id: row.get(1)?,
        title: row.get(2)?,
        world: row.get(3)?,
        created_at_ms: row.get(4)?,
        updated_at_ms: row.get(5)?,
        turn_count: u32::try_from(row.get::<_, i64>(6)?).unwrap_or(0),
    })
}

fn read_scene_record(db: &Connection, scene_id: &str) -> DbResult<Option<SceneRecord>> {
    let sql = format!("{SCENE_SELECT} WHERE s.id = ?1");
    let mut stmt = db.prepare(&sql)?;
    let row = stmt
        .query_row(params![scene_id], |row| {
            Ok((
                scene_from_row(row)?,
                row.get::<_, String>(7)?,
                row.get::<_, String>(8)?,
            ))
        })
        .optional()?;
    let Some((dto, state_json, active_branch_id)) = row else {
        return Ok(None);
    };
    Ok(Some(SceneRecord {
        dto,
        state: state::from_json(&state_json),
        active_branch_id,
    }))
}

fn turn_from_row(row: &Row<'_>) -> rusqlite::Result<RpTurnDto> {
    Ok(RpTurnDto {
        id: row.get(0)?,
        scene_id: row.get(1)?,
        branch_id: row.get(2)?,
        kind: row.get(3)?,
        text: row.get(4)?,
        created_at_ms: row.get(5)?,
        edited: row.get(6)?,
    })
}

fn read_turn_rows(
    db: &Connection,
    scene_id: &str,
    branch_id: &str,
    limit: u32,
    before_seq: Option<i64>,
    after_seq: Option<i64>,
) -> DbResult<Vec<(RpTurnDto, i64)>> {
    let limit = if limit == 0 {
        TURN_LIMIT
    } else {
        limit.min(TURN_LIMIT)
    };
    let sql = format!(
        "SELECT {TURN_COLUMNS} FROM rp_turns t
         WHERE t.scene_id = ?1 AND t.branch_id = ?2 AND t.seq < ?3 AND t.seq > ?4
         ORDER BY t.seq DESC LIMIT ?5"
    );
    let mut stmt = db.prepare(&sql)?;
    let rows = stmt.query_map(
        params![
            scene_id,
            branch_id,
            before_seq.unwrap_or(i64::MAX),
            after_seq.unwrap_or(i64::MIN),
            i64::from(limit)
        ],
        |row| Ok((turn_from_row(row)?, row.get::<_, i64>(7)?)),
    )?;
    let mut turns: Vec<(RpTurnDto, i64)> = rows.collect::<rusqlite::Result<_>>()?;
    turns.reverse();
    Ok(turns)
}

fn read_turn_with_seq(
    db: &Connection,
    scene_id: &str,
    turn_id: &str,
) -> DbResult<Option<(RpTurnDto, i64)>> {
    let sql = format!("SELECT {TURN_COLUMNS} FROM rp_turns t WHERE t.scene_id = ?1 AND t.id = ?2");
    let mut stmt = db.prepare(&sql)?;
    let row = stmt
        .query_row(params![scene_id, turn_id], |row| {
            Ok((turn_from_row(row)?, row.get::<_, i64>(7)?))
        })
        .optional()?;
    Ok(row)
}

fn ensure_branch(db: &Connection, scene_id: &str, branch_id: &str) -> DbResult<()> {
    let exists: bool = db.query_row(
        "SELECT EXISTS(SELECT 1 FROM rp_branches WHERE id = ?1 AND scene_id = ?2)",
        params![branch_id, scene_id],
        |row| row.get(0),
    )?;
    if exists {
        Ok(())
    } else {
        Err("分支不存在".into())
    }
}

fn read_lore(db: &Connection, scene_id: &str) -> DbResult<Vec<RpLoreDto>> {
    let mut stmt = db.prepare(
        "SELECT id, scene_id, title, keys_json, content, constant, enabled
         FROM rp_lore WHERE scene_id = ?1 ORDER BY position, id",
    )?;
    let rows = stmt.query_map(params![scene_id], |row| {
        let keys_json: String = row.get(3)?;
        Ok(RpLoreDto {
            id: row.get(0)?,
            scene_id: row.get(1)?,
            title: row.get(2)?,
            keys: serde_json::from_str(&keys_json).unwrap_or_default(),
            content: row.get(4)?,
            constant: row.get(5)?,
            enabled: row.get(6)?,
        })
    })?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

fn read_summary(db: &Connection, scene_id: &str, branch_id: &str) -> DbResult<Option<SummaryRow>> {
    Ok(db
        .query_row(
            "SELECT covers_through_turn_id, covers_through_seq, summary FROM rp_summaries
             WHERE scene_id = ?1 AND branch_id = ?2",
            params![scene_id, branch_id],
            |row| {
                Ok(SummaryRow {
                    covers_through_turn_id: row.get(0)?,
                    covers_through_seq: row.get(1)?,
                    summary: row.get(2)?,
                })
            },
        )
        .optional()?)
}

fn insert_turn(
    tx: &Transaction<'_>,
    scene_id: &str,
    branch_id: &str,
    seq: i64,
    kind: &str,
    text: &str,
    created_at_ms: i64,
) -> DbResult<RpTurnDto> {
    let id = crate::background_inbox::unique_id("rp_turn");
    tx.execute(
        "INSERT INTO rp_turns(id, scene_id, branch_id, seq, kind, text, created_at_ms, edited)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, 0)",
        params![id, scene_id, branch_id, seq, kind, text, created_at_ms],
    )?;
    Ok(RpTurnDto {
        id,
        scene_id: scene_id.to_string(),
        branch_id: branch_id.to_string(),
        kind: kind.to_string(),
        text: text.to_string(),
        created_at_ms,
        edited: false,
    })
}

fn next_state(
    db: &Connection,
    scene_id: &str,
    patch: Option<&Value>,
    now_ms: i64,
) -> DbResult<RpStateDto> {
    let raw: Option<String> = db
        .query_row(
            "SELECT state_json FROM rp_scenes WHERE id = ?1",
            params![scene_id],
            |row| row.get(0),
        )
        .optional()?;
    let mut state = state::from_json(&raw.ok_or("场景不存在")?);
    if let Some(patch) = patch {
        state::apply_patch(&mut state, patch, now_ms);
    }
    Ok(state)
}
