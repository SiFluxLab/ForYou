import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The four spring shots of "The Wind Passes By", in storyboard order.
///
/// Each keeps the vector scene language: a screen-space gradient sky, cached
/// contour pictures, small soft sprites and screen-space particles.
enum ForYouWeatherKind { hillLake, blossom, petalWater, swallowSky }

typedef ForYouWeatherBlend = ({
  ForYouWeatherKind from,
  ForYouWeatherKind to,
  double progress,
});

/// Decorative backdrop for a deck, or a quieter treatment for a chat.
///
/// Give it bounded constraints (e.g. `Positioned.fill`). It never receives
/// pointer events. Mount one per surface with a stable key; [page] notifications
/// repaint its one painting layer without building or laying out the surface.
///
/// The scene is drawn as vectors and cached display lists, not as a
/// full-screen image: the sky is a live gradient, hard edges are cached
/// [ui.Picture]s recorded in logical coordinates, and only the small soft
/// sprites are rasterized. The engine therefore rasterizes every contour at
/// the current device scale, at any window size or DPR.
class ForYouWeatherScene extends StatefulWidget {
  /// Unrelated widget tests can quiesce periodic repainting without changing
  /// accessibility or deck drag behavior. Set before mounting the scene.
  @visibleForTesting
  static bool debugDisableAutomaticMotion = false;

  /// Residency of the shared vector scene, not a raster backdrop.
  ///
  /// [entries] counts cached [ui.Picture] objects (two contour layers per
  /// environment), [pixels] counts the small soft sprites (<= 512 squared
  /// each), and the viewport fields report the most recently painted physical
  /// size. No viewport-sized image is ever retained.
  @visibleForTesting
  static ({int entries, int pixels, int mostRecentWidth, int mostRecentHeight})
  get debugBackdropCache =>
      _WeatherAssets._shared?.debugCache ??
      (entries: 0, pixels: 0, mostRecentWidth: 0, mostRecentHeight: 0);

  const ForYouWeatherScene({
    super.key,
    this.page,
    this.readPage,
    this.resolve,
    this.from = ForYouWeatherKind.hillLake,
    this.to,
    this.fromPage = 0,
    this.toPage = 1,
    this.visible = true,
    this.reduceMotion = false,
    this.intensity = 1,
    this.chat = false,
    this.fps = 24,
  }) : assert(fps == 24 || fps == 30);

  /// Repaint signal for fractional position changes, including while reduced.
  /// A [ValueListenable<double>] can also supply the position directly.
  final Listenable? page;

  /// Read the current position when [page] isn't a [ValueListenable<double>].
  /// For a PageController, guard reads before it has an attached viewport.
  final double Function()? readPage;

  /// For circular/rebased decks: resolve both neighbors and the fraction from
  /// current deck state. Takes precedence over [readPage], [from] and [to].
  /// For an empty deck, return a fixed fallback (`from == to`). Do not notify
  /// listeners from this callback; it's called in paint, including after layout.
  final ForYouWeatherBlend Function()? resolve;

  final ForYouWeatherKind from;
  final ForYouWeatherKind? to;
  final double fromPage;
  final double toPage;

  /// Set false for a retained, hidden tab. This freezes the rendered phase and
  /// ignores deck notifications without removing the current scene from layout.
  final bool visible;

  /// Override in addition to the system preference. The deck's own drag still
  /// controls the blend; only autonomous weather motion is stopped.
  final bool reduceMotion;

  /// Overall coverage over the underlying theme or wallpaper (0–1, clamped).
  /// Zero disables drawing and the autonomous frame clock.
  final double intensity;

  /// Use the same composition with lower opacity, slower motion and fewer
  /// particles so text and the user's wallpaper remain the focus.
  final bool chat;

  final int fps;

  @override
  State<ForYouWeatherScene> createState() => _ForYouWeatherSceneState();
}

class _PaintSignal extends ChangeNotifier {
  void invalidate() => notifyListeners();
}

class _ForYouWeatherSceneState extends State<ForYouWeatherScene>
    with WidgetsBindingObserver {
  final _repaint = _PaintSignal();
  _WeatherAssets? _assets;
  _Effects? _effects;
  Listenable? _listenedPage;
  Timer? _timer;
  Stopwatch? _segment;
  double _segmentStart = 0;
  double _seconds = 0;
  bool _tickerEnabled = true;
  bool _currentRoute = true;
  bool _systemReduced = false;
  double _devicePixelRatio = 1;
  late AppLifecycleState? _lifecycle;

  bool get _inForeground =>
      _lifecycle == null || _lifecycle == AppLifecycleState.resumed;
  bool get _active =>
      widget.visible && _tickerEnabled && _currentRoute && _inForeground;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    _lifecycle = binding.lifecycleState;
    binding.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _currentRoute = ModalRoute.isCurrentOf(context) ?? true;
    _devicePixelRatio =
        MediaQuery.maybeDevicePixelRatioOf(context) ??
        View.maybeOf(context)?.devicePixelRatio ??
        1;
    _systemReduced =
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
        (MediaQuery.maybeAccessibleNavigationOf(context) ?? false);
    _syncActivity();
  }

  @override
  void didUpdateWidget(covariant ForYouWeatherScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.fps != oldWidget.fps || widget.chat != oldWidget.chat) {
      _stopClock();
    }
    _syncActivity();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    _syncActivity();
    if (_active) _repaint.invalidate();
  }

  void _syncActivity() {
    final hasWeather = _unit(widget.intensity) > 0;
    if (hasWeather) {
      _assets ??= _WeatherAssets.acquire();
      _effects ??= _Effects();
    }
    final draw = _active && hasWeather;
    final nextPage = draw ? widget.page : null;
    if (nextPage != _listenedPage) {
      _listenedPage?.removeListener(_pageChanged);
      _listenedPage = nextPage;
      _listenedPage?.addListener(_pageChanged);
    }
    if (!draw ||
        widget.reduceMotion ||
        _systemReduced ||
        (kDebugMode && ForYouWeatherScene.debugDisableAutomaticMotion)) {
      _stopClock();
    } else if (_timer == null) {
      _segmentStart = _seconds;
      _segment = clock.stopwatch()..start();
      final speed = widget.chat ? .54 : 1.0;
      _timer = Timer.periodic(
        Duration(microseconds: (1000000 / widget.fps).round()),
        (_) {
          _seconds =
              _segmentStart + _segment!.elapsedMicroseconds * speed / 1000000;
          _repaint.invalidate();
        },
      );
    }
  }

  void _pageChanged() => _repaint.invalidate();

  void _stopClock() {
    _timer?.cancel();
    _timer = null;
    _segment?.stop();
    _segment = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopClock();
    _listenedPage?.removeListener(_pageChanged);
    _repaint.dispose();
    _assets?.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _WeatherPainter(this, widget),
        size: Size.infinite,
      ),
    ),
  );
}

double _unit(double value) => value.isFinite ? value.clamp(0, 1) : 0;

/// Physical-pixel quality tier. Larger viewports keep the two contour layers
/// and the sky, but shed soft layers and particles before they dominate fill
/// rate. The thresholds are device pixels, not logical pixels.
enum _QualityTier {
  full,
  balanced,
  lean;

  double get particleScale => switch (this) {
    _QualityTier.full => 1,
    _QualityTier.balanced => .72,
    _QualityTier.lean => .45,
  };
}

class _SceneLayout {
  const _SceneLayout(this.size, this.dpr);

  final Size size;
  final double dpr;

  Rect get rect => Offset.zero & size;
  double get sx => size.width / _artboard.width;
  double get sy => size.height / _artboard.height;
  double get minSide => math.min(size.width, size.height);
  double get maxSide => math.max(size.width, size.height);

  /// Wide viewports keep the detailed composition in a centered portrait
  /// frame and only extend sky, water and distant hills to the sides.
  bool get wide => size.width > size.height * 1.12;

  /// The centered content frame (0.714 aspect) used on wide screens; the full
  /// viewport on phones and tablets.
  Rect get subject {
    if (!wide) return rect;
    final scale = size.height / _artboard.height;
    final width = _artboard.width * scale;
    return Rect.fromLTWH((size.width - width) / 2, 0, width, size.height);
  }

  double get physicalPixels => size.width * dpr * size.height * dpr;

  _QualityTier get tier {
    final pixels = physicalPixels;
    if (pixels <= 1.5e6) return _QualityTier.full;
    if (pixels <= 4e6) return _QualityTier.balanced;
    return _QualityTier.lean;
  }

  Offset p(double x, double y) => Offset(x * sx, y * sy);
  Rect r(double x, double y, double width, double height) =>
      Rect.fromLTWH(x * sx, y * sy, width * sx, height * sy);

  /// Logical length that rasterizes to [physical] device pixels.
  double physical(double physical) =>
      physical / (dpr.isFinite && dpr > 0 ? dpr : 1);
}

class _WeatherPainter extends CustomPainter {
  _WeatherPainter(this.state, this.config) : super(repaint: state._repaint);

  final _ForYouWeatherSceneState state;
  final ForYouWeatherScene config;

  ForYouWeatherBlend _blend() {
    final resolve = config.resolve;
    if (resolve != null) return resolve();
    final from = config.from;
    final to = config.to ?? from;
    if (from == to) return (from: from, to: to, progress: 0);
    final source = config.page;
    final position =
        config.readPage?.call() ??
        (source is ValueListenable<double> ? source.value : config.fromPage);
    final span = config.toPage - config.fromPage;
    return (
      from: from,
      to: to,
      progress: span == 0 ? 0 : (position - config.fromPage) / span,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final opacity = _unit(config.intensity) * (config.chat ? .24 : 1.0);
    if (size.isEmpty || opacity == 0) return;
    final layout = _SceneLayout(
      size,
      state._devicePixelRatio.isFinite && state._devicePixelRatio > 0
          ? state._devicePixelRatio
          : 1,
    );
    final blend = _blend();
    final t = blend.from == blend.to ? 0.0 : _unit(blend.progress);
    final incoming = opacity * t;
    // Pre-compensate the outgoing coverage so the wallpaper coverage is
    // invariant during scrubs. For an opaque scene (opacity == 1) this is
    // simply 1 until the incoming scene fully covers it.
    final outgoing = t == 1 ? 0.0 : opacity * (1 - t) / (1 - incoming);
    if (outgoing > 0) {
      _paintScene(canvas, layout, blend.from, outgoing);
    }
    if (incoming > 0) {
      _paintScene(canvas, layout, blend.to, incoming);
    }
  }

  void _paintScene(
    Canvas canvas,
    _SceneLayout layout,
    ForYouWeatherKind kind,
    double alpha,
  ) {
    final assets = state._assets!;
    assets.noteViewport(layout);
    // The sky itself is one opaque gradient fill. A scene-level layer is only
    // needed to apply coverage to a *composite* of sky, contours and soft
    // layers; no viewport-sized raster is kept. Purely opaque single scenes
    // therefore paint straight to the canvas without a layer.
    final usesLayer = alpha < .999;
    if (usesLayer) {
      canvas.saveLayer(
        layout.rect,
        Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: alpha),
      );
    }
    _paintSceneContent(canvas, layout, kind, assets);
    if (usesLayer) canvas.restore();
  }

  void _paintSceneContent(
    Canvas canvas,
    _SceneLayout layout,
    ForYouWeatherKind kind,
    _WeatherAssets assets,
  ) {
    final effects = state._effects!;
    _paintSky(canvas, layout, kind);
    _paintSkyHaze(canvas, layout, kind);
    _paintCelestial(canvas, layout, kind);
    effects.paintBack(
      canvas,
      layout,
      assets,
      kind,
      state._seconds,
      config.chat,
    );
    final pictures = assets.picturesFor(kind);
    if (layout.wide) {
      // Only sky, water and a hazy range continue past the content frame;
      // all detailed subjects stay inside it.
      _paintWideBackdrop(canvas, layout, kind);
    }
    _paintPicture(canvas, layout, pictures.far);
    _paintAtmosphere(canvas, layout, kind);
    _paintPicture(canvas, layout, pictures.near);
    effects.paintFront(
      canvas,
      layout,
      assets,
      kind,
      state._seconds,
      config.chat,
    );
    _paintLegibility(canvas, layout, kind);
    if (layout.tier != _QualityTier.lean) {
      _paintGrain(canvas, layout, assets);
    }
    _paintVignette(canvas, layout);
  }

