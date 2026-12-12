import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:foryou/theme/foryou_role_art.dart';

/// The four stock types correspond to the existing role-art palette slots.
enum ForYouTicketStock { cotton, satin, botanical, woven }

/// An immutable, shared stock-and-ink profile for a role ticket.
@immutable
class ForYouTicketMaterial {
  const ForYouTicketMaterial._(this.stock, this.usesLightInk, this._stock);

  /// Use the same slot (including group ID namespacing) as the deck atmosphere.
  /// Woven night stock always uses light ink, even in the light app theme.
  factory ForYouTicketMaterial.forPalette(
    int paletteIndex, {
    bool dark = false,
  }) {
    RangeError.checkValidIndex(paletteIndex, _lightMaterials, 'paletteIndex');
    return (dark ? _darkMaterials : _lightMaterials)[paletteIndex];
  }

  final ForYouTicketStock stock;
  final bool usesLightInk;
  final _Stock _stock;

  Color get sky => ForYouRoleArt.skies[stock.index];
  Color get _top => usesLightInk ? _stock.darkTop : _stock.top;
  Color get _bottom => usesLightInk ? _stock.darkBottom : _stock.bottom;

  /// A conservative preview/ink contrast reference. The light sweep does not
  /// cross the preview, but allow headroom for small fibre highlights.
  Color get paperContrast => usesLightInk
      ? Color.alphaBlend(const Color(0x12FFFFFF), _top)
      : Color.alphaBlend(const Color(0x08221621), _bottom);

  static const _lightMaterials = [
    ForYouTicketMaterial._(ForYouTicketStock.cotton, false, _cotton),
    ForYouTicketMaterial._(ForYouTicketStock.satin, false, _satin),
    ForYouTicketMaterial._(ForYouTicketStock.botanical, false, _botanical),
    ForYouTicketMaterial._(ForYouTicketStock.woven, true, _woven),
  ];
  static const _darkMaterials = [
    ForYouTicketMaterial._(ForYouTicketStock.cotton, true, _cotton),
    ForYouTicketMaterial._(ForYouTicketStock.satin, true, _satin),
    ForYouTicketMaterial._(ForYouTicketStock.botanical, true, _botanical),
    ForYouTicketMaterial._(ForYouTicketStock.woven, true, _wovenDark),
  ];
}

class _Stock {
  const _Stock(
    this.top,
    this.bottom,
    this.darkTop,
    this.darkBottom,
    this.light,
    this.edgeTint,
    this.reflectance,
    this.rimWidth,
  );

  final Color top, bottom, darkTop, darkBottom;
  final Offset light;
  final Color edgeTint;
  final double reflectance, rimWidth;
}

const _cotton = _Stock(
  Color(0xFFFCEDD8),
  Color(0xFFF0D0B1),
  Color(0xFF4A3432),
  Color(0xFF2E2226),
  Offset(-.95, -.86),
  Color(0xFFFFE9C0),
  .54,
  2.25,
);
const _satin = _Stock(
  Color(0xFFF0F7F9),
  Color(0xFFC1D6E4),
  Color(0xFF314860),
  Color(0xFF223046),
  Offset(1, -.33),
  Color(0xFFD8F3FF),
  .84,
  2.45,
);
const _botanical = _Stock(
  Color(0xFFEDF0D9),
  Color(0xFFC9D8B3),
  Color(0xFF3B4D3D),
  Color(0xFF283A32),
  Offset(-.24, -.78),
  Color(0xFFEAF2BE),
  .35,
  1.65,
);
const _woven = _Stock(
  Color(0xFF4D3C5A),
  Color(0xFF302839),
  Color(0xFF4D3C5A),
  Color(0xFF302839),
  Offset(.67, 1),
  Color(0xFFFFBA87),
  .70,
  1.55,
);
const _wovenDark = _Stock(
  Color(0xFF42334F),
  Color(0xFF282130),
  Color(0xFF42334F),
  Color(0xFF282130),
  Offset(.67, 1),
  Color(0xFFFFBA87),
  .70,
  1.55,
);

