import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foryou/widgets/foryou_weather_scene.dart';

const _width = 180;
const _height = 252;
const _clockStep = Duration(milliseconds: 48);

final _weather = find.descendant(
  of: find.byType(ForYouWeatherScene),
  matching: find.byType(CustomPaint),
);

Widget _stage(
  ForYouWeatherScene scene, {
  bool reduced = false,
  bool tickers = true,
  double pixelRatio = 1,
  Size size = const Size(_width * 1.0, _height * 1.0),
}) => MediaQuery(
  data: MediaQueryData(
    disableAnimations: reduced,
    devicePixelRatio: pixelRatio,
  ),
  child: TickerMode(
    enabled: tickers,
    child: Center(
      child: SizedBox(width: size.width, height: size.height, child: scene),
    ),
  ),
);

Future<Uint8List> _pixels(
  WidgetTester tester, {
  double pixelRatio = 1,
  ui.ImageByteFormat format = ui.ImageByteFormat.rawRgba,
}) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.descendant(
      of: find.byType(ForYouWeatherScene),
      matching: find.byType(RepaintBoundary),
    ),
  );
  return (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    try {
      final data = (await image.toByteData(format: format))!;
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  }))!;
}

int _changedPixels(Uint8List a, Uint8List b) {
  var changes = 0;
  for (var i = 0; i < a.length; i += 4) {
    if ((a[i] - b[i]).abs() +
            (a[i + 1] - b[i + 1]).abs() +
            (a[i + 2] - b[i + 2]).abs() >
        4) {
      changes++;
    }
  }
  return changes;
}

int _sample(Uint8List bytes, int x, int y, int channel) =>
    bytes[(y * _width + x) * 4 + channel];