  @override
  bool shouldRepaint(covariant _WeatherPainter oldDelegate) => true;
}

void _paintWideBackdrop(
  Canvas canvas,
  _SceneLayout layout,
  ForYouWeatherKind kind,
) {
  final scale = layout.subject.width / _artboard.width;
  final width = layout.size.width;
  final height = layout.size.height;

  void band(
    double top,
    double bottom,
    List<Color> colors, [
    List<double>? stops,
  ]) {
    final rect = Rect.fromLTWH(0, top, width, bottom - top);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topCenter,
          rect.bottomCenter,
          colors,
          stops,
        ),
    );
  }

  // The ridge tops meet the framed picture's edge heights exactly, so the
  // feathered frame edge dissolves into the same terrain hue.
  switch (kind) {
    case ForYouWeatherKind.hillLake:
      band(
        366 * scale,
        height,
        const [
          Color(0xFFE7D6B3),
          Color(0xFFC7CEAB),
          Color(0xFF9BAF91),
          Color(0xFF77927C),
          Color(0xFF5C7866),
        ],
        const [0, .10, .36, .70, 1],
      );
      final leftRidge = Path()
        ..moveTo(0, 304 * scale)
        ..cubicTo(
          width * .16,
          326 * scale,
          width * .34,
          338 * scale,
          width * .55,
          338 * scale,
        )
        ..lineTo(width * .55, 366 * scale)
        ..lineTo(0, 366 * scale)
        ..close();
      _shade(
        canvas,
        leftRidge,
        Offset(0, 278 * scale),
        Offset(0, 372 * scale),
        const [Color(0xFF8CA68D), Color(0xFF607D68), Color(0xFF405B4A)],
        const [0, .52, 1],
      );
      final rightRidge = Path()
        ..moveTo(width * .45, 338 * scale)
        ..cubicTo(
          width * .68,
          336 * scale,
          width * .84,
          310 * scale,
          width,
          284 * scale,
        )
        ..lineTo(width, 366 * scale)
        ..lineTo(width * .45, 366 * scale)
        ..close();
      _shade(
        canvas,
        rightRidge,
        Offset(0, 274 * scale),
        Offset(0, 372 * scale),
        const [Color(0xFF8CA489), Color(0xFF64806A), Color(0xFF445E4C)],
        const [0, .54, 1],
      );
      _stroke(
        canvas,
        (0, 366 * scale),
        (width, 366 * scale),
        const Color(0x3DF4E3BE),
        1.2,
      );
    case ForYouWeatherKind.blossom:
      final ridge = Path()
        ..moveTo(0, 470 * scale)
        ..cubicTo(
          width * .3,
          458 * scale,
          width * .68,
          456 * scale,
          width,
          450 * scale,
        )
        ..lineTo(width, 500 * scale)
        ..lineTo(0, 500 * scale)
        ..close();
      _shade(
        canvas,
        ridge,
        Offset(0, 438 * scale),
        Offset(0, 500 * scale),
        const [Color(0xFFA6AD97), Color(0xFF858E7C)],
      );
      band(
        500 * scale,
        568 * scale,
        const [Color(0xFFDDD4B6), Color(0xFFB9C1A2), Color(0xFF96A38C)],
        const [0, .48, 1],
      );
      band(
        568 * scale,
        height,
        const [Color(0xFFC6AB84), Color(0xFFA68C68), Color(0xFF7C684F)],
        const [0, .44, 1],
      );
    case ForYouWeatherKind.petalWater:
      band(
        250 * scale,
        height,
        const [
          Color(0xFFE9D9B7),
          Color(0xFFC9D2B4),
          Color(0xFF9DB399),
          Color(0xFF7B9680),
          Color(0xFF5F7B69),
        ],
        const [0, .12, .36, .68, 1],
      );
      band(238 * scale, 250 * scale, const [
        Color(0xFF8AA081),
        Color(0xFF5F7962),
      ]);
      canvas.drawRect(
        Rect.fromLTWH(0, 250 * scale, width, 34 * scale),
        Paint()..color = const Color(0x2E33503F),
      );
    case ForYouWeatherKind.swallowSky:
      band(610 * scale, height, const [Color(0xFFA8BCB3), Color(0xFF8AA398)]);
      band(646 * scale, height, const [Color(0xFF74908A), Color(0xFF587470)]);
  }
}

void _paintPicture(Canvas canvas, _SceneLayout layout, ui.Picture picture) {
  if (!layout.wide) {
    canvas.save();
    canvas.scale(layout.sx, layout.sy);
    canvas.drawPicture(picture);
    canvas.restore();
    return;
  }
  final content = layout.subject;
  final scale = content.width / _artboard.width;
  canvas.saveLayer(layout.rect, Paint());
  canvas.save();
  canvas.translate(content.left, 0);
  canvas.scale(scale, scale);
  canvas.drawPicture(picture);
  canvas.restore();
  canvas.drawRect(
    content,
    Paint()
      ..blendMode = BlendMode.dstIn
      ..shader = ui.Gradient.linear(
        content.centerLeft,
        content.centerRight,
        const [
          Color(0x00FFFFFF),
          Color(0xFFFFFFFF),
          Color(0xFFFFFFFF),
          Color(0x00FFFFFF),
        ],
        const [0, .13, .87, 1],
      ),
  );
  canvas.restore();
}

// ---------------------------------------------------------------------------
// Sky, light and screen-space atmosphere
// ---------------------------------------------------------------------------

typedef _SkySpec = ({List<Color> colors, List<double> stops});

_SkySpec _skySpec(ForYouWeatherKind kind) => switch (kind) {
  // Shot 01: pale cyan morning turning to cream gold over the water.
  ForYouWeatherKind.hillLake => (
    colors: const [
      Color(0xFFA6CBD5),
      Color(0xFFAFD2D8),
      Color(0xFFC2DAD4),
      Color(0xFFDCDCC2),
      Color(0xFFEFDFB8),
      Color(0xFFF7E2B4),
      Color(0xFFFBE5B7),
      Color(0xFFE9D6B4),
      Color(0xFFC6C9AE),
      Color(0xFF9FAF9A),
    ],
    stops: const [0, .12, .28, .40, .475, .52, .548, .60, .78, 1],
  ),
  // Shot 02: backlit blossom haze; rose-grey above, honey behind the bough.
  ForYouWeatherKind.blossom => (
    colors: const [
      Color(0xFFB7C0D2),
      Color(0xFFCBBEC6),
      Color(0xFFE0C8BD),
      Color(0xFFF0D6B8),
      Color(0xFFF8DFBC),
      Color(0xFFF5D3A6),
      Color(0xFFEBC094),
      Color(0xFFDBAE88),
      Color(0xFFC89A82),
      Color(0xFFB28677),
    ],
    stops: const [0, .14, .28, .42, .52, .62, .72, .84, .93, 1],
  ),
  // Shot 03: looking down at water; the sky survives only as a pale band and
  // the lake carries the reflected cream light.
  ForYouWeatherKind.petalWater => (
    colors: const [
      Color(0xFFC3D9D5),
      Color(0xFFD2DECE),
      Color(0xFFE2DCC2),
      Color(0xFFF0DFBB),
      Color(0xFFE8D9BE),
      Color(0xFFCDD4BD),
      Color(0xFFAEC3B3),
      Color(0xFF93AC9A),
      Color(0xFF7D9786),
      Color(0xFF6C8575),
    ],
    stops: const [0, .10, .20, .28, .34, .42, .55, .72, .88, 1],
  ),
  // Shot 04: high spring sky above the cloud deck.
  ForYouWeatherKind.swallowSky => (
    colors: const [
      Color(0xFF79B2D4),
      Color(0xFF8FC4DF),
      Color(0xFFB2D5E4),
      Color(0xFFD2E3E2),
      Color(0xFFE9E6D4),
      Color(0xFFF4E3C8),
      Color(0xFFF7E2C4),
      Color(0xFFE8D6BE),
      Color(0xFFC9C8BC),
      Color(0xFFA9B6AF),
    ],
    stops: const [0, .14, .30, .48, .62, .74, .82, .90, .96, 1],
  ),
};

void _paintSky(Canvas canvas, _SceneLayout layout, ForYouWeatherKind kind) {
  final spec = _skySpec(kind);
  canvas.drawRect(
    layout.rect,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, layout.size.height),
        spec.colors,
        spec.stops,
      ),
  );
  switch (kind) {
    case ForYouWeatherKind.hillLake:
      // A small, low warm source: the halo hugs the waterline instead of
      // washing the pale top of the sky.
      _radialGlow(
        canvas,
        layout.p(252, 352),
        layout.maxSide * .125,
        layout.minSide * .042,
        const Color(0x42FFD79E),
        blend: BlendMode.plus,
      );
    case ForYouWeatherKind.blossom:
      _radialGlow(
        canvas,
        layout.p(392, 252),
        layout.maxSide * .22,
        layout.minSide * .20,
        const Color(0x5CFFD9A4),
        blend: BlendMode.plus,
      );
    case ForYouWeatherKind.petalWater:
      // The sun is above the frame; only its reflected pool warms the far
      // waterline.
      _radialGlow(
        canvas,
        layout.p(300, 254),
        layout.maxSide * .26,
        layout.minSide * .075,
        const Color(0x4DFFE3B0),
        blend: BlendMode.plus,
      );
    case ForYouWeatherKind.swallowSky:
      _radialGlow(
        canvas,
        layout.p(382, 300),
        layout.maxSide * .24,
        layout.minSide * .22,
        const Color(0x38FFEAC4),
        blend: BlendMode.plus,
      );
  }
}

void _paintSkyHaze(Canvas canvas, _SceneLayout layout, ForYouWeatherKind kind) {
  final (y, height, color) = switch (kind) {
    ForYouWeatherKind.hillLake => (.521, .13, const Color(0x5CF5DDB2)),
    ForYouWeatherKind.blossom => (.44, .22, const Color(0x40F6D2A6)),
    ForYouWeatherKind.petalWater => (.30, .08, const Color(0x4DF6DFB4)),
    ForYouWeatherKind.swallowSky => (.70, .20, const Color(0x40F2E7CE)),
  };
  final band = Rect.fromLTWH(
    0,
    (y - height / 2) * layout.size.height,
    layout.size.width,
    height * layout.size.height,
  );
  canvas.drawRect(
    band,
    Paint()
      ..blendMode = BlendMode.srcOver
      ..shader = ui.Gradient.linear(
        band.topCenter,
        band.bottomCenter,
        [color.withValues(alpha: 0), color, color.withValues(alpha: 0)],
        const [0, .5, 1],
      ),
  );
}

void _paintAtmosphere(
  Canvas canvas,
  _SceneLayout layout,
  ForYouWeatherKind kind,
) {
  final (y, height, color) = switch (kind) {
    ForYouWeatherKind.hillLake => (.549, .055, const Color(0x3DFBE4B8)),
    ForYouWeatherKind.blossom => (.60, .10, const Color(0x33F0C293)),
    ForYouWeatherKind.petalWater => (.39, .03, const Color(0x2EF8E3B8)),
    ForYouWeatherKind.swallowSky => (.78, .12, const Color(0x30F8EBD2)),
  };
  final band = Rect.fromLTWH(
    0,
    (y - height / 2) * layout.size.height,
    layout.size.width,
    height * layout.size.height,
  );
  canvas.drawRect(
    band,
    Paint()
      ..shader = ui.Gradient.linear(
        band.topCenter,
        band.bottomCenter,
        [color.withValues(alpha: 0), color, color.withValues(alpha: 0)],
        const [0, .5, 1],
      ),
  );
}