/// The static face. Place it behind the existing avatar and text inside the
/// slot's cached [RepaintBoundary]. It never takes tilt or an animation.
class ForYouTicketSurfacePainter extends CustomPainter {
  const ForYouTicketSurfacePainter({
    required this.material,
    required this.seam,
  });

  final ForYouTicketMaterial material;

  /// Fractional vertical position of the ticket's original perforation seam.
  final double seam;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final shape = _TicketShape.resolve(size, seam);
    final top = material._top;
    final bottom = material._bottom;
    final ink = material.sky;
    final tint = material._stock.edgeTint;
    final dark = material.usesLightInk;
    final rect = shape.rect;
    final center = rect.center;
    final light = material._stock.light;
    final vector = Offset(center.dx * light.dx, center.dy * light.dy);
    final brush = Paint();

    canvas.drawShadow(shape.outline, const Color(0x9F24121B), 6, false);
    canvas.drawPath(
      shape.outline,
      brush
        ..shader = ui.Gradient.linear(
          center + vector,
          center - vector,
          [top, Color.lerp(top, bottom, .57)!, bottom],
          [0, .56, 1],
        ),
    );

    canvas.save();
    canvas.clipPath(shape.outline);
    if (material.stock == ForYouTicketStock.satin) {
      // A soft reflection in the portrait window, never in the preview panel.
      final shoulder = Rect.fromLTRB(0, 0, size.width, shape.y);
      canvas.drawRect(
        shoulder,
        brush
          ..shader = const LinearGradient(
            begin: Alignment(.35, -1),
            end: Alignment(-.60, 1),
            colors: [Color(0x00F2FDFF), Color(0x28F2FDFF), Color(0x00F2FDFF)],
            stops: [.08, .37, .82],
          ).createShader(shoulder),
      );
    }

    brush
      ..shader = null
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    _paintGrain(canvas, shape, brush);
    _paintImpression(canvas, shape, brush);

