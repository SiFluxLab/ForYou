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
    if (outgoing > 0) _paintScene(canvas, blend.from, outgoing, opacity);
    if (incoming > 0) _paintScene(canvas, blend.to, incoming, opacity);
    canvas.restore();
  }

  void _paintScene(
    Canvas canvas,
    ForYouWeatherKind kind,
    double alpha,
    double opacity,
  ) {
    _imagePaint.color = const Color(0xFFFFFFFF).withValues(alpha: alpha);
    final textures = state._textures!;
    textures.backdrops[kind.index].paint(canvas, _artboard, _imagePaint);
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

/// Pre-rendered into small shared images once for all mounted scenes. Picture
/// fallback covers platforms where raster images cannot be created synchronously.
class _WeatherTexture {
  _WeatherTexture(
    double width,
    double height,
    void Function(Canvas) draw, {
    double resolution = 1,
  }) : logicalSize = Size(width, height) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(resolution);
    draw(canvas);
    final recording = recorder.endRecording();
    try {
      final widthPx = (width * resolution).round();
      final heightPx = (height * resolution).round();
      _image = recording.toImageSync(widthPx, heightPx);
      _source = Rect.fromLTWH(0, 0, widthPx.toDouble(), heightPx.toDouble());
      recording.dispose();
    } on UnsupportedError {
      _picture = recording;
      _pictureScale = resolution;
    }
  }

  final Size logicalSize;
  ui.Image? _image;
  late final Rect _source;
  ui.Picture? _picture;
  double _pictureScale = 1;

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
    canvas.scale(
      dst.width / (logicalSize.width * _pictureScale),
      dst.height / (logicalSize.height * _pictureScale),
    );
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
    : backdrops = [
        for (final draw in [
          _paintStudy,
          _paintCoast,
          _paintGarden,
          _paintNight,
        ])
          _WeatherTexture(480, 672, draw, resolution: .75),
      ],
      mist = _WeatherTexture(224, 52, _paintMist),
      cloud = _WeatherTexture(242, 82, _paintCloud),
      leaves = _WeatherTexture(174, 218, _paintLeafShadow);

  static _WeatherTextures? _shared;
  int _owners = 0;
  final List<_WeatherTexture> backdrops;
  final _WeatherTexture mist;
  final _WeatherTexture cloud;
  final _WeatherTexture leaves;

  static _WeatherTextures acquire() {
    final textures = _shared ??= _WeatherTextures();
    textures._owners++;
    return textures;
  }

  void release() {
    if (--_owners > 0) return;
    _shared = null;
    for (final texture in [...backdrops, mist, cloud, leaves]) {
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
        159 + drift * 198,
        104 + math.sin(time * .12) * 10,
        421,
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

void _speckle(Canvas c, int seed, int count, Color color) {
  final rng = math.Random(seed);
  final points = Float32List(count * 2);
  for (var i = 0; i < points.length; i += 2) {
    points[i] = rng.nextDouble() * 480;
    points[i + 1] = rng.nextDouble() * 672;
  }
  c.drawRawPoints(
    ui.PointMode.points,
    points,
    Paint()
      ..color = color
      ..strokeWidth = 1.4,
  );
}

void _paintStudy(Canvas c) {
  _base(
    c,
    const [
      Color(0xFF352432),
      Color(0xFF644034),
      Color(0xFF3B2930),
      Color(0xFF221A24),
    ],
    const [0, .34, .70, 1],
  );
  _glow(c, const Rect.fromLTWH(-140, -113, 590, 649), const Color(0xA9A75E3B));
  _glow(c, const Rect.fromLTWH(51, 185, 509, 516), const Color(0x427B4635));
  // Recessed panes and a wide sill crop off the top-left instead of outlining
  // the entire wallpaper. Off-axis shafts lead away from the readable center.
  final casing = _poly([(-20, 42), (127, 24), (143, 237), (-20, 269)]);
  _fill(c, casing, const Color(0xFF433039));
  final glass = _poly([(-20, 56), (113, 40), (127, 223), (-20, 254)]);
  c.drawPath(
    glass,
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(30, 39),
        const Offset(130, 239),
        const [Color(0xFFC38962), Color(0xFFFBCE91), Color(0xFFAC6F51)],
        const [0, .52, 1],
      ),
  );
  _stroke(c, (57, 48), (71, 236), const Color(0xFF69453B), 8);
  _stroke(c, (-13, 144), (119, 124), const Color(0xFF68463D), 9);
  _stroke(c, (-14, 150), (120, 130), const Color(0xD6DFA474), 1.4);
  _stroke(c, (-11, 253), (135, 225), const Color(0xFF4A3030), 8);
  _stroke(c, (-12, 248), (134, 221), const Color(0xBCDEA176), 1.5);
  for (final (nodes, alpha) in <(List<_XY>, int)>[
    ([(2, 79), (111, 51), (491, 487), (480, 656)], 84),
    ([(75, 135), (119, 126), (479, 497), (369, 510)], 73),
    ([(-12, 159), (67, 144), (429, 579), (328, 577)], 54),
    ([(-13, 211), (63, 206), (354, 585), (254, 563)], 42),
  ]) {
    final amber = Color.fromARGB(alpha, 255, 188, 113);
    c.drawPath(
      _poly(nodes),
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(43, 109),
          const Offset(409, 539),
          [
            amber,
            amber.withValues(alpha: amber.a * .44),
            amber.withValues(alpha: 0),
          ],
          const [0, .45, 1],
        ),
    );
  }
  final desk = _poly([(0, 600), (159, 617), (480, 585), (480, 672), (0, 672)]);
  c.drawPath(
    desk,
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 580),
        const Offset(0, 672),
        const [Color(0xD64B3130), Color(0xFF201923)],
      ),
  );
  _stroke(c, (143, 616), (480, 584), const Color(0x417F5543), 1.15);
  // Narrow stack of books on the far right, below content.
  _fill(
    c,
    _poly([(345, 598), (422, 583), (469, 586), (389, 603)]),
    const Color(0xFF6D4843),
  );
  _fill(
    c,
    _poly([
      (345, 598),
      (389, 603),
      (469, 586),
      (469, 594),
      (390, 612),
      (344, 608),
    ]),
    const Color(0xFF3D2830),
  );
  _stroke(c, (390, 605), (464, 589), const Color(0x8AB28068), 1.7);
  _speckle(c, 136, 2000, const Color(0x11FFD09B));
}