void _paintCelestial(
  Canvas canvas,
  _SceneLayout layout,
  ForYouWeatherKind kind,
) {
  switch (kind) {
    case ForYouWeatherKind.hillLake:
      final center = layout.p(252, 352);
      final radius = layout.minSide * .021;
      _radialGlow(
        canvas,
        center,
        radius * 4.2,
        radius * 3.7,
        const Color(0x38FFF0D2),
        blend: BlendMode.plus,
      );
      _radialGlow(
        canvas,
        center,
        layout.maxSide * .065,
        layout.minSide * .022,
        const Color(0x24FFE3B0),
        blend: BlendMode.plus,
      );
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(
            center - Offset(0, radius * .22),
            radius * 1.22,
            const [Color(0xFFFFF9E8), Color(0xFFF9DFAF), Color(0xFFEFCB92)],
            const [0, .56, 1],
          ),
      );
    case ForYouWeatherKind.blossom:
      final center = layout.p(392, 252);
      final radius = layout.minSide * .026;
      _radialGlow(
        canvas,
        center,
        radius * 5.0,
        radius * 4.4,
        const Color(0x40FFEFD0),
        blend: BlendMode.plus,
      );
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            radius * 1.2,
            const [Color(0xFFFFF8E8), Color(0xFFF9DFB2), Color(0xFFF0C48D)],
            const [0, .52, 1],
          ),
      );
    case ForYouWeatherKind.petalWater:
      return;
    case ForYouWeatherKind.swallowSky:
      final center = layout.p(382, 300);
      final radius = layout.minSide * .023;
      _radialGlow(
        canvas,
        center,
        radius * 4.6,
        radius * 4.2,
        const Color(0x38FFF0D0),
        blend: BlendMode.plus,
      );
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            radius * 1.2,
            const [Color(0xFFFFFAEC), Color(0xFFF8E7C6), Color(0xFFEBD5B0)],
            const [0, .55, 1],
          ),
      );
  }
}

void _radialGlow(
  Canvas canvas,
  Offset center,
  double rx,
  double ry,
  Color inner, {
  BlendMode blend = BlendMode.srcOver,
}) {
  if (rx <= 0 || ry <= 0) return;
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.scale(rx, ry);
  canvas.drawCircle(
    Offset.zero,
    1,
    Paint()
      ..blendMode = blend
      ..shader = ui.Gradient.radial(
        Offset.zero,
        1,
        [
          inner,
          inner.withValues(alpha: inner.a * .42),
          inner.withValues(alpha: 0),
        ],
        const [0, .40, 1],
      ),
  );
  canvas.restore();
}

void _softEllipse(
  Canvas canvas,
  Offset center,
  double rx,
  double ry,
  Color inner,
  Color outer,
  List<double> stops,
) {
  if (rx <= 0 || ry <= 0) return;
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.scale(rx, ry);
  canvas.drawCircle(
    Offset.zero,
    1,
    Paint()
      ..shader = ui.Gradient.radial(Offset.zero, 1, [
        inner,
        outer,
        outer.withValues(alpha: 0),
      ], stops),
  );
  canvas.restore();
}

// ---------------------------------------------------------------------------
// Screen-space legibility, grain, vignette
// ---------------------------------------------------------------------------

void _paintLegibility(
  Canvas canvas,
  _SceneLayout layout,
  ForYouWeatherKind kind,
) {
  final ink = switch (kind) {
    ForYouWeatherKind.hillLake => const Color(0xFF16201A),
    ForYouWeatherKind.blossom => const Color(0xFF241823),
    ForYouWeatherKind.petalWater => const Color(0xFF10201D),
    ForYouWeatherKind.swallowSky => const Color(0xFF101D27),
  };
  final width = layout.size.width;
  final height = layout.size.height;
  final top = Rect.fromLTWH(0, 0, width, height * .26);
  canvas.drawRect(
    top,
    Paint()
      ..shader = ui.Gradient.linear(
        top.topCenter,
        top.bottomCenter,
        [
          ink.withValues(alpha: .78),
          ink.withValues(alpha: .58),
          ink.withValues(alpha: 0),
        ],
        const [0, .55, 1],
      ),
  );
  // Brighter scenes need a firmer bottom scrim: the area under the Dock must
  // stay calm even when the sky runs all the way down.
  final (bottomMid, bottomEnd) = switch (kind) {
    ForYouWeatherKind.hillLake => (.36, .74),
    ForYouWeatherKind.petalWater => (.36, .74),
    ForYouWeatherKind.blossom => (.55, .90),
    ForYouWeatherKind.swallowSky => (.60, .92),
  };
  final bottom = Rect.fromLTWH(0, height * .78, width, height * .22);
  canvas.drawRect(
    bottom,
    Paint()
      ..shader = ui.Gradient.linear(
        bottom.topCenter,
        bottom.bottomCenter,
        [
          ink.withValues(alpha: 0),
          ink.withValues(alpha: bottomMid),
          ink.withValues(alpha: bottomEnd),
        ],
        const [0, .35, 1],
      ),
  );
}

void _paintGrain(Canvas canvas, _SceneLayout layout, _WeatherAssets assets) {
  final image = assets.grain.image;
  if (image == null) return;
  final scale = 1 / (layout.dpr.isFinite && layout.dpr > 0 ? layout.dpr : 1);
  final matrix = Float64List.fromList([
    scale,
    0,
    0,
    0,
    0,
    scale,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    0,
    1,
  ]);
  final shader = ui.ImageShader(
    image,
    ui.TileMode.repeated,
    ui.TileMode.repeated,
    matrix,
  );
  canvas.drawRect(
    layout.rect,
    Paint()
      ..shader = shader
      ..filterQuality = FilterQuality.none
      ..blendMode = BlendMode.srcOver,
  );
}

void _paintVignette(Canvas canvas, _SceneLayout layout) {
  final width = layout.size.width;
  final height = layout.size.height;
  if (width <= 0 || height <= 0) return;
  canvas.save();
  canvas.translate(width / 2, height / 2);
  canvas.scale(1, height / width);
  final radius = width * .78;
  canvas.drawCircle(
    Offset.zero,
    radius,
    Paint()
      ..shader = ui.Gradient.radial(
        Offset.zero,
        radius,
        const [Color(0x000A0912), Color(0x000A0912), Color(0x380A0912)],
        const [0, .52, 1],
      ),
  );
  canvas.restore();
}

// ---------------------------------------------------------------------------
// Shared vector pictures and soft sprites
// ---------------------------------------------------------------------------

class _ScenePictures {
  _ScenePictures(this.far, this.near);

  final ui.Picture far;
  final ui.Picture near;

  static _ScenePictures record(ForYouWeatherKind kind) {
    final farRecorder = ui.PictureRecorder();
    _paintFar(Canvas(farRecorder), kind);
    final far = farRecorder.endRecording();
    final nearRecorder = ui.PictureRecorder();
    _paintNear(Canvas(nearRecorder), kind);
    final near = nearRecorder.endRecording();
    return _ScenePictures(far, near);
  }

  void dispose() {
    far.dispose();
    near.dispose();
  }
}

class _SoftSprite {
  _SoftSprite(
    this.width,
    this.height,
    void Function(Canvas) draw, {
    this.quality = FilterQuality.medium,
  }) {
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder));
    final picture = recorder.endRecording();
    try {
      _image = picture.toImageSync(width, height);
      picture.dispose();
    } on UnsupportedError {
      _picture = picture;
    }
  }

  final int width;
  final int height;
  final FilterQuality quality;
  ui.Image? _image;
  ui.Picture? _picture;

  int get pixels => width * height;
  ui.Image? get image => _image;

  void paint(Canvas canvas, Rect dst, Color tint) {
    final image = _image;
    final source = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
    if (image != null) {
      canvas.drawImageRect(
        image,
        source,
        dst,
        Paint()
          ..filterQuality = quality
          ..colorFilter = ColorFilter.mode(tint, BlendMode.modulate),
      );
      return;
    }
    final picture = _picture;
    if (picture == null) return;
    canvas.save();
    canvas.translate(dst.left, dst.top);
    canvas.scale(dst.width / width, dst.height / height);
    canvas.saveLayer(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..colorFilter = ColorFilter.mode(tint, BlendMode.modulate),
    );
    canvas.drawPicture(picture);
    canvas.restore();
    canvas.restore();
  }

  void dispose() {
    _image?.dispose();
    _picture?.dispose();
  }
}

class _WeatherAssets {
  _WeatherAssets()
    : cloud = _SoftSprite(512, 256, _paintCloudSprite),
      mist = _SoftSprite(384, 96, _paintMistSprite),
      leaves = _SoftSprite(384, 384, _paintLeafSprite),
      grain = _SoftSprite(
        128,
        128,
        _paintGrainSprite,
        quality: FilterQuality.none,
      );

  static _WeatherAssets? _shared;
  int _owners = 0;
  int _lastPhysicalWidth = 0;
  int _lastPhysicalHeight = 0;
  final _pictures = <ForYouWeatherKind, _ScenePictures>{};
  final _SoftSprite cloud;
  final _SoftSprite mist;
  final _SoftSprite leaves;
  final _SoftSprite grain;

  static _WeatherAssets acquire() {
    final assets = _shared ??= _WeatherAssets();
    assets._owners++;
    return assets;
  }

  void release() {
    if (--_owners > 0) return;
    _shared = null;
    for (final pictures in _pictures.values) {
      pictures.dispose();
    }
    _pictures.clear();
    cloud.dispose();
    mist.dispose();
    leaves.dispose();
    grain.dispose();
    _lastPhysicalWidth = 0;
    _lastPhysicalHeight = 0;
  }

  _ScenePictures picturesFor(ForYouWeatherKind kind) =>
      _pictures.putIfAbsent(kind, () => _ScenePictures.record(kind));

  void noteViewport(_SceneLayout layout) {
    _lastPhysicalWidth = (layout.size.width * layout.dpr).round();
    _lastPhysicalHeight = (layout.size.height * layout.dpr).round();
  }

  ({int entries, int pixels, int mostRecentWidth, int mostRecentHeight})
  get debugCache => (
    entries: _pictures.length * 2,
    pixels: cloud.pixels + mist.pixels + leaves.pixels + grain.pixels,
    mostRecentWidth: _lastPhysicalWidth,
    mostRecentHeight: _lastPhysicalHeight,
  );
}

// ---------------------------------------------------------------------------
// Soft sprites: rasterized once at <= 512 squared, never viewport-sized
// ---------------------------------------------------------------------------

void _paintCloudSprite(Canvas canvas) {
  void blob(double x, double y, double rx, double ry, double alpha) {
    canvas.save();
    canvas.translate(x, y);
    canvas.scale(rx, ry);
    canvas.drawCircle(
      Offset.zero,
      1,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          1,
          [
            const Color(0xFFFFFFFF).withValues(alpha: alpha),
            const Color(0xFFFFFFFF).withValues(alpha: alpha * .52),
            const Color(0xFFFFFFFF).withValues(alpha: 0),
          ],
          const [0, .52, 1],
        ),
    );
    canvas.restore();
  }

  blob(256, 158, 246, 58, .58);
  blob(126, 136, 106, 62, .62);
  blob(206, 108, 108, 70, .72);
  blob(304, 104, 104, 68, .74);
  blob(398, 132, 86, 54, .58);
  blob(260, 172, 210, 42, .38);
  blob(74, 166, 66, 38, .34);
  blob(448, 170, 60, 34, .30);
}

void _paintMistSprite(Canvas canvas) {
  void sheet(double cx, double cy, double rx, double ry, double alpha) {
    canvas.save();
    canvas.translate(cx, cy);
    canvas.scale(rx, ry);
    canvas.drawCircle(
      Offset.zero,
      1,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          1,
          [
            const Color(0xFFFFFFFF).withValues(alpha: alpha),
            const Color(0xFFFFFFFF).withValues(alpha: alpha * .38),
            const Color(0xFFFFFFFF).withValues(alpha: 0),
          ],
          const [0, .46, 1],
        ),
    );
    canvas.restore();
  }

  sheet(78, 50, 78, 22, .55);
  sheet(178, 46, 112, 26, .62);
  sheet(286, 52, 96, 22, .52);
  sheet(348, 50, 52, 16, .36);
}

