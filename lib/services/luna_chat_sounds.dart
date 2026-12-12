import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

@immutable
class LunaChatSoundPreferences {
  const LunaChatSoundPreferences({
    this.enabled = false,
    this.send = true,
    this.receive = true,
  });

  final bool enabled;
  final bool send;
  final bool receive;
}

enum LunaChatSound { send, receive }

/// Consumes the first real message of a reply, even when that message was not
/// audible. Later bubbles must not suddenly ring after a resume or setting change.
class LunaChatReplySound {
  bool _consumed = false;

  void onDelivery({required bool isMessage, VoidCallback? play}) {
    if (_consumed || !isMessage) return;
    _consumed = true;
    play?.call();
  }
}

/// Optional local feedback. It never queues a clip while settings or samples
/// are loading; a slow start, a missing channel or a native error stays silent.
class LunaChatSounds {
  LunaChatSounds({bool Function()? isResumed})
    : _isResumed = isResumed ?? _appIsResumed,
      _stopwatch = clock.stopwatch()..start();

  static final instance = LunaChatSounds();

  static bool _appIsResumed() =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  static const _channel = MethodChannel('com.foryou.app/chat_sounds');
  final bool Function() _isResumed;
  final Stopwatch _stopwatch;
  final _preferences = ValueNotifier<LunaChatSoundPreferences?>(null);
  final Map<LunaChatSound, int> _lastPlayed = {};
  Future<void>? _load;
  bool _saving = false;
  int _settingsRevision = 0;

  /// Null before loading or if the platform does not support local sounds.
  ValueListenable<LunaChatSoundPreferences?> get preferences => _preferences;

  Future<void> load() => _load ??= _loadPreferences();

  Future<void> _loadPreferences() async {
    try {
      final values = await _channel.invokeMapMethod<String, bool>(
        'getSettings',
      );
      if (values == null) return;
      _preferences.value = LunaChatSoundPreferences(
        enabled: values['enabled'] ?? false,
        send: values['send'] ?? true,
        receive: values['receive'] ?? true,
      );
    } on MissingPluginException {
      // No substitute system alert or vibration on unsupported platforms.
    } on PlatformException {
      // Sound is optional and must not interrupt settings or chat.
    }
  }

  Future<bool> save(LunaChatSoundPreferences next) async {
    final previous = _preferences.value;
    if (previous == null || _saving) return false;
    _saving = true;
    _settingsRevision++;
    try {
      final saved = await _channel.invokeMethod<bool>('setSettings', {
        'enabled': next.enabled,
        'send': next.send,
        'receive': next.receive,
      });
      if (saved != true) return false;
      _preferences.value = next;
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } finally {
      _saving = false;
    }
  }

  bool _allowed(LunaChatSound sound, bool Function() isVisible) {
    final settings = _preferences.value;
    if (_saving || settings?.enabled != true || !_isResumed() || !isVisible()) {
      return false;
    }
    return switch (sound) {
      LunaChatSound.send => settings!.send,
      LunaChatSound.receive => settings!.receive,
    };
  }

  /// Called at the actual send/arrival, not by bubble animation or feed diffs.
  /// For optimistic private chat publication, [committed] is the storage ack.
  /// Check both ends of that async gap and never replay stale acknowledgements.
  void onMessage(
    LunaChatSound sound, {
    required bool Function() isVisible,
    Future<bool>? committed,
  }) {
    if (!_allowed(sound, isVisible)) return;
    final revision = _settingsRevision;
    final at = _stopwatch.elapsedMilliseconds;
    unawaited(() async {
      if (committed != null) {
        try {
          if (!await committed) return;
        } catch (_) {
          return;
        }
        if (revision != _settingsRevision ||
            _stopwatch.elapsedMilliseconds - at > 600 ||
            !_allowed(sound, isVisible)) {
          return;
        }
      }
      final now = _stopwatch.elapsedMilliseconds;
      final last = _lastPlayed[sound];
      final cooldown = sound == LunaChatSound.send ? 350 : 1000;
      if (last != null && now - last < cooldown) return;
      _lastPlayed[sound] = now;
      try {
        await _channel.invokeMethod<void>('play', sound.name);
      } on MissingPluginException {
        // Playback is never a prerequisite to sending or reading.
      } on PlatformException {
        // No audio still counts as a handled event; never retry a stale clip.
      }
    }());
  }
}

/// Tracks the real chat route for event hooks. [isCurrent] samples the route
/// immediately; it does not rely on a widget rebuild that may not have run yet.
class LunaChatSoundVisibility {
  final _routes =
      <String, ({Object owner, Object token, bool Function() isCurrent})>{};
  Object _foregroundEpoch = Object();
  bool _foreground = true;

  void setForeground(bool foreground) {
    if (_foreground == foreground) return;
    _foreground = foreground;
    _foregroundEpoch = Object();
  }

  void attach(String id, Object owner, bool Function() isCurrent) {
    _routes[id] = (owner: owner, token: Object(), isCurrent: isCurrent);
  }

  void invalidate(String id) {
    final route = _routes[id];
    if (route != null) attach(id, route.owner, route.isCurrent);
  }

  void detach(String id, Object owner) {
    if (identical(_routes[id]?.owner, owner)) _routes.remove(id);
  }

  bool Function()? capture(String id) {
    final route = _routes[id];
    if (!_foreground || route == null || !route.isCurrent()) return null;
    final epoch = _foregroundEpoch;
    return () =>
        identical(epoch, _foregroundEpoch) &&
        identical(route.token, _routes[id]?.token) &&
        route.isCurrent();
  }
}
