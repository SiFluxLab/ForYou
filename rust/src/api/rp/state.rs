//! World state: patch semantics, character/location normalization and roster.
//!
//! A patch is JSON produced by the model (or by the backstage editor):
//!
//! ```json
//! {"time":"深夜","location":"书房",
//!  "characters":{"林晚":{"affinity":12,"status":"警惕","at":"窗边"},"周叙":null},
//!  "inventory":["铜钥匙"],"flags":{"雨停":true},"plot_threads":["谁拿走了信"]}
//! ```
//!
//! `time`/`location` replace, `characters` merge by name (`null` removes),
//! `inventory`/`plot_threads` replace the whole group, `flags` merge by key
//! (`null` removes). Unknown fields are rejected with a warning instead of
//! being written.
//!
//! The persisted DTO uses ordered vectors (not maps) so the generated Dart type
//! stays a plain value class that can be iterated.

use std::collections::HashSet;

use serde_json::{Map, Value};

use super::{RpCharacterStateDto, RpFlagDto, RpRosterDto, RpRosterEntryDto, RpStateDto};

pub(super) const CHARACTER_CAPACITY: usize = 100;
pub(super) const PLACE_CAPACITY: usize = 100;
pub(super) const ITEM_CAPACITY: usize = 60;
pub(super) const EVENT_CAPACITY: usize = 30;

pub(super) const KNOWN_FIELDS: [&str; 7] = [
    "time",
    "location",
    "characters",
    "inventory",
    "flags",
    "plot_threads",
    "roster",
];

/// Fresh scene state: the first world line becomes the place and the cast
/// starts with the chosen character card.
pub(super) fn default_state(world: &str, card_name: Option<&str>, now_ms: i64) -> RpStateDto {
    let location = world
        .lines()
        .map(str::trim)
        .find(|line| !line.is_empty())
        .map(|line| truncate(line, 24))
        .unwrap_or_default();
    let mut state = RpStateDto {
        location,
        ..RpStateDto::default()
    };
    if let Some(name) = card_name.map(str::trim).filter(|name| !name.is_empty()) {
        state.characters.push(RpCharacterStateDto {
            name: name.to_string(),
            ..RpCharacterStateDto::default()
        });
    }
    register_roster(&mut state, now_ms);
    state
}

pub(super) fn from_json(raw: &str) -> RpStateDto {
    serde_json::from_str(raw).unwrap_or_default()
}

pub(super) fn to_json(state: &RpStateDto) -> serde_json::Result<String> {
    serde_json::to_string(state)
}

/// Applies one patch in place and returns the warnings it produced. The caller
/// persists the state only after this returns, so a patch either lands whole or
/// not at all.
pub(super) fn apply_patch(state: &mut RpStateDto, patch: &Value, now_ms: i64) -> Vec<String> {
    let mut warnings = Vec::new();
    let Some(object) = patch.as_object() else {
        warnings.push("状态补丁必须是 JSON 对象，已整条忽略".to_string());
        state.warnings = warnings.clone();
        return warnings;
    };

    let placed = explicitly_placed_characters(object);

    if let Some(value) = object.get("time") {
        match value.as_str() {
            Some(time) => state.time = time.trim().to_string(),
            None => warnings.push("time 必须是字符串，已忽略".to_string()),
        }
    }

    let mut location_changed = false;
    if let Some(value) = object.get("location") {
        match value.as_str() {
            Some(location) => {
                let next = location.trim().to_string();
                location_changed = next != state.location;
                state.location = next;
            }
            None => warnings.push("location 必须是字符串，已忽略".to_string()),
        }
    }

    if let Some(value) = object.get("characters") {
        apply_characters(state, value, &mut warnings);
    }
    if let Some(value) = object.get("inventory") {
        if let Some(items) = string_list(value, "inventory", &mut warnings) {
            state.inventory = items;
        }
    }
    if let Some(value) = object.get("flags") {
        apply_flags(state, value, &mut warnings);
    }
    if let Some(value) = object.get("plot_threads") {
        if let Some(threads) = string_list(value, "plot_threads", &mut warnings) {
            state.plot_threads = threads;
        }
    }

    for key in object.keys() {
        if KNOWN_FIELDS.contains(&key.as_str()) {
            if key == "roster" {
                warnings.push("roster 由系统登记，补丁中的 roster 已忽略".to_string());
            }
            continue;
        }
        warnings.push(format!("未知的状态字段 {key}，已忽略"));
    }

    if location_changed {
        // Everyone follows the scene unless this patch explicitly placed them.
        for character in state.characters.iter_mut() {
            if !placed.contains(&normalize(&character.name)) {
                character.at.clear();
            }
        }
    }

    register_roster(state, now_ms);
    state.warnings = warnings.clone();
    warnings
}