void _paintLeafSprite(Canvas canvas) {
  canvas.saveLayer(
    const Rect.fromLTWH(0, 0, 384, 384),
    Paint()..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 6),
  );
  canvas.save();
  canvas.translate(18, 6);
  canvas.scale(1.85, 1.85);
  _branch(
    canvas,
    [(177, 19), (132, 43), (108, 75), (91, 117), (65, 155), (37, 187)],
    [
      ((131, 43), (74, 27), 18),
      ((128, 49), (156, 100), 15),
      ((108, 75), (55, 55), 14),
      ((106, 83), (130, 138), 16),
      ((91, 117), (32, 86), 17),
      ((86, 128), (103, 181), 14),
      ((65, 155), (18, 123), 12),
      ((59, 163), (64, 208), 11),
      ((39, 185), (10, 164), 9),
    ],
    const Color(0xE6FFFFFF),
    const Color(0x66FFFFFF),
    width: 3,
  );
  canvas.restore();
  canvas.restore();
}

void _paintGrainSprite(Canvas canvas) {
  final random = math.Random(11);
  for (var i = 0; i < 2400; i++) {
    final x = random.nextInt(128).toDouble();
    final y = random.nextInt(128).toDouble();
    final bright = random.nextBool();
    final alpha = 2 + random.nextInt(5);
    canvas.drawRect(
      Rect.fromLTWH(x, y, 1, 1),
      Paint()
        ..color = (bright ? const Color(0xFFFFFFFF) : const Color(0xFF000000))
            .withValues(alpha: alpha / 255),
    );
  }
}

// ---------------------------------------------------------------------------
// Dynamic effects, drawn in screen coordinates
// ---------------------------------------------------------------------------

class _Effects {
  final _water = Float32List(4 * 30);
  final _waterSeeds = _particles(87, 30);
  final _petalSeeds = _particles(151, 22);
  final _bokehSeeds = _particles(163, 18);
  final _birdSeeds = _particles(173, 12);

  static List<({double x, double y, double s})> _particles(
    int seed,
    int count,
  ) {
    final random = math.Random(seed);
    return List.generate(
      count,
      (_) => (
        x: random.nextDouble(),
        y: random.nextDouble(),
        s: random.nextDouble(),
      ),
      growable: false,
    );
  }

  void paintBack(
    Canvas canvas,
    _SceneLayout layout,
    _WeatherAssets assets,
    ForYouWeatherKind kind,
    double time,
    bool chat,
  ) {
    switch (kind) {
      case ForYouWeatherKind.hillLake:
      case ForYouWeatherKind.blossom:
      case ForYouWeatherKind.petalWater:
        return;
      case ForYouWeatherKind.swallowSky:
        _cloudBank(canvas, layout, assets, time, chat);
    }
  }

  void paintFront(
    Canvas canvas,
    _SceneLayout layout,
    _WeatherAssets assets,
    ForYouWeatherKind kind,
    double time,
    bool chat,
  ) {
    switch (kind) {
      case ForYouWeatherKind.hillLake:
        _lakeShimmer(canvas, layout, time, chat);
        _floatPetals(canvas, layout, time, chat);
        _fallingPetals(canvas, layout, time, chat, 7);
        _hillShore(canvas, layout, time, chat);
      case ForYouWeatherKind.blossom:
        _bokeh(canvas, layout, time, chat);
        _blossomBough(canvas, layout, time, chat);
        _fallingPetals(canvas, layout, time, chat, 16);
      case ForYouWeatherKind.petalWater:
        _pondBands(canvas, layout, time, chat);
        _pondRipples(canvas, layout, time, chat);
        _fallingPetals(canvas, layout, time, chat, 5);
        _pondReeds(canvas, layout, time, chat);
      case ForYouWeatherKind.swallowSky:
        _swallows(canvas, layout, time, chat);
    }
  }

  void _cloud(
    Canvas canvas,
    _SceneLayout layout,
    _WeatherAssets assets,
    Offset center,
    double width,
    double heightFactor,
    Color tint,
    double alpha,
  ) {
    assets.cloud.paint(
      canvas,
      Rect.fromCenter(
        center: center,
        width: width,
        height: width * heightFactor,
      ),
      tint.withValues(alpha: alpha),
    );
  }

  void _cloudBank(
    Canvas canvas,
    _SceneLayout layout,
    _WeatherAssets assets,
    double time,
    bool chat,
  ) {
    final width = layout.size.width;
    final height = layout.size.height;
    final drift = time * width * .0018;
    final sway = math.sin(time * .045) * width * .010;
    // Each deck gets a muted underside and a lit crown, which is what makes
    // the soft sprite read as a cloud against the pale sky.
    void deck(
      double fx,
      double y,
      double widthFactor,
      double heightFactor,
      double alpha,
    ) {
      final center = Offset(
        ((width * fx + drift + sway) % (width * 1.7)) - width * .35,
        height * y,
      );
      final cloudWidth = math.min(width * widthFactor, height * heightFactor);
      _cloud(
        canvas,
        layout,
        assets,
        center + Offset(0, height * .014),
        cloudWidth,
        .20,
        const Color(0xFFC3B8A6),
        alpha * .42,
      );
      _cloud(
        canvas,
        layout,
        assets,
        center,
        cloudWidth,
        .21,
        const Color(0xFFFFF7E9),
        alpha,
      );
    }

    deck(.18, .40, 1.02, 1.30, chat ? .22 : .70);
    deck(.62, .50, .92, 1.18, chat ? .18 : .58);
    if (layout.tier != _QualityTier.lean) {
      deck(.36, .60, 1.18, 1.55, chat ? .14 : .48);
      deck(.78, .31, .62, .82, chat ? .10 : .38);
    }
  }

  void _swallows(Canvas canvas, _SceneLayout layout, double time, bool chat) {
    final height = layout.size.height;
    final s = layout.minSide;
    final count = chat
        ? 3
        : (7 * layout.tier.particleScale).round().clamp(4, 7);
    final ink = const Color(0xFF1C2A33);
    for (var i = 0; i < count; i++) {
      final seed = _birdSeeds[i];
      final speed = .022 + seed.s * .014;
      final progress = (seed.x + time * speed) % 1.20 - .10;
      final x = layout.subject.left + layout.subject.width * progress;
      final y =
          height * (.26 + seed.y * .40) +
          math.sin(time * (.62 + seed.s * .5) + i * 1.9) * s * .028;
      final size = s * (.011 + seed.s * .008);
      final flap = math.sin(time * (5.8 + seed.s * 4.2) + i * 1.7);
      _swallow(
        canvas,
        Offset(x, y),
        size,
        flap,
        math.sin(time * .5 + i) * .18,
        ink.withValues(alpha: chat ? .34 : .88),
        layout.physical(1.1),
      );
    }
    if (chat) return;
    // A few distant birds keep the upper sky alive without adding a flock.
    for (var i = 0; i < 4; i++) {
      final seed = _birdSeeds[(count + i) % _birdSeeds.length];
      final x =
          layout.subject.left +
          layout.subject.width * ((seed.x + time * .012) % 1.1 - .05);
      final y = height * (.16 + seed.y * .24);
      _swallow(
        canvas,
        Offset(x, y),
        s * .0045,
        math.sin(time * 4.6 + i),
        0,
        ink.withValues(alpha: .38),
        layout.physical(.8),
      );
    }
  }

