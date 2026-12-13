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
class ForYouWeatherScene extends StatefulWidget {
  /// Unrelated widget tests can quiesce periodic repainting without changing
  /// accessibility or deck drag behavior. Set before mounting the scene.
  @visibleForTesting
  static bool debugDisableAutomaticMotion = false;

  /// Backdrop raster residency (excludes the three small effect sprites).
  @visibleForTesting
  static ({int entries, int pixels, int mostRecentWidth, int mostRecentHeight})
  get debugBackdropCache =>
      _WeatherTextures._shared?.debugBackdropCache ??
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
  _WeatherTextures? _textures;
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
      _textures ??= _WeatherTextures.acquire();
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
    _textures?.release();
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

class _WeatherPainter extends CustomPainter {
  _WeatherPainter(this.state, this.config) : super(repaint: state._repaint);

  final _ForYouWeatherSceneState state;
  final ForYouWeatherScene config;
  final _imagePaint = Paint()..filterQuality = FilterQuality.low;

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
    final blend = _blend();
    final t = blend.from == blend.to ? 0.0 : _unit(blend.progress);
    final incoming = opacity * t;
    // Two source-over images, no fullscreen saveLayer. Pre-compensate the
    // outgoing alpha so total wallpaper coverage is invariant during scrubs.
    final outgoing = t == 1 ? 0.0 : opacity * (1 - t) / (1 - incoming);
    canvas.save();
    // Keep landmarks within the viewport rather than cropping a static image.
    canvas.scale(size.width / _artboard.width, size.height / _artboard.height);
    canvas.clipRect(_artboard, doAntiAlias: false);
    final raster = _WeatherTextures.rasterSize(size, state._devicePixelRatio);
    if (outgoing > 0) {
      _paintScene(canvas, blend.from, raster, outgoing, opacity);
    }
    if (incoming > 0) _paintScene(canvas, blend.to, raster, incoming, opacity);
    canvas.restore();
  }

  void _paintScene(
    Canvas canvas,
    ForYouWeatherKind kind,
    (int, int) raster,
    double alpha,
    double opacity,
  ) {
    _imagePaint.color = const Color(0xFFFFFFFF).withValues(alpha: alpha);
    final textures = state._textures!;
    textures.backdrop(kind, raster).paint(canvas, _artboard, _imagePaint);
    // At full coverage the outgoing texture remains opaque while fading in the
    // incoming one; its effect is attenuated by the incoming opaque texture.
    // For overlay mode diminish weather independently to be gentler than art.
    state._effects!.paint(
      canvas,
      textures,
      kind,
      state._seconds,
      alpha * (config.chat ? .45 : .65 + .35 * opacity),
      config.chat,
    );
  }

  @override
  bool shouldRepaint(covariant _WeatherPainter oldDelegate) => true;
}

/// Cached raster art, with a picture fallback for renderers without toImageSync.
class _WeatherTexture {
  _WeatherTexture(
    double width,
    double height,
    void Function(Canvas) draw, {
    (int, int)? raster,
  }) {
    final (widthPx, heightPx) = raster ?? (width.round(), height.round());
    _source = Rect.fromLTWH(0, 0, widthPx.toDouble(), heightPx.toDouble());
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder)..scale(widthPx / width, heightPx / height));
    final recording = recorder.endRecording();
    try {
      _image = recording.toImageSync(widthPx, heightPx);
      recording.dispose();
    } on UnsupportedError {
      _picture = recording;
    }
  }

  ui.Image? _image;
  late final Rect _source;
  ui.Picture? _picture;

  void paint(Canvas canvas, Rect dst, Paint paint) {
    final image = _image;
    if (image != null) {
      canvas.drawImageRect(image, _source, dst, paint);
      return;
    }
    // Only the fallback needs a layer to apply texture opacity once.
    if (paint.color.a < 1) canvas.saveLayer(dst, paint);
    canvas.save();
    canvas.translate(dst.left, dst.top);
    canvas.scale(dst.width / _source.width, dst.height / _source.height);
    canvas.drawPicture(_picture!);
    canvas.restore();
    if (paint.color.a < 1) canvas.restore();
  }

  void dispose() {
    _image?.dispose();
    _picture?.dispose();
  }
}

