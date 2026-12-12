import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:foryou/theme/foryou_role_art.dart';
import 'package:foryou/widgets/foryou_role_deck.dart';

final _ids = [
  ForYouRoleArt.builtInCardId,
  for (var slot = 1; slot < 4; slot++)
    List.generate(
      100,
      (i) => 'ticket-$i',
    ).firstWhere((id) => ForYouRoleArt.paletteIndex(id) == slot),
];

Key _key(String id) => ValueKey('front-$id');
Finder _card(int index) => find.byKey(_key(_ids[index]));
final _stage = find.byKey(ForYouRoleDeck.gestureKey);
final _next = find.byKey(ForYouRoleDeck.nextKey);
final _previous = find.byKey(ForYouRoleDeck.previousKey);

Future<void> _pump(
  WidgetTester tester, {
  List<String>? ids,
  bool reduced = false,
  Size size = const Size(370, 430),
  ValueChanged<String>? onOpen,
  ValueChanged<String>? onMenu,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: child!,
      ),
      home: Scaffold(
        body: ForYouRoleDeck(
          tickets: [
            for (final id in ids ?? _ids)
              ForYouRoleTicket(
                id: id,
                interactionKey: _key(id),
                name: 'Name $id',
                preview: 'Preview $id',
                avatar: (size) => SizedBox.square(dimension: size),
                onOpen: () => onOpen?.call(id),
                onMenu: (_) => onMenu?.call(id),
                hasDraft: true,
                hasUnread: true,
                isPinned: true,
              ),
          ],
          builder: (context, backdrop, deck) => Stack(
            fit: StackFit.expand,
            children: [
              backdrop,
              Center(
                child: SizedBox.fromSize(size: size, child: deck),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

List<Color> _sky(WidgetTester tester) =>
    ((tester
                        .widget<DecoratedBox>(
                          find.byKey(ForYouRoleDeck.backdropKey),
                        )
                        .decoration
                    as BoxDecoration)
                .gradient
            as LinearGradient)
        .colors;

Future<void> _drag(
  WidgetTester tester,
  double dx, {
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) async {
  final gesture = await tester.startGesture(
    tester.getCenter(_stage),
    kind: kind,
  );
  await gesture.moveBy(Offset(dx, 0));
  await tester.pump(const Duration(milliseconds: 100));
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('reverse and forward wrap by pointer with live backdrop', (
    tester,
  ) async {
    final opened = <String>[];
    await _pump(tester, onOpen: opened.add);
    final start = _sky(tester);
    expect(_card(0), findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(_card(0)));
    await gesture.moveBy(const Offset(90, 0));
    await tester.pump(const Duration(milliseconds: 100));
    final intermediate = _sky(tester);
    expect(intermediate, isNot(start));
    expect(_card(0), findsOneWidget);
    await gesture.moveBy(const Offset(195, 0));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(_card(3), findsOneWidget);
    final end = _sky(tester);
    expect(end, isNot(intermediate));
    final mixed = intermediate.first.r;
    expect(
      mixed,
      inInclusiveRange(
        start.first.r < end.first.r ? start.first.r : end.first.r,
        start.first.r > end.first.r ? start.first.r : end.first.r,
      ),
    );
    await _drag(tester, -275, kind: PointerDeviceKind.mouse);
    expect(_card(0), findsOneWidget);
    expect(_sky(tester), start);
    expect(opened, isEmpty);
  });

  testWidgets('rebases after repeated looping and remaps by ID on reorder', (
    tester,
  ) async {
    await _pump(tester, reduced: true);
    for (var i = 0; i < 74; i++) {
      await tester.tap(_previous);
      await tester.pump();
    }
    expect(_card(2), findsOneWidget);
    final settled = _sky(tester);
    await _pump(
      tester,
      ids: [_ids[2], _ids[1], _ids[3], _ids[0]],
      reduced: true,
    );
    expect(_card(2), findsOneWidget);
    expect(_sky(tester), settled);
    await tester.tap(_next);
    await tester.pump();
    expect(_card(1), findsOneWidget);
  });

  testWidgets(
    'reduced motion snaps visuals and pointer crossing selects a card',
    (tester) async {
      await _pump(tester, reduced: true);
      final start = _sky(tester);
      final startRect = tester.getRect(_card(0));
      final gesture = await tester.startGesture(startRect.center);
      await gesture.moveBy(const Offset(-115, 0));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_sky(tester), start);
      expect(tester.getRect(_card(0)), startRect);
      await gesture.moveBy(const Offset(-140, 0));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_card(1), findsOneWidget);
      expect(tester.getRect(_card(1)), startRect);
      expect(_sky(tester), isNot(start));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_card(1), findsOneWidget);
    },
  );

  testWidgets('front supports pointer, long press, keyboard and semantics', (
    tester,
  ) async {
    final opened = <String>[];
    final managed = <String>[];
    final semantics = tester.ensureSemantics();
    await _pump(tester, onOpen: opened.add, onMenu: managed.add);
    await tester.tap(_card(0));
    await tester.longPress(_card(0));
    await tester.pumpAndSettle();
    expect(opened, [_ids[0]]);
    expect(managed, [_ids[0]]);
    final front = find.bySemanticsLabel('Name ${_ids[0]}');
    final node = tester.getSemantics(front);
    final data = node.getSemanticsData();
    expect(data.value, contains('已置顶，有未读消息，草稿'));
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.hasAction(SemanticsAction.longPress), isTrue);
    expect(data.hasAction(SemanticsAction.increase), isTrue);
    expect(data.hasAction(SemanticsAction.decrease), isTrue);
    expect(find.bySemanticsLabel('Name ${_ids[1]}'), findsNothing);
    node.owner!.performAction(node.id, SemanticsAction.increase);
    await tester.pumpAndSettle();
    expect(_card(1), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(_card(0), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, [_ids[0], _ids[0]]);
    semantics.dispose();
  });

  testWidgets('empty and single card have no paging or fake actions', (
    tester,
  ) async {
    final opened = <String>[];
    await _pump(tester, ids: [], onOpen: opened.add);
    expect(find.byType(PageView), findsNothing);
    expect(_stage, findsNothing);
    await _pump(
      tester,
      ids: [_ids[1]],
      onOpen: opened.add,
      size: const Size(280, 124),
    );
    expect(find.byType(PageView), findsNothing);
    expect(_next, findsNothing);
    await tester.tap(_card(1));
    expect(opened, [_ids[1]]);
    await _pump(tester, ids: _ids);
    expect(find.byType(PageView), findsOneWidget);
    expect(_card(1), findsOneWidget);
  });
}