    canvas.drawPath(
      shape.outline,
      brush
        ..strokeWidth = 1.9
        ..color = tint.withValues(alpha: dark ? .19 : .52),
    );
    canvas.drawPath(
      shape.outline,
      brush
        ..strokeWidth = .65
        ..color = (dark ? Colors.black : ink).withValues(
          alpha: dark ? .34 : .26,
        ),
    );
    canvas.restore();
  }

  void _paintGrain(Canvas canvas, _TicketShape shape, Paint brush) {
    final stock = material.stock;
    final dark = material.usesLightInk;
    final w = shape.rect.width;
    final h = shape.rect.height;
    if (w < 28 || h < 36) return;
    final lighter = Path();
    final darker = Path();
    final woven = stock == ForYouTicketStock.woven;
    final count = math.min(232, math.max(56, (w * h / 289).round()));
    final weaveColumns = (math.sqrt(count * w / h) * .75).ceil();
    final weaveRows = (count / weaveColumns).ceil();
    var state = 0x540f + stock.index * 113;
    double sample() {
      state = (state * 25173 + 13849) & 0xffff;
      return state / 65536;
    }

    for (var i = 0; i < count; i++) {
      final u = sample();
      final v = sample();
      final variation = sample();
      if (woven) {
        // Stagger the short over-under crossings and leave small gaps rather
        // than filling the stock with an aliased screen-door pattern.
        final row = i ~/ weaveColumns;
        final column = i % weaveColumns;
        final x =
            (column + .28 + (row.isEven ? .32 : 0) + u * .15) *
            w /
            weaveColumns;
        final y = (row + .40 + v * .22) * h / weaveRows;
        final run = 1.15 + variation * 1.3;
        final cross = .65 + variation * 1.1;
        final (dx, dy) = (row + column).isEven ? (run, .0) : (.0, run);
        final (cx, cy) = dx == 0 ? (cross, .0) : (.0, cross);
        darker
          ..moveTo(x - cx, y - cy)
          ..lineTo(x + cx, y + cy);
        lighter
          ..moveTo(x - dx, y - dy)
          ..lineTo(x + dx, y + dy);
        continue;
      }
      final mark = i.isEven ? lighter : darker;
      final x = u * w;
      final y = v * h;
      final (dx, dy) = switch (stock) {
        ForYouTicketStock.cotton => (.50 + variation * 1.55, variation - .45),
        ForYouTicketStock.satin => (
          2.5 + variation * 6.5,
          -.8 - variation * 2.1,
        ),
        ForYouTicketStock.botanical => (
          1 + variation * 2.3,
          (variation - .24) * (i % 3 == 0 ? 6.0 : -5.0),
        ),
        ForYouTicketStock.woven => throw StateError('Handled above'),
      };
      mark.moveTo(x, y);
      if (stock == ForYouTicketStock.botanical) {
        mark.quadraticBezierTo(x + dx * .58, y + dy * .10, x + dx, y + dy);
      } else {
        mark.lineTo(x + dx, y + dy);
      }
    }

    final (lightAlpha, darkAlpha, stroke) = switch (stock) {
      ForYouTicketStock.cotton => (dark ? .13 : .34, dark ? .21 : .17, .58),
      ForYouTicketStock.satin => (dark ? .20 : .39, dark ? .18 : .12, .48),
      ForYouTicketStock.botanical => (dark ? .10 : .29, dark ? .24 : .22, .58),
      ForYouTicketStock.woven => (.16, .22, .55),
    };
    canvas.drawPath(
      darker,
      brush
        ..color = (dark ? Colors.black : material.sky).withValues(
          alpha: darkAlpha,
        )
        ..strokeWidth = stroke,
    );
    canvas.drawPath(
      lighter,
      brush..color = material._stock.edgeTint.withValues(alpha: lightAlpha),
    );
  }

  void _paintImpression(Canvas canvas, _TicketShape shape, Paint brush) {
    final stock = material.stock;
    final dark = material.usesLightInk;
    final tint = material._stock.edgeTint;
    final shadow = dark ? const Color(0xFF100D14) : material.sky;
    final (seamDepth, seamShine) = switch (stock) {
      ForYouTicketStock.cotton => (dark ? .53 : .50, .48),
      ForYouTicketStock.satin => (dark ? .46 : .41, .40),
      ForYouTicketStock.botanical => (dark ? .59 : .43, .32),
      ForYouTicketStock.woven => (.62, .29),
    };

    // The seams and side cuts are at the same positions for all four stocks.
    canvas.drawPath(
      shape.perforation,
      brush
        ..strokeWidth = .85
        ..color = shadow.withValues(alpha: seamDepth),
    );
    canvas.save();
    canvas.translate(0, .8);
    canvas.drawPath(
      shape.perforation,
      brush
        ..strokeWidth = .55
        ..color = tint.withValues(alpha: seamShine),
    );
    canvas.restore();

    final lamination = shape.lamination;
    if (lamination == null) return;
    if (stock == ForYouTicketStock.cotton ||
        stock == ForYouTicketStock.botanical) {
      // A slender pair of depression/raised-edge strokes at the corners and
      // foot; the preview and title keep the same quiet field behind them.
      canvas.drawPath(
        lamination,
        brush
          ..strokeWidth = .72
          ..color = shadow.withValues(
            alpha: stock == ForYouTicketStock.cotton ? .34 : .26,
          ),
      );
      canvas.save();
      canvas.translate(0, .85);
      canvas.drawPath(
        lamination,
        brush
          ..strokeWidth = .62
          ..color = tint.withValues(alpha: dark ? .25 : .65),
      );
      if (stock == ForYouTicketStock.cotton) {
        canvas.translate(0, 1.35);
        canvas.drawPath(lamination, brush..strokeWidth = .49);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(ForYouTicketSurfacePainter oldDelegate) =>
      material != oldDelegate.material || seam != oldDelegate.seam;
}

/// An independently repaintable edge light. Overlay it at the same size as
/// the face, but outside its static repaint boundary. Only a narrow stroke
/// inside the card outline is drawn; there is no face or content overdraw.
class ForYouTicketRimPainter extends CustomPainter {
  const ForYouTicketRimPainter({
    required this.material,
    required this.seam,
    required this.tilt,
    this.strength = 1,
  });

  final ForYouTicketMaterial material;
  final double seam;

  /// The signed yaw passed to the deck's Matrix4.rotateY, in radians.
  final double tilt;

  /// Overall light gain, clamped to 0–1. At zero this painter draws nothing.
  final double strength;

  double get _lean => tilt.isFinite ? (tilt / .46).clamp(-1.0, 1.0) : 0;
  double get _gain => strength.isFinite ? strength.clamp(0.0, 1.0) : 0;

  @override
  void paint(Canvas canvas, Size size) {
    final gain = _gain;
    if (size.isEmpty || gain == 0) return;
    final shape = _TicketShape.resolve(size, seam);
    final stock = material._stock;
    final center = shape.rect.center;
    final lean = _lean;
    final direction = Offset(
      center.dx * (stock.light.dx - lean * .88),
      center.dy * stock.light.dy,
    );
    final alpha = stock.reflectance * gain * (.76 + lean.abs() * .24);
    final tint = stock.edgeTint;
    canvas.save();
    canvas.clipPath(shape.outline);
    canvas.drawPath(
      shape.outline,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.min(stock.rimWidth, size.shortestSide * .032)
        ..shader = ui.Gradient.linear(
          center + direction,
          center - direction,
          [
            tint.withValues(alpha: alpha),
            tint.withValues(alpha: alpha * .24),
            tint.withValues(alpha: 0),
          ],
          [0, .46, .78],
        ),
    );
    canvas.restore();
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(ForYouTicketRimPainter oldDelegate) =>
      _gain != oldDelegate._gain ||
      (_gain != 0 &&
          (material != oldDelegate.material ||
              seam != oldDelegate.seam ||
              _lean != oldDelegate._lean));
}

/// All cards of the same size use one silhouette and seam; retain only a
/// small number of layouts through incremental window resizing.
class _TicketShape {
  _TicketShape(
    this.rect,
    this.y,
    this.outline,
    this.perforation,
    this.lamination,
  );

  final Rect rect;
  final double y;
  final Path outline, perforation;
  final Path? lamination;

  static final _recent = <(Size, double), _TicketShape>{};

  static _TicketShape resolve(Size size, double seam) {
    final fraction = seam.isFinite ? seam.clamp(.22, .78) : .62;
    final key = (size, fraction);
    final cached = _recent[key];
    if (cached != null) return cached;
    if (_recent.length >= 6) _recent.remove(_recent.keys.first);
    return _recent[key] = _build(size, fraction);
  }

  static _TicketShape _build(Size size, double seam) {
    final w = size.width;
    final h = size.height;
    final r = math.min(24.0, size.shortestSide * .115);
    final edge = math.min(7.0, r * .43);
    final y = h * seam;
    final outline = Path()
      ..moveTo(r, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, y - edge)
      ..cubicTo(
        w - edge * 1.36,
        y - edge,
        w - edge * 1.36,
        y + edge,
        w,
        y + edge,
      )
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, y + edge)
      ..cubicTo(edge * 1.36, y + edge, edge * 1.36, y - edge, 0, y - edge)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..close();
    final perforation = Path();
    for (var x = edge + 5; x < w - edge - 5; x += 7) {
      perforation.moveTo(x, y);
      perforation.lineTo(math.min(w - edge - 5, x + 3.5), y);
    }
    Path? lamination;
    if (r >= 4) {
      final inset = math.min(4.5, r * .40);
      lamination = Path()
        ..moveTo(inset, h - r - 2)
        ..lineTo(inset, h - r)
        ..quadraticBezierTo(inset, h - inset, r, h - inset)
        ..lineTo(w - r, h - inset)
        ..quadraticBezierTo(w - inset, h - inset, w - inset, h - r)
        ..lineTo(w - inset, h - r - 2);
    }
    return _TicketShape(
      Offset.zero & size,
      y,
      outline,
      perforation,
      lamination,
    );
  }
}
