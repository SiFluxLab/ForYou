// 权威节奏实现在 rust/src/api/reply_delivery.rs（`CadenceTuning`）。
// 本文件的 `LunaLocalCadence` 只是原生引擎不可用时的降级实现（模拟对话 /
// headless 回退），任何节奏参数调整都必须与 Rust 侧同步。

import 'dart:async';
import 'dart:math' as math;

import 'package:foryou/src/rust/api/chat_completion.dart';
import 'package:foryou/src/rust/api/reply_delivery.dart';

/// 节奏参数表（毫秒）。**权威实现在 `rust/src/api/reply_delivery.rs` 的
/// `CadenceTuning`**；这里只是为了没有原生引擎时（模拟对话、headless 降级）
/// 保持同样的手感，改动必须两边同步。
///
/// 注意力数组/映射的取值顺序：engaged / regular / busy / drowsy / reflective。
abstract final class _Cadence {
  // ---- 阅读预算（readingMs）----
  static const noticeAndThinkMs = <ReplyAttention, int>{
    ReplyAttention.engaged: 1100,
    ReplyAttention.regular: 1750,
    ReplyAttention.busy: 3150,
    ReplyAttention.drowsy: 2800,
    ReplyAttention.reflective: 2300,
  };
  static const readingMsPerChar = 36;
  static const readingLongTextChars = 240;
  static const readingLongMsPerChar = 12;
  static const photoReadingMs = 2200;
  static const extraPhotoReadingMs = 750;
  static const readingCapMs = 8000;

  // ---- 打字与气泡节奏（plan）----
  static const msPerChar = <ReplyAttention, int>{
    ReplyAttention.engaged: 245,
    ReplyAttention.regular: 330,
    ReplyAttention.busy: 295,
    ReplyAttention.drowsy: 505,
    ReplyAttention.reflective: 365,
  };
  static const tailMs = <ReplyAttention, int>{
    ReplyAttention.engaged: 4100,
    ReplyAttention.regular: 4800,
    ReplyAttention.busy: 4600,
    ReplyAttention.drowsy: 6900,
    ReplyAttention.reflective: 5400,
  };
  static const softCapMs = 1800;
  static const bubbleGapBaseMs = 210;
  static const bubbleGapPerCharMs = 12;
  static const bubbleGapCharCap = 35;
  static const afterRecallGapMs = 650;
  static const cueGapMs = 380;
  static const busyExtraGapMs = 520;
  static const maxPauses = 2;
  static const pauseBaseMs = 1260;
  static const breathMs = <ReplyAttention, int>{
    ReplyAttention.engaged: 0,
    ReplyAttention.regular: 120,
    ReplyAttention.busy: 300,
    ReplyAttention.drowsy: 500,
    ReplyAttention.reflective: 240,
  };
  static const pauseJitterMs = 45;
  static const pauseJitterMod = 11;

  // ---- 首条短犹豫 ----
  static const hesitationLeadBaseMs = 1200;
  static const hesitationLeadJitterMs = 90;
  static const hesitationLeadSpan = 5;
  static const hesitationTypeBaseMs = 540;
  static const hesitationTypeJitterMs = 70;
  static const hesitationTypeSpan = 4;
  static const hesitationPauseBaseMs = 1500;
  static const hesitationPauseJitterMs = 110;
  static const hesitationPauseSpan = 5;
  static const naturalPauseShortBubbleChars = 12;

  // ---- 自然停顿阈值 ----
  static const naturalPauseMinChars = 4;
  static const naturalPauseReflectiveChars = 28;
  static const naturalPauseReflectiveFirstChars = 6;
  static const naturalPauseTiredChars = 26;

  // ---- 物理约束 ----
  static const maxBubbleTypingMs = 9000;
  static const mediaBubbleMs = 880;

  // ---- provider 时间抵扣与撤回窗口 ----
  static const creditReserveMs = 620;
  static const recallBaseMs = 1500;
  static const recallPerCharMs = 18;
  static const recallCapMs = 900;

  // 抖动盐值：让 lead / typing / pause 三处抖动互相独立。
  static const leadSalt = 0x51ED270B;
  static const typeSalt = 0x1B56C4E9;
  static const pauseSalt = 0x7F4A7C15;

  /// 32 位 splitmix 风格雪崩，替代对字数取模的伪随机，保证同一输入可复现，
  /// 同时避免「字数每 +1 节奏循环一次」。
  static int mix32(int value) {
    var hashed = value & 0xFFFFFFFF;
    hashed ^= hashed >>> 16;
    hashed = (hashed * 0x7FEB352D) & 0xFFFFFFFF;
    hashed ^= hashed >>> 15;
    hashed = (hashed * 0x846CA68B) & 0xFFFFFFFF;
    hashed ^= hashed >>> 16;
    return hashed & 0xFFFFFFFF;
  }

  static int jitter(int index, int characters, int salt, int span) {
    if (span <= 1) return 0;
    final seed =
        ((index * 0x9E3779B1) & 0xFFFFFFFF) ^
        ((characters * 0x85EBCA77) & 0xFFFFFFFF) ^
        salt;
    return mix32(seed) % span;
  }
}

