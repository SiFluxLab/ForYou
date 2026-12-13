import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:foryou/rp/rp_models.dart';
import 'package:foryou/rp/rp_store.dart';
import 'package:foryou/screens/rp_stage_screen.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/rp_composer.dart';
import 'package:foryou/widgets/rp_sheets.dart';
import 'package:foryou/widgets/rp_turn_feed.dart';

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

class _Seed {
  _Seed({
    required this.store,
    required this.scene,
    required this.user,
    required this.narration,
    required this.assistant,
  });

  final FakeRpStore store;
  final RpScene scene;
  final RpTurn user;
  final RpTurn narration;
  final RpTurn assistant;
}

_Seed _seed({bool recap = false, bool extraTurns = false}) {
  final FakeRpStore store = FakeRpStore();
  final RpScene scene = store.seedScene(
    title: '雨夜书房',
    world: '一场没停的雨，一间只亮着一盏灯的书房。',
  );
  final RpTurn user = store.seedTurn(
    scene.id,
    kind: RpTurnKind.user,
    text: '我推门进去。',
  );
  final RpTurn narration = store.seedTurn(
    scene.id,
    kind: RpTurnKind.narration,
    text: '门轴响了一声，雨声被关在身后。',
  );
  final RpTurn assistant = store.seedTurn(
    scene.id,
    kind: RpTurnKind.assistant,
    text: '「你终于来了。」',
    choices: const <RpChoice>[
      RpChoice(id: 'approach', label: '再靠近一点'),
      RpChoice(id: 'ask', label: '问他在想什么'),
      RpChoice(id: 'wait', label: '什么都不说，等一等'),
    ],
  );
  if (extraTurns) {
    store.seedTurn(scene.id, kind: RpTurnKind.user, text: '我把外套挂到门边。');
    store.seedTurn(scene.id, kind: RpTurnKind.assistant, text: '「别站在风口。」');
  }
  if (recap) {
    store.seedRecap(
      scene.id,
      summary: '你们上次在雨里分开，他把一把钥匙留给了你。',
      coversThrough: 2,
    );
  }
  return _Seed(
    store: store,
    scene: scene,
    user: user,
    narration: narration,
    assistant: assistant,
  );
}