void _paintCoast(Canvas c) {
  _base(
    c,
    const [
      Color(0xFF233952),
      Color(0xFF52718C),
      Color(0xFF7699A9),
      Color(0xFF2C5269),
      Color(0xFF152C42),
    ],
    const [0, .34, .557, .74, 1],
  );
  _glow(c, const Rect.fromLTWH(-52, 48, 525, 504), const Color(0x52B9CBDC));
  _glow(c, const Rect.fromLTWH(63, 310, 340, 245), const Color(0x88BAD9DE));
  // Three headlands at different scales and horizons. The shore is low and
  // horizontal, distinct from the enclosed and diagonal book-room perspective.
  final far = _poly([
    (160, 371),
    (233, 352),
    (279, 341),
    (301, 345),
    (326, 333),
    (346, 323),
    (365, 321),
    (384, 310),
    (412, 311),
    (437, 293),
    (480, 286),
    (480, 383),
    (160, 383),
  ]);
  final middle = _poly([
    (287, 378),
    (339, 364),
    (373, 361),
    (392, 352),
    (406, 348),
    (422, 333),
    (436, 330),
    (459, 308),
    (480, 305),
    (480, 390),
    (316, 390),
  ]);
  c.drawPath(
    far,
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 302),
        const Offset(0, 381),
        const [Color(0xBC3C607B), Color(0xA0759DB0)],
      ),
  );
  _fill(c, middle, const Color(0xB643687F));
  _fill(
    c,
    _poly([
      (0, 338),
      (23, 347),
      (39, 361),
      (70, 369),
      (139, 383),
      (81, 393),
      (0, 396),
    ]),
    const Color(0xA2497186),
  );
  _glow(c, const Rect.fromLTWH(-24, 354, 535, 61), const Color(0x86ABC9CF));
  _stroke(c, (88, 385), (381, 385), const Color(0x776E9DAB), .9);
  final random = math.Random(44);
  for (var i = 0; i < 67; i++) {
    final d = random.nextDouble();
    final y = 397 + d * d * 189;
    final x = random.nextDouble() * 489 - 9;
    _stroke(
      c,
      (x, y),
      (x + (3 + d * 31) * random.nextDouble(), y),
      Color.fromARGB(i % 3 == 0 ? 34 : 19, 190, 218, 228),
      .9 + d,
    );
  }
  _fill(
    c,
    _poly([
      (0, 613),
      (25, 602),
      (42, 609),
      (59, 627),
      (91, 635),
      (114, 650),
      (183, 663),
      (258, 672),
      (0, 672),
    ]),
    const Color(0xFF1E354B),
  );
  _speckle(c, 672, 1900, const Color(0x1199BECF));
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
    const [
      Color(0xFF213D38),
      Color(0xFF415C49),
      Color(0xFF3D5845),
      Color(0xFF1A342F),
    ],
    const [0, .36, .63, 1],
  );
  _glow(c, const Rect.fromLTWH(-98, 97, 568, 562), const Color(0x8990A36A));
  _glow(c, const Rect.fromLTWH(153, 113, 391, 404), const Color(0x546F9473));
  // Offset, broken stone steps and a damp pool under the leaves.
  _fill(
    c,
    _poly([(0, 563), (137, 541), (267, 567), (480, 616), (480, 672), (0, 672)]),
    const Color(0xB52C4238),
  );
  _glow(c, const Rect.fromLTWH(39, 526, 361, 154), const Color(0x6C99AB79));
  for (final (coords, body, edge) in <(List<_XY>, Color, Color)>[
    (
      [(105, 545), (192, 530), (235, 542), (203, 553), (128, 560)],
      const Color(0xFF5C725B),
      const Color(0xAF8A9B79),
    ),
    (
      [(128, 584), (229, 562), (283, 572), (293, 583), (251, 598), (159, 601)],
      const Color(0xFF516854),
      const Color(0xA58BA47C),
    ),
    (
      [(228, 635), (339, 605), (400, 616), (425, 635), (366, 656), (258, 654)],
      const Color(0xFF425B4E),
      const Color(0x9E809F74),
    ),
  ]) {
    _fill(c, _poly(coords), body);
    _stroke(c, coords[0], coords[1], edge, 1.2);
  }
  _branch(
    c,
    [(481, 8), (443, 48), (398, 77), (360, 95), (322, 106)],
    [
      ((443, 48), (425, -12), 17),
      ((447, 45), (478, 107), 18),
      ((418, 63), (395, 13), 12),
      ((415, 66), (431, 135), 16),
      ((390, 81), (357, 44), 11),
      ((384, 84), (386, 143), 13),
      ((366, 93), (319, 70), 10),
      ((352, 97), (338, 144), 10),
      ((331, 104), (286, 103), 10),
    ],
    const Color(0xFF20352D),
    const Color(0x85769967),
    width: 3,
  );
  _branch(
    c,
    [(-3, 666), (35, 598), (68, 562), (88, 513)],
    [
      ((35, 598), (1, 540), 17),
      ((35, 598), (104, 604), 14),
      ((58, 574), (35, 515), 15),
      ((57, 574), (126, 570), 15),
      ((77, 544), (64, 478), 12),
      ((77, 544), (137, 520), 11),
      ((88, 515), (109, 469), 10),
    ],
    const Color(0xFF1E392E),
    const Color(0x96697E58),
    width: 2.8,
  );
  _speckle(c, 734, 3100, const Color(0x159AB384));
}

