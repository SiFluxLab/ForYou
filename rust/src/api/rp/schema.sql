-- Roleplay storage. Every table is scene-scoped so a scene delete cascades.
-- Bump `user_version` and add a migration branch in `store::migrate` for changes.
-- Version 2 adds compacted summaries and the archived raw turns they replaced.

CREATE TABLE IF NOT EXISTS rp_meta (
    key TEXT PRIMARY KEY NOT NULL,
    value TEXT NOT NULL
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS rp_scenes (
    id TEXT PRIMARY KEY NOT NULL,
    card_id TEXT NOT NULL,
    title TEXT NOT NULL,
    world TEXT NOT NULL,
    state_json TEXT NOT NULL,
    active_branch_id TEXT NOT NULL,
    created_at_ms INTEGER NOT NULL,
    updated_at_ms INTEGER NOT NULL
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS rp_branches (
    id TEXT PRIMARY KEY NOT NULL,
    scene_id TEXT NOT NULL REFERENCES rp_scenes(id) ON DELETE CASCADE,
    parent_branch_id TEXT,
    from_turn_id TEXT,
    created_at_ms INTEGER NOT NULL
) WITHOUT ROWID;

CREATE INDEX IF NOT EXISTS rp_branches_scene ON rp_branches(scene_id, created_at_ms);

CREATE TABLE IF NOT EXISTS rp_lore (
    id TEXT PRIMARY KEY NOT NULL,
    scene_id TEXT NOT NULL REFERENCES rp_scenes(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    keys_json TEXT NOT NULL,
    content TEXT NOT NULL,
    constant INTEGER NOT NULL CHECK (constant IN (0, 1)),
    enabled INTEGER NOT NULL CHECK (enabled IN (0, 1)),
    position INTEGER NOT NULL
) WITHOUT ROWID;

CREATE INDEX IF NOT EXISTS rp_lore_scene ON rp_lore(scene_id, position);

CREATE TABLE IF NOT EXISTS rp_turns (
    id TEXT PRIMARY KEY NOT NULL,
    scene_id TEXT NOT NULL REFERENCES rp_scenes(id) ON DELETE CASCADE,
    branch_id TEXT NOT NULL REFERENCES rp_branches(id) ON DELETE CASCADE,
    seq INTEGER NOT NULL,
    kind TEXT NOT NULL CHECK (kind IN ('user', 'assistant', 'narration')),
    text TEXT NOT NULL,
    created_at_ms INTEGER NOT NULL,
    edited INTEGER NOT NULL DEFAULT 0 CHECK (edited IN (0, 1))
) WITHOUT ROWID;

CREATE INDEX IF NOT EXISTS rp_turns_branch ON rp_turns(scene_id, branch_id, seq);

-- Rewrites append a revision instead of overwriting the original row; reads
-- project the highest revision onto the turn.
CREATE TABLE IF NOT EXISTS rp_turn_revisions (
    turn_id TEXT NOT NULL REFERENCES rp_turns(id) ON DELETE CASCADE,
    revision INTEGER NOT NULL CHECK (revision > 0),
    text TEXT NOT NULL,
    instruction TEXT NOT NULL DEFAULT '',
    created_at_ms INTEGER NOT NULL,
    PRIMARY KEY (turn_id, revision)
) WITHOUT ROWID;

-- One rolling summary per branch. `covers_through_seq` marks the newest turn
-- already folded into it, so the model only replays later turns.
CREATE TABLE IF NOT EXISTS rp_summaries (
    scene_id TEXT NOT NULL REFERENCES rp_scenes(id) ON DELETE CASCADE,
    branch_id TEXT NOT NULL REFERENCES rp_branches(id) ON DELETE CASCADE,
    covers_through_turn_id TEXT NOT NULL,
    covers_through_seq INTEGER NOT NULL,
    summary TEXT NOT NULL,
    updated_at_ms INTEGER NOT NULL,
    PRIMARY KEY (scene_id, branch_id)
) WITHOUT ROWID;

-- Raw text is archived before it is folded into a summary; the archive is an
-- audit trail and is never shown on stage.
CREATE TABLE IF NOT EXISTS rp_archived_turns (
    turn_id TEXT PRIMARY KEY NOT NULL,
    scene_id TEXT NOT NULL REFERENCES rp_scenes(id) ON DELETE CASCADE,
    branch_id TEXT NOT NULL,
    seq INTEGER NOT NULL,
    kind TEXT NOT NULL,
    text TEXT NOT NULL,
    created_at_ms INTEGER NOT NULL
) WITHOUT ROWID;

CREATE INDEX IF NOT EXISTS rp_archived_branch ON rp_archived_turns(scene_id, branch_id, seq);

PRAGMA user_version = 2;