  void _swallow(
    Canvas canvas,
    Offset center,
    double size,
    double flap,
    double bank,
    Color color,
    double strokeWidth,
  ) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(bank);
    final lift = size * (.24 + .58 * flap);
    final wing = Path()
      ..moveTo(-size, size * .10)
      ..quadraticBezierTo(-size * .52, -lift, -size * .07, 0)
      ..quadraticBezierTo(size * .46, -lift * .92, size, size * .10);
    canvas.drawPath(
      wing,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size * .05, size * .02),
        width: size * .62,
        height: size * .22,
      ),
      Paint()..color = color,
    );
    canvas.restore();
  }

  void _lakeShimmer(
    Canvas canvas,
    _SceneLayout layout,
    double time,
    bool chat,
  ) {
    final subject = layout.subject;
    final width = subject.width;
    final height = layout.size.height;
    final minSide = layout.minSide;
    final warm = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = layout.physical(1.05)
      ..color = const Color(0xFFFFE6BA).withValues(alpha: chat ? .15 : .34);
    final count = chat
        ? 5
        : (14 * layout.tier.particleScale).round().clamp(6, 14);
    for (var i = 0; i < count; i++) {
      final seed = _waterSeeds[i];
      final y = height * (.572 + seed.y * .255);
      final wave = math.sin(time * (.62 + seed.s * .48) + i * 1.9);
      final x =
          subject.left +
          width * (.525 + (seed.x - .5) * .15) +
          wave * minSide * .010;
      final length = minSide * (.008 + seed.x * .022) * (.70 + .30 * wave);
      canvas.drawLine(Offset(x - length, y), Offset(x + length, y), warm);
    }
    if (chat) return;
    final calm = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = layout.physical(.9)
      ..color = const Color(0xFFE8ECD2).withValues(alpha: .18);
    final bands = (5 * layout.tier.particleScale).round().clamp(2, 5);
    for (var i = 0; i < bands; i++) {
      final seed = _waterSeeds[count + i];
      final y = height * (.60 + seed.y * .30);
      final drift = math.sin(time * (.18 + seed.s * .12) + i * 2.2);
      final x =
          subject.left + width * (.10 + seed.x * .72) + drift * minSide * .02;
      final half = minSide * (.05 + seed.s * .10);
      canvas.drawLine(Offset(x - half, y), Offset(x + half, y), calm);
    }
  }

  void _pondBands(Canvas canvas, _SceneLayout layout, double time, bool chat) {
    final width = layout.size.width;
    final height = layout.size.height;
    final s = layout.minSide;
    final count = chat
        ? 5
        : (13 * layout.tier.particleScale).round().clamp(6, 13);
    var n = 0;
    for (var i = 0; i < count; i++) {
      final seed = _waterSeeds[i];
      final scroll = (seed.x + time * (.012 + seed.s * .010)) % 1.2 - .1;
      final x = width * scroll;
      final y = height * (.40 + seed.y * .52);
      final half =
          s * (.05 + seed.s * .16) * (.7 + .3 * math.sin(time * .3 + i));
      _water[n++] = x - half;
      _water[n++] = y;
      _water[n++] = x + half;
      _water[n++] = y;
    }
    _points(
      canvas,
      _water,
      n,
      ui.PointMode.lines,
      const Color(0xFFF1E9CE),
      chat ? .12 : .24,
      layout.physical(.9),
    );
    if (chat) return;
    var m = 0;
    for (var i = 0; i < 9; i++) {
      final seed = _waterSeeds[count + i];
      final y = height * (.40 + seed.y * .30);
      final x =
          layout.subject.left +
          layout.subject.width * (.50 + (seed.x - .5) * .10) +
          math.sin(time * (.8 + seed.s) + i) * s * .012;
      final length = s * (.008 + seed.x * .020);
      _water[m++] = x - length;
      _water[m++] = y;
      _water[m++] = x + length;
      _water[m++] = y;
    }
    _points(
      canvas,
      _water,
      m,
      ui.PointMode.lines,
      const Color(0xFFFFE3B2),
      .34,
      layout.physical(1.1),
    );
  }

  void _pondRipples(
    Canvas canvas,
    _SceneLayout layout,
    double time,
    bool chat,
  ) {
    final height = layout.size.height;
    final s = layout.minSide;
    const spots = <(double, double, double)>[
      (.38, .56, .2),
      (.60, .69, 1.4),
      (.30, .80, 2.6),
      (.70, .87, 3.7),
      (.47, .94, 4.6),
    ];
    final count = chat ? 3 : spots.length;
    for (var i = 0; i < count; i++) {
      final (nx, ny, phase) = spots[i];
      final cx =
          layout.subject.left +
          layout.subject.width * nx +
          math.sin(time * .08 + phase) * s * .007;
      final cy = height * ny;
      for (var ring = 0; ring < 2; ring++) {
        final cycle = (time * (.075 + i * .002) + phase + ring * .46) % 1;
        final radius = s * (.016 + cycle * .12);
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(cx, cy),
            width: radius * 2.4,
            height: radius * .82,
          ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = layout.physical(.9)
            ..color = const Color(0xFFF6EED8)
                .withValues(alpha: (1 - cycle) * (chat ? .14 : .34)),
        );
      }
      // The petal that started the ripple.
      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(phase + math.sin(time * .3 + i) * .3);
      canvas.scale(s * .017, s * .0074);
      canvas.drawPath(
        _petalShape,
        Paint()..color = const Color(0xFFEEC4CA).withValues(alpha: .80),
      );
      canvas.restore();
    }
  }

  void _pondReeds(Canvas canvas, _SceneLayout layout, double time, bool chat) {
    if (chat) return;
    final height = layout.size.height;
    final s = layout.minSide;
    final sway =
        math.sin(time * .42) * s * .004 + math.sin(time * .23 + 1.1) * s * .002;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final (xf, length, lean, widthF, shade)
        in <(double, double, double, double, double)>[
          (0.012, .120, .18, .0036, .35),
          (0.042, .155, .07, .0044, .55),
          (0.074, .102, .25, .0032, .70),
          (.986, .130, -.16, .0038, .40),
          (.952, .165, -.05, .0046, .58),
          (.920, .108, -.24, .0032, .72),
        ]) {
      final x = layout.subject.left + layout.subject.width * xf;
      final y = height + s * .01;
      final tipX = x + lean * s * length + sway;
      final tipY = y - s * length;
      canvas.drawPath(
        Path()
          ..moveTo(x, y)
          ..quadraticBezierTo(
            x + lean * s * length * .35,
            y - s * length * .60,
            tipX,
            tipY,
          ),
        paint
          ..strokeWidth = s * widthF
          ..color = Color.lerp(
            const Color(0xFF2C4436),
            const Color(0xFF64805F),
            shade,
          )!,
      );
    }
  }

  void _bokeh(Canvas canvas, _SceneLayout layout, double time, bool chat) {
    final s = layout.minSide;
    final height = layout.size.height;
    final count = chat
        ? 4
        : (13 * layout.tier.particleScale).round().clamp(6, 13);
    for (var i = 0; i < count; i++) {
      final seed = _bokehSeeds[i];
      final x =
          layout.subject.left +
          layout.subject.width * (.16 + seed.x * .74) +
          math.sin(time * (.05 + seed.s * .035) + i) * s * .014;
      final y =
          height * (.16 + seed.y * .44) +
          math.cos(time * (.04 + seed.x * .03) + i * 1.3) * s * .010;
      final r = s * (.016 + seed.s * .060);
      if (i.isEven) {
        // Out-of-focus foliage: a warm, slightly darker disc.
        _softEllipse(
          canvas,
          Offset(x, y),
          r,
          r,
          const Color(0x4DC08E67),
          const Color(0x14C08E67),
          const [0, .45, 1],
        );
      } else {
        // A specular highlight from the low sun.
        _radialGlow(
          canvas,
          Offset(x, y),
          r,
          r,
          const Color(0x3DFFF0CE),
          blend: BlendMode.plus,
        );
      }
    }
  }

  void _floatPetals(
    Canvas canvas,
    _SceneLayout layout,
    double time,
    bool chat,
  ) {
    if (chat) return;
    final height = layout.size.height;
    final s = layout.minSide;
    const spots = <(double, double, double)>[
      (.335, .695, .3),
      (.615, .775, 1.7),
      (.455, .855, 3.1),
    ];
    final petal = Paint()
      ..color = const Color(0xFFEFC7CC).withValues(alpha: .78);
    for (final (i, (nx, ny, phase)) in spots.indexed) {
      final cx =
          layout.subject.left +
          layout.subject.width * nx +
          math.sin(time * .12 + phase) * s * .008;
      final cy = height * ny;
      final cycle = (time * .10 + phase * .17) % 1;
      final radius = s * (.012 + cycle * .045);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(cx, cy),
          width: radius * 2.5,
          height: radius * .85,
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = layout.physical(.8)
          ..color = const Color(0xFFF2EBCF)
              .withValues(alpha: (1 - cycle) * .22),
      );
      canvas.save();
      canvas.translate(cx, cy);
      canvas.rotate(phase + math.sin(time * .3 + i) * .3);
      canvas.scale(s * .016, s * .0072);
      canvas.drawPath(_petalShape, petal);
      canvas.restore();
    }
  }

  void _fallingPetals(
    Canvas canvas,
    _SceneLayout layout,
    double time,
    bool chat,
    int maximum,
  ) {
    final height = layout.size.height;
    final s = layout.minSide;
    final count = chat
        ? math.min(3, maximum)
        : (maximum * layout.tier.particleScale).round().clamp(3, maximum);
    final length = s * .019;
    final breadth = length * .46;
    final petal = Paint()
      ..color = const Color(0xFFDE9FA9).withValues(alpha: chat ? .16 : .78);
    final highlight = Paint()
      ..color = const Color(0xFFFFE9DF).withValues(alpha: chat ? .08 : .30);
    for (var i = 0; i < count; i++) {
      final seed = _petalSeeds[i];
      final speed = .030 + seed.s * .018;
      final fall = (seed.y + time * speed) % 1.10 - .05;
      final sway =
          math.sin(time * (.20 + seed.x * .12) + seed.s * 6.28) * s * .034 +
          math.sin(time * .09 + i) * s * .012;
      final x =
          layout.subject.left +
          layout.subject.width * (.42 + seed.x * .60) +
          sway -
          time * s * .0025;
      final y = height * fall + math.cos(time * .19 + seed.s * 4) * s * .008;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(
        math.sin(time * (.30 + seed.s * .36) + i) * 1.0 + seed.s * 3,
      );
      canvas.scale(length, breadth);
      canvas.drawPath(_petalShape, petal);
      canvas.scale(.55, .42);
      canvas.drawPath(_petalShape, highlight);
      canvas.restore();
    }
  }

  void _hillShore(Canvas canvas, _SceneLayout layout, double time, bool chat) {
    if (chat) return;
    final height = layout.size.height;
    final s = layout.minSide;
    final sway =
        math.sin(time * .5) * s * .004 + math.sin(time * .27 + 1.4) * s * .002;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    void blade(
      double x,
      double y,
      double length,
      double lean,
      double strokeWidth,
      double shade,
    ) {
      final tipX = x + lean * length + sway;
      final tipY = y - length;
      canvas.drawPath(
        Path()
          ..moveTo(x, y)
          ..quadraticBezierTo(
            x + lean * length * .35,
            y - length * .6,
            tipX,
            tipY,
          ),
        paint
          ..strokeWidth = strokeWidth
          ..color = Color.lerp(
            const Color(0xFF2C4436),
            const Color(0xFF64805F),
            shade,
          )!,
      );
    }

    for (final (xf, length, lean, strokeWidth, shade)
        in <(double, double, double, double, double)>[
          (.004, .150, .17, .0042, .20),
          (.030, .190, .08, .0052, .48),
          (.058, .126, .23, .0038, .68),
          (.082, .172, .13, .0048, .32),
          (.108, .102, .30, .0034, .58),
          (.992, .162, -.14, .0048, .34),
          (.966, .204, -.06, .0056, .54),
          (.938, .136, -.22, .0042, .70),
          (.912, .174, -.10, .0048, .40),
        ]) {
      blade(
        layout.subject.left + layout.subject.width * xf,
        height + s * .01,
        s * length,
        lean,
        s * strokeWidth,
        shade,
      );
    }
  }

  void _blossomBough(
    Canvas canvas,
    _SceneLayout layout,
    double time,
    bool chat,
  ) {
    final s = layout.minSide;
    final sway =
        math.sin(time * .17) * s * .006 + math.sin(time * .43 + 1.2) * s * .002;
    canvas.save();
    canvas.translate(layout.subject.right - s * .012 + sway, -s * .025);
    canvas.scale(s);
    final bark = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFF4A3440).withValues(alpha: chat ? .26 : .90);
    final Path bough = Path()
      ..moveTo(.04, -.08)
      ..cubicTo(-.01, .06, -.12, .05, -.20, .13)
      ..cubicTo(-.30, .22, -.36, .31, -.46, .37)
      ..cubicTo(-.52, .41, -.57, .42, -.63, .47);
    canvas.drawPath(bough, bark..strokeWidth = .021);
    void twig(Path path, double width) {
      canvas.drawPath(path, bark..strokeWidth = width);
    }

    twig(
      Path()
        ..moveTo(-.09, .07)
        ..cubicTo(-.16, -.005, -.24, -.02, -.29, .01),
      .008,
    );
    twig(
      Path()
        ..moveTo(-.19, .12)
        ..cubicTo(-.28, .11, -.36, .15, -.40, .20),
      .007,
    );
    twig(
      Path()
        ..moveTo(-.31, .25)
        ..cubicTo(-.27, .33, -.22, .40, -.16, .43),
      .007,
    );
    twig(
      Path()
        ..moveTo(-.45, .35)
        ..cubicTo(-.53, .33, -.60, .37, -.64, .42),
      .006,
    );
    twig(
      Path()
        ..moveTo(-.02, .15)
        ..cubicTo(.02, .26, .00, .36, -.02, .43),
      .006,
    );
    twig(
      Path()
        ..moveTo(-.55, .40)
        ..cubicTo(-.60, .46, -.58, .52, -.57, .54),
      .005,
    );
    twig(
      Path()
        ..moveTo(-.34, .30)
        ..cubicTo(-.40, .36, -.44, .42, -.45, .44),
      .005,
    );
    twig(
      Path()
        ..moveTo(-.12, .10)
        ..cubicTo(-.06, .20, -.04, .28, -.04, .30),
      .005,
    );

    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = .0045
      ..color = const Color(0xFFC29383).withValues(alpha: chat ? .10 : .34);
    canvas.save();
    canvas.translate(-.0015, -.005);
    canvas.drawPath(bough, rim);
    canvas.restore();

    final dark = const Color(0xFF7A4E5A);
    final rose = const Color(0xFFC8969F);
    final pale = const Color(0xFFEDD0CB);
    final detailed = layout.tier != _QualityTier.lean;
    void blossom(double x, double y, double r, double shade) {
      canvas.save();
      canvas.translate(x, y);
      canvas.drawCircle(
        Offset.zero,
        r * .62,
        Paint()
          ..color = Color.lerp(
            dark,
            rose,
            .22 + shade * .34,
          )!.withValues(alpha: chat ? .12 : .42),
      );
      for (var i = 0; i < 5; i++) {
        final a = i * 1.2566 + shade * 2.1 + .3;
        final tint = Color.lerp(rose, pale, .20 + ((i + shade) % 1) * .62)!;
        canvas.save();
        canvas.rotate(a);
        canvas.scale(r * .92, r * .74);
        canvas.drawPath(
          _blossomPetal,
          Paint()..color = tint.withValues(alpha: chat ? .12 : .86),
        );
        if (detailed) {
          canvas.drawPath(
            _blossomVein,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = .045
              ..color = const Color(0x4DFFFFFF),
          );
        }
        canvas.restore();
      }
      canvas.drawCircle(
        Offset.zero,
        r * .11,
        Paint()
          ..color = const Color(0xFF8A5560).withValues(alpha: chat ? .10 : .68),
      );
      if (detailed) {
        for (var i = 0; i < 5; i++) {
          final a = i * 1.2566 + .6;
          canvas.drawCircle(
            Offset(math.cos(a) * r * .21, math.sin(a) * r * .19),
            r * .028,
            Paint()..color = const Color(0xFFE9BE86).withValues(alpha: .75),
          );
        }
      }
      canvas.restore();
    }

    const clusters = <(double, double, double, double)>[
      (-.30, .00, .034, .2),
      (-.24, -.015, .038, .7),
      (-.35, .045, .028, .3),
      (-.41, .21, .036, .9),
      (-.37, .16, .028, .5),
      (-.15, .44, .034, .1),
      (-.23, .41, .030, .6),
      (-.65, .43, .030, .4),
      (-.60, .37, .026, .8),
      (-.02, .44, .030, .2),
      (-.01, .35, .026, .55),
      (-.57, .54, .028, .75),
      (-.45, .44, .026, .35),
      (-.04, .30, .026, .65),
      (-.47, .30, .026, .45),
      (-.54, .36, .028, .2),
      (-.26, .20, .024, .5),
      (-.11, .08, .022, .9),
      (-.63, .47, .028, .3),
      (-.33, .05, .026, .4),
    ];
    for (final (i, (x, y, r, shade)) in clusters.indexed) {
      if (chat && i.isOdd) continue;
      blossom(x, y, r, shade);
      if (!chat && i.isEven) {
        blossom(x + r * .62, y + r * .34, r * .66, (shade + .4) % 1);
      }
    }
    // A lower arm reaches toward the sun so the subject fills the frame
    // instead of stopping at the top corner.
    final lowerBark = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF4A3440).withValues(alpha: chat ? .22 : .84);
    canvas.drawPath(
      Path()
        ..moveTo(-.34, .28)
        ..cubicTo(-.40, .34, -.46, .42, -.52, .50)
        ..cubicTo(-.55, .54, -.57, .56, -.60, .59),
      lowerBark..strokeWidth = .012,
    );
    canvas.drawPath(
      Path()
        ..moveTo(-.44, .38)
        ..cubicTo(-.47, .44, -.46, .48, -.43, .53),
      lowerBark..strokeWidth = .006,
    );
    for (final (x, y, r, shade) in <(double, double, double, double)>[
      (-.37, .32, .032, .3),
      (-.42, .37, .036, .7),
      (-.47, .43, .034, .2),
      (-.52, .49, .030, .6),
      (-.57, .55, .032, .4),
      (-.60, .59, .026, .8),
      (-.43, .53, .024, .5),
    ]) {
      blossom(x, y, r, shade);
      if (!chat) blossom(x + r * .6, y + r * .3, r * .62, (shade + .4) % 1);
    }

    // A second, smaller bough enters from the upper left so the blossom frame
    // does not read as a single lopsided arm.
    canvas.save();
    canvas.translate(-s * .006, s * .10);
    canvas.scale(-s * .78, s * .78);
    final leftBark = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF4A3440).withValues(alpha: chat ? .18 : .72);
    canvas.drawPath(
      Path()
        ..moveTo(.02, .02)
        ..cubicTo(.10, .08, .17, .13, .25, .18)
        ..cubicTo(.29, .21, .32, .24, .35, .28),
      leftBark..strokeWidth = .010,
    );
    void leftBlossom(double x, double y, double r) => blossom(x, y, r, .35);
    leftBlossom(.25, .18, .034);
    leftBlossom(.31, .25, .028);
    leftBlossom(.36, .29, .024);
    canvas.restore();
    canvas.restore();
  }

  void _points(
    Canvas canvas,
    Float32List points,
    int count,
    ui.PointMode mode,
    Color color,
    double alpha,
    double width,
  ) {
    if (count <= 0) return;
    canvas.drawRawPoints(
      mode,
      Float32List.sublistView(points, 0, count),
      Paint()
        ..color = color.withValues(alpha: alpha)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width,
    );
  }
}
// ---------------------------------------------------------------------------
// Hard-edge contour art, recorded once in 480 x 672 logical coordinates
// ---------------------------------------------------------------------------