class _WeatherTextures {
  _WeatherTextures()
    : mist = _WeatherTexture(224, 52, _paintMist, raster: (672, 156)),
      cloud = _WeatherTexture(242, 82, _paintCloud, raster: (726, 246)),
      leaves = _WeatherTexture(174, 218, _paintLeafShadow, raster: (522, 654));

  static _WeatherTextures? _shared;
  static const _maxPixels = 8 * 1024 * 1024; // 32 MiB at RGBA8.
  static const _maxEntries = 8;
  static const _maxEdge = 2304;
  static const _bucket = 64;
  static const _art = [_paintStudy, _paintCoast, _paintGarden, _paintNight];
  int _owners = 0;
  int _pixels = 0;
  final _backdrops = <(ForYouWeatherKind, (int, int)), _WeatherTexture>{};
  final _WeatherTexture mist;
  final _WeatherTexture cloud;
  final _WeatherTexture leaves;

  static (int, int) rasterSize(Size size, double dpr) {
    final scale = dpr.isFinite && dpr > 0 ? dpr : 1.0;
    final longest = size.longestSide;
    // Snap up to absorb small layout changes; preserve a pair of entries for
    // swiping even on large square displays (the worst case for area).
    final cap = math.min(
      scale,
      math.min(_maxEdge, 2048 / math.sqrt(size.shortestSide / longest)) /
          longest,
    );
    int bucket(double extent) =>
        math.max(1, (extent * cap / _bucket).ceil()) * _bucket;
    var width = bucket(size.width);
    var height = bucket(size.height);
    while (width * height > _maxPixels ~/ 2) {
      if (width > height) {
        width -= _bucket;
      } else {
        height -= _bucket;
      }
    }
    return (width, height);
  }

  _WeatherTexture backdrop(ForYouWeatherKind kind, (int, int) size) {
    final key = (kind, size);
    final hit = _backdrops.remove(key);
    if (hit != null) return _backdrops[key] = hit;
    final (width, height) = size;
    final pixels = width * height;
    while (_pixels + pixels > _maxPixels || _backdrops.length >= _maxEntries) {
      final oldest = _backdrops.keys.first;
      _backdrops.remove(oldest)!.dispose();
      _pixels -= oldest.$2.$1 * oldest.$2.$2;
    }
    final texture = _WeatherTexture(_artboard.width, _artboard.height, (c) {
      _art[kind.index](c);
      _paintLegibility(c, kind);
    }, raster: size);
    _pixels += pixels;
    return _backdrops[key] = texture;
  }

  ({int entries, int pixels, int mostRecentWidth, int mostRecentHeight})
  get debugBackdropCache {
    final (width, height) = _backdrops.isEmpty
        ? (0, 0)
        : _backdrops.keys.last.$2;
    return (
      entries: _backdrops.length,
      pixels: _pixels,
      mostRecentWidth: width,
      mostRecentHeight: height,
    );
  }

  static _WeatherTextures acquire() {
    final textures = _shared ??= _WeatherTextures();
    textures._owners++;
    return textures;
  }

  void release() {
    if (--_owners > 0) return;
    _shared = null;
    for (final texture in [..._backdrops.values, mist, cloud, leaves]) {
      texture.dispose();
    }
  }
}

class _Effects {
  final _dust = Float32List(12);
  final _silverDust = Float32List(6);
  final _rain = Float32List(124);
  final _farRain = Float32List(76);
  final _water = Float32List(52);
  final _smallWater = Float32List(28);
  final _dustSeeds = _particles(19, 9);
  final _rainSeeds = _particles(63, 50);
  final _waterSeeds = _particles(87, 20);
  final _paint = Paint();
  final _sprite = Paint()..filterQuality = FilterQuality.low;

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