fn apply_characters(state: &mut RpStateDto, value: &Value, warnings: &mut Vec<String>) {
    let Some(entries) = value.as_object() else {
        warnings.push("characters 必须是对象，已忽略".to_string());
        return;
    };
    for (raw_name, entry) in entries {
        let display = raw_name.trim();
        if display.is_empty() {
            warnings.push("角色名为空，已忽略".to_string());
            continue;
        }
        let existing = find_character(&state.characters, display);
        match entry {
            Value::Null => {
                if let Some(index) = existing {
                    state.characters.remove(index);
                }
            }
            Value::Object(fields) => match existing {
                Some(index) => {
                    merge_character(&mut state.characters[index], display, fields, warnings)
                }
                None => {
                    let mut character = RpCharacterStateDto {
                        name: display.to_string(),
                        ..RpCharacterStateDto::default()
                    };
                    merge_character(&mut character, display, fields, warnings);
                    state.characters.push(character);
                }
            },
            _ => warnings.push(format!("角色 {display} 的状态必须是对象或 null，已忽略")),
        }
    }
}

fn merge_character(
    slot: &mut RpCharacterStateDto,
    display: &str,
    fields: &Map<String, Value>,
    warnings: &mut Vec<String>,
) {
    for (field, value) in fields {
        match field.as_str() {
            "affinity" => match value.as_i64() {
                Some(affinity) => slot.affinity = affinity.clamp(-100, 100) as i32,
                None => warnings.push(format!("角色 {display} 的 affinity 必须是整数，已忽略")),
            },
            "status" => match value.as_str() {
                Some(status) => slot.status = status.trim().to_string(),
                None => warnings.push(format!("角色 {display} 的 status 必须是字符串，已忽略")),
            },
            "notes" => match value.as_str() {
                Some(notes) => slot.notes = notes.trim().to_string(),
                None => warnings.push(format!("角色 {display} 的 notes 必须是字符串，已忽略")),
            },
            "at" => match value.as_str() {
                Some(at) => slot.at = at.trim().to_string(),
                None => warnings.push(format!("角色 {display} 的 at 必须是字符串，已忽略")),
            },
            other => warnings.push(format!("角色 {display} 的未知字段 {other}，已忽略")),
        }
    }
}

fn apply_flags(state: &mut RpStateDto, value: &Value, warnings: &mut Vec<String>) {
    let Some(entries) = value.as_object() else {
        warnings.push("flags 必须是对象，已忽略".to_string());
        return;
    };
    for (raw_key, flag) in entries {
        let name = raw_key.trim();
        if name.is_empty() {
            warnings.push("flag 名为空，已忽略".to_string());
            continue;
        }
        let value = match flag {
            Value::Null => {
                state.flags.retain(|entry| entry.name != name);
                continue;
            }
            Value::Bool(flag) => if *flag { "true" } else { "false" }.to_string(),
            Value::Number(number) => number.to_string(),
            Value::String(text) => text.clone(),
            _ => {
                warnings.push(format!("flag {name} 的值必须是标量，已忽略"));
                continue;
            }
        };
        match state.flags.iter_mut().find(|entry| entry.name == name) {
            Some(entry) => entry.value = value,
            None => state.flags.push(RpFlagDto {
                name: name.to_string(),
                value,
            }),
        }
    }
}

fn string_list(value: &Value, field: &str, warnings: &mut Vec<String>) -> Option<Vec<String>> {
    let Some(items) = value.as_array() else {
        warnings.push(format!("{field} 必须是数组，已忽略"));
        return None;
    };
    let mut list = Vec::new();
    for item in items {
        match item.as_str() {
            Some(text) => {
                let text = text.trim();
                if !text.is_empty() && !list.iter().any(|existing| existing == text) {
                    list.push(text.to_string());
                }
            }
            None => warnings.push(format!("{field} 的条目必须是字符串，已跳过")),
        }
    }
    Some(list)
}