const _artboard = Rect.fromLTWH(0, 0, 480, 672);

/// Unit-space petals used by the breeze, the floating petals and the bough.
final _petalShape = Path()
  ..moveTo(0, -.55)
  ..cubicTo(.46, -.30, .50, .12, .10, .52)
  ..cubicTo(-.06, .60, -.24, .48, -.34, .24)
  ..cubicTo(-.46, -.02, -.34, -.34, 0, -.55)
  ..close();

/// Notched cherry petal and its vein, recorded once in unit space so the
/// foreground bough does not rebuild them on every frame.
final _blossomPetal = Path()
  ..moveTo(0, 0)
  ..cubicTo(.26, -.44, .80, -.46, .95, -.15)
  ..quadraticBezierTo(1.01, -.03, .90, .02)
  ..quadraticBezierTo(1.00, .07, .93, .15)
  ..cubicTo(.76, .43, .26, .40, 0, 0)
  ..close();

final _blossomVein = Path()
  ..moveTo(.04, 0)
  ..quadraticBezierTo(.42, -.015, .62, .005);

typedef _XY = (double x, double y);

Offset _offset(_XY p) => Offset(p.$1, p.$2);

Path _poly(List<_XY> nodes) {
  final path = Path()..moveTo(nodes.first.$1, nodes.first.$2);
  for (final (x, y) in nodes.skip(1)) {
    path.lineTo(x, y);
  }
  return path..close();
}

void _fill(Canvas canvas, Path shape, Color color) {
  canvas.drawPath(shape, Paint()..color = color);
}

void _shade(
  Canvas canvas,
  Path shape,
  Offset from,
  Offset to,
  List<Color> colors, [
  List<double>? stops,
]) {
  canvas.drawPath(
    shape,
    Paint()..shader = ui.Gradient.linear(from, to, colors, stops),
  );
}

void _stroke(Canvas canvas, _XY a, _XY b, Color color, double width) {
  canvas.drawLine(
    _offset(a),
    _offset(b),
    Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round,
  );
}

Path _leaf(_XY base, _XY tip, double width) {
  final (x, y) = base;
  final (tx, ty) = tip;
  final dx = tx - x;
  final dy = ty - y;
  final length = math.sqrt(dx * dx + dy * dy);
  final wx = -dy / length * width;
  final wy = dx / length * width;
  return Path()
    ..moveTo(x, y)
    ..cubicTo(
      x + dx * .28 + wx,
      y + dy * .28 + wy,
      x + dx * .63 + wx,
      y + dy * .63 + wy,
      tx,
      ty,
    )
    ..cubicTo(
      x + dx * .67 - wx * .72,
      y + dy * .67 - wy * .72,
      x + dx * .26 - wx * .81,
      y + dy * .26 - wy * .81,
      x,
      y,
    )
    ..close();
}

void _branch(
  Canvas canvas,
  List<_XY> stems,
  List<(_XY, _XY, double)> leaves,
  Color body,
  Color vein, {
  double width = 2,
}) {
  for (var i = 1; i < stems.length; i++) {
    _stroke(canvas, stems[i - 1], stems[i], body, width);
  }
  for (final (base, tip, breadth) in leaves) {
    _fill(canvas, _leaf(base, tip, breadth), body);
    if (vein.a != 0) {
      final end = (
        base.$1 + (tip.$1 - base.$1) * .73,
        base.$2 + (tip.$2 - base.$2) * .73,
      );
      _stroke(canvas, base, end, vein, .65);
    }
  }
}

void _paintFar(Canvas canvas, ForYouWeatherKind kind) {
  switch (kind) {
    case ForYouWeatherKind.hillLake:
      _paintHillLakeFar(canvas);
    case ForYouWeatherKind.blossom:
      _paintBlossomFar(canvas);
    case ForYouWeatherKind.petalWater:
      _paintPetalWaterFar(canvas);
    case ForYouWeatherKind.swallowSky:
      _paintSwallowSkyFar(canvas);
  }
}

void _paintNear(Canvas canvas, ForYouWeatherKind kind) {
  switch (kind) {
    case ForYouWeatherKind.hillLake:
      _paintHillLakeNear(canvas);
    case ForYouWeatherKind.blossom:
      _paintBlossomNear(canvas);
    case ForYouWeatherKind.petalWater:
      _paintPetalWaterNear(canvas);
    case ForYouWeatherKind.swallowSky:
      _paintSwallowSkyNear(canvas);
  }
}

void _paintHillLakeFar(Canvas canvas) {
  // Water: warm at the far shore, cooling into muted green depth. A flat
  // gradient keeps the horizon a crisp line instead of a soft-focus blur.
  _shade(
    canvas,
    _poly([(0, 366), (480, 366), (480, 672), (0, 672)]),
    const Offset(0, 366),
    const Offset(0, 672),
    const [
      Color(0xFFE7D6B3),
      Color(0xFFC7CEAB),
      Color(0xFF9BAF91),
      Color(0xFF77927C),
      Color(0xFF5C7866),
    ],
    const [0, .10, .36, .70, 1],
  );

  // Reflected light: overlapping radial pools, so the column has no straight
  // geometric edge and never reads as a hard strip.
  _softEllipse(
    canvas,
    const Offset(252, 375),
    40,
    15,
    const Color(0x59FFF3D6),
    const Color(0x00FFE7B4),
    const [0, .44, 1],
  );
  for (var i = 0; i < 12; i++) {
    final y = 383.0 + i * 15.5;
    final half = 14 + i * 4.4;
    _softEllipse(
      canvas,
      Offset(252 + math.sin(i * .82) * 4, y),
      half,
      17,
      const Color(0x2AFFF1CE),
      const Color(0x00FFE7B4),
      const [0, .42, 1],
    );
  }
  // Short wave highlights ride inside the column; each row is broken into two
  // or three dashes so the reflection reads as water, not as a light cone.
  for (final (y, spread, length) in <(double, double, double)>[
    (386, 22, 11),
    (404, 26, 14),
    (424, 31, 12),
    (446, 36, 17),
    (470, 42, 15),
    (496, 49, 19),
    (524, 56, 16),
    (554, 63, 21),
  ]) {
    final cx = 252 + math.sin(y * .062) * 7;
    _stroke(
      canvas,
      (cx - spread, y),
      (cx - spread + length, y),
      const Color(0x24FFF1CE),
      1,
    );
    _stroke(
      canvas,
      (cx + spread * .12, y + 1),
      (cx + spread * .12 + length * 1.25, y + 1),
      const Color(0x1AFFF1CE),
      1,
    );
  }
  // Quiet depth bands: thin, broken lines rather than a soft sheet.
  for (final (y, x, width) in <(double, double, double)>[
    (404, 74, 148),
    (438, 304, 166),
    (486, 120, 196),
    (540, 292, 160),
    (598, 96, 182),
  ]) {
    _stroke(canvas, (x, y), (x + width, y), const Color(0x22DCE4C6), 1.3);
    _stroke(
      canvas,
      (x + width + 14, y),
      (x + width + 40, y),
      const Color(0x14DCE4C6),
      1.1,
    );
  }

  // Left wooded hill: rolling shoulder, lit along its sun-facing slope.
  final left = Path()
    ..moveTo(0, 370)
    ..lineTo(0, 312)
    ..lineTo(14, 304)
    ..lineTo(30, 306)
    ..lineTo(44, 292)
    ..lineTo(58, 296)
    ..lineTo(72, 284)
    ..lineTo(86, 288)
    ..lineTo(98, 302)
    ..lineTo(112, 316)
    ..lineTo(126, 305)
    ..lineTo(140, 320)
    ..lineTo(154, 336)
    ..lineTo(168, 349)
    ..lineTo(184, 360)
    ..lineTo(198, 367)
    ..lineTo(210, 370)
    ..close();
  _shade(
    canvas,
    left,
    const Offset(0, 278),
    const Offset(0, 372),
    const [Color(0xFF7E9A83), Color(0xFF5B7862), Color(0xFF3E5848)],
    const [0, .54, 1],
  );
  _stroke(canvas, (142, 306), (204, 366), const Color(0x52F6E2BC), 1.3);

  // Right wooded hill, a touch lighter because it faces the sun.
  final right = Path()
    ..moveTo(480, 370)
    ..lineTo(480, 306)
    ..lineTo(466, 298)
    ..lineTo(452, 301)
    ..lineTo(438, 288)
    ..lineTo(424, 292)
    ..lineTo(410, 283)
    ..lineTo(396, 287)
    ..lineTo(382, 300)
    ..lineTo(368, 315)
    ..lineTo(354, 331)
    ..lineTo(342, 345)
    ..lineTo(330, 358)
    ..lineTo(318, 366)
    ..lineTo(304, 370)
    ..close();
  _shade(
    canvas,
    right,
    const Offset(480, 284),
    const Offset(480, 372),
    const [Color(0xFF8CA489), Color(0xFF64806A), Color(0xFF445E4C)],
    const [0, .54, 1],
  );
  _stroke(canvas, (346, 320), (304, 370), const Color(0x4DF6E2BC), 1.2);

  // A darker foothill in front of each side hill gives the valley three planes.
  _shade(
    canvas,
    _poly([(0, 370), (0, 348), (40, 338), (88, 354), (140, 366), (176, 370)]),
    const Offset(0, 334),
    const Offset(0, 370),
    const [Color(0xFF4F6A56), Color(0xFF33493B)],
  );
  _shade(
    canvas,
    _poly([
      (480, 370),
      (480, 352),
      (446, 344),
      (404, 356),
      (370, 366),
      (340, 370),
    ]),
    const Offset(480, 344),
    const Offset(480, 370),
    const [Color(0xFF536E58), Color(0xFF375041)],
  );

  // Low haze veils the hill bases so they sit in the air instead of being
  // pasted onto the waterline.
  final baseHaze = Rect.fromLTWH(0, 348, 480, 24);
  canvas.drawRect(
    baseHaze,
    Paint()
      ..shader = ui.Gradient.linear(
        baseHaze.topCenter,
        baseHaze.bottomCenter,
        const [Color(0x00E4E3C8), Color(0x33E4E3C8), Color(0x14E9E6CC)],
        const [0, .62, 1],
      ),
  );

  // The far shore: a hazy bank, a bright waterline, tree clumps and a boat.
  _fill(
    canvas,
    _poly([
      (196, 368),
      (208, 360),
      (234, 357),
      (258, 359),
      (284, 356),
      (308, 361),
      (330, 368),
    ]),
    const Color(0xFF90A693),
  );
  _fill(
    canvas,
    _poly([
      (198, 368),
      (222, 364),
      (250, 362),
      (280, 363),
      (308, 366),
      (326, 368),
    ]),
    const Color(0xFF7A927F),
  );
  _stroke(canvas, (196, 367), (330, 367), const Color(0x59F4E3BE), 1.1);
  for (final (x, height, width) in <(double, double, double)>[
    (214, 6, 4.2),
    (224, 9, 3.4),
    (236, 7, 4.6),
    (248, 5, 3.2),
    (276, 8, 4.4),
    (288, 6, 3.6),
    (300, 7, 4.8),
    (312, 4, 3.0),
  ]) {
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(x, 367 - height * .55),
        width: width,
        height: height,
      ),
      Paint()..color = const Color(0xFF5C7864),
    );
  }
  // Two slim poplars break the rounded clumps.
  _fill(canvas, _leaf((232, 368), (231, 356), 1.6), const Color(0xFF54705D));
  _fill(canvas, _leaf((292, 368), (294, 355), 1.7), const Color(0xFF5A7763));
  _fill(
    canvas,
    _poly([(246, 369), (259, 369), (257, 372), (248, 372)]),
    const Color(0xFF4E6655),
  );
  _stroke(canvas, (250, 369), (251, 361), const Color(0xFF4E6655), .8);
}