  void paint(
    Canvas canvas,
    _WeatherTextures textures,
    ForYouWeatherKind kind,
    double time,
    double alpha,
    bool chat,
  ) {
    switch (kind) {
      case ForYouWeatherKind.study:
        _study(canvas, time, alpha, chat);
      case ForYouWeatherKind.coast:
        _coast(canvas, textures, time, alpha, chat);
      case ForYouWeatherKind.rainGarden:
        _garden(canvas, textures, time, alpha, chat);
      case ForYouWeatherKind.nightLetter:
        _night(canvas, textures, time, alpha, chat);
    }
  }

  void _study(Canvas canvas, double time, double alpha, bool chat) {
    final points = chat ? _silverDust : _dust;
    for (var i = 0; i < points.length ~/ 2; i++) {
      final s = _dustSeeds[i];
      final t = time * (.21 + s.s * .12);
      final x = 81 + s.x * 241 + math.sin(t + s.y * 6) * (11 + s.s * 9);
      points[i * 2] = x;
      points[i * 2 + 1] = 76 + x * .99 + s.y * 68 + math.cos(t) * 17;
    }
    _points(
      canvas,
      points,
      ui.PointMode.points,
      const Color(0xFFFFDC9B),
      alpha * .50,
      2.45,
    );
    if (!chat) {
      for (var i = 0; i < 3; i++) {
        final s = _dustSeeds[i + 6];
        final t = time * (.16 + s.s * .15);
        _silverDust[i * 2] = 146 + s.x * 194 + math.cos(t + i) * 13;
        _silverDust[i * 2 + 1] = 216 + s.x * 166 + math.sin(t) * 22;
      }
      _points(
        canvas,
        _silverDust,
        ui.PointMode.points,
        const Color(0xFFFFE7BB),
        alpha * .32,
        1.4,
      );
    }
  }

  void _coast(
    Canvas canvas,
    _WeatherTextures textures,
    double time,
    double alpha,
    bool chat,
  ) {
    // Air and water run on different periods. The highlights only occupy the
    // narrow face of the sea, not the foreground or the whole screen.
    _texture(
      canvas,
      textures.mist,
      Rect.fromLTWH(-108 + math.sin(time * .08) * 78, 325, 534, 77),
      alpha * .91,
    );
    _texture(
      canvas,
      textures.mist,
      Rect.fromLTWH(103 - math.sin(time * .065 + .84) * 91, 359, 478, 61),
      alpha * .62,
    );
    final p = chat ? _smallWater : _water;
    for (var i = 0; i < p.length ~/ 4; i++) {
      final seed = _waterSeeds[i];
      final phase = time * (.51 + seed.s * .65) + i * 1.7;
      final spread = 48 + seed.y * 76;
      final x = 203 + (seed.x * 2 - 1) * spread + math.sin(phase * .37) * 11;
      final y = 418 + seed.y * 111;
      final length = (3 + seed.y * 12) * (.66 + math.cos(phase) * .34);
      p[i * 4] = x - length;
      p[i * 4 + 1] = y;
      p[i * 4 + 2] = x + length;
      p[i * 4 + 3] = y;
    }
    _points(
      canvas,
      p,
      ui.PointMode.lines,
      const Color(0xFFBFDFEA),
      alpha * .28,
      1.1,
    );
  }

  void _garden(
    Canvas canvas,
    _WeatherTextures textures,
    double time,
    double alpha,
    bool chat,
  ) {
    final sway = math.sin(time * .73) * 12 + math.sin(time * .29) * 4;
    _texture(
      canvas,
      textures.leaves,
      Rect.fromLTWH(312 + sway, 33 + sway * .37, 203, 274),
      alpha * .75,
    );
    if (!chat) {
      // The soft shadow at the opposite edge is larger and moves more slowly.
      canvas.save();
      canvas.translate(150 - sway * .46, 544);
      canvas.rotate(-.27 + sway * .003);
      canvas.scale(-1, 1);
      _texture(
        canvas,
        textures.leaves,
        const Rect.fromLTWH(0, 0, 209, 195),
        alpha * .45,
      );
      canvas.restore();
    }
    _rainLines(canvas, _farRain, 0, time, alpha * .25, wide: false);
    if (!chat) {
      _rainLines(canvas, _rain, 19, time, alpha * .38, wide: true);
    }
  }

