import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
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

double _luma(Uint8List bytes, int width, int x, int y) {
  final i = (y * width + x) * 4;
  return .2126 * bytes[i] + .7152 * bytes[i + 1] + .0722 * bytes[i + 2];
}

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

  // Opt-in host captures for the three acceptance viewport/DPR tiers. The
  // harness sets FORYOU_WEATHER_HIRES_DIR; normal CI keeps this test skipped.
  const hiresDir = String.fromEnvironment('FORYOU_WEATHER_HIRES_DIR');
  if (hiresDir.isNotEmpty) {
    testWidgets('export three viewport tiers for four environments', (
      tester,
    ) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final (label, size, dpr) in <(String, Size, double)>[
        ('360x780@3', const Size(360, 780), 3),
        ('1024x1366@2', const Size(1024, 1366), 2),
        ('1600x1000@2', const Size(1600, 1000), 2),
      ]) {
        tester.view.physicalSize = Size(size.width * dpr, size.height * dpr);
        tester.view.devicePixelRatio = dpr;
        for (final kind in ForYouWeatherKind.values) {
          await tester.pumpWidget(
            _stage(
              ForYouWeatherScene(from: kind, reduceMotion: true),
              size: size,
              pixelRatio: dpr,
            ),
          );
          final png = await _pixels(
            tester,
            pixelRatio: dpr,
            format: ui.ImageByteFormat.png,
          );
          final directory = Directory(hiresDir)..createSync(recursive: true);
          File('${directory.path}/${label}_${kind.name}.png')
              .writeAsBytesSync(png);
        }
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
      // Location-specific landmarks, one per shot: warm cream above the
      // lake, a honey backlight behind the bough, water darker than the sky
      // band, and a warm high sun above the cloud deck.
      expect(
        _sample(initial[0], 60, 118, 0) - _sample(initial[0], 60, 118, 2),
        greaterThan(
          _sample(initial[0], 60, 30, 0) - _sample(initial[0], 60, 30, 2) + 24,
        ),
      );
      expect(
        _luma(initial[0], _width, 60, 163),
        lessThan(_luma(initial[0], _width, 60, 118) - 12),
      );
      expect(
        _sample(initial[1], 120, 100, 0) - _sample(initial[1], 120, 100, 2),
        greaterThan(
          _sample(initial[1], 120, 20, 0) -
              _sample(initial[1], 120, 20, 2) +
              18,
        ),
      );
      expect(
        _luma(initial[2], _width, 90, 120),
        lessThan(_luma(initial[2], _width, 90, 80) - 12),
      );
      expect(
        _sample(initial[3], 143, 112, 0) - _sample(initial[3], 143, 112, 2),
        greaterThan(
          _sample(initial[3], 40, 20, 0) - _sample(initial[3], 40, 20, 2) + 16,
        ),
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
      (ForYouWeatherKind.hillLake, (160, 320), (160, 460), 18),
      (ForYouWeatherKind.blossom, (392, 252), (392, 620), 20),
      (ForYouWeatherKind.petalWater, (240, 210), (240, 520), 18),
      (ForYouWeatherKind.swallowSky, (382, 300), (120, 300), 18),
    ]) {
      await tester.pumpWidget(
        _stage(
          ForYouWeatherScene(from: kind, reduceMotion: true),
          size: size,
          pixelRatio: dpr,
        ),
      );
      final pixels = await _pixels(tester, pixelRatio: dpr);
      double luma(int x, int y) => _luma(pixels, widthPx, x, y);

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

  testWidgets('shared vector scene caches pictures, not viewport rasters', (
    tester,
  ) async {
    const scene = ForYouWeatherScene(reduceMotion: true);
    await tester.pumpWidget(_stage(scene));
    final small = ForYouWeatherScene.debugBackdropCache;
    // The study scene lazily recorded its far and near contour pictures.
    expect(small.entries, 2);
    expect(small.pixels, 331776);
    expect(small.pixels, lessThan(8 * 1024 * 1024));
    expect(small.mostRecentWidth, 180);
    expect(small.mostRecentHeight, 252);

    await tester.pumpWidget(_stage(scene, pixelRatio: 3));
    final large = ForYouWeatherScene.debugBackdropCache;
    // DPR changes the rasterization transform, not the retained vector cache.
    expect(large.entries, 2);
    expect(large.pixels, small.pixels);
    expect(large.mostRecentWidth, 540);
    expect(large.mostRecentHeight, 756);

    await tester.pumpWidget(
      _stage(scene, pixelRatio: 3, size: const Size(181, 253)),
    );
    final resized = ForYouWeatherScene.debugBackdropCache;
    expect(resized.entries, 2);
    expect(resized.pixels, small.pixels);
    expect(resized.mostRecentWidth, 543);
    expect(resized.mostRecentHeight, 759);

    for (final kind in ForYouWeatherKind.values) {
      await tester.pumpWidget(
        _stage(
          ForYouWeatherScene(
            from: kind,
            to: ForYouWeatherKind.hillLake,
            page: const AlwaysStoppedAnimation(.5),
            reduceMotion: true,
          ),
          size: const Size(620, 560),
          pixelRatio: 5,
        ),
      );
    }
    final all = ForYouWeatherScene.debugBackdropCache;
    expect(all.entries, 8);
    expect(all.pixels, small.pixels);
    expect(all.mostRecentWidth, 3100);
    expect(all.mostRecentHeight, 2800);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(ForYouWeatherScene.debugBackdropCache.entries, 0);
    expect(ForYouWeatherScene.debugBackdropCache.pixels, 0);
    expect(ForYouWeatherScene.debugBackdropCache.mostRecentWidth, 0);
    expect(ForYouWeatherScene.debugBackdropCache.mostRecentHeight, 0);
  });

  testWidgets(
    'one hard contour keeps its edge across three viewport/DPR tiers',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final stepValues = <double>[];
      final contrastValues = <double>[];
      // Same contour in every capture: the left hill's inner edge against the
      // sky at artboard y = 330. Vector rasterization keeps the full color
      // separation at every scale instead of an upscaled 480x672 raster.
      for (final (label, size, dpr) in <(String, Size, double)>[
        ('360x780@3', const Size(360, 780), 3),
        ('1024x1366@2', const Size(1024, 1366), 2),
        ('1600x1000@2', const Size(1600, 1000), 2),
      ]) {
        tester.view.physicalSize = Size(size.width * dpr, size.height * dpr);
        tester.view.devicePixelRatio = dpr;
        await tester.pumpWidget(
          _stage(
            const ForYouWeatherScene(
              from: ForYouWeatherKind.hillLake,
              reduceMotion: true,
            ),
            size: size,
            pixelRatio: dpr,
          ),
        );
        final pixels = await _pixels(tester, pixelRatio: dpr);
        final widthPx = (size.width * dpr).round();
        final heightPx = (size.height * dpr).round();
        // Wide viewports draw the contour picture in a centered 0.714 frame.
        final wide = size.width > size.height * 1.12;
        final contentLeft = wide
            ? (size.width - size.height * 480 / 672) / 2
            : 0.0;
        final contentWidth = wide ? size.height * 480 / 672 : size.width;
        double artX(double ax) => (contentLeft + ax / 480 * contentWidth) * dpr;
        final edgeX = artX(149);
        final y = (330 / 672 * heightPx).round().clamp(0, heightPx - 1);
        var maxStep = 0.0;
        for (var x = (edgeX - 8).round(); x < (edgeX + 8).round(); x++) {
          if (x < 1 || x >= widthPx - 1) continue;
          final step =
              (_luma(pixels, widthPx, x + 1, y) - _luma(pixels, widthPx, x, y))
                  .abs();
          if (step > maxStep) maxStep = step;
        }
        // Broad samples at artboard x = 356 and x = 364, clear of antialiasing
        // and of any frame stroke.
        final leftX = artX(144).round().clamp(0, widthPx - 1);
        final rightX = artX(154).round().clamp(0, widthPx - 1);
        final contrast =
            (_luma(pixels, widthPx, leftX, y) -
                    _luma(pixels, widthPx, rightX, y))
                .abs();
        stepValues.add(maxStep);
        contrastValues.add(contrast);
        debugPrint(
          'edge $label: max adjacent step ${maxStep.toStringAsFixed(1)}, '
          'broad contrast ${contrast.toStringAsFixed(1)}',
        );
        // The edge is diagonal, so its subpixel phase changes with DPR; the
        // full separation still survives at every tier.
        expect(maxStep, greaterThan(45), reason: label);
        expect(contrast, greaterThan(24), reason: label);
      }
      double spread(List<double> values) =>
          values.reduce((a, b) => a > b ? a : b) -
          values.reduce((a, b) => a < b ? a : b);
      expect(spread(stepValues), lessThan(46), reason: 'adjacent steps');
      expect(spread(contrastValues), lessThan(14), reason: 'broad contrast');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('pond ripples move the reflection but not the waterline', (
    tester,
  ) async {
    await tester.pumpWidget(
      _stage(const ForYouWeatherScene(from: ForYouWeatherKind.petalWater)),
    );
    final still = await _pixels(tester);
    await tester.pump(const Duration(seconds: 2));
    final moving = await _pixels(tester);
    expect(_changedPixels(still, moving), greaterThan(120));
    // The far bank and the waterline are part of the cached picture; only the
    // screen-space ripples and bands animate below it.
    for (var x = 30; x < 160; x += 18) {
      expect(
        _sample(still, x, 90, 1),
        closeTo(_sample(moving, x, 90, 1), 3),
        reason: 'waterline at x=$x',
      );
    }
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
            from: ForYouWeatherKind.hillLake,
            to: ForYouWeatherKind.blossom,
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
        from: ForYouWeatherKind.petalWater,
        to: ForYouWeatherKind.swallowSky,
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
      blend = (from: blend.to, to: ForYouWeatherKind.blossom, progress: 0);
      source.notifyListeners();
      await tester.pump();
      expect(await _pixels(tester), orderedEquals(before));
      blend = (from: blend.from, to: blend.to, progress: double.nan);
      source.notifyListeners();
      await tester.pump();
      expect(await _pixels(tester), orderedEquals(before));
      blend = (
        from: ForYouWeatherKind.hillLake,
        to: ForYouWeatherKind.hillLake,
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
          from: ForYouWeatherKind.petalWater,
          to: ForYouWeatherKind.petalWater,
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
    for (final kind in [
      ForYouWeatherKind.swallowSky,
      ForYouWeatherKind.hillLake,
    ]) {
      await tester.pumpWidget(
        _stage(ForYouWeatherScene(from: kind, reduceMotion: true, chat: true)),
      );
      final chat = await _pixels(tester);
      expect(_sample(chat, 30, 34, 3), closeTo(61, 2), reason: kind.name);
      expect(_sample(chat, 126, 54, 3), lessThan(90), reason: kind.name);
    }
    await tester.pumpWidget(_stage(const ForYouWeatherScene(intensity: 0)));
    expect(await _pixels(tester), everyElement(0));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
