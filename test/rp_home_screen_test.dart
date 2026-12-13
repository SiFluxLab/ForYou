import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:foryou/rp/rp_models.dart';
import 'package:foryou/rp/rp_store.dart';
import 'package:foryou/screens/rp_home_screen.dart';
import 'package:foryou/screens/rp_stage_screen.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/luna_floating_navigation_dock.dart';
import 'package:foryou/widgets/rp_scene_card.dart';
import 'package:foryou/widgets/rp_sheets.dart';

void _setViewport(WidgetTester tester, Size logicalSize) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = logicalSize;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Widget _app(
  Widget home, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildLunaTheme(brightness: brightness),
    builder: (BuildContext context, Widget? child) {
      return MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      );
    },
    home: home,
  );
}

Future<void> _pumpHome(
  WidgetTester tester, {
  required FakeRpStore store,
  bool embedded = true,
  Size size = const Size(390, 844),
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) async {
  _setViewport(tester, size);
  await tester.pumpWidget(
    _app(
      RpHomeScreen(store: store, embedded: embedded),
      brightness: brightness,
      textScale: textScale,
    ),
  );
  await tester.pumpAndSettle();
}

void _expectNoDeadButtons(WidgetTester tester, Finder scope) {
  final Iterable<InkWell> wells = tester.widgetList<InkWell>(
    find.descendant(of: scope, matching: find.byType(InkWell)),
  );
  for (final InkWell well in wells) {
    expect(
      well.onTap != null || well.onLongPress != null,
      isTrue,
      reason: 'found an InkWell with no callback: $well',
    );
  }
  final Iterable<GestureDetector> detectors = tester
      .widgetList<GestureDetector>(
        find.descendant(of: scope, matching: find.byType(GestureDetector)),
      );
  for (final GestureDetector detector in detectors) {
    final bool hasCallback =
        detector.onTap != null ||
        detector.onTapDown != null ||
        detector.onTapUp != null ||
        detector.onLongPress != null ||
        detector.onDoubleTap != null ||
        detector.onVerticalDragStart != null ||
        detector.onHorizontalDragStart != null ||
        detector.onPanStart != null;
    expect(
      hasCallback,
      isTrue,
      reason: 'found a GestureDetector with no callback',
    );
  }
}

void main() {
  testWidgets('empty state creates a scene, enters the stage and deletes it', (
    WidgetTester tester,
  ) async {
    final FakeRpStore store = FakeRpStore();
    await _pumpHome(tester, store: store);

    expect(find.text('还没有场景'), findsOneWidget);
    expect(find.byKey(RpHomeScreen.emptyCreateKey), findsOneWidget);
    expect(find.byKey(RpHomeScreen.backButtonKey), findsNothing);
    _expectNoDeadButtons(tester, find.byKey(RpHomeScreen.screenKey));

    await tester.tap(find.byKey(RpHomeScreen.emptyCreateKey));
    await tester.pumpAndSettle();
    expect(find.text('新建场景'), findsOneWidget);

    await tester.tap(find.byKey(RpSheetKeys.createCard('card-zhou')));
    await tester.enterText(find.byKey(RpSheetKeys.createTitle), '雨夜书房');
    await tester.enterText(
      find.byKey(RpSheetKeys.createWorld),
      '一场没停的雨，一间只亮着一盏灯的书房。',
    );
    await tester.pump();
    await tester.ensureVisible(find.byKey(RpSheetKeys.createSubmit));
    await tester.tap(find.byKey(RpSheetKeys.createSubmit));
    await tester.pumpAndSettle();

    expect(find.byKey(RpStageScreen.screenKey), findsOneWidget);
    expect(find.text('雨夜书房'), findsWidgets);
    final List<RpScene> scenes = await store.listScenes();
    expect(scenes, hasLength(1));
    expect(scenes.single.cardId, 'card-zhou');

    await tester.tap(find.byKey(RpStageScreen.backButtonKey));
    await tester.pumpAndSettle();
    expect(find.byKey(RpHomeScreen.screenKey), findsOneWidget);
    expect(find.byKey(RpSceneCard.cardKey(scenes.single.id)), findsOneWidget);

    await tester.tap(find.byKey(RpSceneCard.moreKey(scenes.single.id)));
    await tester.pumpAndSettle();
    expect(find.byKey(RpSheetKeys.sceneActionOpen), findsOneWidget);
    await tester.tap(find.byKey(RpSheetKeys.sceneActionDelete));
    await tester.pumpAndSettle();
    expect(find.textContaining('删除「雨夜书房」'), findsOneWidget);
    await tester.tap(find.byKey(RpSheetKeys.confirmAction));
    await tester.pumpAndSettle();

    expect(await store.listScenes(), isEmpty);
    expect(find.text('还没有场景'), findsOneWidget);
    expect(find.byKey(RpHomeScreen.noticeKey), findsOneWidget);
  });

  testWidgets('scene card opens the stage with recap and choices', (
    WidgetTester tester,
  ) async {
    final FakeRpStore store = FakeRpStore();
    final RpScene scene = store.seedScene(title: '旧书店的夜班');
    store.seedTurn(scene.id, kind: RpTurnKind.user, text: '我把伞收在门口。');
    store.seedTurn(scene.id, kind: RpTurnKind.narration, text: '门上的铜铃响了一声。');
    store.seedTurn(
      scene.id,
      kind: RpTurnKind.assistant,
      text: '「你来得比约定的早。」',
      choices: const <RpChoice>[
        RpChoice(id: 'a', label: '坐到灯下'),
        RpChoice(id: 'b', label: '问他为什么'),
      ],
    );
    store.seedRecap(
      scene.id,
      summary: '你们上次在雨里分开，他把一把钥匙留给了你。',
      coversThrough: 2,
    );
    await _pumpHome(tester, store: store);

    expect(find.byKey(RpSceneCard.cardKey(scene.id)), findsOneWidget);
    _expectNoDeadButtons(tester, find.byKey(RpHomeScreen.screenKey));

    await tester.tap(find.byKey(RpSceneCard.cardKey(scene.id)));
    await tester.pumpAndSettle();
    expect(find.byKey(RpStageScreen.screenKey), findsOneWidget);
    expect(find.text('「你来得比约定的早。」'), findsOneWidget);
    expect(find.text('坐到灯下'), findsOneWidget);
    expect(find.text('自己写下一句'), findsOneWidget);

    await tester.dragUntilVisible(
      find.text('前情提要'),
      find.byKey(const Key('rp_turn_feed')),
      const Offset(0, 320),
    );
    await tester.pumpAndSettle();
    expect(find.text('前情提要'), findsOneWidget);
    expect(find.textContaining('一把钥匙'), findsOneWidget);
  });

  testWidgets('long press opens the scene actions and can open the stage', (
    WidgetTester tester,
  ) async {
    final FakeRpStore store = FakeRpStore();
    final RpScene scene = store.seedScene(title: '阁楼来信');
    await _pumpHome(tester, store: store);

    await tester.longPress(find.byKey(RpSceneCard.cardKey(scene.id)));
    await tester.pumpAndSettle();
    expect(find.byKey(RpSheetKeys.sceneActionDelete), findsOneWidget);
    await tester.tap(find.byKey(RpSheetKeys.sceneActionOpen));
    await tester.pumpAndSettle();
    expect(find.byKey(RpStageScreen.screenKey), findsOneWidget);
  });

  testWidgets('1024dp tablet centers the scene column at the shared cap', (
    WidgetTester tester,
  ) async {
    final FakeRpStore store = FakeRpStore();
    final RpScene scene = store.seedScene(title: '一张很长的纸');
    await _pumpHome(tester, store: store, size: const Size(1024, 1366));

    final Size card = tester.getSize(find.byKey(RpSceneCard.cardKey(scene.id)));
    expect(card.width, lessThanOrEqualTo(841));
    expect(card.width, greaterThanOrEqualTo(500));
    // Chat-tab geometry: 16dp page inset plus the centered 720dp feed column.
    expect(tester.getTopLeft(find.text('扮演')).dx, closeTo(152, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('embedded home reserves the floating dock inset', (
    WidgetTester tester,
  ) async {
    final FakeRpStore store = FakeRpStore();
    store.seedScene(title: '靠岸');
    await _pumpHome(tester, store: store);
    final BuildContext context = tester.element(
      find.byKey(RpHomeScreen.screenKey),
    );
    final ListView list = tester.widget<ListView>(
      find.byKey(RpHomeScreen.listKey),
    );
    final EdgeInsets padding = list.padding! as EdgeInsets;
    expect(
      padding.bottom,
      closeTo(LunaFloatingNavigationDock.insetOf(context) + 16, .1),
    );
  });

  testWidgets('1.8x text on a phone does not overflow the scene card', (
    WidgetTester tester,
  ) async {
    final FakeRpStore store = FakeRpStore();
    final RpScene scene = store.seedScene(
      title: '很长很长的场景标题，用来验证大字号下不会溢出',
      world: '一段很长的世界设定，用来撑开摘要。',
    );
    store.seedTurn(
      scene.id,
      kind: RpTurnKind.narration,
      text: '这是一段很长的最近回合摘要，应该在两行内折行，而不是把卡片撑破。',
    );
    await _pumpHome(
      tester,
      store: store,
      size: const Size(360, 800),
      textScale: 1.8,
    );

    expect(find.byKey(RpSceneCard.cardKey(scene.id)), findsOneWidget);
    expect(tester.takeException(), isNull);
    _expectNoDeadButtons(tester, find.byKey(RpHomeScreen.screenKey));
  });

  testWidgets('dark appearance keeps paper cards readable', (
    WidgetTester tester,
  ) async {
    final FakeRpStore store = FakeRpStore();
    final RpScene scene = store.seedScene(title: '夜里的纸');
    await _pumpHome(tester, store: store, brightness: Brightness.dark);
    expect(find.text('夜里的纸'), findsOneWidget);
    expect(find.text('扮演'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(find.byKey(RpSceneCard.cardKey(scene.id)), findsOneWidget);
  });

  testWidgets('load failure shows retry and recovers', (
    WidgetTester tester,
  ) async {
    final FakeRpStore store = FakeRpStore()..failNextLoad = 1;
    await _pumpHome(tester, store: store);
    expect(find.text('重试'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('还没有场景'), findsOneWidget);
  });

  testWidgets('no character cards explains where to add one', (
    WidgetTester tester,
  ) async {
    final FakeRpStore store = FakeRpStore(cards: const <RpCharacterCard>[]);
    await _pumpHome(tester, store: store);
    expect(find.textContaining('先到「聊天」里添加一个角色'), findsOneWidget);
    expect(find.byKey(RpHomeScreen.emptyCreateKey), findsOneWidget);
  });

  testWidgets('standalone mode shows a back button', (
    WidgetTester tester,
  ) async {
    final FakeRpStore store = FakeRpStore();
    await _pumpHome(tester, store: store, embedded: false);
    expect(find.byKey(RpHomeScreen.backButtonKey), findsOneWidget);
  });
}