  void _rainLines(
    Canvas canvas,
    Float32List p,
    int start,
    double time,
    double alpha, {
    required bool wide,
  }) {
    for (var i = 0; i < p.length ~/ 4; i++) {
      final s = _rainSeeds[i + start];
      final y =
          ((s.y * 734 + time * ((wide ? 174 : 112) + 99 * s.s)) % 734) - 31;
      final x = s.x * 530 + y * .081 - 49;
      final length = (wide ? 9 : 5) + 13 * s.s;
      p[i * 4] = x;
      p[i * 4 + 1] = y;
      p[i * 4 + 2] = x + length * .081;
      p[i * 4 + 3] = y + length;
    }
    _points(
      canvas,
      p,
      ui.PointMode.lines,
      const Color(0xFFCFDFB8),
      alpha,
      wide ? 1.15 : .69,
    );
  }

  void _night(
    Canvas canvas,
    _WeatherTextures textures,
    double time,
    double alpha,
    bool chat,
  ) {
    // Crossing the moon rather than moving its halo reads as occlusion. Both
    // cloud bands reach an out-of-frame/off-moon position without any hard reset.
    final drift = math.sin(time * .102 - 1.18);
    _texture(
      canvas,
      textures.cloud,
      Rect.fromLTWH(
        138 + drift * 230,
        84 + math.sin(time * .12) * 10,
        390,
        101,
      ),
      alpha * .94,
    );
    _texture(
      canvas,
      textures.cloud,
      Rect.fromLTWH(-108 - math.sin(time * .076 + .41) * 108, 197, 445, 83),
      alpha * (chat ? .53 : .70),
    );
  }

  void _texture(
    Canvas canvas,
    _WeatherTexture texture,
    Rect rect,
    double alpha,
  ) {
    _sprite.color = const Color(0xFFFFFFFF).withValues(alpha: alpha);
    texture.paint(canvas, rect, _sprite);
  }

  void _points(
    Canvas canvas,
    Float32List points,
    ui.PointMode mode,
    Color color,
    double alpha,
    double width,
  ) {
    _paint
      ..color = color.withValues(alpha: alpha)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width;
    canvas.drawRawPoints(mode, points, _paint);
  }
}

const _artboard = Rect.fromLTWH(0, 0, 480, 672);

typedef _XY = (double x, double y);

Offset _offset(_XY p) => Offset(p.$1, p.$2);

Path _poly(List<_XY> nodes) {
  final path = Path()..moveTo(nodes.first.$1, nodes.first.$2);
  for (final (x, y) in nodes.skip(1)) {
    path.lineTo(x, y);
  }
  return path..close();
}

void _fill(Canvas c, Path shape, Color color) =>
    c.drawPath(shape, Paint()..color = color);

void _base(Canvas c, List<Color> colors, List<double> stops) => c.drawRect(
  _artboard,
  Paint()
    ..shader = ui.Gradient.linear(
      Offset.zero,
      const Offset(0, 672),
      colors,
      stops,
    ),
);

void _glow(Canvas canvas, Rect bounds, Color center, {double knee = .34}) {
  // Elliptical compact gradients have no live blur or filter cost.
  canvas.save();
  canvas.translate(bounds.center.dx, bounds.center.dy);
  canvas.scale(bounds.width / 2, bounds.height / 2);
  canvas.drawRect(
    const Rect.fromLTRB(-1, -1, 1, 1),
    Paint()
      ..shader = ui.Gradient.radial(
        Offset.zero,
        1,
        [
          center,
          center.withValues(alpha: center.a * .60),
          center.withValues(alpha: 0),
        ],
        [0, knee, 1],
      ),
  );
  canvas.restore();
}

void _stroke(Canvas c, _XY a, _XY b, Color color, double width) {
  c.drawLine(
    _offset(a),
    _offset(b),
    Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round,
  );
}

