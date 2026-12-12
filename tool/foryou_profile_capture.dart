// Optional profile entrypoint for an authorized device lab. No production
// imports this file. It measures the full app, using the normal startup path.
import 'dart:async';
import 'dart:developer' as developer;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:foryou/main.dart' as app;

const _scenario = String.fromEnvironment(
  'FORYOU_PERF_SCENE',
  defaultValue: 'manual',
);
const _warmup = int.fromEnvironment('FORYOU_PERF_WARMUP', defaultValue: 15);
const _window = int.fromEnvironment('FORYOU_PERF_WINDOW', defaultValue: 35);
const _captureDuration = Duration(seconds: _window);

void main() {
  if (!kProfileMode ||
      _warmup < 0 ||
      _window <= 0 ||
      !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(_scenario)) {
    throw StateError('Use profile mode, a positive window and a simple label.');
  }
  final binding = WidgetsFlutterBinding.ensureInitialized();
  binding.addPostFrameCallback((_) {
    Timer(Duration(seconds: _warmup), () {
      final frames = <ui.FrameTiming>[];
      final startMicros = DateTime.now().microsecondsSinceEpoch;
      final endMicros = startMicros + _captureDuration.inMicroseconds;
      void collect(List<ui.FrameTiming> batch) {
        // Engine reports are batched. Filter by raster completion wall time,
        // not receipt time, so warm-up and flush-tail rows cannot leak in.
        for (final frame in batch) {
          final time = frame.timestampInMicroseconds(
            ui.FramePhase.rasterFinishWallTime,
          );
          if (time >= startMicros && time < endMicros) {
            frames.add(frame);
          }
        }
      }

      final span = developer.TimelineTask()..start('ForYouPerf:$_scenario');
      binding.addTimingsCallback(collect);
      debugPrintSynchronously('FORYOU_PERF_BEGIN,$_scenario,$_window');
      Timer(_captureDuration, () {
        span.finish();
        // Give the profile engine's final asynchronous batch time to arrive.
        Timer(const Duration(seconds: 1), () {
          binding.removeTimingsCallback(collect);
          frames.sort((a, b) => a.frameNumber.compareTo(b.frameNumber));
          // Small chunks avoid Android's per-entry log limit without emitting
          // thousands of separate log entries in a burst.
          const chunkSize = 32;
          for (var i = 0; i < frames.length; i += chunkSize) {
            final rows = frames.skip(i).take(chunkSize).map((frame) {
              final vsync = frame.timestampInMicroseconds(
                ui.FramePhase.vsyncStart,
              );
              return '${frame.frameNumber},$vsync,'
                  '${frame.buildDuration.inMicroseconds},'
                  '${frame.rasterDuration.inMicroseconds},'
                  '${frame.totalSpan.inMicroseconds}';
            });
            debugPrintSynchronously('FORYOU_FRAME,${rows.join(';')}');
          }
          debugPrintSynchronously(
            'FORYOU_PERF_END,$_scenario,${frames.length}',
          );
        });
      });
    });
  });
  app.main();
}
