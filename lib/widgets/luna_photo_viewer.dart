import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:foryou/widgets/liquid_glass_surface.dart';
import 'package:foryou/widgets/luna_cover_file_image.dart';
import 'package:foryou/widgets/luna_photo_actions.dart';

Future<void> showLunaPhotoViewer(
  BuildContext context,
  String path,
  Object heroTag, {
  required Widget thumbnail,
}) {
  final reducedMotion = MediaQuery.disableAnimationsOf(context);
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: reducedMotion
          ? Duration.zero
          : const Duration(milliseconds: 300),
      reverseTransitionDuration: reducedMotion
          ? Duration.zero
          : const Duration(milliseconds: 230),
      pageBuilder: (context, animation, _) => FadeTransition(
        opacity: animation.drive(CurveTween(curve: Curves.easeOutCubic)),
        child: ColoredBox(
          color: Colors.black,
          child: SafeArea(
            child: _PhotoViewer(
              path: path,
              heroTag: heroTag,
              thumbnail: thumbnail,
            ),
          ),
        ),
      ),
    ),
  );
}

class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({
    required this.path,
    required this.heroTag,
    required this.thumbnail,
  });
  final String path;
  final Object heroTag;
  final Widget thumbnail;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer>
    with SingleTickerProviderStateMixin {
  static const double _maxZoom = 4;
  final TransformationController _transform = TransformationController();
  late final AnimationController _zoom;
  Animation<Matrix4>? _matrix;
  TapDownDetails? _tap;

  @override
  void initState() {
    super.initState();
    _zoom =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 210),
        )..addListener(() {
          if (_matrix case final matrix?) _transform.value = matrix.value;
        });
  }

  void _toggleZoom() {
    final point = _tap?.localPosition;
    if (point == null) return;
    final zoomIn = _transform.value.getMaxScaleOnAxis() < 1.01;
    const scale = 2.5;
    final end = Matrix4.identity();
    if (zoomIn) {
      end.setTranslationRaw(
        -point.dx * (scale - 1),
        -point.dy * (scale - 1),
        0,
      );
      end.scaleByDouble(scale, scale, 1, 1);
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _transform.value = end;
      return;
    }
    _matrix = Matrix4Tween(
      begin: _transform.value,
      end: end,
    ).animate(_zoom.drive(CurveTween(curve: Curves.easeOutCubic)));
    unawaited(_zoom.forward(from: 0));
  }

  @override
  void dispose() {
    _zoom.dispose();
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTapDown: (details) => _tap = details,
            onDoubleTap: _toggleZoom,
            child: InteractiveViewer(
              transformationController: _transform,
              onInteractionStart: (_) => _zoom.stop(),
              maxScale: _maxZoom,
              child: Center(
                child: LunaPhotoActions(
                  path: widget.path,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 900),
                    child: HeroMode(
                      enabled: !MediaQuery.disableAnimationsOf(context),
                      child: Hero(
                        tag: widget.heroTag,
                        createRectTween: (begin, end) =>
                            MaterialRectCenterArcTween(begin: begin, end: end),
                        flightShuttleBuilder: (_, _, direction, _, to) =>
                            direction == HeroFlightDirection.push
                            ? widget.thumbnail
                            : (to.widget as Hero).child,
                        // Keep the original's image stream alive while the
                        // thumbnail flies; it may decode during the flight.
                        placeholderBuilder: (_, size, child) =>
                            SizedBox.fromSize(
                              size: size,
                              child: Offstage(child: child),
                            ),
                        // Reserve the destination before the first decoded
                        // frame. A loose Image would start at Size.zero and
                        // Hero would fly the thumbnail down to a point.
                        child: SizedBox.expand(
                          child: RepaintBoundary(
                            child: Image(
                              image: LunaOriginalFileImage(File(widget.path)),
                              fit: BoxFit.contain,
                              frameBuilder: (_, child, frame, sync) =>
                                  frame != null || sync
                                  ? child
                                  : const Center(
                                      child: CircularProgressIndicator(),
                                    ),
                              errorBuilder: (_, _, _) => Center(
                                child: Semantics(
                                  liveRegion: true,
                                  child: const Text(
                                    '无法加载原图',
                                    style: TextStyle(color: Colors.white),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          right: 12,
          top: 8,
          child: LiquidGlassCircleButton(
            size: 46,
            rimIntensity: .62,
            semanticsLabel: '关闭图片',
            onTap: () => Navigator.of(context).pop(),
            child: const CustomPaint(
              size: Size.square(18),
              painter: _CloseGlyph(),
            ),
          ),
        ),
      ],
    );
  }
}

class _CloseGlyph extends CustomPainter {
  const _CloseGlyph();

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    final start = size.width * .24;
    final end = size.width * .76;
    canvas.drawLine(Offset(start, start), Offset(end, end), stroke);
    canvas.drawLine(Offset(start, end), Offset(end, start), stroke);
  }

  @override
  bool shouldRepaint(covariant _CloseGlyph oldDelegate) => false;
}