// Keep the wordmark and the bottom text/Dock outside the bright focal areas.
// This is baked into the opaque backdrop, not a filter over UI or wallpaper.
void _paintLegibility(Canvas c, ForYouWeatherKind kind) {
  final ink = switch (kind) {
    ForYouWeatherKind.study => const Color(0xFF201720),
    ForYouWeatherKind.coast => const Color(0xFF111F32),
    ForYouWeatherKind.rainGarden => const Color(0xFF122823),
    ForYouWeatherKind.nightLetter => const Color(0xFF161324),
  };
  _base(
    c,
    [
      ink.withValues(alpha: .72),
      ink.withValues(alpha: .62),
      ink.withValues(alpha: 0),
      ink.withValues(alpha: 0),
      ink.withValues(alpha: .42),
      ink.withValues(alpha: .75),
    ],
    const [0, .12, .25, .70, .86, 1],
  );
}

void _shade(
  Canvas c,
  Path shape,
  Offset from,
  Offset to,
  List<Color> colors, [
  List<double>? stops,
]) {
  c.drawPath(
    shape,
    Paint()..shader = ui.Gradient.linear(from, to, colors, stops),
  );
}

void _paintStudy(Canvas c) {
  _base(
    c,
    const [Color(0xFF352631), Color(0xFF724A3E), Color(0xFF3B2931)],
    const [0, .44, 1],
  );
  // Far wall and the cool return wall give the room a clear corner.
  _shade(
    c,
    _poly([(360, 0), (480, 0), (480, 604), (360, 560)]),
    const Offset(360, 0),
    const Offset(480, 0),
    const [Color(0xFF473039), Color(0xFF2D2330)],
  );
  _stroke(c, (359, 54), (359, 560), const Color(0xFF7C5245), 1.4);
  // Long sunlight shapes with visible perspective edges, not overlapping glows.
  for (final (nodes, alpha) in <(List<_XY>, int)>[
    ([(-2, 101), (116, 72), (375, 418), (329, 492)], 52),
    ([(0, 159), (124, 137), (353, 493), (270, 539)], 38),
    ([(1, 237), (137, 207), (332, 588), (213, 570)], 27),
  ]) {
    _shade(c, _poly(nodes), const Offset(48, 101), const Offset(303, 457), [
      Color.fromARGB(alpha, 250, 184, 114),
      const Color(0x00FAB872),
    ]);
  }
  // Near frame: three nested planes and a solid sill.
  _fill(
    c,
    _poly([(-20, 91), (123, 61), (144, 255), (-20, 292)]),
    const Color(0xFF33252D),
  );
  final glass = _poly([(-20, 103), (110, 75), (128, 242), (-20, 277)]);
  _shade(
    c,
    glass,
    const Offset(3, 83),
    const Offset(114, 242),
    const [Color(0xFF9A6557), Color(0xFFF0BF85), Color(0xFFC28862)],
    const [0, .61, 1],
  );
  _stroke(c, (45, 93), (58, 257), const Color(0xFF754B40), 7);
  _stroke(c, (-13, 184), (120, 155), const Color(0xFF69443D), 9);
  _stroke(c, (-12, 179), (119, 150), const Color(0xFFCB936E), 1.6);
  _fill(
    c,
    _poly([(-20, 270), (139, 236), (154, 247), (-20, 291)]),
    const Color(0xFF885747),
  );
  _stroke(c, (-9, 268), (139, 238), const Color(0xFFD59D72), 2);
  // Wide desk separates the quiet foreground from the wall; stacked books
  // stay at one outer edge so the ruler and dock have a calm center.
  _shade(
    c,
    _poly([(0, 562), (159, 583), (480, 545), (480, 672), (0, 672)]),
    const Offset(0, 550),
    const Offset(0, 672),
    const [Color(0xFF594039), Color(0xFF29202A)],
  );
  _stroke(c, (159, 582), (480, 545), const Color(0xFF8A6151), 1.4);
  for (final (y, trim, deck) in [
    (583.0, const Color(0xFF9B7966), const Color(0xFF664A4A)),
    (568.0, const Color(0xFFC08D6C), const Color(0xFF855849)),
  ]) {
    _fill(
      c,
      _poly([(365, y), (433, y - 15), (477, y - 9), (408, y + 7)]),
      deck,
    );
    _fill(
      c,
      _poly([
        (365, y),
        (408, y + 7),
        (477, y - 9),
        (477, y),
        (409, y + 16),
        (365, y + 9),
      ]),
      const Color(0xFF3B2A31),
    );
    _stroke(c, (410, y + 10), (475, y - 5), trim, 2);
  }
}

