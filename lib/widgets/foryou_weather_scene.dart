import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The four built-in ForYou environments, in portrait palette order.
enum ForYouWeatherKind { study, coast, rainGarden, nightLetter }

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
    this.from = ForYouWeatherKind.study,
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
    canvas.save();
    canvas.scale(layout.sx, layout.sy);
    canvas.drawPicture(pictures.far);
    canvas.restore();
    _paintAtmosphere(canvas, layout, kind);
    canvas.save();
    canvas.scale(layout.sx, layout.sy);
    canvas.drawPicture(pictures.near);
    canvas.restore();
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

// ---------------------------------------------------------------------------
// Sky, light and screen-space atmosphere
// ---------------------------------------------------------------------------

typedef _SkySpec = ({List<Color> colors, List<double> stops});

_SkySpec _skySpec(ForYouWeatherKind kind) => switch (kind) {
  ForYouWeatherKind.study => (
    colors: const [
      Color(0xFF1B121B),
      Color(0xFF2B1B24),
      Color(0xFF452A2C),
      Color(0xFF6E4234),
      Color(0xFF8A583D),
      Color(0xFF6B4436),
      Color(0xFF3C2930),
      Color(0xFF241923),
      Color(0xFF150F17),
    ],
    stops: const [0, .10, .24, .36, .46, .60, .76, .90, 1],
  ),
  ForYouWeatherKind.coast => (
    colors: const [
      Color(0xFF10233D),
      Color(0xFF1B3655),
      Color(0xFF2F5375),
      Color(0xFF5B829C),
      Color(0xFF93AFBA),
      Color(0xFFD8D6C2),
      Color(0xFFE9D3AE),
      Color(0xFF8CA6B2),
      Color(0xFF466A82),
      Color(0xFF1A3550),
    ],
    stops: const [0, .12, .26, .38, .47, .535, .56, .62, .78, 1],
  ),
  ForYouWeatherKind.rainGarden => (
    colors: const [
      Color(0xFF10251F),
      Color(0xFF20392F),
      Color(0xFF3B5949),
      Color(0xFF6F8B72),
      Color(0xFF9FB49A),
      Color(0xFFBEC9B0),
      Color(0xFFA7B79A),
      Color(0xFF6A8868),
      Color(0xFF34533F),
      Color(0xFF142C24),
    ],
    stops: const [0, .10, .24, .35, .43, .49, .54, .64, .80, 1],
  ),
  ForYouWeatherKind.nightLetter => (
    colors: const [
      Color(0xFF080D18),
      Color(0xFF0D1424),
      Color(0xFF151E32),
      Color(0xFF222B44),
      Color(0xFF33344F),
      Color(0xFF46415A),
      Color(0xFF4C445C),
      Color(0xFF373049),
      Color(0xFF1D1A2D),
      Color(0xFF0B0A14),
    ],
    stops: const [0, .10, .22, .34, .46, .56, .63, .72, .86, 1],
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
    case ForYouWeatherKind.study:
      _radialGlow(
        canvas,
        layout.p(54, 104),
        layout.size.width * .70,
        layout.size.height * .55,
        const Color(0xB8FFC383),
      );
    case ForYouWeatherKind.coast:
      _radialGlow(
        canvas,
        layout.p(327, 369),
        layout.size.width * .55,
        layout.size.height * .18,
        const Color(0x8CFFE3B8),
        blend: BlendMode.plus,
      );
    case ForYouWeatherKind.rainGarden:
      break;
    case ForYouWeatherKind.nightLetter:
      _radialGlow(
        canvas,
        layout.p(338, 143),
        layout.size.width * .45,
        layout.size.height * .45,
        const Color(0x7AC9D2F6),
        blend: BlendMode.plus,
      );
  }
}

