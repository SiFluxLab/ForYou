import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foryou/luna_home_page.dart';
import 'package:foryou/rp/rp_models.dart';
import 'package:foryou/rp/rp_store.dart';
import 'package:foryou/screens/rp_home_screen.dart';
import 'package:foryou/screens/rp_stage_screen.dart';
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
    final rpStore = FakeRpStore();
    final scene = rpStore.seedScene(title: '雨夜书房', world: '一场没停的雨，一间只亮着一盏灯的书房。');
    rpStore.seedState(
      scene.id,
      const RpState(
        time: '深夜 23:40',
        location: '旧书店 · 二层',
        characters: {
          '林晚': RpCharacterState(
            name: '林晚',
            affinity: 42,
            status: 'quiet',
            notes: '把伞留在了门口。',
            at: '旧书店 · 二层',
          ),
        },
        inventory: ['一把湿透的伞', '没有寄出的信'],
        plotThreads: ['信是谁写的'],
        roster: RpRoster(
          characters: [RpRosterEntry(name: '林晚', firstSeenMs: 1)],
          places: [RpRosterEntry(name: '旧书店', firstSeenMs: 1)],
          items: [RpRosterEntry(name: '未寄出的信', firstSeenMs: 1)],
          events: [RpRosterEntry(name: '雨夜重逢', firstSeenMs: 1)],
        ),
      ),
    );
    rpStore.seedRecap(scene.id, summary: '此前你们在雨里见过一面，旧书房的灯还亮着。', coversThrough: 3);
    rpStore.seedTurn(scene.id, kind: RpTurnKind.user, text: '你还在等那封信吗？');
    rpStore.seedTurn(
      scene.id,
      kind: RpTurnKind.assistant,
      text: '林晚把灯芯挑亮了一点，雨声忽然显得很远。\n\n“等。等到它自己愿意被读。”',
      choices: const [
        RpChoice(id: 'c1', label: '把信推到她面前'),
        RpChoice(id: 'c2', label: '先问她冷不冷'),
      ],
    );
    final pages = <String, Widget Function()>{
      'rp-home': () => RpHomeScreen(store: rpStore, embedded: true),
      'rp-stage': () => RpStageScreen(store: rpStore, scene: scene),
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