void _paintHillLakeNear(Canvas canvas) {
  final left = Path()
    ..moveTo(0, 556)
    ..cubicTo(36, 560, 70, 584, 98, 610)
    ..cubicTo(130, 640, 170, 660, 208, 672)
    ..lineTo(0, 672)
    ..close();
  _shade(
    canvas,
    left,
    const Offset(0, 552),
    const Offset(0, 672),
    const [Color(0xFF718C71), Color(0xFF415C49), Color(0xFF22382B)],
    const [0, .42, 1],
  );
  final right = Path()
    ..moveTo(480, 544)
    ..cubicTo(448, 558, 414, 582, 386, 610)
    ..cubicTo(362, 636, 340, 658, 324, 672)
    ..lineTo(480, 672)
    ..close();
  _shade(
    canvas,
    right,
    const Offset(480, 540),
    const Offset(480, 672),
    const [Color(0xFF6F8A70), Color(0xFF405A47), Color(0xFF243A2D)],
    const [0, .42, 1],
  );
  _stroke(canvas, (0, 557), (98, 611), const Color(0x55E9DFBB), 1.1);
  _stroke(canvas, (480, 545), (386, 611), const Color(0x55E9DFBB), 1.1);

  final random = math.Random(71);
  double bankTop(double x, bool leftSide) {
    if (leftSide) {
      return x <= 98 ? 556 + x / 98 * 54 : 610 + (x - 98) / 110 * 62;
    }
    return x >= 386 ? 544 + (480 - x) / 94 * 66 : 610 + (386 - x) / 62 * 62;
  }

  void blade(double x, double y, double height, double lean, Color color) {
    _fill(
      canvas,
      _leaf((x, y), (x + height * lean, y - height), height * .06),
      color,
    );
  }

  // Grass sits on the bank edge (never floating in the water): its base is
  // pushed a little into the lit slope.
  for (var i = 0; i < 78; i++) {
    final leftSide = i.isEven;
    final t = (i / 77);
    final x = leftSide ? 6 + t * 198 : 474 - t * 142;
    final y = bankTop(x, leftSide) + 3 + random.nextDouble() * 13;
    final height = 8 + random.nextDouble() * 25;
    final lean = (random.nextDouble() - .6) * .34;
    final green = Color.lerp(
      const Color(0xFF2C4938),
      const Color(0xFF5D7860),
      random.nextDouble(),
    )!;
    blade(x, y, height, lean, green);
  }

  // Wildflower silhouettes: thin stems, five-petal heads in cream and rose.
  for (var i = 0; i < 26; i++) {
    final leftSide = i.isEven;
    final t = (i / 25) * .94;
    final x = leftSide ? 12 + t * 186 : 468 - t * 136;
    final baseY = bankTop(x, leftSide) + 3 + random.nextDouble() * 8;
    final height = 16 + random.nextDouble() * 22;
    final topX = x + (random.nextDouble() - .5) * 9;
    final topY = baseY - height;
    _stroke(canvas, (x, baseY), (topX, topY), const Color(0xFF3A5340), .9);
    final head = i % 3 == 0
        ? const Color(0xFF9E987C)
        : i % 3 == 1
        ? const Color(0xFF9C737B)
        : const Color(0xFF8C9878);
    for (var j = 0; j < 5; j++) {
      final a = j * 1.2566 + i;
      _fill(
        canvas,
        _leaf(
          (topX, topY),
          (topX + math.cos(a) * 3.4, topY + math.sin(a) * 3.4),
          1.5,
        ),
        head,
      );
    }
    canvas.drawCircle(
      Offset(topX, topY),
      1.1,
      Paint()..color = const Color(0xFF6B4A50),
    );
  }

  // Clustered heads read as wildflower patches instead of single stems.
  for (final (x, heads, shade) in <(double, int, double)>[
    (34, 3, .2),
    (72, 4, .5),
    (118, 3, .7),
    (410, 3, .4),
    (448, 4, .6),
  ]) {
    final leftSide = x < 240;
    final baseY = bankTop(x, leftSide) + 6;
    for (var j = 0; j < heads; j++) {
      final hx = x + (j - heads / 2) * 7;
      final topY = baseY - 10 - j * 3;
      _stroke(canvas, (hx, baseY), (hx + 1, topY), const Color(0xFF3A5340), .9);
      final head = Color.lerp(
        const Color(0xFF9E987C),
        const Color(0xFF9C737B),
        shade,
      )!;
      for (var k = 0; k < 5; k++) {
        final a = k * 1.2566 + j;
        _fill(
          canvas,
          _leaf(
            (hx, topY),
            (hx + math.cos(a) * 3.2, topY + math.sin(a) * 3.2),
            1.4,
          ),
          head,
        );
      }
      canvas.drawCircle(
        Offset(hx, topY),
        1,
        Paint()..color = const Color(0xFF6B4A50),
      );
    }
  }

  // A few taller reeds break the bank line and overlap the water.
  for (final (x, height, lean) in <(double, double, double)>[
    (28, 44, .18),
    (40, 56, -.12),
    (52, 38, .24),
    (424, 48, -.2),
    (438, 58, -.08),
    (452, 36, -.26),
  ]) {
    final y = bankTop(x, x < 240) + 5;
    _stroke(
      canvas,
      (x, y),
      (x + height * lean, y - height),
      const Color(0xFF4A6650),
      1.1,
    );
    _fill(
      canvas,
      _leaf(
        (x + height * lean * .5, y - height * .5),
        (x + height * lean * .5 + 7, y - height * .74),
        1.3,
      ),
      const Color(0xFF55715A),
    );
  }
}

// Blossom: a sunlit meadow far below the bough. Low contrast reads as distance
// without a blur pass.
void _paintBlossomFar(Canvas canvas) {
  // Midground: a hazy ridge and a slim lake across the valley, so the bough
  // has something to be backlit against.
  final ridge = Path()
    ..moveTo(0, 470)
    ..lineTo(36, 452)
    ..lineTo(78, 462)
    ..lineTo(118, 440)
    ..lineTo(160, 456)
    ..lineTo(206, 444)
    ..lineTo(250, 458)
    ..lineTo(292, 446)
    ..lineTo(336, 462)
    ..lineTo(380, 448)
    ..lineTo(424, 460)
    ..lineTo(480, 450)
    ..lineTo(480, 500)
    ..lineTo(0, 500)
    ..close();
  _shade(canvas, ridge, const Offset(0, 438), const Offset(0, 500), const [
    Color(0xFFA6AD97),
    Color(0xFF858E7C),
  ]);
  _stroke(canvas, (36, 452), (118, 440), const Color(0x3DF6DCAE), 1.2);
  _shade(
    canvas,
    _poly([(0, 500), (480, 498), (480, 568), (0, 572)]),
    const Offset(0, 500),
    const Offset(0, 572),
    const [Color(0xFFDDD4B6), Color(0xFFB9C1A2), Color(0xFF96A38C)],
    const [0, .48, 1],
  );
  final blossomReflection = Path()
    ..moveTo(380, 500)
    ..lineTo(404, 500)
    ..lineTo(422, 566)
    ..lineTo(362, 566)
    ..close();
  _shade(
    canvas,
    blossomReflection,
    const Offset(392, 500),
    const Offset(392, 566),
    const [Color(0x3DFFF1CE), Color(0x00FFE7B4)],
  );
  for (final (y, x, width) in <(double, double, double)>[
    (514, 366, 34),
    (528, 350, 42),
    (544, 372, 38),
  ]) {
    _stroke(canvas, (x, y), (x + width, y), const Color(0x24FFF1CE), 1);
  }

  _shade(
    canvas,
    _poly([(0, 568), (480, 548), (480, 672), (0, 672)]),
    const Offset(0, 548),
    const Offset(0, 672),
    const [Color(0xFFC6AB84), Color(0xFFA68C68), Color(0xFF7C684F)],
    const [0, .44, 1],
  );
  final crowns = Path()
    ..moveTo(0, 624)
    ..cubicTo(22, 598, 56, 592, 80, 606)
    ..cubicTo(102, 580, 142, 580, 160, 606)
    ..cubicTo(186, 592, 214, 596, 228, 616)
    ..cubicTo(258, 598, 292, 600, 308, 620)
    ..cubicTo(334, 602, 368, 604, 382, 622)
    ..cubicTo(408, 606, 444, 608, 480, 626)
    ..lineTo(480, 672)
    ..lineTo(0, 672)
    ..close();
  _shade(canvas, crowns, const Offset(0, 590), const Offset(0, 672), const [
    Color(0xFFB49A76),
    Color(0xFF89735A),
  ]);
  // Backlit rim along the crowns.
  _stroke(canvas, (20, 610), (78, 610), const Color(0x40F6DCAE), 1.2);
  _stroke(canvas, (160, 610), (226, 618), const Color(0x38F6DCAE), 1.1);
  _stroke(canvas, (310, 622), (380, 624), const Color(0x38F6DCAE), 1.1);
  // Grass tufts on the meadow, almost dissolved by the light.
  for (final (x, height, lean) in <(double, double, double)>[
    (48, 20, .12),
    (126, 26, -.08),
    (266, 18, .16),
    (356, 24, -.12),
    (438, 20, .10),
  ]) {
    _fill(
      canvas,
      _leaf((x, 648), (x + height * lean, 648 - height), height * .06),
      const Color(0x4D6B5B42),
    );
  }
}

