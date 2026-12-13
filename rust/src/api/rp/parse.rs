//! Tolerant parsing of the roleplay reply grammar.
//!
//! The model is asked for an optional `[[NARRATION]]` block, an optional
//! `[[CHOICE: … | …]]` line and an optional `[[SCENE: …]]` line. Models drift:
//! they use full-width colons, forget a closing bracket, or nest brackets in a
//! choice label. Every marker is therefore scanned with balanced brackets and a
//! line-bounded fallback instead of naive string splitting.

pub(super) struct ParsedReply {
    pub body: String,
    /// Leading prose block, when the reply separates narration from dialogue.
    pub narration: Option<String>,
    /// 2–4 cleaned choice labels; empty when the reply offered none.
    pub choices: Vec<String>,
    /// World state patch carried by an optional `[[RP_PATCH: {…}]]` line.
    pub patch: Option<serde_json::Value>,
}

struct Marker {
    start: usize,
    end: usize,
    label: String,
    value: String,
    /// Byte offset where the marker payload starts (`end` when the brackets
    /// closed normally, the first payload byte when the closer is missing).
    content_start: usize,
}

pub(super) fn parse_reply(raw: &str) -> ParsedReply {
    let text = raw.replace("\r\n", "\n").replace('\r', "\n");
    let markers = scan_markers(&text);
    let mut choices = Vec::new();
    let mut patch = None;
    let mut removed = Vec::new();
    for marker in &markers {
        match marker.label.as_str() {
            "CHOICE" | "CHOICES" | "OPTION" | "OPTIONS" => {
                choices.extend(split_choices(&marker.value));
                removed.push((marker.start, marker.end));
            }
            "RP_PATCH" | "PATCH" | "STATE_PATCH" => {
                if let Ok(value) = serde_json::from_str::<serde_json::Value>(&marker.value) {
                    if value.is_object() {
                        patch = Some(value);
                    }
                }
                removed.push((marker.start, marker.end));
            }
            _ => {}
        }
    }
    let cleaned = remove_ranges(&text, &removed);
    let (narration, body) = split_narration(&cleaned);
    ParsedReply {
        body: tidy(&body),
        narration: narration
            .map(|text| tidy(&text))
            .filter(|text| !text.is_empty()),
        choices: dedupe_choices(choices),
        patch,
    }
}

fn opener_len(text: &str, index: usize) -> Option<usize> {
    let rest = text.get(index..)?;
    for opener in ["[[", "［［", "【【"] {
        if rest.starts_with(opener) {
            return Some(opener.len());
        }
    }
    None
}

fn closer_len(text: &str, index: usize) -> Option<usize> {
    let rest = text.get(index..)?;
    for closer in ["]]", "］］", "】】"] {
        if rest.starts_with(closer) {
            return Some(closer.len());
        }
    }
    None
}

fn is_single_closer(ch: char) -> bool {
    matches!(ch, ']' | '］' | '】')
}

fn scan_markers(text: &str) -> Vec<Marker> {
    let mut markers = Vec::new();
    let mut index = 0;
    while index < text.len() {
        let Some(open_len) = opener_len(text, index) else {
            index += next_char_len(text, index);
            continue;
        };
        let body = index + open_len;
        let mut label_end = body;
        for (offset, ch) in text[body..].char_indices() {
            if ch.is_alphanumeric() || ch == '_' || ch == '/' {
                label_end = body + offset + ch.len_utf8();
            } else {
                break;
            }
        }
        let label = text[body..label_end].trim().to_ascii_uppercase();
        let mut value_start = label_end;
        while let Some(ch) = text[value_start..].chars().next() {
            if ch == ' ' || ch == '\t' {
                value_start += ch.len_utf8();
            } else {
                break;
            }
        }
        let mut has_colon = false;
        if let Some(ch) = text[value_start..].chars().next() {
            if ch == ':' || ch == '：' {
                has_colon = true;
                value_start += ch.len_utf8();
            }
        }
        let (value_end, end, closed) = matching_end(text, value_start);
        let value = if has_colon {
            text[value_start..value_end].trim().to_string()
        } else {
            String::new()
        };
        let content_start = if closed { end } else { value_start };
        let end = end.max(index + open_len);
        markers.push(Marker {
            start: index,
            end,
            label,
            value,
            content_start,
        });
        index = end;
    }
    markers
}

fn next_char_len(text: &str, index: usize) -> usize {
    text[index..].chars().next().map_or(1, char::len_utf8)
}

/// Returns `(payload_end, marker_end, closed)` for a marker body starting at
/// `start`, tracking nested bracket pairs so a label may contain `[[…]]`.
fn matching_end(text: &str, start: usize) -> (usize, usize, bool) {
    let mut depth = 1usize;
    let mut index = start;
    while index < text.len() {
        if let Some(len) = closer_len(text, index) {
            depth -= 1;
            if depth == 0 {
                return (index, index + len, true);
            }
            index += len;
            continue;
        }
        if let Some(len) = opener_len(text, index) {
            depth += 1;
            index += len;
            continue;
        }
        let Some(ch) = text[index..].chars().next() else {
            break;
        };
        if is_single_closer(ch) {
            depth -= 1;
            if depth == 0 {
                return (index, index + ch.len_utf8(), true);
            }
        }
        index += ch.len_utf8();
    }
    // Missing closer: stop at the end of the line so following prose survives.
    let line_end = text[start..]
        .find('\n')
        .map_or(text.len(), |offset| start + offset);
    (line_end, line_end, false)
}

