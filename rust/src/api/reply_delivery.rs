use serde::{Deserialize, Serialize};

use super::chat_completion::ReplyTypingRhythm;

#[derive(Debug, Default, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ReplyAttention {
    Engaged,
    #[default]
    Regular,
    Busy,
    Drowsy,
    Reflective,
}

#[derive(Debug, Clone)]
pub struct ReplyDeliveryBubble {
    pub text: String,
    pub recalled: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReplyDeliveryTiming {
    pub typing_at_ms: i64,
    pub deliver_at_ms: i64,
    pub pause_at_ms: Option<i64>,
    pub resume_at_ms: Option<i64>,
    pub recall_until_ms: Option<i64>,
}

/// Every tunable number behind Luna's reply cadence.
///
/// This is the authoritative pacing model. The Dart mirror in
/// `lib/services/luna_typing_rhythm.dart` (`_Cadence`) is only the fallback
/// used when the native engine is unavailable and must stay in sync with these
/// values. Times are milliseconds. The attention-indexed arrays are ordered
/// `[Engaged, Regular, Busy, Drowsy, Reflective]`; use the accessor helpers
/// instead of indexing them directly.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CadenceTuning {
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

impl ReplyAttention {
    const fn index(self) -> usize {
        match self {
            Self::Engaged => 0,
            Self::Regular => 1,
            Self::Busy => 2,
            Self::Drowsy => 3,
            Self::Reflective => 4,
        }
    }

    pub(crate) fn with_chat_gap(self, gap_ms: Option<i64>) -> Self {
        if self == Self::Regular && gap_ms.is_some_and(|gap| (0..=180_000).contains(&gap)) {
            Self::Engaged
        } else {
            self
        }
    }

    pub(crate) fn followup_delay_sec(self) -> u32 {
        match self {
            Self::Engaged => 4,
            Self::Regular => 5,
            Self::Reflective => 6,
            Self::Busy => 7,
            Self::Drowsy => 8,
        }
    }