/// Drives the visible portions of an absolute delivery schedule. The wall
/// clock lets a paused isolate rejoin whichever portion is currently due.
class LunaTypingRhythm {
  LunaTypingRhythm(this.onTypingChanged, {required this.nowMs});

  final void Function() onTypingChanged;
  final int Function() nowMs;
  Timer? _timer;
  Completer<void>? _delivery;
  int? _deliverAtMs;
  bool _visible = false;

  bool get visible => _visible;
  bool get bubbleImminent =>
      _visible && _deliverAtMs != null && _deliverAtMs! - nowMs() < 1500;

  void beginReading(int readyAtMs) {
    _timer?.cancel();
    final delay = readyAtMs - nowMs();
    _setVisible(delay <= 0);
    if (delay > 0) {
      _timer = Timer(Duration(milliseconds: delay), () => _setVisible(true));
    }
  }

  Future<void> waitForDelivery(ReplyDeliveryTiming timing) {
    _timer?.cancel();
    final delivery = _delivery = Completer<void>();
    final due = _deliverAtMs = timing.deliverAtMs.toInt();
    final start = timing.typingAtMs.toInt();
    final pause = timing.pauseAtMs?.toInt();
    final resume = timing.resumeAtMs?.toInt();
    void advance() {
      final now = nowMs();
      if (now >= due) {
        stop();
        return;
      }
      final (typing, nextChange) = switch (now) {
        _ when now < start => (false, start),
        _ when pause != null && now < pause => (true, pause),
        _ when resume != null && now < resume => (false, resume),
        _ => (true, due),
      };
      _setVisible(typing);
      _timer = Timer(Duration(milliseconds: nextChange - now), advance);
    }

    advance();
    return delivery.future;
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _deliverAtMs = null;
    _delivery?.complete();
    _delivery = null;
    _setVisible(false);
  }

  void _setVisible(bool value) {
    if (value == _visible) return;
    _visible = value;
    onTypingChanged();
  }
}

/// **降级实现**：没有原生引擎时的节奏计划（模拟对话 / headless 回退）。
///
/// 生产路径优先走 `LunaRustBridge.hasNativeEngine` 的 Rust 权威实现；只有
/// 原生引擎不可用时才落到这里。参数与算法必须与
/// rust/src/api/reply_delivery.rs 保持一致，改动需同步。
abstract final class LunaLocalCadence {
  static final _turn = RegExp('^[但…而]');
  static final _hesitation = RegExp('^(不过|但是|其实|算了|只是)');

  /// 与 Rust `CadenceTuning::default().max_bubble_typing_ms` 对齐的上限。
  static const int maxBubbleTypingMs = _Cadence.maxBubbleTypingMs;

  /// 与 Rust `CadenceTuning::default().reading_cap_ms` 对齐的上限。
  static const int maxReadingMs = _Cadence.readingCapMs;

  static bool _startsHesitation(String text) =>
      text.trimLeft().startsWith(_hesitation);

  static bool _naturalPause(
    ReplyAttention attention,
    String text,
    int characters,
    bool first,
  ) =>
      characters >= _Cadence.naturalPauseMinChars &&
          (_startsHesitation(text) || text.contains('…')) ||
      attention == ReplyAttention.reflective &&
          (characters >= _Cadence.naturalPauseReflectiveChars ||
              first && characters >= _Cadence.naturalPauseReflectiveFirstChars) ||
      (attention == ReplyAttention.busy ||
              attention == ReplyAttention.drowsy) &&
          characters >= _Cadence.naturalPauseTiredChars;

  /// 注意力归类：原生规划与降级规划共用，不属于降级节奏本身。
  static ReplyAttention attention(Duration? gap, [ReplyAttention? state]) {
    if (state != null && state != ReplyAttention.regular) return state;
    return gap != null && !gap.isNegative && gap <= const Duration(minutes: 3)
        ? ReplyAttention.engaged
        : ReplyAttention.regular;
  }

  static int readingMs(ReplyAttention attention, int characters, int photos) {
    final budget =
        _Cadence.noticeAndThinkMs[attention]! +
        _Cadence.readingMsPerChar *
            math.min<int>(characters, _Cadence.readingLongTextChars) +
        _Cadence.readingLongMsPerChar *
            math.max<int>(0, characters - _Cadence.readingLongTextChars) +
        (photos == 0
            ? 0
            : _Cadence.photoReadingMs +
                  _Cadence.extraPhotoReadingMs * (photos - 1));
    return math.min(budget, _Cadence.readingCapMs);
  }