void _paintSkyHaze(Canvas canvas, _SceneLayout layout, ForYouWeatherKind kind) {
  final (y, height, color) = switch (kind) {
    ForYouWeatherKind.study => (.48, .14, const Color(0x33D8956A)),
    ForYouWeatherKind.coast => (.552, .085, const Color(0x66F0E3C8)),
    ForYouWeatherKind.rainGarden => (.46, .12, const Color(0x4DE3EAD4)),
    ForYouWeatherKind.nightLetter => (.575, .055, const Color(0x267C7AA0)),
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
  if (kind == ForYouWeatherKind.study) return;
  final (y, height, color) = switch (kind) {
    ForYouWeatherKind.study => (.54, .035, const Color(0x00E3A06C)),
    ForYouWeatherKind.coast => (.557, .042, const Color(0x3DE9DCC2)),
    ForYouWeatherKind.rainGarden => (.50, .075, const Color(0x30DCE6CE)),
    ForYouWeatherKind.nightLetter => (.596, .028, const Color(0x148A84AC)),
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
    case ForYouWeatherKind.study:
    case ForYouWeatherKind.rainGarden:
      return;
    case ForYouWeatherKind.coast:
      final center = layout.p(327, 366);
      final radius = layout.minSide * .022;
      _radialGlow(
        canvas,
        center,
        layout.maxSide * .30,
        layout.minSide * .075,
        const Color(0xB8FFE9C4),
        blend: BlendMode.plus,
      );
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(center, radius, const [
            Color(0xFFFFF6DC),
            Color(0xFFF6D9A7),
          ]),
      );
    case ForYouWeatherKind.nightLetter:
      final center = layout.p(338, 143);
      final radius = layout.minSide * .054;
      _radialGlow(
        canvas,
        center,
        radius * 4.4,
        radius * 4.4,
        const Color(0x73C9D2F6),
        blend: BlendMode.plus,
      );
      // The disk is a screen-space circle, not part of the artboard picture;
      // it therefore stays round at every aspect ratio.
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(
            center - Offset(radius * .34, radius * .38),
            radius * 1.85,
            const [Color(0xFFFFF8E8), Color(0xFFF0E3CC), Color(0xFFC9BFD4)],
            const [0, .58, 1],
          ),
      );
      // Two very soft maria keep the disk from looking like a flat sticker.
      canvas.drawCircle(
        center + Offset(-radius * .28, radius * .18),
        radius * .20,
        Paint()..color = const Color(0x160E1020),
      );
      canvas.drawCircle(
        center + Offset(radius * .30, -radius * .24),
        radius * .13,
        Paint()..color = const Color(0x120E1020),
      );
      _paintStars(canvas, layout);
  }
}

const _stars = <(double, double, double)>[
  (121, 61, 1.0),
  (179, 92, 1.7),
  (238, 70, .9),
  (395, 77, 1.2),
  (440, 105, .9),
  (270, 131, 1.2),
  (208, 163, 1.2),
  (442, 218, 1.1),
  (79, 205, 1.25),
  (149, 230, .9),
  (387, 259, .8),
  (269, 247, .9),
  (58, 122, .75),
  (351, 205, .8),
];