    fn natural_pause(
        self,
        tuning: &CadenceTuning,
        text: &str,
        characters: i64,
        first: bool,
    ) -> bool {
        characters >= tuning.natural_pause_min_chars
            && (starts_hesitation(text) || text.contains('…'))
            || self == Self::Reflective
                && (characters >= tuning.natural_pause_reflective_chars
                    || first && characters >= tuning.natural_pause_reflective_first_chars)
            || matches!(self, Self::Busy | Self::Drowsy)
                && characters >= tuning.natural_pause_tired_chars
    }
}

fn starts_hesitation(text: &str) -> bool {
    let text = text.trim_start();
    ["不过", "但是", "其实", "算了", "只是"]
        .iter()
        .any(|cue| text.starts_with(cue))
}

/// 32-bit avalanche (splitmix-style finalizer) used instead of `%` on the
/// character count. The result jumps around the bucket range, so adding one
/// character no longer advances the rhythm by exactly one step.
fn mix32(value: u32) -> u32 {
    let mut hashed = value;
    hashed ^= hashed >> 16;
    hashed = hashed.wrapping_mul(0x7FEB_352D);
    hashed ^= hashed >> 15;
    hashed = hashed.wrapping_mul(0x846C_A68B);
    hashed ^= hashed >> 16;
    hashed
}

/// Deterministic bucket in `0..span` for (bubble index, character count, salt).
/// The same triple always maps to the same bucket; different call sites use
/// distinct salts so lead, typing and pause jitter are independent.
fn jitter(index: usize, characters: i64, salt: u32, span: u32) -> i64 {
    if span <= 1 {
        return 0;
    }
    let seed = (index as u32)
        .wrapping_mul(0x9E37_79B1)
        ^ (characters as u32).wrapping_mul(0x85EB_CA77)
        ^ salt;
    i64::from(mix32(seed) % span)
}

const LEAD_SALT: u32 = 0x51ED_270B;
const TYPE_SALT: u32 = 0x1B56_C4E9;
const PAUSE_SALT: u32 = 0x7F4A_7C15;

#[flutter_rust_bridge::frb(sync)]
pub fn reply_reading_ms(attention: ReplyAttention, characters: u32, photos: u32) -> i64 {
    reply_reading_ms_with(&CadenceTuning::default(), attention, characters, photos)
}

fn reply_reading_ms_with(
    tuning: &CadenceTuning,
    attention: ReplyAttention,
    characters: u32,
    photos: u32,
) -> i64 {
    let text = i64::from(characters);
    let photos = i64::from(photos);
    // Long paragraphs take longer to scan, with a progressively smaller cost
    // per extra character. Seeing an attachment has its own reading budget.
    let budget = tuning.notice_and_think_ms[attention.index()]
        + tuning.reading_ms_per_char * text.min(tuning.reading_long_text_chars)
        + tuning.reading_long_ms_per_char * (text - tuning.reading_long_text_chars).max(0)
        + if photos == 0 {
            0
        } else {
            tuning.photo_reading_ms + tuning.extra_photo_reading_ms * (photos - 1)
        };
    budget.min(tuning.reading_cap_ms)
}

/// Absolute times shared by history, typing indicators and Android notifications.
/// `not_before_ms` also lets a foreground continuation preload silently.
///
/// Guarantees: `deliver_at_ms` is strictly increasing, every bubble's
/// typing + pause budget stays within `max_bubble_typing_ms`, and timestamps
/// never fall behind `result_ready_ms`, so no negative delay is produced when
/// `not_before_ms` is already in the past.
#[flutter_rust_bridge::frb(sync)]
pub fn plan_reply_delivery(
    bubbles: Vec<ReplyDeliveryBubble>,
    attention: ReplyAttention,
    rhythm: ReplyTypingRhythm,
    ready_to_type_ms: i64,
    result_ready_ms: i64,
    not_before_ms: i64,
    credit_request_time: bool,
) -> Vec<ReplyDeliveryTiming> {
    plan_reply_delivery_with(
        &CadenceTuning::default(),
        bubbles,
        attention,
        rhythm,
        ready_to_type_ms,
        result_ready_ms,
        not_before_ms,
        credit_request_time,
    )
}

#[allow(clippy::too_many_arguments)]
fn plan_reply_delivery_with(
    tuning: &CadenceTuning,
    bubbles: Vec<ReplyDeliveryBubble>,
    attention: ReplyAttention,
    rhythm: ReplyTypingRhythm,
    ready_to_type_ms: i64,
    result_ready_ms: i64,
    not_before_ms: i64,
    credit_request_time: bool,
) -> Vec<ReplyDeliveryTiming> {
    // A past or stale preload deadline must not push the first bubble behind
    // the moment the reply is actually ready (negative delay).
    let not_before_ms = not_before_ms.max(result_ready_ms);
    let mut pauses = if rhythm == ReplyTypingRhythm::SinglePause {
        1
    } else {
        tuning.max_pauses
    };
    let mut previous_end = ready_to_type_ms;
    let mut previous_deliver = i64::MIN / 2;
    let mut after_recall = false;
    bubbles
        .into_iter()
        .enumerate()
        .map(|(index, bubble)| {
            let characters = bubble.text.chars().count() as i64;
            let raw = characters * tuning.ms_per_char[attention.index()];
            let extra = (raw - tuning.soft_cap_ms).max(0);
            let tail = tuning.tail_ms[attention.index()].max(1);
            let budget = if characters == 0 {
                tuning.media_bubble_ms
            } else {
                raw.min(tuning.soft_cap_ms) + tail * extra / (tail + extra)
            };
            let quiet = if index == 0 {
                0
            } else {
                tuning.bubble_gap_base_ms
                    + tuning.breath_ms[attention.index()]
                    + characters.min(tuning.bubble_gap_char_cap) * tuning.bubble_gap_per_char_ms
                    + if after_recall {
                        tuning.after_recall_gap_ms
                    } else {
                        0
                    }
                    + if bubble.text.starts_with(['但', '…', '而'])
                        || starts_hesitation(&bubble.text)
                    {
                        tuning.cue_gap_ms
                    } else {
                        0
                    }
                    + if attention == ReplyAttention::Busy && index % 3 == 2 {
                        tuning.busy_extra_gap_ms
                    } else {
                        0
                    }
            };
            let natural = !bubble.recalled
                && attention.natural_pause(tuning, &bubble.text, characters, index == 0);
            let pause = pauses > 0 && (natural || rhythm != ReplyTypingRhythm::Steady && characters >= 6);
            if pause {
                pauses -= 1;
            }
            let earliest_start = previous_end + quiet;
            let credited = if index == 0 && credit_request_time {
                (result_ready_ms - earliest_start)
                    .clamp(0, (budget - tuning.credit_reserve_ms).max(0))
            } else {
                0
            };
            let remaining = budget - credited;
            let hesitation = pause
                && natural
                && index == 0
                && characters <= tuning.natural_pause_short_bubble_chars;
            let pause_ms = if pause {
                if hesitation {
                    tuning.hesitation_pause_base_ms
                        + jitter(
                            index,
                            characters,
                            PAUSE_SALT,
                            tuning.hesitation_pause_span,
                        ) * tuning.hesitation_pause_jitter_ms
                } else {
                    tuning.pause_base_ms
                        + tuning.breath_ms[attention.index()]
                        + jitter(index, characters, PAUSE_SALT, tuning.pause_jitter_mod)
                            * tuning.pause_jitter_ms
                }
            } else {
                0
            };
            let (mut typing_ms, mut pause_offset) = if hesitation {
                let lead = tuning.hesitation_lead_base_ms
                    + jitter(index, characters, LEAD_SALT, tuning.hesitation_lead_span)
                        * tuning.hesitation_lead_jitter_ms;
                (
                    lead + tuning.hesitation_type_base_ms
                        + jitter(index, characters, TYPE_SALT, tuning.hesitation_type_span)
                            * tuning.hesitation_type_jitter_ms,
                    lead,
                )
            } else if pause {
                (remaining, remaining / 2)
            } else {
                (remaining, 0)
            };
            let typing_cap = (tuning.max_bubble_typing_ms - pause_ms).max(0);
            if typing_ms > typing_cap {
                typing_ms = typing_cap;
                pause_offset = if hesitation {
                    pause_offset.min(typing_ms)
                } else {
                    typing_ms / 2
                };
            }
            let typing_at_ms = if index == 0 {
                earliest_start
                    .max(result_ready_ms)
                    .max(not_before_ms - typing_ms - pause_ms)
            } else {
                earliest_start
            }
            .max(result_ready_ms)
            .max(previous_deliver + 1);
            let pause_at_ms = pause.then_some(typing_at_ms + pause_offset);
            let resume_at_ms = pause_at_ms.map(|at| at + pause_ms);
            let deliver_at_ms = typing_at_ms + typing_ms + pause_ms;
            let recall_until_ms = bubble.recalled.then_some(
                deliver_at_ms
                    + tuning.recall_base_ms
                    + (characters * tuning.recall_per_char_ms).min(tuning.recall_cap_ms),
            );
            after_recall = bubble.recalled;
            previous_end = recall_until_ms.unwrap_or(deliver_at_ms);
            previous_deliver = deliver_at_ms;
            ReplyDeliveryTiming {
                typing_at_ms,
                deliver_at_ms,
                pause_at_ms,
                resume_at_ms,
                recall_until_ms,
            }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reading_budget_scales_with_text_and_photos() {
        assert_eq!(
            ReplyAttention::Regular.with_chat_gap(Some(100)),
            ReplyAttention::Engaged
        );
        assert_eq!(
            ReplyAttention::Busy.with_chat_gap(Some(100)),
            ReplyAttention::Busy
        );
        let short = reply_reading_ms(ReplyAttention::Engaged, 4, 0);
        assert!(short > 1_000);
        assert!(reply_reading_ms(ReplyAttention::Engaged, 200, 0) - short > 4_000);
        assert!(reply_reading_ms(ReplyAttention::Engaged, 4, 1) - short > 2_000);
    }

    fn plan_texts(
        tuning: &CadenceTuning,
        attention: ReplyAttention,
        rhythm: ReplyTypingRhythm,
        texts: &[&str],
        ready_to_type_ms: i64,
        result_ready_ms: i64,
        not_before_ms: i64,
        credit_request_time: bool,
    ) -> Vec<ReplyDeliveryTiming> {
        plan_reply_delivery_with(
            tuning,
            texts
                .iter()
                .map(|&text| ReplyDeliveryBubble {
                    text: text.into(),
                    recalled: false,
                })
                .collect(),
            attention,
            rhythm,
            ready_to_type_ms,
            result_ready_ms,
            not_before_ms,
            credit_request_time,
        )
    }

    fn natural_plan(attention: ReplyAttention, texts: &[&str]) -> Vec<ReplyDeliveryTiming> {
        plan_texts(
            &CadenceTuning::default(),
            attention,
            ReplyTypingRhythm::Steady,
            texts,
            0,
            5_000,
            7_000,
            true,
        )
    }

    #[test]
    fn natural_pauses_follow_cues_and_stop_after_two() {
        let paused = |texts: &[&str]| {
            natural_plan(ReplyAttention::Regular, texts)
                .iter()
                .enumerate()
                .filter_map(|(index, timing)| timing.pause_at_ms.map(|_| index))
                .collect::<Vec<_>>()
        };
        assert!(paused(&["收到啦", "等会儿见"]).is_empty());
        assert_eq!(paused(&["收到啦", "其实我还有个想法"]), [1]);
        assert_eq!(paused(&["收到啦", "不过说真的", "我想想…", "算了先聊这件事"]), [1, 2]);
    }

    #[test]
    fn a_short_hesitation_types_pauses_and_resumes_before_delivery() {
        for (attention, text) in [
            (ReplyAttention::Reflective, "我想了想还是这样"),
            (ReplyAttention::Engaged, "其实也不着急"),
        ] {
            let timing = &natural_plan(attention, &[text, "就这么定了"])[0];
            let pause = timing.pause_at_ms.unwrap();
            let resume = timing.resume_at_ms.unwrap();
            assert!(timing.typing_at_ms >= 5_000);
            assert!((1_200..=1_600).contains(&(pause - timing.typing_at_ms)));
            assert!((1_500..=2_000).contains(&(resume - pause)));
            assert!((500..=800).contains(&(timing.deliver_at_ms - resume)));
            assert!(timing.deliver_at_ms >= 7_000);
        }
    }

    #[test]
    fn automatic_followup_delay_moves_with_attention() {
        assert_eq!(
            [ReplyAttention::Engaged, ReplyAttention::Regular, ReplyAttention::Reflective,
             ReplyAttention::Busy, ReplyAttention::Drowsy].map(ReplyAttention::followup_delay_sec),
            [4, 5, 6, 7, 8],
        );
    }

    #[test]
    fn delivery_credits_provider_time_and_preloads_a_short_followup_silently() {
        let bubbles = |text: &str| {
            vec![ReplyDeliveryBubble {
                text: text.into(),
                recalled: false,
            }]
        };
        let plan = |text: &str, ready, result, earliest, credit| {
            plan_reply_delivery(
                bubbles(text),
                ReplyAttention::Regular,
                ReplyTypingRhythm::Steady,
                ready,
                result,
                earliest,
                credit,
            )
            .remove(0)
        };
        let fast = plan("先听我说完这件事", 2_000, 200, 0, true);
        let slow = plan("先听我说完这件事", 2_000, 3_500, 0, true);
        assert_eq!(fast.typing_at_ms, 2_000);
        assert_eq!(fast.deliver_at_ms, slow.deliver_at_ms);
        assert_eq!(
            plan("先听我说完这件事", 2_000, 15_000, 0, true).deliver_at_ms,
            15_620
        );
        let short_followup = plan("好", 0, 0, 6_000, false);
        assert_eq!(
            (short_followup.typing_at_ms, short_followup.deliver_at_ms),
            (5_670, 6_000)
        );
    }

    #[test]
    fn delivery_times_are_strictly_monotonic_and_pauses_stay_inside_the_bubble() {
        let tuning = CadenceTuning::default();
        let texts = ["我在听", "嗯", "但这件事我有一个问题想先和你商量一下", "好"];
        for attention in [
            ReplyAttention::Engaged,
            ReplyAttention::Regular,
            ReplyAttention::Busy,
            ReplyAttention::Drowsy,
            ReplyAttention::Reflective,
        ] {
            let plan = plan_texts(
                &tuning,
                attention,
                ReplyTypingRhythm::SinglePause,
                &texts,
                0,
                1_234,
                0,
                true,
            );
            for pair in plan.windows(2) {
                assert!(
                    pair[1].deliver_at_ms > pair[0].deliver_at_ms,
                    "{attention:?} delivery must strictly increase: {plan:?}"
                );
                assert!(
                    pair[1].typing_at_ms > pair[0].deliver_at_ms,
                    "{attention:?} bubbles must not overlap: {plan:?}"
                );
            }
            for timing in &plan {
                assert!(timing.typing_at_ms <= timing.deliver_at_ms);
                assert!(
                    timing.deliver_at_ms - timing.typing_at_ms <= tuning.max_bubble_typing_ms
                );
                match (timing.pause_at_ms, timing.resume_at_ms) {
                    (Some(pause), Some(resume)) => {
                        assert!(timing.typing_at_ms <= pause);
                        assert!(pause < resume);
                        assert!(resume <= timing.deliver_at_ms);
                    }
                    (None, None) => {}
                    other => panic!("pause/resume must both be set: {other:?}"),
                }
            }
        }
    }

    #[test]
    fn long_text_and_photos_saturate_at_the_reading_and_typing_caps() {
        let tuning = CadenceTuning::default();
        assert_eq!(
            reply_reading_ms(ReplyAttention::Regular, 4_000, 0),
            tuning.reading_cap_ms
        );
        assert_eq!(
            reply_reading_ms(ReplyAttention::Regular, 10, 12),
            tuning.reading_cap_ms
        );
        let long_text = "啊".repeat(2_000);
        for attention in [
            ReplyAttention::Engaged,
            ReplyAttention::Regular,
            ReplyAttention::Busy,
            ReplyAttention::Drowsy,
            ReplyAttention::Reflective,
        ] {
            let timing = plan_texts(
                &tuning,
                attention,
                ReplyTypingRhythm::SinglePause,
                &[long_text.as_str()],
                0,
                0,
                0,
                false,
            )
            .remove(0);
            assert!(timing.pause_at_ms.is_some(), "{attention:?} should pause");
            assert!(
                timing.deliver_at_ms - timing.typing_at_ms <= tuning.max_bubble_typing_ms,
                "{attention:?} bubble exceeded the physical typing cap"
            );
        }
    }

    #[test]
    fn image_only_bubbles_use_an_independent_media_budget() {
        let tuning = CadenceTuning::default();
        let timing = plan_texts(
            &tuning,
            ReplyAttention::Regular,
            ReplyTypingRhythm::Steady,
            &[""],
            0,
            0,
            0,
            false,
        )
        .remove(0);
        assert_eq!(
            timing.deliver_at_ms - timing.typing_at_ms,
            tuning.media_bubble_ms
        );
        assert!(tuning.media_bubble_ms > 520);

        let mut custom = tuning;
        custom.media_bubble_ms = 1_234;
        let timing = plan_texts(
            &custom,
            ReplyAttention::Regular,
            ReplyTypingRhythm::Steady,
            &[""],
            0,
            0,
            0,
            false,
        )
        .remove(0);
        assert_eq!(timing.deliver_at_ms - timing.typing_at_ms, 1_234);
    }

    #[test]
    fn zero_character_bubbles_keep_a_media_typing_budget() {
        let tuning = CadenceTuning::default();
        let plan = plan_texts(
            &tuning,
            ReplyAttention::Regular,
            ReplyTypingRhythm::Steady,
            &["", "", ""],
            0,
            0,
            0,
            false,
        );
        for timing in &plan {
            assert_eq!(
                timing.deliver_at_ms - timing.typing_at_ms,
                tuning.media_bubble_ms
            );
        }
        assert!(plan
            .windows(2)
            .all(|pair| pair[1].deliver_at_ms > pair[0].deliver_at_ms));
    }

    fn hesitation_lead(tuning: &CadenceTuning, characters: usize) -> i64 {
        let text = format!("…{}", "啊".repeat(characters.saturating_sub(1)));
        let timing = plan_texts(
            tuning,
            ReplyAttention::Reflective,
            ReplyTypingRhythm::Steady,
            &[text.as_str()],
            0,
            0,
            0,
            false,
        )
        .remove(0);
        timing.pause_at_ms.unwrap() - timing.typing_at_ms
    }

    #[test]
    fn jitter_is_deterministic_and_does_not_cycle_with_character_count() {
        let tuning = CadenceTuning::default();
        let plan_once = plan_texts(
            &tuning,
            ReplyAttention::Reflective,
            ReplyTypingRhythm::Steady,
            &["我想了想还是这样", "就这么定了"],
            0,
            5_000,
            7_000,
            true,
        );
        let plan_twice = plan_texts(
            &tuning,
            ReplyAttention::Reflective,
            ReplyTypingRhythm::Steady,
            &["我想了想还是这样", "就这么定了"],
            0,
            5_000,
            7_000,
            true,
        );
        assert_eq!(plan_once, plan_twice, "same input must be reproducible");

        // With the old `characters % 5` jitter, 6 and 11 characters always
        // landed on the same bucket (1 and 1). The hash must break that cycle.
        assert_ne!(
            hesitation_lead(&tuning, 6),
            hesitation_lead(&tuning, 11),
            "lead jitter must not repeat every five characters"
        );
        let buckets = i64::from(tuning.hesitation_lead_span);
        for characters in 6..=12 {
            let lead = hesitation_lead(&tuning, characters);
            assert!(lead >= tuning.hesitation_lead_base_ms);
            assert!(
                lead
                    < tuning.hesitation_lead_base_ms
                        + buckets * tuning.hesitation_lead_jitter_ms
            );
        }
    }

    #[test]
    fn cadence_tuning_overrides_the_defaults() {
        let default = CadenceTuning::default();
        let mut tuning = default;
        tuning.notice_and_think_ms[ReplyAttention::Regular.index()] = 10;
        tuning.reading_ms_per_char = 1;
        tuning.reading_long_ms_per_char = 0;
        tuning.reading_cap_ms = 900;
        assert_eq!(reply_reading_ms_with(&tuning, ReplyAttention::Regular, 100, 0), 110);
        tuning.reading_ms_per_char = default.reading_ms_per_char;
        tuning.reading_long_ms_per_char = default.reading_long_ms_per_char;
        assert_eq!(
            reply_reading_ms_with(&tuning, ReplyAttention::Regular, 100_000, 0),
            900
        );

        let slow = plan_texts(
            &default,
            ReplyAttention::Regular,
            ReplyTypingRhythm::Steady,
            &["我在听"],
            0,
            0,
            0,
            false,
        );
        tuning.ms_per_char[ReplyAttention::Regular.index()] = 20;
        let fast = plan_texts(
            &tuning,
            ReplyAttention::Regular,
            ReplyTypingRhythm::Steady,
            &["我在听"],
            0,
            0,
            0,
            false,
        );
        assert!(fast[0].deliver_at_ms < slow[0].deliver_at_ms);
    }

    #[test]
    fn a_stale_not_before_never_produces_negative_delays() {
        let tuning = CadenceTuning::default();
        let plan = plan_texts(
            &tuning,
            ReplyAttention::Regular,
            ReplyTypingRhythm::Steady,
            &["先听我说完这件事", "嗯"],
            0,
            10_000,
            -50_000,
            true,
        );
        assert!(plan[0].typing_at_ms >= 10_000);
        for timing in &plan {
            assert!(timing.typing_at_ms >= 10_000);
            assert!(timing.deliver_at_ms > timing.typing_at_ms);
        }
    }
}
