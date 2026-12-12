import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foryou/models/luna_chat_models.dart';
import 'package:foryou/services/luna_photo_picker.dart';
import 'package:foryou/widgets/luna_chat_feed.dart';

const List<int> _kPng = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, //
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, //
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, //
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, //
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, //
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, //
  0x42, 0x60, 0x82,
];

class _PushObserver extends NavigatorObserver {
  final routes = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    routes.add(route);
    super.didPush(route, previousRoute);
  }
}

void main() {
  late Directory tempDir;
  late List<LunaPickedPhoto> photos;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('luna_photo_viewer_');
    photos = [
      for (var index = 0; index < 3; index++)
        LunaPickedPhoto(
          path: (File('${tempDir.path}/photo_$index.png')
                ..writeAsBytesSync(_kPng))
              .path,
          name: 'photo_$index.png',
        ),
    ];
  });

  tearDownAll(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Future<(String, _PushObserver)> pumpFeed(
    WidgetTester tester, {
    required bool isUser,
    required int photoCount,
    required bool group,
  }) async {
    final messageId = isUser ? 'user_photos' : 'ai_photos';
    final observer = _PushObserver();
    LunaGroupSpeaker speaker(LunaChatMessage message) =>
        (name: '小满', avatarPath: '');
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        home: Scaffold(
          body: LunaChatFeed(
            conversationId: group ? 'group_chat' : 'chat',
            groupSpeakerFor: group ? speaker : null,
            groupUserName: group ? '我' : null,
            messages: [
              LunaChatMessage(
                id: messageId,
                sender: isUser ? LunaMessageSender.user : LunaMessageSender.ai,
                photos: photos.take(photoCount).toList(),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (messageId, observer);
  }

  Finder hero(String messageId, int index) => find.byWidgetPredicate(
    (widget) => widget is Hero && widget.tag == (messageId, index),
  );

  for (final group in [false, true]) {
    for (final isUser in [true, false]) {
      for (final photoCount in [1, 2]) {
        testWidgets(
          '${group ? 'group' : 'private'} ${isUser ? 'user' : 'AI'} '
          '$photoCount photo(s) open the full-screen viewer',
          (tester) async {
            final (messageId, observer) = await pumpFeed(
              tester,
              isUser: isUser,
              photoCount: photoCount,
              group: group,
            );
            final initialRoutes = observer.routes.length;
            expect(
              find.byWidgetPredicate(
                (widget) =>
                    widget is Semantics &&
                    widget.properties.label == '查看图片',
              ),
              findsNWidgets(photoCount),
            );
            final tags = {
              for (final element in find.byType(Hero).evaluate())
                if (element.widget case Hero(:final tag)) tag,
            };
            expect(tags.length, greaterThanOrEqualTo(photoCount));

            for (var index = 0; index < photoCount; index++) {
              await tester.tap(hero(messageId, index));
              await tester.pumpAndSettle();
              expect(observer.routes, hasLength(initialRoutes + index + 1));
              expect(observer.routes.last, isA<PageRouteBuilder<void>>());
              Navigator.of(tester.element(find.byType(LunaChatFeed))).pop();
              await tester.pumpAndSettle();
            }
          },
        );
      }
    }
  }
}
