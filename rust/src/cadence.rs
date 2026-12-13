//! Reply cadence tuning, kept outside `crate::api` so the Flutter bridge does
//! not export its fixed-size arrays.

/// Every tunable number behind Luna's reply cadence.
///
/// This is the authoritative pacing model. The Dart mirror in
/// `lib/services/luna_typing_rhythm.dart` (`_Cadence`) is only the fallback
/// used when the native engine is unavailable and must stay in sync with these
/// values. Times are milliseconds. The attention-indexed arrays are ordered
/// `[Engaged, Regular, Busy, Drowsy, Reflective]`; use the accessor helpers
/// instead of indexing them directly.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct CadenceTuning {
    // ---- Reading budget (`reply_reading_ms`) ----
    /// Notice-and-think time before the first keystroke, per attention.
    pub notice_and_think_ms: [i64; 5],
    /// Reading cost per visible character while the text is still short.
    pub reading_ms_per_char: i64,
    /// Characters past this point are scanned, not read word by word.
    pub reading_long_text_chars: i64,
    /// Reduced per-character reading cost past `reading_long_text_chars`.
    pub reading_long_ms_per_char: i64,
    /// Reading budget for the first attachment in a message.
    pub photo_reading_ms: i64,
    /// Extra reading budget for every additional attachment.
    pub extra_photo_reading_ms: i64,
    /// Hard ceiling for `reply_reading_ms`; long text/photo batches saturate.
    pub reading_cap_ms: i64,

    // ---- Typing and bubble pacing (`plan_reply_delivery`) ----
    /// Typing duration per character, per attention.
    pub ms_per_char: [i64; 5],
    /// Extra typing tail once the per-bubble budget saturates, per attention.
    pub tail_ms: [i64; 5],
    /// Character cost is linear up to this cap, then saturates through the tail.
    pub soft_cap_ms: i64,
    /// Quiet gap before a follow-up bubble.
    pub bubble_gap_base_ms: i64,
    /// Extra quiet gap per character of the follow-up bubble.
    pub bubble_gap_per_char_ms: i64,
    /// Character count at which `bubble_gap_per_char_ms` stops growing.
    pub bubble_gap_char_cap: i64,
    /// Longer gap after a recalled bubble.
    pub after_recall_gap_ms: i64,
    /// Extra gap before a continuation cue ("但", "…", "其实", …).
    pub cue_gap_ms: i64,
    /// Extra gap for a busy character every third bubble.
    pub busy_extra_gap_ms: i64,
    /// Maximum number of typed pauses in a single reply.
    pub max_pauses: usize,
    /// Base length of a mid-bubble pause.
    pub pause_base_ms: i64,
    /// Per-attention extra pause length ("breath").
    pub breath_ms: [i64; 5],
    /// Step size of the deterministic pause jitter.
    pub pause_jitter_ms: i64,
    /// Number of deterministic jitter buckets for a mid-bubble pause.
    pub pause_jitter_mod: u32,

    // ---- Short hesitation before the first bubble ----
    /// Base wait before the "typing" indicator appears.
    pub hesitation_lead_base_ms: i64,
    /// Step size of the deterministic lead jitter.
    pub hesitation_lead_jitter_ms: i64,
    /// Number of deterministic jitter buckets for the lead.
    pub hesitation_lead_span: u32,
    /// Base typing time shown after the lead.
    pub hesitation_type_base_ms: i64,
    /// Step size of the deterministic typing jitter.
    pub hesitation_type_jitter_ms: i64,
    /// Number of deterministic jitter buckets for the typing jitter.
    pub hesitation_type_span: u32,
    /// Base pause length for a short hesitation.
    pub hesitation_pause_base_ms: i64,
    /// Step size of the deterministic hesitation pause jitter.
    pub hesitation_pause_jitter_ms: i64,
    /// Number of deterministic jitter buckets for the hesitation pause.
    pub hesitation_pause_span: u32,
    /// Minimum characters before a mid-bubble pause is considered.
    pub natural_pause_min_chars: i64,
    /// Bubbles at or below this character count may use the hesitation shape.
    pub natural_pause_short_bubble_chars: i64,
    /// Reflective pauses after this many characters, even without a cue.
    pub natural_pause_reflective_chars: i64,
    /// Reflective first bubbles pause earlier than later ones.
    pub natural_pause_reflective_first_chars: i64,
    /// Tired (busy/drowsy) characters pause on longer bubbles.
    pub natural_pause_tired_chars: i64,

    // ---- Physical constraints ----
    /// Typing + pause budget for a single bubble, in milliseconds.
    pub max_bubble_typing_ms: i64,
    /// Typing budget for an empty-text (image-only) bubble.
    pub media_bubble_ms: i64,

    // ---- Provider credit and recall ----
    /// Minimum visible typing tail that provider latency credit cannot remove.
    pub credit_reserve_ms: i64,
    /// Base recall window after delivery.
    pub recall_base_ms: i64,
    /// Extra recall window per character.
    pub recall_per_char_ms: i64,
    /// Ceiling for the per-character recall extension.
    pub recall_cap_ms: i64,
}

impl Default for CadenceTuning {
    fn default() -> Self {
        Self {
            notice_and_think_ms: [1100, 1750, 3150, 2800, 2300],
            reading_ms_per_char: 36,
            reading_long_text_chars: 240,
            reading_long_ms_per_char: 12,
            photo_reading_ms: 2200,
            extra_photo_reading_ms: 750,
            reading_cap_ms: 8000,

            ms_per_char: [245, 330, 295, 505, 365],
            tail_ms: [4100, 4800, 4600, 6900, 5400],
            soft_cap_ms: 1800,
            bubble_gap_base_ms: 210,
            bubble_gap_per_char_ms: 12,
            bubble_gap_char_cap: 35,
            after_recall_gap_ms: 650,
            cue_gap_ms: 380,
            busy_extra_gap_ms: 520,
            max_pauses: 2,
            pause_base_ms: 1260,
            breath_ms: [0, 120, 300, 500, 240],
            pause_jitter_ms: 45,
            pause_jitter_mod: 11,

            hesitation_lead_base_ms: 1200,
            hesitation_lead_jitter_ms: 90,
            hesitation_lead_span: 5,
            hesitation_type_base_ms: 540,
            hesitation_type_jitter_ms: 70,
            hesitation_type_span: 4,
            hesitation_pause_base_ms: 1500,
            hesitation_pause_jitter_ms: 110,
            hesitation_pause_span: 5,
            natural_pause_min_chars: 4,
            natural_pause_short_bubble_chars: 12,
            natural_pause_reflective_chars: 28,
            natural_pause_reflective_first_chars: 6,
            natural_pause_tired_chars: 26,

            max_bubble_typing_ms: 9000,
            media_bubble_ms: 880,

            credit_reserve_ms: 620,
            recall_base_ms: 1500,
            recall_per_char_ms: 18,
            recall_cap_ms: 900,
        }
    }
}
