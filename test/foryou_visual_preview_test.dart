import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foryou/luna_home_page.dart';
import 'package:foryou/screens/customize_screen.dart';
import 'package:foryou/screens/image_model_screen.dart';
import 'package:foryou/screens/model_config_controls.dart';
import 'package:foryou/src/rust/api/provider_config.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/foryou_weather_scene.dart';

// Opt-in, deterministic host captures. No network, private data or Android build.
const _output = String.fromEnvironment('FORYOU_PREVIEW_DIR');
const _canvas = Key('foryou_visual_preview_canvas');

void main() {
  testWidgets('capture weather and model pages for visual comparison', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      for (final (family, path) in const [
        ('MiSans', 'assets/fonts/MiSans-Regular.ttf'),
        ('Nunito', 'assets/fonts/Nunito-VF.ttf'),
        ('Tabler', 'assets/fonts/tabler-icons.ttf'),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load(path))).load();
      }
    });
    final models = ValueNotifier<ModelPickerData>((
      primaryModel: 'deepseek-chat',
      models: const [
        ModelCatalogEntry(
          id: 'deepseek-chat',
          displayName: 'DeepSeek Chat',
          ownedBy: 'Example',
          isManual: false,
        ),
        ModelCatalogEntry(
          id: 'gemini-2.5-flash',
          displayName: 'Gemini 2.5 Flash',
          ownedBy: 'Example',
          isManual: false,
        ),
        ModelCatalogEntry(
          id: 'gpt-4.1-mini',
          displayName: 'GPT-4.1 Mini',
          ownedBy: 'Example',
          isManual: true,
        ),
      ],
      busy: false,
      fetching: false,
      refreshMessage: null,
      refreshFailed: false,
    ));
    addTearDown(models.dispose);
    final pages = <String, Widget Function()>{
      for (final kind in ForYouWeatherKind.values)
        kind.name: () => ForYouWeatherScene(from: kind, reduceMotion: true),
      'home': () => const LunaHomePage(),
      'model-hub': () => const CustomizeScreen(),
      'model-text': () => const TextModelConfigScreen(),
      'model-image': () => const ImageModelConfigScreen(),
      'model-catalog': () => LunaModelPicker(
        data: models,
        manualTitle: '手动添加文本模型',
        onFetch: () async {},
        onDelete: (_) {},
        onAdd: (_) {},
      ),
    };
    for (final entry in pages.entries) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLunaTheme(),
          debugShowCheckedModeBanner: false,
          home: RepaintBoundary(key: _canvas, child: entry.value()),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: entry.key);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(_canvas),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        try {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!;
          final dir = await Directory(_output).create(recursive: true);
          await File('${dir.path}/${entry.key}.png').writeAsBytes(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          );
        } finally {
          image.dispose();
        }
      });
    }
  }, skip: _output.isEmpty);
}