void _paintCoast(Canvas c) {
  _base(
    c,
    const [
      Color(0xFF2D415B),
      Color(0xFF436581),
      Color(0xFF87A8B6),
      Color(0xFF466F87),
      Color(0xFF1F3C54),
    ],
    const [0, .36, .55, .67, 1],
  );
  // Separate horizon from high clouds and silhouettes. Only this narrow
  // band holds the pale light; the central sky and lower sea stay quiet.
  _shade(
    c,
    _poly([(0, 368), (480, 368), (480, 672), (0, 672)]),
    const Offset(0, 368),
    const Offset(0, 659),
    const [Color(0xFF6D96A5), Color(0xFF315970), Color(0xFF20384F)],
    const [0, .59, 1],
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
  _shade(c, far, const Offset(0, 279), const Offset(0, 369), const [
    Color(0xFF4F6F87),
    Color(0xFF6891A2),
  ]);
  _fill(
    c,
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
    const Color(0xFF476B82),
  );
  _fill(
    c,
    _poly([
      (0, 326),
      (29, 344),
      (44, 360),
      (86, 369),
      (118, 380),
      (70, 389),
      (0, 387),
    ]),
    const Color(0xFF436D84),
  );
  _stroke(c, (98, 373), (262, 373), const Color(0xFF9DBCC4), 1.3);
  // Tapered bands suggest swell without fine-grain water noise.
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
    _fill(c, swell, const Color(0x427FAEBE));
  }
  _fill(
    c,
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
    const Color(0xFF20364A),
  );
  _fill(
    c,
    _poly([(0, 547), (36, 567), (47, 580), (23, 578), (0, 571)]),
    const Color(0xFF455F70),
  );
  _fill(
    c,
    _poly([
      (480, 574),
      (438, 585),
      (411, 610),
      (371, 620),
      (331, 672),
      (480, 672),
    ]),
    const Color(0xFF182D42),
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
  Canvas c,
  List<_XY> stems,
  List<(_XY, _XY, double)> leaves,
  Color body,
  Color vein, {
  double width = 2,
}) {
  for (var i = 1; i < stems.length; i++) {
    _stroke(c, stems[i - 1], stems[i], body, width);
  }
  for (final (base, tip, breadth) in leaves) {
    _fill(c, _leaf(base, tip, breadth), body);
    if (vein.a != 0) {
      final end = (
        base.$1 + (tip.$1 - base.$1) * .73,
        base.$2 + (tip.$2 - base.$2) * .73,
      );
      _stroke(c, base, end, vein, .65);
    }
  }
}

void _paintGarden(Canvas c) {
  _base(
    c,
    const [Color(0xFF223A36), Color(0xFF607A5C), Color(0xFF344D40)],
    const [0, .45, 1],
  );
  // Pale opening between two hedges; visible trunks and banks establish the
  // middle distance before the foreground foliage and stepping stones.
  final hedge = Path()
    ..moveTo(0, 202)
    ..cubicTo(110, 158, 154, 230, 129, 304)
    ..cubicTo(106, 374, 169, 406, 244, 439)
    ..cubicTo(299, 440, 346, 379, 343, 304)
    ..cubicTo(325, 207, 392, 166, 480, 182)
    ..lineTo(480, 672)
    ..lineTo(0, 672)
    ..close();
  _shade(
    c,
    hedge,
    const Offset(0, 183),
    const Offset(0, 551),
    const [Color(0xFF425F50), Color(0xFF3F5C4B), Color(0xFF284538)],
    const [0, .55, 1],
  );
  _fill(
    c,
    _poly([(33, 134), (43, 134), (55, 345), (74, 411), (44, 417), (35, 356)]),
    const Color(0xFF324B3F),
  );
  _fill(
    c,
    _poly([
      (414, 148),
      (429, 145),
      (416, 358),
      (424, 428),
      (393, 423),
      (402, 353),
    ]),
    const Color(0xFF304B40),
  );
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
    c,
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
    _fill(c, _poly(coords), body);
    _stroke(c, coords[0], coords[1], edge, 1.65);
  }
  _branch(
    c,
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
    const Color(0xA6769967),
    width: 3,
  );
  _branch(
    c,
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
}

void _paintNight(Canvas c) {
  _base(
    c,
    const [
      Color(0xFF27253F),
      Color(0xFF464260),
      Color(0xFF66526D),
      Color(0xFF302840),
    ],
    const [0, .33, .64, 1],
  );
  // A small local halo sets the disk apart without washing out the sky.
  _glow(c, const Rect.fromLTWH(266, 70, 146, 144), const Color(0x62B69EB7));
  for (final (x, y, r) in <(double, double, double)>[
    (121, 61, 1),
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
  ]) {
    c.drawCircle(Offset(x, y), r, Paint()..color = const Color(0xC4E0CDDC));
  }
  const moon = Rect.fromLTWH(306, 111, 64, 64);
  c.drawOval(
    moon,
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(321, 112),
        const Offset(357, 175),
        const [Color(0xFFFFEBD3), Color(0xFFD7BBCD)],
      ),
  );
  // Three ridges: remote cool profile, midground plum shoulder, then near
  // land in deep violet. No speckle and no bright detail under the Dock.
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
  _shade(c, far, const Offset(0, 345), const Offset(0, 525), const [
    Color(0xFF514761),
    Color(0xFF4B415B),
  ]);
  final middle = Path()
    ..moveTo(0, 483)
    ..cubicTo(79, 448, 133, 416, 209, 458)
    ..cubicTo(323, 523, 383, 454, 480, 439)
    ..lineTo(480, 672)
    ..lineTo(0, 672)
    ..close();
  _fill(c, middle, const Color(0xFF3F354F));
  final near = Path()
    ..moveTo(0, 506)
    ..cubicTo(126, 512, 157, 566, 258, 555)
    ..cubicTo(372, 531, 397, 511, 480, 529)
    ..lineTo(480, 672)
    ..lineTo(0, 672)
    ..close();
  _shade(c, near, const Offset(0, 507), const Offset(0, 672), const [
    Color(0xFF302A44),
    Color(0xFF262139),
  ]);
}