void _paintStars(Canvas canvas, _SceneLayout layout) {
  final paint = Paint()..color = const Color(0xC7E8E6FF);
  for (final (x, y, scale) in _stars) {
    canvas.drawCircle(
      layout.p(x, y),
      layout.physical(.65 + scale * .55),
      paint,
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
    ForYouWeatherKind.study => const Color(0xFF1A1118),
    ForYouWeatherKind.coast => const Color(0xFF0D1A2A),
    ForYouWeatherKind.rainGarden => const Color(0xFF0F231D),
    ForYouWeatherKind.nightLetter => const Color(0xFF0C0A16),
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
  final bottom = Rect.fromLTWH(0, height * .78, width, height * .22);
  canvas.drawRect(
    bottom,
    Paint()
      ..shader = ui.Gradient.linear(
        bottom.topCenter,
        bottom.bottomCenter,
        [
          ink.withValues(alpha: 0),
          ink.withValues(alpha: .36),
          ink.withValues(alpha: .74),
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

  // A wide, soft base with a few brighter cauliflower tops. The center is
  // deliberately dense so it can occlude the moon when tinted opaquely.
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
  final _dust = Float32List(32);
  final _silver = Float32List(12);
  final _rain = Float32List(4 * 58);
  final _farRain = Float32List(4 * 38);
  final _water = Float32List(4 * 24);
  final _dustSeeds = _particles(19, 16);
  final _silverSeeds = _particles(29, 6);
  final _rainSeeds = _particles(63, 100);
  final _waterSeeds = _particles(87, 24);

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
      case ForYouWeatherKind.coast:
        _coastClouds(canvas, layout, assets, time, chat);
      case ForYouWeatherKind.nightLetter:
        _nightClouds(canvas, layout, assets, time);
      case ForYouWeatherKind.study:
      case ForYouWeatherKind.rainGarden:
        return;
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
      case ForYouWeatherKind.study:
        _studyDust(canvas, layout, time, chat);
      case ForYouWeatherKind.coast:
        _coastMist(canvas, layout, assets, time, chat);
        _coastWater(canvas, layout, time, chat);
      case ForYouWeatherKind.rainGarden:
        _gardenLeaves(canvas, layout, assets, time, chat);
        _rainLines(
          canvas,
          layout,
          _farRain,
          _rainSeeds,
          0,
          (36 * layout.tier.particleScale).round().clamp(10, 36),
          time,
          const Color(0xFFCFDFB8),
          .27,
          .75,
          .72,
        );
        _rainLines(
          canvas,
          layout,
          _rain,
          _rainSeeds,
          36,
          (58 * layout.tier.particleScale).round().clamp(16, 58),
          time,
          const Color(0xFFCFDFB8),
          .40,
          1.15,
          1,
        );
      case ForYouWeatherKind.nightLetter:
        return;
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

  void _coastClouds(
    Canvas canvas,
    _SceneLayout layout,
    _WeatherAssets assets,
    double time,
    bool chat,
  ) {
    final width = layout.size.width;
    final height = layout.size.height;
    final drift = math.sin(time * .05);
    final tint = const Color(0xFFDDE8E8);
    _cloud(
      canvas,
      layout,
      assets,
      Offset(width * (.30 + drift * .06), height * .275),
      math.min(width * .78, height * 1.15),
      .20,
      tint,
      chat ? .12 : .22,
    );
    if (layout.tier != _QualityTier.lean) {
      _cloud(
        canvas,
        layout,
        assets,
        Offset(width * (.72 - drift * .05), height * .365),
        math.min(width * .62, height * .95),
        .17,
        const Color(0xFFE8EDE6),
        chat ? .08 : .15,
      );
    }
  }

  void _nightClouds(
    Canvas canvas,
    _SceneLayout layout,
    _WeatherAssets assets,
    double time,
  ) {
    final width = layout.size.width;
    final height = layout.size.height;
    final drift = math.sin(time * .102 - 1.18);
    final mainWidth = math.min(width * .85, height * 1.3);
    final mainCenter = Offset(width * (.55 + drift * .48), height * .215);
    const tint = Color(0xFF7C6F91);
    // A narrow occluding wisp crosses the moon rather than washing out the
    // whole sky; the moon's upper edge stays readable while the disk is
    // actually covered. The soft band plus the tinted sprite gives the wisp
    // body and broken detail without a viewport-sized raster.
    final veilRx = mainWidth * .52;
    final veilRy = math.max(height * .020, layout.physical(4.5));
    _softEllipse(
      canvas,
      mainCenter,
      veilRx,
      veilRy,
      const Color(0xD24A3E5C),
      const Color(0x99504863),
      const [0, .55, 1],
    );
    _softEllipse(
      canvas,
      mainCenter + Offset(width * .015, height * .006),
      veilRx * .88,
      veilRy * .86,
      const Color(0xA6504668),
      const Color(0x70483F60),
      const [0, .55, 1],
    );
    _cloud(canvas, layout, assets, mainCenter, mainWidth, .14, tint, .34);
    _cloud(
      canvas,
      layout,
      assets,
      mainCenter + Offset(-width * .010, height * .004),
      mainWidth * .92,
      .12,
      tint,
      .24,
    );
    final drift2 = math.sin(time * .076 + .41);
    _cloud(
      canvas,
      layout,
      assets,
      Offset(width * (.55 - drift2 * .38), height * .36),
      math.min(width * .90, height * 1.10),
      .26,
      const Color(0xFF6A5F80),
      layout.tier == _QualityTier.full ? .18 : .12,
    );
    if (layout.tier == _QualityTier.full) {
      _cloud(
        canvas,
        layout,
        assets,
        Offset(width * (.25 + drift * .20), height * .285),
        math.min(width * .58, height * .80),
        .20,
        const Color(0xFF615774),
        .10,
      );
    }
  }

  void _studyDust(Canvas canvas, _SceneLayout layout, double time, bool chat) {
    final warmCount = (chat ? 5 : 12 * layout.tier.particleScale).round().clamp(
      3,
      14,
    );
    final width = layout.size.width;
    final height = layout.size.height;
    final minSide = layout.minSide;
    var n = 0;
    for (var i = 0; i < warmCount; i++) {
      final seed = _dustSeeds[i];
      final phase = time * (.21 + seed.s * .12) + seed.y * 6;
      final x =
          width * (.15 + seed.x * .55) + math.sin(phase) * (minSide * .035);
      final y =
          height * (.16 + seed.y * .55) +
          math.cos(phase * .9) * (minSide * .028);
      _dust[n++] = x;
      _dust[n++] = y;
    }
    _points(
      canvas,
      _dust,
      n,
      ui.PointMode.points,
      const Color(0xFFFFDC9B),
      .42,
      layout.physical(2.1),
    );
    if (chat) return;
    var m = 0;
    for (var i = 0; i < 5; i++) {
      final seed = _silverSeeds[i];
      final phase = time * (.16 + seed.s * .15);
      _silver[m++] =
          width * (.30 + seed.x * .50) + math.cos(phase + i) * (minSide * .03);
      _silver[m++] =
          height * (.34 + seed.x * .40) + math.sin(phase) * (minSide * .04);
    }
    _points(
      canvas,
      _silver,
      m,
      ui.PointMode.points,
      const Color(0xFFFFE7BB),
      .30,
      layout.physical(1.4),
    );
  }

  void _coastMist(
    Canvas canvas,
    _SceneLayout layout,
    _WeatherAssets assets,
    double time,
    bool chat,
  ) {
    final width = layout.size.width;
    final height = layout.size.height;
    final drift = math.sin(time * .08) * width * .055;
    final tint = const Color(0xFFDDE8EC);
    assets.mist.paint(
      canvas,
      Rect.fromCenter(
        center: Offset(width * .34 + drift, height * .565),
        width: width * .92,
        height: height * (.05 + (chat ? 0 : .012)),
      ),
      tint.withValues(alpha: chat ? .30 : .52),
    );
    if (layout.tier != _QualityTier.lean) {
      assets.mist.paint(
        canvas,
        Rect.fromCenter(
          center: Offset(width * .67 - drift * .8, height * .592),
          width: width * .74,
          height: height * .045,
        ),
        tint.withValues(alpha: chat ? .18 : .30),
      );
    }
  }

  void _coastWater(Canvas canvas, _SceneLayout layout, double time, bool chat) {
    final count = (chat ? 6 : 18 * layout.tier.particleScale).round().clamp(
      4,
      22,
    );
    final width = layout.size.width;
    final height = layout.size.height;
    var n = 0;
    for (var i = 0; i < count; i++) {
      final seed = _waterSeeds[i];
      final phase = time * (.51 + seed.s * .65) + i * 1.7;
      final spread = width * (.10 + seed.y * .24);
      final x =
          width * .56 +
          (seed.x * 2 - 1) * spread +
          math.sin(phase * .37) * width * .018;
      final y = height * (.565 + seed.y * .32);
      final length =
          width * (.008 + seed.y * .025) * (.66 + math.cos(phase) * .34);
      _water[n++] = x - length;
      _water[n++] = y;
      _water[n++] = x + length;
      _water[n++] = y;
    }
    _points(
      canvas,
      _water,
      n,
      ui.PointMode.lines,
      const Color(0xFFD3E8ED),
      .30,
      layout.physical(1.05),
    );
  }

  void _gardenLeaves(
    Canvas canvas,
    _SceneLayout layout,
    _WeatherAssets assets,
    double time,
    bool chat,
  ) {
    final width = layout.size.width;
    final height = layout.size.height;
    final sway =
        math.sin(time * .73) * width * .018 +
        math.sin(time * .29) * width * .006;
    final size = layout.minSide * .46;
    canvas.save();
    canvas.translate(width * .78 + sway, height * .17);
    canvas.rotate(.13 + sway / math.max(1, width) * .35);
    assets.leaves.paint(
      canvas,
      Rect.fromCenter(center: Offset.zero, width: size, height: size),
      const Color(0xFF1C3A30).withValues(alpha: chat ? .18 : .27),
    );
    canvas.restore();
    if (chat) return;
    canvas.save();
    canvas.translate(width * .18 - sway * .42, height * .82);
    canvas.rotate(-.24 + sway / math.max(1, width) * .20);
    canvas.scale(-1, 1);
    assets.leaves.paint(
      canvas,
      Rect.fromCenter(
        center: Offset.zero,
        width: size * .84,
        height: size * .84,
      ),
      const Color(0xFF163127).withValues(alpha: .14),
    );
    canvas.restore();
  }

  void _rainLines(
    Canvas canvas,
    _SceneLayout layout,
    Float32List points,
    List<({double x, double y, double s})> seeds,
    int start,
    int count,
    double time,
    Color color,
    double alpha,
    double physicalWidth,
    double speedScale,
  ) {
    final width = layout.size.width;
    final height = layout.size.height;
    var n = 0;
    for (var i = 0; i < count; i++) {
      final seed = seeds[start + i];
      final speed = height * (.42 + seed.s * .78) * speedScale;
      final y =
          ((seed.y * height + time * speed) % (height * 1.12)) - height * .06;
      final x = seed.x * width + y * .075 - width * .045;
      final length = layout.minSide * (.022 + seed.s * .032);
      points[n++] = x;
      points[n++] = y;
      points[n++] = x + length * .075;
      points[n++] = y + length;
    }
    _points(
      canvas,
      points,
      n,
      ui.PointMode.lines,
      color,
      alpha,
      layout.physical(physicalWidth),
    );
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

void _paintFar(Canvas canvas, ForYouWeatherKind kind) {
  switch (kind) {
    case ForYouWeatherKind.study:
      _paintStudyFar(canvas);
    case ForYouWeatherKind.coast:
      _paintCoastFar(canvas);
    case ForYouWeatherKind.rainGarden:
      _paintGardenFar(canvas);
    case ForYouWeatherKind.nightLetter:
      _paintNightFar(canvas);
  }
}

void _paintNear(Canvas canvas, ForYouWeatherKind kind) {
  switch (kind) {
    case ForYouWeatherKind.study:
      _paintStudyNear(canvas);
    case ForYouWeatherKind.coast:
      _paintCoastNear(canvas);
    case ForYouWeatherKind.rainGarden:
      _paintGardenNear(canvas);
    case ForYouWeatherKind.nightLetter:
      _paintNightNear(canvas);
  }
}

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

// Study: warm late light through a slanted window, dark return wall, desk.
void _paintStudyFar(Canvas canvas) {
  // The solid frame is behind the glass; the mullions and sill live in the
  // near layer so the window reads as depth.
  _fill(
    canvas,
    _poly([(-20, 91), (123, 61), (144, 255), (-20, 292)]),
    const Color(0xFF2B1F27),
  );
  _fill(
    canvas,
    _poly([(-20, 96), (117, 68), (124, 78), (-20, 108)]),
    const Color(0xFF3E2B32),
  );
  final glass = _poly([(-20, 103), (110, 75), (128, 242), (-20, 277)]);
  _shade(
    canvas,
    glass,
    const Offset(2, 84),
    const Offset(114, 242),
    const [
      Color(0xFF8D594D),
      Color(0xFFFCE1A6),
      Color(0xFFF2C18A),
      Color(0xFFB87B5D),
    ],
    const [0, .38, .72, 1],
  );
  _shade(
    canvas,
    _poly([(4, 118), (50, 102), (92, 205), (48, 220)]),
    const Offset(20, 110),
    const Offset(80, 220),
    const [Color(0x38FFF4D8), Color(0x00FFF4D8)],
  );
  // The right-hand wall is the hard vertical edge used by the clarity test.
  final wall = _poly([(360, 0), (480, 0), (480, 672), (360, 548)]);
  _shade(canvas, wall, const Offset(360, 0), const Offset(480, 0), const [
    Color(0xFF4E333B),
    Color(0xFF231A26),
  ]);
  _shade(
    canvas,
    _poly([(360, 0), (480, 0), (480, 150), (360, 145)]),
    const Offset(400, 0),
    const Offset(400, 150),
    const [Color(0x2AF0B078), Color(0x00F0B078)],
  );
  // Long, soft sunlight wedges. They are recorded once; the edge of the wall
  // and the window frame remain crisp.
  for (final (nodes, alpha) in <(List<_XY>, int)>[
    ([(-2, 101), (116, 72), (375, 418), (329, 492)], 58),
    ([(0, 159), (124, 137), (353, 493), (270, 539)], 40),
    ([(1, 237), (137, 207), (332, 588), (213, 570)], 29),
  ]) {
    _shade(
      canvas,
      _poly(nodes),
      const Offset(48, 101),
      const Offset(303, 457),
      [Color.fromARGB(alpha, 250, 184, 114), const Color(0x00FAB872)],
    );
  }
  _shade(
    canvas,
    _poly([(110, 548), (480, 500), (480, 566), (110, 612)]),
    const Offset(260, 548),
    const Offset(260, 610),
    const [Color(0x2E140E16), Color(0x00140E16)],
  );
}

void _paintStudyNear(Canvas canvas) {
  _stroke(canvas, (45, 93), (58, 257), const Color(0xFF6D473D), 6);
  _stroke(canvas, (-13, 184), (120, 155), const Color(0xFF624039), 8);
  _stroke(canvas, (-12, 179), (119, 150), const Color(0xFFD49C72), 1.6);
  _stroke(canvas, (43, 96), (55, 248), const Color(0xFF9A6651), 1);
  _fill(
    canvas,
    _poly([(-20, 270), (139, 236), (154, 247), (-20, 291)]),
    const Color(0xFF7E5143),
  );
  _stroke(canvas, (-9, 268), (139, 238), const Color(0xFFD59D72), 2);
  _shade(
    canvas,
    _poly([(0, 562), (159, 583), (480, 545), (480, 672), (0, 672)]),
    const Offset(0, 550),
    const Offset(0, 672),
    const [Color(0xFF4A3633), Color(0xFF201A24)],
  );
  _stroke(canvas, (159, 582), (480, 545), const Color(0xFF7A5648), 1.4);
  for (final (y, trim, deck) in [
    (583.0, const Color(0xFF8F6F5D), const Color(0xFF5C4344)),
    (568.0, const Color(0xFFB98463), const Color(0xFF775043)),
  ]) {
    _fill(
      canvas,
      _poly([(365, y), (433, y - 15), (477, y - 9), (408, y + 7)]),
      deck,
    );
    _fill(
      canvas,
      _poly([
        (365, y),
        (408, y + 7),
        (477, y - 9),
        (477, y),
        (409, y + 16),
        (365, y + 9),
      ]),
      const Color(0xFF33252C),
    );
    _stroke(canvas, (410, y + 10), (475, y - 5), trim, 2);
  }
}

// Coast: low sun, a narrow pale horizon, layered headlands and a calm sea.
void _paintCoastFar(Canvas canvas) {
  _shade(
    canvas,
    _poly([(0, 369), (480, 369), (480, 672), (0, 672)]),
    const Offset(0, 369),
    const Offset(0, 672),
    const [Color(0xFF7FA0AE), Color(0xFF3D6479), Color(0xFF1E3B52)],
    const [0, .36, 1],
  );
  final far = _poly([
    (155, 369),
    (242, 347),
    (283, 348),
    (324, 321),
    (344, 326),
    (373, 303),
    (407, 298),
    (448, 269),
    (480, 261),
    (480, 369),
  ]);
  _shade(canvas, far, const Offset(0, 279), const Offset(0, 369), const [
    Color(0xFF7895A7),
    Color(0xFF5E8198),
  ]);
  _fill(
    canvas,
    _poly([
      (283, 370),
      (329, 358),
      (363, 354),
      (395, 332),
      (426, 327),
      (446, 307),
      (480, 301),
      (480, 383),
      (341, 379),
    ]),
    const Color(0xFF54778D),
  );
  _fill(
    canvas,
    _poly([
      (0, 326),
      (29, 344),
      (44, 360),
      (86, 369),
      (118, 380),
      (70, 389),
      (0, 387),
    ]),
    const Color(0xFF4C7188),
  );
  _stroke(canvas, (98, 373), (262, 373), const Color(0xFFD3DCD8), 1.2);
  for (final (x, y, w, h) in <(double, double, double, double)>[
    (62, 399, 112, 3),
    (179, 411, 118, 2),
    (312, 425, 126, 4),
    (22, 440, 117, 4),
    (133, 463, 179, 5),
    (331, 487, 136, 4),
    (40, 511, 163, 5),
    (198, 538, 153, 5),
    (90, 574, 184, 6),
  ]) {
    final swell = Path()
      ..moveTo(x, y)
      ..quadraticBezierTo(x + w * .52, y - h, x + w, y)
      ..quadraticBezierTo(x + w * .51, y + h, x, y)
      ..close();
    _fill(canvas, swell, const Color(0x3294BCC8));
  }
}

void _paintCoastNear(Canvas canvas) {
  _fill(
    canvas,
    _poly([
      (0, 547),
      (36, 567),
      (56, 593),
      (97, 605),
      (126, 628),
      (210, 664),
      (242, 672),
      (0, 672),
    ]),
    const Color(0xFF1A3044),
  );
  _fill(
    canvas,
    _poly([(0, 547), (36, 567), (47, 580), (23, 578), (0, 571)]),
    const Color(0xFF3C586C),
  );
  _fill(
    canvas,
    _poly([
      (480, 574),
      (438, 585),
      (411, 610),
      (371, 620),
      (331, 672),
      (480, 672),
    ]),
    const Color(0xFF14293E),
  );
  _fill(
    canvas,
    _poly([(480, 574), (449, 583), (448, 592), (480, 588)]),
    const Color(0xFF345267),
  );
  _shade(
    canvas,
    _poly([(0, 620), (120, 610), (250, 672), (0, 672)]),
    const Offset(0, 620),
    const Offset(0, 672),
    const [Color(0x00122438), Color(0x66122438)],
  );
}

// Garden: a pale opening between hedges, wet stones and two moving branches.
void _paintGardenFar(Canvas canvas) {
  // A horizontal far hedge closes the clearing, with dark canopy and side
  // hedges framing it. The pale sky is a band above the hedge, not a circular
  // hole, which keeps the wide layout believable.
  _shade(
    canvas,
    _poly([
      (0, 0),
      (480, 0),
      (480, 84),
      (430, 108),
      (386, 76),
      (334, 100),
      (282, 66),
      (236, 108),
      (184, 88),
      (132, 122),
      (76, 84),
      (0, 112),
    ]),
    const Offset(0, 0),
    const Offset(0, 122),
    const [Color(0xFF142A22), Color(0xFF203A2E), Color(0xFF2B4737)],
    const [0, .58, 1],
  );
  _shade(
    canvas,
    _poly([
      (0, 374),
      (64, 362),
      (122, 386),
      (180, 376),
      (238, 366),
      (294, 390),
      (350, 378),
      (410, 368),
      (480, 380),
      (480, 520),
      (0, 520),
    ]),
    const Offset(0, 356),
    const Offset(0, 520),
    const [Color(0xFF718C77), Color(0xFF4D6B59), Color(0xFF2D4A3C)],
    const [0, .56, 1],
  );
  final treeline = Path()
    ..moveTo(0, 396)
    ..lineTo(42, 372)
    ..lineTo(78, 386)
    ..lineTo(112, 362)
    ..lineTo(148, 382)
    ..lineTo(184, 356)
    ..lineTo(218, 380)
    ..lineTo(252, 360)
    ..lineTo(288, 384)
    ..lineTo(322, 358)
    ..lineTo(356, 378)
    ..lineTo(392, 360)
    ..lineTo(430, 382)
    ..lineTo(480, 368)
    ..lineTo(480, 430)
    ..lineTo(0, 430)
    ..close();
  _fill(canvas, treeline, const Color(0xFF3D5A49));
  final left = Path()
    ..moveTo(0, 176)
    ..cubicTo(58, 168, 108, 218, 134, 280)
    ..cubicTo(148, 332, 158, 378, 152, 438)
    ..lineTo(120, 500)
    ..lineTo(0, 520)
    ..close();
  _shade(
    canvas,
    left,
    const Offset(0, 170),
    const Offset(0, 500),
    const [Color(0xFF7A9782), Color(0xFF4B6958), Color(0xFF2A4739)],
    const [0, .55, 1],
  );
  final right = Path()
    ..moveTo(480, 180)
    ..cubicTo(422, 170, 372, 218, 346, 280)
    ..cubicTo(332, 332, 320, 378, 326, 438)
    ..lineTo(358, 500)
    ..lineTo(480, 520)
    ..close();
  _shade(
    canvas,
    right,
    const Offset(480, 174),
    const Offset(480, 500),
    const [Color(0xFF62806D), Color(0xFF3D5B4C), Color(0xFF254135)],
    const [0, .55, 1],
  );
  _fill(
    canvas,
    _poly([(33, 134), (43, 134), (55, 345), (74, 411), (44, 417), (35, 356)]),
    const Color(0xFF3D5849),
  );
  _fill(
    canvas,
    _poly([
      (414, 148),
      (429, 145),
      (416, 358),
      (424, 428),
      (393, 423),
      (402, 353),
    ]),
    const Color(0xFF3A574A),
  );
  _shade(
    canvas,
    _poly([(0, 430), (480, 430), (480, 672), (0, 672)]),
    const Offset(0, 430),
    const Offset(0, 672),
    const [Color(0xFF30503F), Color(0xFF213B30)],
  );
  // Subtle shafts; the scene is overcast, so they must not read as triangles.
  _shade(
    canvas,
    _poly([(150, 236), (226, 214), (352, 512), (276, 530)]),
    const Offset(200, 220),
    const Offset(330, 540),
    const [Color(0x10EDF3D6), Color(0x00EDF3D6)],
  );
}

void _paintGardenNear(Canvas canvas) {
  final pool = Path()
    ..moveTo(232, 424)
    ..cubicTo(313, 454, 231, 478, 315, 502)
    ..cubicTo(366, 529, 402, 518, 480, 520)
    ..lineTo(480, 672)
    ..lineTo(0, 672)
    ..cubicTo(88, 585, 81, 562, 143, 528)
    ..cubicTo(205, 491, 231, 475, 185, 444)
    ..close();
  _shade(
    canvas,
    pool,
    const Offset(190, 424),
    const Offset(310, 672),
    const [Color(0xFF6C856A), Color(0xFF567562), Color(0xFF2C493E)],
    const [0, .44, 1],
  );
  for (final (coords, body, edge) in <(List<_XY>, Color, Color)>[
    (
      [(211, 457), (245, 449), (273, 454), (271, 465), (225, 470)],
      const Color(0xFF465F50),
      const Color(0xFF98AB86),
    ),
    (
      [(151, 503), (205, 489), (257, 497), (248, 509), (188, 520)],
      const Color(0xFF476052),
      const Color(0xFF8FA482),
    ),
    (
      [(185, 551), (258, 530), (319, 541), (303, 556), (226, 569)],
      const Color(0xFF425D50),
      const Color(0xFF81997A),
    ),
    (
      [(231, 612), (329, 585), (401, 599), (393, 620), (286, 640)],
      const Color(0xFF355349),
      const Color(0xFF759075),
    ),
  ]) {
    _fill(canvas, _poly(coords), body);
    _stroke(canvas, coords[0], coords[1], edge, 1.65);
  }
  for (final (x, y, width) in <(double, double, double)>[
    (244, 476, 38),
    (286, 508, 52),
    (328, 548, 46),
    (368, 604, 58),
  ]) {
    _stroke(canvas, (x, y), (x + width, y - 2), const Color(0x33D8E7C8), 1.1);
  }
  _branch(
    canvas,
    [(481, 52), (443, 82), (398, 105), (360, 120), (319, 123)],
    [
      ((443, 82), (425, 29), 17),
      ((447, 80), (478, 142), 18),
      ((418, 95), (394, 46), 12),
      ((415, 97), (431, 162), 16),
      ((390, 108), (357, 69), 11),
      ((384, 111), (386, 168), 13),
      ((366, 117), (319, 94), 10),
      ((352, 121), (338, 166), 10),
      ((331, 123), (286, 119), 10),
    ],
    const Color(0xFF1F3A31),
    const Color(0x8C6F8E62),
    width: 3,
  );
  for (final (x, y, width) in <(double, double, double)>[
    (262, 470, 42),
    (306, 501, 56),
    (236, 548, 52),
    (348, 574, 66),
    (286, 625, 80),
  ]) {
    final ripple = Path()
      ..moveTo(x - width / 2, y)
      ..quadraticBezierTo(x, y - 4, x + width / 2, y);
    canvas.drawPath(
      ripple,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x2ED8E7C8),
    );
  }
  _branch(
    canvas,
    [(-3, 624), (35, 570), (70, 512), (88, 469)],
    [
      ((35, 570), (1, 513), 19),
      ((35, 570), (112, 581), 18),
      ((58, 534), (21, 470), 16),
      ((57, 535), (124, 534), 16),
      ((77, 496), (63, 425), 13),
      ((77, 498), (140, 470), 12),
      ((88, 469), (109, 421), 10),
    ],
    const Color(0xFF1B382E),
    const Color(0xAA7D996E),
    width: 3.2,
  );
  _shade(
    canvas,
    _poly([(0, 610), (160, 586), (330, 640), (480, 620), (480, 672), (0, 672)]),
    const Offset(0, 600),
    const Offset(0, 672),
    const [Color(0x00122A22), Color(0x66122A22)],
  );
}

// Night: a small moon, quiet stars and three violet ridge planes.
void _paintNightFar(Canvas canvas) {
  final far = Path()
    ..moveTo(0, 399)
    ..lineTo(68, 367)
    ..lineTo(133, 388)
    ..lineTo(198, 426)
    ..lineTo(241, 411)
    ..lineTo(314, 359)
    ..lineTo(374, 373)
    ..lineTo(420, 401)
    ..lineTo(480, 390)
    ..lineTo(480, 672)
    ..lineTo(0, 672)
    ..close();
  _shade(canvas, far, const Offset(0, 345), const Offset(0, 525), const [
    Color(0xFF4A415C),
    Color(0xFF3A334B),
  ]);
  final middle = Path()
    ..moveTo(0, 483)
    ..cubicTo(79, 448, 133, 416, 209, 458)
    ..cubicTo(323, 523, 383, 454, 480, 439)
    ..lineTo(480, 672)
    ..lineTo(0, 672)
    ..close();
  _fill(canvas, middle, const Color(0xFF3F354F));
  final near = Path()
    ..moveTo(0, 506)
    ..cubicTo(126, 512, 157, 566, 258, 555)
    ..cubicTo(372, 531, 397, 511, 480, 529)
    ..lineTo(480, 672)
    ..lineTo(0, 672)
    ..close();
  _shade(canvas, near, const Offset(0, 507), const Offset(0, 672), const [
    Color(0xFF302A44),
    Color(0xFF262139),
  ]);
  _shade(
    canvas,
    _poly([(0, 440), (190, 450), (480, 432), (480, 475), (0, 492)]),
    const Offset(0, 440),
    const Offset(0, 492),
    const [Color(0x1F9C92B8), Color(0x009C92B8)],
  );
}

void _paintNightNear(Canvas canvas) {
  _shade(
    canvas,
    _poly([(0, 560), (150, 548), (330, 578), (480, 552), (480, 672), (0, 672)]),
    const Offset(0, 555),
    const Offset(0, 672),
    const [Color(0xFF211C32), Color(0xFF100E1B)],
  );
}
