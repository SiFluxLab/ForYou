import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:foryou/screens/luna_chat_list_screen.dart';
import 'package:foryou/widgets/foryou_role_deck.dart';

/// Visits a conversation through the same visible next-ticket control a user
/// can use, without assuming every conversation is mounted or tappable.
Future<Finder> selectForYouTicket(WidgetTester tester, Key key) async {
  final ticket = find.byKey(key);
  final next = find.byKey(ForYouRoleDeck.nextKey);
  final count = tester
      .widget<ForYouRoleDeck>(find.byType(ForYouRoleDeck))
      .tickets
      .length;
  for (var i = 0; i < count && ticket.evaluate().isEmpty; i++) {
    await tester.tap(next);
    await tester.pumpAndSettle();
  }
  expect(ticket, findsOneWidget);
  return ticket;
}

Future<void> tapForYouRole(WidgetTester tester, String id) async {
  final ticket = await selectForYouTicket(
    tester,
    LunaChatListScreen.roleTileKey(id),
  );
  await tester.tap(ticket);
}