void _paintNight(Canvas c) {
  _base(
    c,
    const [
      Color(0xFF25253D),
      Color(0xFF3A3253),
      Color(0xFF5D465F),
      Color(0xFF30263F),
      Color(0xFF211E33),
    ],
    const [0, .32, .665, .85, 1],
  );
  _glow(c, const Rect.fromLTWH(116, -10, 410, 390), const Color(0x557A6D9A));
  _glow(c, const Rect.fromLTWH(-26, 324, 513, 244), const Color(0x63AD738D));
  final random = math.Random(81);
  for (var i = 0; i < 32; i++) {
    c.drawCircle(
      Offset(20 + random.nextDouble() * 452, 22 + random.nextDouble() * 227),
      .40 + random.nextDouble() * .96,
      Paint()..color = Color.fromARGB(39 + random.nextInt(87), 226, 218, 234),
    );
  }
  _glow(c, const Rect.fromLTWH(209, 39, 258, 221), const Color(0x79D6B2C7));
  _glow(c, const Rect.fromLTWH(271, 88, 135, 132), const Color(0x58F1CCD5));
  const moon = Rect.fromLTWH(306.5, 118, 63, 60);
  c.drawOval(
    moon,
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(323, 123),
        const Offset(363, 178),
        const [Color(0xFFFFECD9), Color(0xFFDBC0CF)],
      ),
  );
  _glow(c, const Rect.fromLTWH(313, 137, 32, 30), const Color(0x3A977F9F));
  _glow(c, const Rect.fromLTWH(331, 124, 26, 31), const Color(0x27B894AC));
  final ridge = Path()
    ..moveTo(0, 508)
    ..cubicTo(94, 548, 169, 525, 238, 484)
    ..cubicTo(304, 446, 385, 443, 480, 470)
    ..lineTo(480, 672)
    ..lineTo(0, 672)
    ..close();
  _fill(c, ridge, const Color(0x9B4C3B56));
  final nearRidge = Path()
    ..moveTo(0, 538)
    ..cubicTo(82, 484, 174, 563, 276, 563)
    ..cubicTo(356, 559, 420, 523, 480, 521)
    ..lineTo(480, 672)
    ..lineTo(0, 672)
    ..close();
  c.drawPath(
    nearRidge,
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 515),
        const Offset(0, 672),
        const [Color(0xAA352D49), Color(0xFF211D30)],
      ),
  );
  _speckle(c, 931, 1800, const Color(0x12CAA7CC));
}