  static List<ReplyDeliveryTiming> plan({
    required List<ReplyDeliveryBubble> bubbles,
    required ReplyAttention attention,
    required ReplyTypingRhythm rhythm,
    required int readyToTypeMs,
    required int resultReadyMs,
    required int notBeforeMs,
    required bool creditRequestTime,
  }) {
    // 过期/未来的 notBefore 不能把第一条气泡推到当前时刻之前（负延迟）。
    final notBefore = math.max(notBeforeMs, resultReadyMs);
    var pauses = rhythm == ReplyTypingRhythm.singlePause
        ? 1
        : _Cadence.maxPauses;
    var previousEnd = readyToTypeMs;
    var previousDeliver = -1 << 62;
    var afterRecall = false;
    final tailMs = _Cadence.tailMs[attention]!;
    final breath = _Cadence.breathMs[attention]!;
    final result = <ReplyDeliveryTiming>[];
    for (final (index, bubble) in bubbles.indexed) {
      final characters = bubble.text.runes.length;
      final raw = characters * _Cadence.msPerChar[attention]!;
      final extra = math.max<int>(0, raw - _Cadence.softCapMs);
      final tail = math.max<int>(1, tailMs);
      final budget = characters == 0
          ? _Cadence.mediaBubbleMs
          : math.min<int>(_Cadence.softCapMs, raw) +
                tail * extra ~/ (tail + extra);
      final quiet = index == 0
          ? 0
          : _Cadence.bubbleGapBaseMs +
                breath +
                math.min<int>(_Cadence.bubbleGapCharCap, characters) *
                    _Cadence.bubbleGapPerCharMs +
                (afterRecall ? _Cadence.afterRecallGapMs : 0) +
                (bubble.text.startsWith(_turn) || _startsHesitation(bubble.text)
                    ? _Cadence.cueGapMs
                    : 0) +
                (attention == ReplyAttention.busy && index % 3 == 2
                    ? _Cadence.busyExtraGapMs
                    : 0);
      final natural =
          !bubble.recalled &&
          _naturalPause(attention, bubble.text, characters, index == 0);
      final pause =
          pauses > 0 &&
          (natural || rhythm != ReplyTypingRhythm.steady && characters >= 6);
      if (pause) pauses--;
      final earliestStart = previousEnd + quiet;
      final credit = index == 0 && creditRequestTime
          ? (resultReadyMs - earliestStart)
                .clamp(0, math.max<int>(0, budget - _Cadence.creditReserveMs))
                .toInt()
          : 0;
      final remaining = budget - credit;
      final hesitation =
          pause &&
          natural &&
          index == 0 &&
          characters <= _Cadence.naturalPauseShortBubbleChars;
      final pauseMs = !pause
          ? 0
          : hesitation
          ? _Cadence.hesitationPauseBaseMs +
                _Cadence.jitter(
                      index,
                      characters,
                      _Cadence.pauseSalt,
                      _Cadence.hesitationPauseSpan,
                    ) *
                    _Cadence.hesitationPauseJitterMs
          : _Cadence.pauseBaseMs +
                breath +
                _Cadence.jitter(
                      index,
                      characters,
                      _Cadence.pauseSalt,
                      _Cadence.pauseJitterMod,
                    ) *
                    _Cadence.pauseJitterMs;
      final (typingBase, offsetBase) = switch (hesitation) {
        true => (
          _Cadence.hesitationLeadBaseMs +
              _Cadence.jitter(
                    index,
                    characters,
                    _Cadence.leadSalt,
                    _Cadence.hesitationLeadSpan,
                  ) *
                  _Cadence.hesitationLeadJitterMs +
              _Cadence.hesitationTypeBaseMs +
              _Cadence.jitter(
                    index,
                    characters,
                    _Cadence.typeSalt,
                    _Cadence.hesitationTypeSpan,
                  ) *
                  _Cadence.hesitationTypeJitterMs,
          _Cadence.hesitationLeadBaseMs +
              _Cadence.jitter(
                    index,
                    characters,
                    _Cadence.leadSalt,
                    _Cadence.hesitationLeadSpan,
                  ) *
                  _Cadence.hesitationLeadJitterMs,
        ),
        false when pause => (remaining, remaining ~/ 2),
        false => (remaining, 0),
      };
      var typingMs = typingBase;
      var pauseOffset = offsetBase;
      final typingCap = math.max<int>(0, _Cadence.maxBubbleTypingMs - pauseMs);
      if (typingMs > typingCap) {
        typingMs = typingCap;
        pauseOffset = hesitation
            ? math.min(pauseOffset, typingMs)
            : typingMs ~/ 2;
      }
      var start = index == 0
          ? math.max(
              math.max(earliestStart, resultReadyMs),
              notBefore - typingMs - pauseMs,
            )
          : earliestStart;
      start = math.max(
        math.max(start, resultReadyMs),
        previousDeliver + 1,
      );
      final due = start + typingMs + pauseMs;
      final pauseAt = pause ? start + pauseOffset : null;
      final recalledAt = bubble.recalled
          ? due +
                _Cadence.recallBaseMs +
                math.min<int>(
                  _Cadence.recallCapMs,
                  characters * _Cadence.recallPerCharMs,
                )
          : null;
      result.add(
        ReplyDeliveryTiming(
          typingAtMs: start,
          deliverAtMs: due,
          pauseAtMs: pauseAt,
          resumeAtMs: pauseAt == null ? null : pauseAt + pauseMs,
          recallUntilMs: recalledAt,
        ),
      );
      previousEnd = recalledAt ?? due;
      previousDeliver = due;
      afterRecall = bubble.recalled;
    }
    return result;
  }
}