Future<void> _pumpStage(
  WidgetTester tester,
  _Seed seed, {
  Size size = const Size(390, 844),
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) async {
  _setViewport(tester, size);
  await tester.pumpWidget(
    _app(
      RpStageScreen(
        store: seed.store,
        scene: seed.scene,
        card: FakeRpStore.defaultCards.first,
      ),
      brightness: brightness,
      textScale: textScale,
    ),
  );
  await tester.pumpAndSettle();
}

void _expectNoDeadButtons(WidgetTester tester) {
  final Finder scope = find.byKey(RpStageScreen.screenKey);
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
  testWidgets(
    'seeded stage renders recap, narration, paper bubbles and choices',
    (WidgetTester tester) async {
      final _Seed seed = _seed(recap: true);
      await _pumpStage(tester, seed);

      expect(find.byKey(RpStageScreen.screenKey), findsOneWidget);
      expect(find.text('雨夜书房'), findsOneWidget);
      expect(find.text('「你终于来了。」'), findsOneWidget);
      expect(find.text('旁白'), findsOneWidget);
      expect(find.text('再靠近一点'), findsOneWidget);
      expect(find.text('自己写下一句'), findsOneWidget);
      await tester.dragUntilVisible(
        find.text('前情提要'),
        find.byKey(const Key('rp_turn_feed')),
        const Offset(0, 320),
      );
      await tester.pumpAndSettle();
      expect(find.text('前情提要'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(RpTurnFeed.recapKey)).dy,
        lessThan(
          tester
              .getTopLeft(find.byKey(RpTurnFeed.userBubbleKey(seed.user.id)))
              .dy,
        ),
      );
      _expectNoDeadButtons(tester);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('sending clears the composer and appends grouped turns', (
    WidgetTester tester,
  ) async {
    final _Seed seed = _seed(recap: true);
    await _pumpStage(tester, seed);

    await tester.enterText(find.byKey(RpComposerBar.fieldKey), '我把伞收好，坐到灯下。');
    await tester.pump();
    await tester.tap(find.byKey(RpComposerBar.sendKey));
    await tester.pumpAndSettle();

    final List<RpTurn> turns = await seed.store.turns(seed.scene.id);
    expect(turns.where((RpTurn turn) => turn.isUser).last.text, '我把伞收好，坐到灯下。');
    expect(find.text('我把伞收好，坐到灯下。'), findsOneWidget);
    expect(find.text('接下来'), findsOneWidget);
    expect(find.text('自己写下一句'), findsOneWidget);
    final TextField field = tester.widget<TextField>(
      find.byKey(RpComposerBar.fieldKey),
    );
    expect(field.controller!.text, isEmpty);
    expect(find.byKey(RpTurnFeed.busyKey), findsNothing);
  });

  testWidgets('a choice is sent as the next user turn', (
    WidgetTester tester,
  ) async {
    final _Seed seed = _seed();
    await _pumpStage(tester, seed);

    final Finder choice = find.byKey(
      RpTurnFeed.choiceKey(seed.assistant.id, 'approach'),
    );
    await tester.ensureVisible(choice);
    await tester.pumpAndSettle();
    await tester.tap(choice);
    await tester.pumpAndSettle();

    final List<RpTurn> turns = await seed.store.turns(seed.scene.id);
    expect(turns.where((RpTurn turn) => turn.isUser).last.text, '再靠近一点');
    expect(find.text('再靠近一点'), findsOneWidget);
  });

  testWidgets('rewrite updates the latest assistant turn and marks it edited', (
    WidgetTester tester,
  ) async {
    final _Seed seed = _seed();
    await _pumpStage(tester, seed);

    final Finder rewrite = find.byKey(RpTurnFeed.rewriteKey(seed.assistant.id));
    await tester.ensureVisible(rewrite);
    await tester.pumpAndSettle();
    await tester.tap(rewrite);
    await tester.pumpAndSettle();
    expect(find.text('开始改稿'), findsOneWidget);

    await tester.enterText(find.byKey(RpSheetKeys.promptField), '更克制一点');
    await tester.pump();
    await tester.tap(find.byKey(RpSheetKeys.promptSubmit));
    await tester.pumpAndSettle();

    expect(find.text('（改稿）更克制一点'), findsOneWidget);
    expect(find.text('已改稿'), findsOneWidget);
    final List<RpTurn> turns = await seed.store.turns(seed.scene.id);
    expect(turns.last.edited, isTrue);
    expect(turns.last.text, '（改稿）更克制一点');
  });

  testWidgets('branches from a turn and truncates later turns', (
    WidgetTester tester,
  ) async {
    final _Seed seed = _seed(extraTurns: true);
    await _pumpStage(tester, seed);
    expect(find.text('我把外套挂到门边。'), findsOneWidget);

    final Finder bubble = find.byKey(
      RpTurnFeed.assistantBubbleKey(seed.assistant.id),
    );
    await tester.ensureVisible(bubble);
    await tester.pumpAndSettle();
    await tester.longPress(bubble);
    await tester.pumpAndSettle();
    expect(find.byKey(RpSheetKeys.turnActionBranch), findsOneWidget);
    await tester.tap(find.byKey(RpSheetKeys.turnActionBranch));
    await tester.pumpAndSettle();

    expect(find.text('我把外套挂到门边。'), findsNothing);
    expect(find.textContaining('已从这一回合重开'), findsOneWidget);
    expect(find.textContaining('新分支'), findsWidgets);
    final List<RpTurn> turns = await seed.store.turns(seed.scene.id);
    expect(turns, hasLength(3));
  });

  testWidgets(
    'send failure is visible, retryable and does not swallow errors',
    (WidgetTester tester) async {
      final _Seed seed = _seed();
      seed.store.failNextSend = 1;
      await _pumpStage(tester, seed);

      await tester.enterText(find.byKey(RpComposerBar.fieldKey), '这一句先失败');
      await tester.pump();
      await tester.tap(find.byKey(RpComposerBar.sendKey));
      await tester.pumpAndSettle();

      expect(find.byKey(RpTurnFeed.failureKey), findsOneWidget);
      expect(find.textContaining('发送失败'), findsOneWidget);
      expect(find.byKey(RpTurnFeed.busyKey), findsNothing);

      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.byKey(RpTurnFeed.failureKey), findsNothing);
      final List<RpTurn> turns = await seed.store.turns(seed.scene.id);
      expect(turns.where((RpTurn turn) => turn.isUser).last.text, '这一句先失败');
      expect(find.text('这一句先失败'), findsOneWidget);
    },
  );

  testWidgets('director note rides with one send and clears afterwards', (
    WidgetTester tester,
  ) async {
    final _Seed seed = _seed();
    await _pumpStage(tester, seed);

    await tester.tap(find.byKey(RpComposerBar.directorNoteKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(RpSheetKeys.promptField), '让雨声更近一点');
    await tester.pump();
    await tester.tap(find.byKey(RpSheetKeys.promptSubmit));
    await tester.pumpAndSettle();
    expect(find.text('导演备注 · 只随这一轮发送'), findsOneWidget);
    expect(find.text('让雨声更近一点'), findsOneWidget);

    await tester.enterText(find.byKey(RpComposerBar.fieldKey), '我抬头看他。');
    await tester.pump();
    await tester.tap(find.byKey(RpComposerBar.sendKey));
    await tester.pumpAndSettle();

    expect(find.text('导演备注 · 只随这一轮发送'), findsNothing);
    expect(seed.store.sentDirectorNotes, <String>['让雨声更近一点']);
    expect(find.text('我抬头看他。'), findsOneWidget);
  });

  testWidgets(
    'empty stage offers a write-first entry and focuses the composer',
    (WidgetTester tester) async {
      final FakeRpStore store = FakeRpStore();
      final RpScene scene = store.seedScene(title: '还没开场');
      _setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(
        _app(
          RpStageScreen(
            store: store,
            scene: scene,
            card: FakeRpStore.defaultCards.first,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(RpTurnFeed.emptyKey), findsOneWidget);
      await tester.tap(find.text('写下第一句'));
      await tester.pump();
      final TextField field = tester.widget<TextField>(
        find.byKey(RpComposerBar.fieldKey),
      );
      expect(field.focusNode?.hasFocus, isTrue);
    },
  );

  testWidgets(
    'state panel edits time, characters, inventory and threads, then patches',
    (WidgetTester tester) async {
      final _Seed seed = _seed();
      await _pumpStage(tester, seed);

      await tester.tap(find.byKey(RpStageScreen.settingsButtonKey));
      await tester.pumpAndSettle();
      expect(find.text('场景设定'), findsOneWidget);

      await tester.enterText(find.byKey(RpSheetKeys.stateTime), '深夜');
      await tester.enterText(find.byKey(RpSheetKeys.stateLocation), '阁楼');
      await tester.pump();

      await tester.ensureVisible(find.byKey(RpSheetKeys.stateAddCharacter));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(RpSheetKeys.stateAddCharacter));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(RpSheetKeys.characterName), '周叙');
      await tester.enterText(find.byKey(RpSheetKeys.characterStatus), '迟疑');
      await tester.enterText(
        find.byKey(RpSheetKeys.characterNotes),
        '他握着一把旧钥匙。',
      );
      await tester.drag(
        find.byKey(RpSheetKeys.characterAffinity),
        const Offset(70, 0),
      );
      await tester.pump();
      await tester.ensureVisible(find.byKey(RpSheetKeys.characterSave));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(RpSheetKeys.characterSave));
      await tester.pumpAndSettle();
      expect(find.text('周叙'), findsWidgets);

      await tester.ensureVisible(find.byKey(RpSheetKeys.inventoryAdd));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(RpSheetKeys.inventoryAdd));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(RpSheetKeys.promptField), '旧钥匙');
      await tester.pump();
      await tester.tap(find.byKey(RpSheetKeys.promptSubmit));
      await tester.pumpAndSettle();
      expect(find.text('旧钥匙'), findsOneWidget);

      await tester.ensureVisible(find.byKey(RpSheetKeys.threadAdd));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(RpSheetKeys.threadAdd));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(RpSheetKeys.promptField), '谁在阁楼里等过你');
      await tester.pump();
      await tester.tap(find.byKey(RpSheetKeys.promptSubmit));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(RpSheetKeys.stateSave));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(RpSheetKeys.stateSave));
      await tester.pumpAndSettle();

      final RpState state = await seed.store.state(seed.scene.id);
      expect(state.time, '深夜');
      expect(state.location, '阁楼');
      expect(state.characters.containsKey('周叙'), isTrue);
      expect(state.characters['周叙']!.affinity, greaterThan(0));
      expect(state.characters['周叙']!.status, '迟疑');
      expect(state.characters['周叙']!.notes, '他握着一把旧钥匙。');
      expect(state.characters['林晚']!.at, isEmpty);
      expect(state.inventory, contains('旧钥匙'));
      expect(state.plotThreads, contains('谁在阁楼里等过你'));
      expect(
        state.roster.characters.map((RpRosterEntry entry) => entry.name),
        containsAll(<String>['林晚', '周叙']),
      );
      expect(
        state.roster.places.map((RpRosterEntry entry) => entry.name),
        contains('阁楼'),
      );
      expect(
        state.roster.items.map((RpRosterEntry entry) => entry.name),
        contains('旧钥匙'),
      );
      expect(
        state.roster.events.map((RpRosterEntry entry) => entry.name),
        contains('谁在阁楼里等过你'),
      );
      expect(find.byKey(RpSheetKeys.stateSaved), findsOneWidget);
      expect(find.textContaining('世界状态已保存'), findsOneWidget);

      await tester.ensureVisible(find.byKey(RpSheetKeys.roster('characters')));
      await tester.pumpAndSettle();
      expect(find.byKey(RpSheetKeys.roster('characters')), findsOneWidget);
      expect(find.byKey(RpSheetKeys.roster('places')), findsOneWidget);
      expect(find.byKey(RpSheetKeys.roster('items')), findsOneWidget);
      expect(find.byKey(RpSheetKeys.roster('events')), findsOneWidget);
    },
  );

  testWidgets('lore search, create, toggle, edit and delete work together', (
    WidgetTester tester,
  ) async {
    final _Seed seed = _seed();
    final RpLore hidden = seed.store.seedLore(
      seed.scene.id,
      title: '暗门',
      keys: const <String>['暗门', '钥匙'],
      content: '书架后面有一道暗门。',
    );
    seed.store.seedLore(seed.scene.id, title: '阁楼', content: '阁楼的窗总是关不严。');
    await _pumpStage(tester, seed);

    await tester.tap(find.byKey(RpStageScreen.settingsButtonKey));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(RpSheetKeys.loreSearch));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(RpSheetKeys.loreSearch), '钥匙');
    await tester.pumpAndSettle();
    expect(find.text('暗门'), findsWidgets);
    expect(find.text('阁楼'), findsNothing);

    await tester.tap(find.byKey(RpSheetKeys.panelAddLore));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(RpSheetKeys.loreTitle), '钥匙的来历');
    await tester.enterText(find.byKey(RpSheetKeys.loreContent), '钥匙是在雨里捡到的。');
    await tester.pump();
    await tester.tap(find.byKey(RpSheetKeys.loreSave));
    await tester.pumpAndSettle();
    expect(find.text('钥匙的来历'), findsOneWidget);

    final List<RpLore> lore = await seed.store.loreList(seed.scene.id);
    final RpLore created = lore.firstWhere(
      (RpLore item) => item.title == '钥匙的来历',
    );
    await tester.ensureVisible(
      find.byKey(RpSheetKeys.loreConstant(created.id)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(RpSheetKeys.loreConstant(created.id)));
    await tester.pumpAndSettle();
    expect(
      (await seed.store.loreList(seed.scene.id))
          .firstWhere((RpLore item) => item.id == created.id)
          .constant,
      isTrue,
    );

    await tester.ensureVisible(find.byKey(RpSheetKeys.loreEdit(hidden.id)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(RpSheetKeys.loreEdit(hidden.id)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(RpSheetKeys.loreContent), '改过的暗门说明。');
    await tester.pump();
    await tester.tap(find.byKey(RpSheetKeys.loreSave));
    await tester.pumpAndSettle();
    expect(
      (await seed.store.loreList(seed.scene.id))
          .firstWhere((RpLore item) => item.id == hidden.id)
          .content,
      '改过的暗门说明。',
    );

    await tester.ensureVisible(find.byKey(RpSheetKeys.loreDelete(hidden.id)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(RpSheetKeys.loreDelete(hidden.id)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(RpSheetKeys.confirmAction));
    await tester.pumpAndSettle();
    expect(
      (await seed.store.loreList(seed.scene.id))
          .any((RpLore item) => item.id == hidden.id),
      isFalse,
    );
  });

  testWidgets('recap block collapses and expands', (WidgetTester tester) async {
    final _Seed seed = _seed(recap: true);
    await _pumpStage(tester, seed);
    await tester.dragUntilVisible(
      find.byKey(RpTurnFeed.recapToggleKey),
      find.byKey(const Key('rp_turn_feed')),
      const Offset(0, 320),
    );
    await tester.pumpAndSettle();

    Text summary() =>
        tester.widget<Text>(find.byKey(const Key('rp_recap_summary')));
    expect(summary().maxLines, 3);

    await tester.tap(find.byKey(RpTurnFeed.recapToggleKey));
    await tester.pump();
    expect(summary().maxLines, isNull);
    expect(find.byKey(RpTurnFeed.recapCompactKey), findsOneWidget);

    await tester.tap(find.byKey(RpTurnFeed.recapToggleKey));
    await tester.pump();
    expect(summary().maxLines, 3);
    expect(find.byKey(RpTurnFeed.recapCompactKey), findsNothing);
  });

  testWidgets('compact shows a slim progress row and retries failure', (
    WidgetTester tester,
  ) async {
    final FakeRpStore store = FakeRpStore();
    final RpScene scene = store.seedScene(title: '很长的一夜');
    store.seedTurn(scene.id, kind: RpTurnKind.user, text: '开始吧。');
    store.seedTurn(
      scene.id,
      kind: RpTurnKind.narration,
      text: List<String>.filled(1100, '雨').join(),
    );
    store.seedTurn(
      scene.id,
      kind: RpTurnKind.assistant,
      text: List<String>.filled(1100, '灯').join(),
    );
    store.seedRecap(scene.id, summary: '旧提要。', coversThrough: 1);
    final _Seed seed = _Seed(
      store: store,
      scene: scene,
      user: store.seedTurn(scene.id, kind: RpTurnKind.user, text: '旧回合。'),
      narration: store.seedTurn(
        scene.id,
        kind: RpTurnKind.narration,
        text: '旧旁白。',
      ),
      assistant: store.seedTurn(
        scene.id,
        kind: RpTurnKind.assistant,
        text: '旧对白。',
      ),
    );
    await _pumpStage(tester, seed);
    await tester.dragUntilVisible(
      find.byKey(RpTurnFeed.recapToggleKey),
      find.byKey(const Key('rp_turn_feed')),
      const Offset(0, 320),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(RpTurnFeed.recapToggleKey));
    await tester.pump();
    await tester.ensureVisible(find.byKey(RpTurnFeed.recapCompactKey));
    await tester.pumpAndSettle();

    store.latency = const Duration(milliseconds: 300);
    store.failNextCompact = 1;
    await tester.tap(find.byKey(RpTurnFeed.recapCompactKey));
    await tester.pump();
    expect(find.byKey(RpStageScreen.compactProgressKey), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.byKey(RpStageScreen.compactErrorKey), findsOneWidget);
    expect(find.textContaining('整理前情失败'), findsOneWidget);

    store.latency = Duration.zero;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.byKey(RpStageScreen.compactErrorKey), findsNothing);
    expect(find.byKey(RpStageScreen.compactProgressKey), findsNothing);
    expect(find.text('前情提要已整理。'), findsOneWidget);
    final RpRecap? recap = await store.recap(scene.id);
    expect(recap, isNotNull);
    expect(recap!.summary, isNot('旧提要。'));
  });

  testWidgets(
    '1024dp stage caps the feed column and large text does not overflow',
    (WidgetTester tester) async {
      final _Seed wideSeed = _seed(recap: true);
      await _pumpStage(tester, wideSeed, size: const Size(1024, 1366));
      final Size feed = tester.getSize(find.byType(RpTurnFeed));
      expect(feed.width, lessThanOrEqualTo(841));
      expect(tester.takeException(), isNull);

      final _Seed largeSeed = _seed(recap: true, extraTurns: true);
      await _pumpStage(
        tester,
        largeSeed,
        size: const Size(390, 844),
        textScale: 1.8,
      );
      expect(find.byKey(RpStageScreen.screenKey), findsOneWidget);
      expect(tester.takeException(), isNull);
      _expectNoDeadButtons(tester);
    },
  );

  testWidgets('dark stage stays readable', (WidgetTester tester) async {
    final _Seed seed = _seed(recap: true);
    await _pumpStage(tester, seed, brightness: Brightness.dark);
    expect(find.text('雨夜书房'), findsOneWidget);
    expect(find.text('旁白'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