void main() {
  setUp(() {
    final oldOverride = ForYouWeatherScene.debugDisableAutomaticMotion;
    ForYouWeatherScene.debugDisableAutomaticMotion = false;
    addTearDown(
      () => ForYouWeatherScene.debugDisableAutomaticMotion = oldOverride,
    );
  });

  const previewDir = String.fromEnvironment('FORYOU_WEATHER_PREVIEW_DIR');
  if (previewDir.isNotEmpty) {
    testWidgets('export four stationary weather previews', (tester) async {
      for (final kind in ForYouWeatherKind.values) {
        await tester.pumpWidget(
          _stage(
            ForYouWeatherScene(from: kind, reduceMotion: true),
            size: const Size(360, 600),
            pixelRatio: 3,
          ),
        );
        final png = await _pixels(
          tester,
          pixelRatio: 3,
          format: ui.ImageByteFormat.png,
        );
        File('$previewDir/${kind.name}.png').writeAsBytesSync(png);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('the debug override permits default pumpAndSettle', (
    tester,
  ) async {
    ForYouWeatherScene.debugDisableAutomaticMotion = true;
    await tester.pumpWidget(_stage(const ForYouWeatherScene()));
    final frames = await tester.pumpAndSettle();
    expect(frames, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets(
    'four distinct environments each animate with a stationary page',
    (tester) async {
      final initial = <Uint8List>[];
      for (final kind in ForYouWeatherKind.values) {
        await tester.pumpWidget(_stage(ForYouWeatherScene(from: kind)));
        final painter = tester
            .renderObject<RenderCustomPaint>(_weather)
            .painter;
        final still = await _pixels(tester);
        initial.add(still);
        await tester.pump(const Duration(milliseconds: 700));
        final moving = await _pixels(tester);
        expect(
          _changedPixels(still, moving),
          greaterThan(3),
          reason: kind.name,
        );
        expect(
          tester.renderObject<RenderCustomPaint>(_weather).painter,
          same(painter),
        );
        expect(_sample(still, 70, 32, 3), 255);
      }
      for (var i = 0; i < initial.length; i++) {
        for (var j = 0; j < i; j++) {
          expect(_changedPixels(initial[i], initial[j]), greaterThan(39000));
        }
      }
      // Location-specific landmarks: window at the upper left, coast lighter
      // near the low horizon, garden lit left-of-center, moon at upper right.
      expect(
        _sample(initial[0], 10, 40, 0),
        greaterThan(_sample(initial[0], 155, 40, 0) + 60),
      );
      expect(
        _sample(initial[1], 70, 140, 2),
        greaterThan(_sample(initial[1], 70, 30, 2) + 32),
      );
      expect(
        _sample(initial[2], 66, 104, 1),
        greaterThan(_sample(initial[2], 154, 104, 1) + 6),
      );
      expect(
        _sample(initial[3], 126, 54, 0),
        greaterThan(_sample(initial[3], 35, 54, 0) + 55),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('sharp landmark transitions and calm chrome at phone DPR', (
    tester,
  ) async {
    const size = Size(360, 600);
    const dpr = 3.0;
    const widthPx = 1080;
    const heightPx = 1800;
    for (final (kind, a, b, step) in [
      (ForYouWeatherKind.study, (356, 310), (363, 310), 20),
      (ForYouWeatherKind.coast, (150, 363), (150, 371), 16),
      (ForYouWeatherKind.rainGarden, (131, 282), (141, 282), 16),
      (ForYouWeatherKind.nightLetter, (269, 388), (269, 395), 8),
    ]) {
      await tester.pumpWidget(
        _stage(
          ForYouWeatherScene(from: kind, reduceMotion: true),
          size: size,
          pixelRatio: dpr,
        ),
      );
      final pixels = await _pixels(tester, pixelRatio: dpr);
      double luma(int x, int y) {
        final i = (y * widthPx + x) * 4;
        return .2126 * pixels[i] +
            .7152 * pixels[i + 1] +
            .0722 * pixels[i + 2];
      }

      double artLuma((int, int) p) =>
          luma(p.$1 * widthPx ~/ 480, p.$2 * heightPx ~/ 672);
      expect(
        (artLuma(a) - artLuma(b)).abs(),
        greaterThan(step),
        reason: kind.name,
      );

      // Sample the home wordmark area and the section directly under the Dock.
      for (final (x0, x1, y0, y1) in [
        (27, 605, 63, 270),
        (130, 950, 1548, 1764),
      ]) {
        var brightest = 0.0;
        for (var y = y0; y < y1; y += 13) {
          for (var x = x0; x < x1; x += 13) {
            final pixel = luma(x, y);
            if (pixel > brightest) brightest = pixel;
          }
        }
        expect(brightest, lessThan(118), reason: '${kind.name}, y=$y0');
      }
    }
  });

  testWidgets(
    'shared raster follows viewport and DPR, reuses buckets and evicts',
    (tester) async {
      const scene = ForYouWeatherScene(reduceMotion: true);
      await tester.pumpWidget(_stage(scene));
      final small = ForYouWeatherScene.debugBackdropCache;
      expect(small.mostRecentWidth, 192);
      expect(small.mostRecentHeight, 256);
      expect(small.entries, 1);

      await tester.pumpWidget(_stage(scene, pixelRatio: 3));
      final large = ForYouWeatherScene.debugBackdropCache;
      expect(large.mostRecentWidth, 576);
      expect(large.mostRecentHeight, 768);
      expect(large.entries, 2);
      await tester.pumpWidget(
        _stage(scene, pixelRatio: 3, size: const Size(181, 253)),
      );
      expect(ForYouWeatherScene.debugBackdropCache, large);

      for (final kind in ForYouWeatherKind.values) {
        await tester.pumpWidget(
          _stage(
            ForYouWeatherScene(
              from: kind,
              to: ForYouWeatherKind.study,
              page: const AlwaysStoppedAnimation(.5),
              reduceMotion: true,
            ),
            size: const Size(620, 560),
            pixelRatio: 5,
          ),
        );
        final cache = ForYouWeatherScene.debugBackdropCache;
        expect(cache.mostRecentWidth, lessThanOrEqualTo(2304));
        expect(cache.mostRecentHeight, lessThanOrEqualTo(2304));
        expect(cache.entries, lessThanOrEqualTo(8));
        expect(cache.pixels, lessThanOrEqualTo(8 * 1024 * 1024));
      }
      final capped = ForYouWeatherScene.debugBackdropCache;
      expect(capped.entries, 2);
      expect(
        capped.pixels,
        2 * capped.mostRecentWidth * capped.mostRecentHeight,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      expect(ForYouWeatherScene.debugBackdropCache.entries, 0);
      expect(ForYouWeatherScene.debugBackdropCache.pixels, 0);
    },
  );

  testWidgets('a passing cloud covers the moon without shifting it', (
    tester,
  ) async {
    await tester.pumpWidget(
      _stage(const ForYouWeatherScene(from: ForYouWeatherKind.nightLetter)),
    );
    final clear = await _pixels(tester);
    await tester.pump(const Duration(seconds: 10));
    final covered = await _pixels(tester);
    expect(
      _sample(clear, 127, 55, 0) - _sample(covered, 127, 55, 0),
      greaterThan(45),
    );
    expect(
      _sample(covered, 127, 44, 0),
      greaterThan(_sample(covered, 90, 44, 0) + 35),
    );
    expect(
      _sample(clear, 127, 82, 0),
      closeTo(_sample(covered, 127, 82, 0), 12),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'fractional position follows reversed spans and backs out exactly',
    (tester) async {
      final page = ValueNotifier<double>(4);
      addTearDown(page.dispose);
      await tester.pumpWidget(
        _stage(
          ForYouWeatherScene(
            page: page,
            from: ForYouWeatherKind.study,
            to: ForYouWeatherKind.coast,
            fromPage: 4,
            toPage: 3,
            intensity: .60,
          ),
          reduced: true,
        ),
      );
      final painter = tester.renderObject<RenderCustomPaint>(_weather).painter;
      final from = await _pixels(tester);
      page.value = 3.5;
      await tester.pump();
      final middle = await _pixels(tester);
      page.value = 3;
      await tester.pump();
      final to = await _pixels(tester);
      expect(_changedPixels(from, middle), greaterThan(25000));
      expect(_changedPixels(middle, to), greaterThan(25000));
      for (final image in [from, middle, to]) {
        expect(_sample(image, 70, 23, 3), closeTo(153, 2));
      }
      // Captures also verify actual scene colors, not just endpoint alpha.
      expect(
        _sample(middle, 70, 23, 1),
        closeTo((_sample(from, 70, 23, 1) + _sample(to, 70, 23, 1)) / 2, 2),
      );
      page.value = 3.5;
      await tester.pump();
      expect(await _pixels(tester), orderedEquals(middle));
      page.value = 4;
      await tester.pump();
      expect(await _pixels(tester), orderedEquals(from));
      expect(
        tester.renderObject<RenderCustomPaint>(_weather).painter,
        same(painter),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'resolver handles rebase, no neighbors, and nonfinite fractions',
    (tester) async {
      final source = ChangeNotifier();
      addTearDown(source.dispose);
      ForYouWeatherBlend blend = (
        from: ForYouWeatherKind.rainGarden,
        to: ForYouWeatherKind.nightLetter,
        progress: 1,
      );
      await tester.pumpWidget(
        _stage(
          ForYouWeatherScene(
            page: source,
            resolve: () => blend,
            reduceMotion: true,
          ),
        ),
      );
      final before = await _pixels(tester);
      blend = (from: blend.to, to: ForYouWeatherKind.coast, progress: 0);
      source.notifyListeners();
      await tester.pump();
      expect(await _pixels(tester), orderedEquals(before));
      blend = (from: blend.from, to: blend.to, progress: double.nan);
      source.notifyListeners();
      await tester.pump();
      expect(await _pixels(tester), orderedEquals(before));
      blend = (
        from: ForYouWeatherKind.study,
        to: ForYouWeatherKind.study,
        progress: double.infinity,
      );
      source.notifyListeners();
      await tester.pump();
      expect(_changedPixels(before, await _pixels(tester)), greaterThan(39000));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'hidden, reduced and non-foreground scenes stop and resume phase',
    (tester) async {
      final page = ValueNotifier<double>(0);
      addTearDown(page.dispose);
      var paints = 0;
      ForYouWeatherBlend resolve() {
        paints++;
        return (
          from: ForYouWeatherKind.rainGarden,
          to: ForYouWeatherKind.rainGarden,
          progress: 0,
        );
      }

      Widget stage({
        bool visible = true,
        bool reduced = false,
        bool tickers = true,
      }) => _stage(
        ForYouWeatherScene(
          page: page,
          resolve: resolve,
          visible: visible,
          fps: 30,
        ),
        reduced: reduced,
        tickers: tickers,
      );

      Future<void> frozen() async {
        final count = paints;
        await tester.pump(const Duration(seconds: 9));
        expect(paints, count);
        expect(tester.binding.hasScheduledFrame, isFalse);
      }

      await tester.pumpWidget(stage());
      await tester.pump(_clockStep);
      final active = await _pixels(tester);
      await tester.pumpWidget(stage(visible: false));
      page.value = .2;
      await frozen();
      await tester.pumpWidget(stage());
      expect(await _pixels(tester), orderedEquals(active));

      await tester.pumpWidget(stage(reduced: true));
      await frozen();
      page.value = .4;
      await tester.pump();
      expect(await _pixels(tester), orderedEquals(active));

      await tester.pumpWidget(stage(tickers: false));
      await frozen();
      await tester.pumpWidget(stage());
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      await frozen();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(await _pixels(tester), orderedEquals(active));
      await tester.pump(_clockStep);
      expect(_changedPixels(active, await _pixels(tester)), greaterThan(12));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('chat is a faint overlay and zero intensity paints nothing', (
    tester,
  ) async {
    await tester.pumpWidget(
      _stage(
        const ForYouWeatherScene(
          from: ForYouWeatherKind.nightLetter,
          reduceMotion: true,
          chat: true,
        ),
      ),
    );
    final chat = await _pixels(tester);
    expect(_sample(chat, 30, 34, 3), closeTo(61, 2));
    expect(_sample(chat, 126, 54, 3), lessThan(90));
    await tester.pumpWidget(_stage(const ForYouWeatherScene(intensity: 0)));
    expect(await _pixels(tester), everyElement(0));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