void _paintMist(Canvas c) {
  // A narrow tapered sheet with a defined crest and feathered lower face.
  final sheet = Path()
    ..moveTo(0, 27)
    ..cubicTo(53, 14, 89, 15, 117, 19)
    ..cubicTo(159, 23, 183, 15, 224, 25)
    ..cubicTo(179, 29, 165, 37, 112, 33)
    ..cubicTo(64, 29, 26, 34, 0, 27)
    ..close();
  _shade(c, sheet, const Offset(0, 15), const Offset(0, 35), const [
    Color(0x69C1D8DE),
    Color(0x00C1D8DE),
  ]);
}

void _paintCloud(Canvas c) {
  final cloud = Path()
    ..moveTo(0, 45)
    ..cubicTo(17, 43, 31, 31, 49, 32)
    ..cubicTo(63, 32, 69, 19, 84, 20)
    ..cubicTo(103, 13, 112, 31, 129, 32)
    ..cubicTo(157, 31, 163, 39, 183, 42)
    ..cubicTo(209, 42, 227, 46, 242, 48)
    ..cubicTo(212, 52, 200, 54, 166, 52)
    ..cubicTo(135, 52, 123, 63, 81, 62)
    ..cubicTo(42, 60, 33, 56, 0, 45)
    ..close();
  _shade(
    c,
    cloud,
    const Offset(0, 24),
    const Offset(0, 63),
    const [Color(0xD2685C77), Color(0xE34B425F), Color(0x40473D59)],
    const [0, .54, 1],
  );
}

void _paintLeafShadow(Canvas c) {
  _branch(
    c,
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
    const Color(0xAB233D32),
    const Color(0x656E8B68),
    width: 3,
  );
}