/// Characters this patch explicitly places with an `at` value. Everyone else
/// follows the scene when the location changes.
fn explicitly_placed_characters(object: &Map<String, Value>) -> HashSet<String> {
    let Some(entries) = object.get("characters").and_then(Value::as_object) else {
        return HashSet::new();
    };
    entries
        .iter()
        .filter(|(_, entry)| {
            entry
                .as_object()
                .and_then(|fields| fields.get("at"))
                .is_some_and(|at| at.is_string())
        })
        .map(|(name, _)| normalize(name))
        .collect()
}

fn normalize(name: &str) -> String {
    name.trim().to_lowercase()
}

fn find_character(characters: &[RpCharacterStateDto], name: &str) -> Option<usize> {
    let target = normalize(name);
    characters
        .iter()
        .position(|character| normalize(&character.name) == target)
}

/// Looks up one character by normalized name (tests and future editors).
#[cfg(test)]
pub(super) fn character<'a>(state: &'a RpStateDto, name: &str) -> Option<&'a RpCharacterStateDto> {
    let target = normalize(name);
    state
        .characters
        .iter()
        .find(|character| normalize(&character.name) == target)
}

/// Looks up one flag's value by exact (trimmed) key (tests and future editors).
#[cfg(test)]
pub(super) fn flag<'a>(state: &'a RpStateDto, name: &str) -> Option<&'a str> {
    state
        .flags
        .iter()
        .find(|entry| entry.name == name)
        .map(|entry| entry.value.as_str())
}

fn register_roster(state: &mut RpStateDto, now_ms: i64) {
    let mut characters: Vec<String> = state
        .characters
        .iter()
        .map(|character| character.name.trim().to_string())
        .filter(|name| !name.is_empty())
        .collect();
    characters.sort();
    register(
        &mut state.roster.characters,
        &characters,
        now_ms,
        CHARACTER_CAPACITY,
    );

    let mut places = Vec::new();
    if !state.location.trim().is_empty() {
        places.push(state.location.trim().to_string());
    }
    let mut character_places: Vec<String> = state
        .characters
        .iter()
        .map(|character| character.at.trim().to_string())
        .filter(|at| !at.is_empty())
        .collect();
    character_places.sort();
    places.extend(character_places);
    register(&mut state.roster.places, &places, now_ms, PLACE_CAPACITY);
    register(
        &mut state.roster.items,
        &state.inventory,
        now_ms,
        ITEM_CAPACITY,
    );
    register(
        &mut state.roster.events,
        &state.plot_threads,
        now_ms,
        EVENT_CAPACITY,
    );
}

fn register(entries: &mut Vec<RpRosterEntryDto>, names: &[String], now_ms: i64, capacity: usize) {
    for name in names {
        let name = name.trim();
        if name.is_empty() {
            continue;
        }
        let target = normalize(name);
        if entries.iter().any(|entry| normalize(&entry.name) == target) {
            continue;
        }
        entries.push(RpRosterEntryDto {
            name: name.to_string(),
            first_seen_at_ms: now_ms,
        });
    }
    trim(entries, capacity);
}

fn trim(entries: &mut Vec<RpRosterEntryDto>, capacity: usize) {
    while entries.len() > capacity {
        let oldest = entries
            .iter()
            .enumerate()
            .min_by_key(|(index, entry)| (entry.first_seen_at_ms, *index))
            .map(|(index, _)| index)
            .unwrap_or(0);
        entries.remove(oldest);
    }
}

/// Full roster index. Names are never shortened: a long name is more useful
/// than a truncated one, and times are optional for the model.
pub(super) fn roster_names(roster: &RpRosterDto) -> String {
    let mut lines = Vec::new();
    for (label, entries) in [
        ("角色", &roster.characters),
        ("地点", &roster.places),
        ("物品", &roster.items),
        ("剧情线", &roster.events),
    ] {
        if entries.is_empty() {
            continue;
        }
        let names: Vec<&str> = entries.iter().map(|entry| entry.name.trim()).collect();
        lines.push(format!("{label}（{}）：{}", names.len(), names.join("、")));
    }
    lines.join("\n")
}

fn truncate(text: &str, max: usize) -> String {
    if text.chars().count() <= max {
        return text.to_string();
    }
    text.chars().take(max).collect()
}