void _paintMist(Canvas c) {
  for (final (rect, color) in <(Rect, Color)>[
    (const Rect.fromLTWH(0, 2, 224, 49), const Color(0x93B6D1D8)),
    (const Rect.fromLTWH(9, 15, 151, 22), const Color(0x72CBDDE1)),
    (const Rect.fromLTWH(66, 22, 151, 21), const Color(0x63BFD6DF)),
    (const Rect.fromLTWH(100, 8, 118, 20), const Color(0x3CABC3D2)),
  ]) {
    _glow(c, rect, color);
  }
}

void _paintCloud(Canvas c) {
  for (final (rect, color) in <(Rect, Color)>[
    (const Rect.fromLTWH(0, 16, 242, 65), const Color(0xCD3C3554)),
    (const Rect.fromLTWH(54, 2, 135, 65), const Color(0xD94B3C5E)),
    (const Rect.fromLTWH(10, 23, 150, 47), const Color(0xAC514360)),
    (const Rect.fromLTWH(103, 26, 137, 37), const Color(0xD9504263)),
    (const Rect.fromLTWH(36, 16, 161, 17), const Color(0x5D98849E)),
    (const Rect.fromLTWH(19, 44, 219, 21), const Color(0x685F4F70)),
  ]) {
    _glow(c, rect, color);
  }
}

void _paintLeafShadow(Canvas c) {
  // Bake both the soft edges and the twig, so no frame has a blur filter.
  c.saveLayer(
    const Rect.fromLTWH(0, 0, 174, 218),
    Paint()..imageFilter = ui.ImageFilter.blur(sigmaX: 2.7, sigmaY: 2.7),
  );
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
    const Color(0x98243427),
    const Color(0x00000000),
    width: 5,
  );
  c.restore();
}
