import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foryou/theme/foryou_role_art.dart';
import 'package:foryou/widgets/foryou_ticket_material.dart';

const _seam = .62;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('stable role palettes select a reusable stock and readable ink', () {
    final builtIn = ForYouRoleArt.paletteIndex(ForYouRoleArt.builtInCardId);
    expect(
      ForYouTicketMaterial.forPalette(builtIn).stock,
      ForYouTicketStock.cotton,
    );
    for (final stock in ForYouTicketStock.values) {
      for (final dark in [false, true]) {
        final material = ForYouTicketMaterial.forPalette(
          stock.index,
          dark: dark,
        );
        expect(material.stock, stock);
        expect(material.sky, ForYouRoleArt.skies[stock.index]);
        expect(material.usesLightInk, dark || stock == ForYouTicketStock.woven);
        expect(
          ForYouTicketMaterial.forPalette(stock.index, dark: dark),
          same(material),
        );
        _expectInkContrast(material, material.paperContrast);
      }
    }
  });

  test('only relevant changes repaint either part of a slot', () {
    final material = ForYouTicketMaterial.forPalette(0);
    final dark = ForYouTicketMaterial.forPalette(0, dark: true);
    ForYouTicketSurfacePainter face({
      ForYouTicketMaterial? stock,
      double seam = _seam,
    }) => ForYouTicketSurfacePainter(material: stock ?? material, seam: seam);
    ForYouTicketRimPainter rim({
      double tilt = 0,
      double strength = 1,
      ForYouTicketMaterial? stock,
    }) => ForYouTicketRimPainter(
      material: stock ?? material,
      seam: _seam,
      tilt: tilt,
      strength: strength,
    );

    expect(face().shouldRepaint(face()), isFalse);
    expect(face(stock: dark).shouldRepaint(face()), isTrue);
    expect(face(seam: .59).shouldRepaint(face()), isTrue);
    expect(rim().shouldRepaint(rim()), isFalse);
    expect(rim(tilt: .25).shouldRepaint(rim()), isTrue);
    expect(rim(strength: 0).shouldRepaint(rim()), isTrue);
    expect(rim(stock: dark).shouldRepaint(rim()), isTrue);
    expect(rim(tilt: 2).shouldRepaint(rim(tilt: 1)), isFalse);
    expect(
      rim(strength: 0, tilt: .25).shouldRepaint(rim(strength: 0)),
      isFalse,
    );
    expect(rim().hitTest(Offset.zero), isFalse);
  });

  testWidgets('a changed rim leaves the cached slot face unpainted', (
    tester,
  ) async {
    final material = ForYouTicketMaterial.forPalette(0);
    final tilt = ValueNotifier(0.0);
    addTearDown(tilt.dispose);
    var facePaints = 0;
    var rimPaints = 0;
    await tester.pumpWidget(
      Center(
        child: SizedBox(
          width: 110,
          height: 150,
          child: ValueListenableBuilder<double>(
            valueListenable: tilt,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _CountedFace(material, () => facePaints++),
              ),
            ),
            builder: (_, angle, face) => Stack(
              alignment: Alignment.center,
              fit: StackFit.expand,
              children: [
                face!,
                CustomPaint(
                  willChange: true,
                  painter: _CountedRim(material, angle, () => rimPaints++),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(facePaints, 1);
    expect(rimPaints, 1);
    for (final angle in [.1, -.1, .2, -.2]) {
      tilt.value = angle;
      await tester.pump();
    }
    expect(facePaints, 1);
    expect(rimPaints, 5);
  });

  test('face batches fibres; rim is one clipped stroke and zero when off', () {
    const size = Size(170, 240);
    for (final stock in ForYouTicketStock.values) {
      final material = ForYouTicketMaterial.forPalette(stock.index);
      final face = TestRecordingCanvas();
      ForYouTicketSurfacePainter(
        material: material,
        seam: _seam,
      ).paint(face, size);
      final calls = [
        for (final item in face.invocations) item.invocation.memberName,
      ];
      expect(
        calls.where((call) => call == #drawPath).length,
        lessThanOrEqualTo(10),
      );
      expect(
        calls,
        isNot(
          contains(anyOf(#drawLine, #drawImage, #drawImageRect, #saveLayer)),
        ),
      );
      expect(face.getSaveCount(), 0);

      final rim = TestRecordingCanvas();
      ForYouTicketRimPainter(
        material: material,
        seam: _seam,
        tilt: .3,
      ).paint(rim, size);
      expect(
        [for (final item in rim.invocations) item.invocation.memberName],
        [#save, #clipPath, #drawPath, #restore],
      );
      final off = TestRecordingCanvas();
      ForYouTicketRimPainter(
        material: material,
        seam: _seam,
        tilt: .3,
        strength: 0,
      ).paint(off, size);
      expect(off.invocations, isEmpty);
    }
  });

  test('all stocks retain the compact seam and preview contrast in grayscale', () async {
    const size = Size(96, 132);
    const seam = .59;
    for (final dark in [false, true]) {
      final gradients = <(double, double)>[];
      for (final stock in ForYouTicketStock.values) {
        final material = ForYouTicketMaterial.forPalette(
          stock.index,
          dark: dark,
        );
        final patch = await _raster(
          size,
          ForYouTicketSurfacePainter(material: material, seam: seam),
        );
        final y = (size.height * seam).floor();
        // Sample away from the notches and name/preview backplates. Compare the
        // luminance deltas with neighboring rows, independently of stock hue.
        final seamDelta =
            (patch.meanLuminance(const Rect.fromLTWH(14, 73, 68, 3)) -
                    patch.meanLuminance(Rect.fromLTWH(14, y.toDouble(), 68, 1)))
                .abs();
        expect(seamDelta, greaterThan(.003), reason: '$stock / dark=$dark');
        for (final x in [17, 47, 79]) {
          for (final y in [85, 100, 116]) {
            _expectInkContrast(material, patch.color(x, y));
          }
        }
        gradients.add((
          patch.meanLuminance(const Rect.fromLTWH(7, 23, 12, 12)) -
              patch.meanLuminance(const Rect.fromLTWH(77, 23, 12, 12)),
          patch.meanLuminance(const Rect.fromLTWH(41, 12, 14, 12)) -
              patch.meanLuminance(const Rect.fromLTWH(41, 106, 14, 12)),
        ));
      }
      expect(gradients[0].$1, greaterThan(.006)); // Cotton: upper-left.
      expect(gradients[1].$1, lessThan(-.008)); // Satin: right.
      expect(gradients[2].$2, greaterThan(.022)); // Green: diffuse overhead.
      expect(gradients[3].$2, lessThan(-.009)); // Woven: lower-right.
      expect(
        gradients[0].$1 / gradients[0].$2,
        greaterThan(gradients[2].$1 / gradients[2].$2 + .10),
      );
    }
  });

  test(
    'signed yaw changes the edge balance but never paints the text field',
    () async {
      const size = Size(96, 132);
      for (final stock in ForYouTicketStock.values) {
        final material = ForYouTicketMaterial.forPalette(stock.index);
        Future<_Raster> rim(double angle) => _raster(
          size,
          ForYouTicketRimPainter(material: material, seam: _seam, tilt: angle),
        );
        final leftFacing = await rim(.40);
        final rightFacing = await rim(-.40);
        double edgeBias(_Raster raster) =>
            raster.alphaSum(const Rect.fromLTWH(0, 12, 3, 108)) -
            raster.alphaSum(const Rect.fromLTWH(93, 12, 3, 108));
        expect(
          edgeBias(leftFacing),
          greaterThan(edgeBias(rightFacing) + 32),
          reason: '$stock',
        );
        for (final frame in [leftFacing, rightFacing]) {
          expect(frame.alphaSum(const Rect.fromLTWH(9, 8, 78, 116)), 0);
          expect(frame.alphaSum(Offset.zero & size), greaterThan(0));
        }
      }
    },
  );
}

class _CountedFace extends ForYouTicketSurfacePainter {
  _CountedFace(ForYouTicketMaterial material, this.onPaint)
    : super(material: material, seam: _seam);

  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) {
    onPaint();
    super.paint(canvas, size);
  }
}

class _CountedRim extends ForYouTicketRimPainter {
  _CountedRim(ForYouTicketMaterial material, double tilt, this.onPaint)
    : super(material: material, seam: _seam, tilt: tilt);

  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) {
    onPaint();
    super.paint(canvas, size);
  }
}

void _expectInkContrast(ForYouTicketMaterial material, Color paper) {
  final (ink, muted) = material.usesLightInk
      ? (const Color(0xFFF9F0E5), const Color(0xFFE3CFC5))
      : (const Color(0xFF2D2526), const Color(0xFF665251));
  for (final color in [ink, muted]) {
    final a = color.computeLuminance() + .05;
    final b = paper.computeLuminance() + .05;
    expect(
      a > b ? a / b : b / a,
      greaterThanOrEqualTo(4.5),
      reason: '${material.stock} / ${material.usesLightInk} / $paper / $color',
    );
  }
}

Future<_Raster> _raster(Size size, CustomPainter painter) async {
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), size);
  final picture = recorder.endRecording();
  final image = await picture.toImage(size.width.round(), size.height.round());
  picture.dispose();
  try {
    final pixels = (await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    ))!;
    return _Raster(image.width, pixels);
  } finally {
    image.dispose();
  }
}

class _Raster {
  const _Raster(this.width, this.bytes);
  final int width;
  final ByteData bytes;

  int _offset(int x, int y) => (y * width + x) * 4;

  Color color(int x, int y) {
    final offset = _offset(x, y);
    return Color.fromARGB(
      bytes.getUint8(offset + 3),
      bytes.getUint8(offset),
      bytes.getUint8(offset + 1),
      bytes.getUint8(offset + 2),
    );
  }

  double meanLuminance(Rect rect) {
    var sum = 0.0;
    for (var y = rect.top.toInt(); y < rect.bottom; y++) {
      for (var x = rect.left.toInt(); x < rect.right; x++) {
        sum += color(x, y).computeLuminance();
      }
    }
    return sum / (rect.width * rect.height);
  }

  double alphaSum(Rect rect) {
    var sum = 0.0;
    for (var y = rect.top.toInt(); y < rect.bottom; y++) {
      for (var x = rect.left.toInt(); x < rect.right; x++) {
        sum += bytes.getUint8(_offset(x, y) + 3);
      }
    }
    return sum;
  }
}