// Petal water: looking down at the lake's surface; the reflected bank and sun
// column carry the composition.
void _paintPetalWaterFar(Canvas canvas) {
  _shade(
    canvas,
    _poly([(0, 250), (480, 250), (480, 672), (0, 672)]),
    const Offset(0, 250),
    const Offset(0, 672),
    const [
      Color(0xFFE9D9B7),
      Color(0xFFC9D2B4),
      Color(0xFF9DB399),
      Color(0xFF7B9680),
      Color(0xFF5F7B69),
    ],
    const [0, .12, .36, .68, 1],
  );
  // The far bank, dark and wet, with a handful of reeds.
  final bank = Path()
    ..moveTo(0, 250)
    ..lineTo(0, 238)
    ..lineTo(34, 232)
    ..lineTo(66, 242)
    ..lineTo(104, 236)
    ..lineTo(140, 244)
    ..lineTo(176, 234)
    ..lineTo(214, 242)
    ..lineTo(250, 236)
    ..lineTo(292, 243)
    ..lineTo(326, 234)
    ..lineTo(366, 241)
    ..lineTo(404, 236)
    ..lineTo(440, 243)
    ..lineTo(480, 238)
    ..lineTo(480, 250)
    ..close();
  _shade(canvas, bank, const Offset(0, 230), const Offset(0, 250), const [
    Color(0xFF8AA081),
    Color(0xFF5F7962),
  ]);
  // The bank's broken reflection just below the waterline.
  final bankReflection = Path()
    ..moveTo(0, 252)
    ..cubicTo(60, 258, 120, 262, 180, 258)
    ..cubicTo(250, 254, 320, 264, 390, 260)
    ..cubicTo(430, 258, 460, 260, 480, 256)
    ..lineTo(480, 286)
    ..cubicTo(430, 294, 390, 288, 350, 292)
    ..cubicTo(280, 298, 220, 288, 160, 294)
    ..cubicTo(100, 300, 50, 292, 0, 296)
    ..close();
  _fill(canvas, bankReflection, const Color(0x4433503F));
  // Reflected sun column: soft overlapping pools, feathered on both sides.
  _softEllipse(
    canvas,
    const Offset(300, 258),
    42,
    13,
    const Color(0x66FFF3D6),
    const Color(0x00FFE7B4),
    const [0, .44, 1],
  );
  for (var i = 0; i < 13; i++) {
    final y = 266.0 + i * 18.0;
    final half = 15 + i * 4.2;
    _softEllipse(
      canvas,
      Offset(300 + math.sin(i * .74) * 4, y),
      half,
      18,
      const Color(0x2EFFF1CE),
      const Color(0x00FFE7B4),
      const [0, .42, 1],
    );
  }
  for (final (y, spread, length) in <(double, double, double)>[
    (270, 18, 10),
    (292, 22, 12),
    (318, 27, 15),
    (348, 32, 13),
    (382, 38, 17),
    (420, 44, 15),
    (462, 51, 19),
    (508, 58, 17),
  ]) {
    final cx = 300 + math.sin(y * .05) * 6;
    _stroke(
      canvas,
      (cx - spread, y),
      (cx - spread + length, y),
      const Color(0x24FFF1CE),
      1,
    );
    _stroke(
      canvas,
      (cx + spread * .15, y + 1),
      (cx + spread * .15 + length, y + 1),
      const Color(0x18FFF1CE),
      1,
    );
  }
  // Long, quiet reflection bands.
  for (final (y, x, width) in <(double, double, double)>[
    (330, 40, 130),
    (378, 250, 180),
    (426, 96, 210),
    (486, 300, 160),
    (548, 130, 230),
    (610, 280, 150),
  ]) {
    _stroke(canvas, (x, y), (x + width, y), const Color(0x22E4EBCF), 1.2);
  }
}

// Swallow sky: a hazy ridge under the cloud deck; the birds and clouds carry
// the motion.
void _paintSwallowSkyFar(Canvas canvas) {
  final far = Path()
    ..moveTo(0, 610)
    ..lineTo(38, 594)
    ..lineTo(84, 606)
    ..lineTo(128, 588)
    ..lineTo(176, 604)
    ..lineTo(224, 592)
    ..lineTo(270, 606)
    ..lineTo(316, 590)
    ..lineTo(366, 606)
    ..lineTo(414, 594)
    ..lineTo(480, 610)
    ..lineTo(480, 672)
    ..lineTo(0, 672)
    ..close();
  _shade(canvas, far, const Offset(0, 586), const Offset(0, 672), const [
    Color(0xFFA8BCB3),
    Color(0xFF8AA398),
  ]);
  final nearRidge = Path()
    ..moveTo(0, 646)
    ..cubicTo(60, 634, 120, 650, 180, 640)
    ..cubicTo(250, 628, 320, 652, 380, 642)
    ..cubicTo(420, 636, 460, 644, 480, 640)
    ..lineTo(480, 672)
    ..lineTo(0, 672)
    ..close();
  _shade(canvas, nearRidge, const Offset(0, 630), const Offset(0, 672), const [
    Color(0xFF74908A),
    Color(0xFF587470),
  ]);
  _stroke(canvas, (0, 646), (480, 640), const Color(0x2EF6E4C4), 1.1);
}

// Blossom near: a dark hedge line at the bottom edge, almost a silhouette.
void _paintBlossomNear(Canvas canvas) {
  final hedge = Path()
    ..moveTo(0, 650)
    ..cubicTo(48, 640, 96, 648, 140, 656)
    ..cubicTo(196, 666, 244, 652, 292, 646)
    ..cubicTo(340, 640, 392, 648, 432, 654)
    ..cubicTo(452, 657, 468, 655, 480, 652)
    ..lineTo(480, 672)
    ..lineTo(0, 672)
    ..close();
  _shade(canvas, hedge, const Offset(0, 640), const Offset(0, 672), const [
    Color(0xFF413B31),
    Color(0xFF241F1B),
  ]);
  // Backlit leaf tufts along the hedge top.
  for (final (x, y, height, lean, warm)
      in <(double, double, double, double, double)>[
        (18, 652, 22, .18, .2),
        (42, 650, 16, -.12, .7),
        (96, 648, 20, .10, .4),
        (132, 654, 14, -.18, .9),
        (188, 660, 18, .14, .3),
        (236, 652, 22, -.08, .6),
        (300, 648, 16, .16, .8),
        (352, 646, 20, -.14, .35),
        (412, 650, 24, .10, .7),
        (458, 653, 16, -.16, .5),
      ]) {
    final tint = Color.lerp(
      const Color(0xFF2E3A2C),
      const Color(0xFFC9A276),
      warm * .55,
    )!;
    _fill(
      canvas,
      _leaf((x, y), (x + height * lean, y - height), height * .07),
      tint,
    );
  }
  _stroke(canvas, (0, 651), (480, 653), const Color(0x33E2B98C), 1);
}

// Petal water near: a low bank with reeds at both bottom corners.
void _paintPetalWaterNear(Canvas canvas) {
  final left = Path()
    ..moveTo(0, 636)
    ..cubicTo(40, 642, 78, 656, 112, 672)
    ..lineTo(0, 672)
    ..close();
  _shade(
    canvas,
    left,
    const Offset(0, 632),
    const Offset(0, 672),
    const [Color(0xFF6B856C), Color(0xFF405A48), Color(0xFF243A2D)],
    const [0, .5, 1],
  );
  final right = Path()
    ..moveTo(480, 628)
    ..cubicTo(444, 638, 410, 654, 382, 672)
    ..lineTo(480, 672)
    ..close();
  _shade(
    canvas,
    right,
    const Offset(480, 624),
    const Offset(480, 672),
    const [Color(0xFF6E886E), Color(0xFF425C49), Color(0xFF263B2E)],
    const [0, .5, 1],
  );
  _stroke(canvas, (0, 637), (112, 672), const Color(0x3DE9DFBB), 1);
  _stroke(canvas, (480, 629), (382, 672), const Color(0x3DE9DFBB), 1);

  // Stepping stones at the water's edge, then a flowering branch leaning over
  // them. Both sit in the centered content frame on wide screens.
  for (final (cx, cy, rx, ry, tone)
      in <(double, double, double, double, double)>[
        (214, 588, 26, 10, .25),
        (262, 614, 30, 11, .55),
        (306, 642, 24, 9, .35),
      ]) {
    final stone = Path()
      ..moveTo(cx - rx, cy + ry * .2)
      ..quadraticBezierTo(cx - rx * .4, cy - ry, cx + rx * .55, cy - ry * .6)
      ..quadraticBezierTo(cx + rx, cy - ry * .1, cx + rx, cy + ry * .3)
      ..quadraticBezierTo(cx, cy + ry, cx - rx, cy + ry * .2)
      ..close();
    _fill(
      canvas,
      stone,
      Color.lerp(const Color(0xFF4D5B50), const Color(0xFF6E7C6D), tone)!,
    );
    _stroke(
      canvas,
      (cx - rx * .7, cy - ry * .5),
      (cx + rx * .5, cy - ry * .2),
      const Color(0x33E9E2C6),
      1.1,
    );
  }
  _fill(
    canvas,
    _poly([(188, 596), (230, 606), (214, 616), (176, 606)]),
    const Color(0xFF3E4F42),
  );
  _stroke(canvas, (26, 674), (74, 604), const Color(0xFF3C5541), 2.4);
  _stroke(canvas, (66, 610), (108, 574), const Color(0xFF3C5541), 1.6);
  for (final (x, y, r, head) in <(double, double, double, Color)>[
    (60, 596, 5.2, Color(0xFFD8BE9A)),
    (84, 578, 4.6, Color(0xFFC99FA4)),
    (104, 566, 4.0, Color(0xFFD8BE9A)),
    (40, 622, 4.2, Color(0xFFC99FA4)),
  ]) {
    for (var j = 0; j < 5; j++) {
      final a = j * 1.2566;
      _fill(
        canvas,
        _leaf((x, y), (x + math.cos(a) * r, y + math.sin(a) * r), r * .42),
        head,
      );
    }
    canvas.drawCircle(
      Offset(x, y),
      r * .26,
      Paint()..color = const Color(0xFF6B4A50),
    );
  }
  for (final (x, y, size, angle) in <(double, double, double, double)>[
    (52, 620, 18, -.4),
    (90, 592, 14, .3),
    (118, 578, 12, -.2),
  ]) {
    _fill(
      canvas,
      _leaf(
        (x, y),
        (x + math.cos(angle) * size, y + math.sin(angle) * size),
        size * .26,
      ),
      const Color(0xFF435C47),
    );
  }
  final random = math.Random(23);
  for (var i = 0; i < 34; i++) {
    final leftSide = i.isEven;
    final x = leftSide
        ? 4 + random.nextDouble() * 96
        : 476 - random.nextDouble() * 92;
    final y = leftSide
        ? 640 + (x / 112) * 30 + random.nextDouble() * 6
        : 634 + ((480 - x) / 98) * 34 + random.nextDouble() * 6;
    final height = 8 + random.nextDouble() * 22;
    _fill(
      canvas,
      _leaf((x, y), (x + height * .12, y - height), height * .06),
      Color.lerp(
        const Color(0xFF2C4938),
        const Color(0xFF5D7860),
        random.nextDouble(),
      )!,
    );
  }
}

// Swallow sky near: a treetop seen from below at the lower edge.
void _paintSwallowSkyNear(Canvas canvas) {
  _branch(
    canvas,
    [(-10, 700), (30, 646), (78, 604), (126, 576), (176, 560)],
    [
      ((30, 646), (68, 604), 9),
      ((30, 646), (-4, 616), 8),
      ((78, 604), (112, 566), 7),
      ((78, 604), (52, 568), 8),
      ((126, 576), (158, 542), 6),
      ((126, 576), (104, 540), 7),
      ((176, 560), (204, 534), 5),
    ],
    const Color(0xFF26382F),
    const Color(0x333F5D48),
    width: 4.5,
  );
  // Canopy leaves, kept flat so the treetop reads as a silhouette.
  for (final (x, y, len, angle) in <(double, double, double, double)>[
    (10, 638, 34, -.5),
    (28, 626, 28, -.2),
    (48, 616, 24, .1),
    (68, 604, 20, .35),
    (92, 590, 16, .5),
    (118, 578, 13, .6),
  ]) {
    _fill(
      canvas,
      _leaf(
        (x, y),
        (x + math.cos(angle) * len, y + math.sin(angle) * len),
        len * .30,
      ),
      Color.lerp(
        const Color(0xFF2A3D33),
        const Color(0xFF3C5645),
        (x % 7) / 7,
      )!,
    );
  }
  _stroke(canvas, (0, 672), (120, 568), const Color(0x243C5847), 1.2);
}