fn remove_ranges(text: &str, ranges: &[(usize, usize)]) -> String {
    if ranges.is_empty() {
        return text.to_string();
    }
    let mut sorted = ranges.to_vec();
    sorted.sort_unstable();
    let mut out = String::with_capacity(text.len());
    let mut cursor = 0;
    for (start, end) in sorted {
        if start < cursor || end > text.len() || start > end {
            continue;
        }
        if start > cursor {
            out.push_str(&text[cursor..start]);
        }
        cursor = end;
    }
    if cursor < text.len() {
        out.push_str(&text[cursor..]);
    }
    out
}

fn split_narration(text: &str) -> (Option<String>, String) {
    let trimmed = text.trim_start();
    let lead = text.len() - trimmed.len();
    let markers = scan_markers(text);
    if let Some(open) = markers
        .iter()
        .find(|marker| marker.start == lead && marker.label == "NARRATION")
    {
        let start = open.content_start;
        if let Some(close) = markers.iter().find(|marker| {
            marker.start >= start
                && matches!(marker.label.as_str(), "/NARRATION" | "DIALOGUE" | "/")
        }) {
            let narration = text[start..close.start].trim();
            let body = text[close.end..].trim();
            if !narration.is_empty() && !body.is_empty() {
                return (Some(narration.to_string()), body.to_string());
            }
        }
        let rest = &text[start..];
        if let Some(offset) = rest.find("\n\n") {
            let narration = rest[..offset].trim();
            let body = rest[offset..].trim();
            if !narration.is_empty() && !body.is_empty() {
                return (Some(narration.to_string()), body.to_string());
            }
        }
        // A marker alone with no separate dialogue block: the marker is noise.
        return (None, rest.trim().to_string());
    }
    if let Some(offset) = trimmed.find("\n\n") {
        let first = trimmed[..offset].trim();
        let body = trimmed[offset..].trim();
        if looks_like_narration(first) && !body.is_empty() {
            return (Some(first.to_string()), body.to_string());
        }
    }
    (None, trimmed.to_string())
}

/// A first paragraph counts as narration when it is short prose without any
/// dialogue punctuation; quoted speech always belongs to the character body.
fn looks_like_narration(paragraph: &str) -> bool {
    let text = paragraph.trim();
    let length = text.chars().count();
    if !(4..=260).contains(&length) {
        return false;
    }
    const DIALOGUE_MARKS: [char; 8] = ['「', '」', '“', '”', '"', '『', '』', '\n'];
    if text.chars().any(|ch| DIALOGUE_MARKS.contains(&ch)) {
        return false;
    }
    !text.contains([':', '：'])
}

fn split_choices(value: &str) -> Vec<String> {
    let mut labels: Vec<String> = value
        .split(['|', '｜'])
        .map(clean_choice)
        .filter(|label| !label.is_empty())
        .collect();
    if labels.len() < 2 {
        labels = value
            .lines()
            .map(clean_choice)
            .filter(|label| !label.is_empty())
            .collect();
    }
    labels
}

fn clean_choice(raw: &str) -> String {
    let mut text = raw.trim();
    text = text.trim_start_matches(|ch: char| {
        matches!(ch, '-' | '*' | '•' | '·' | '>' | ' ' | '\t' | '\u{3000}')
    });
    if let Some((index, _)) = text
        .char_indices()
        .find(|(_, ch)| matches!(ch, '.' | ')' | '）' | '、' | '．'))
    {
        if index > 0 && index <= 3 {
            let head = &text[..index];
            if head.chars().all(|ch| ch.is_ascii_alphanumeric()) {
                let skip = index + text[index..].chars().next().map_or(0, char::len_utf8);
                text = &text[skip..];
            }
        }
    }
    text.chars()
        .filter(|ch| !matches!(ch, '[' | ']' | '［' | '］' | '【' | '】'))
        .collect::<String>()
        .trim()
        .trim_matches(|ch: char| {
            matches!(
                ch,
                '「' | '」' | '“' | '”' | '"' | '\'' | '『' | '』' | ' ' | '。' | '\t'
            )
        })
        .trim()
        .to_string()
}

fn dedupe_choices(labels: Vec<String>) -> Vec<String> {
    let mut unique: Vec<String> = Vec::new();
    for label in labels {
        let label = truncate_text(&label, 40);
        if label.is_empty() || unique.contains(&label) {
            continue;
        }
        unique.push(label);
        if unique.len() == 4 {
            break;
        }
    }
    if unique.len() < 2 {
        Vec::new()
    } else {
        unique
    }
}

fn tidy(text: &str) -> String {
    let mut out = String::new();
    let mut blank = false;
    for line in text.trim().lines() {
        if line.trim().is_empty() {
            blank = true;
            continue;
        }
        if !out.is_empty() {
            out.push('\n');
            if blank {
                out.push('\n');
            }
        }
        blank = false;
        out.push_str(line.trim_end());
    }
    out.trim().to_string()
}

fn truncate_text(text: &str, max: usize) -> String {
    if text.chars().count() <= max {
        return text.to_string();
    }
    text.chars().take(max).collect()
}
