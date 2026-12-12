import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foryou/luna_chat_engine.dart';
import 'package:foryou/luna_chat_screen.dart';
import 'package:foryou/models/luna_chat_models.dart';
import 'package:foryou/services/luna_chat_storage.dart';
import 'package:foryou/services/luna_photo_picker.dart';
import 'package:foryou/services/luna_rust_bridge.dart';
import 'package:foryou/widgets/liquid_glass_input_bar.dart';
import 'package:foryou/widgets/luna_chat_feed.dart';
import 'package:foryou/widgets/luna_cover_file_image.dart';
import 'package:foryou/widgets/luna_page_route.dart';

import 'support/luna_test_io.dart';
import 'support/private_chat_fixture.dart';

// Uncompressed 24-bit BMP with opaque, non-square, distinguishable pixels.
// Generating it avoids both async setup and fixtures that only look like PNGs.
Uint8List _photoBytes(int width, int height, int red) {
  final stride = ((width * 3 + 3) ~/ 4) * 4;
  final bytes = Uint8List(54 + stride * height);
  final header = ByteData.sublistView(bytes);
  bytes[0] = 0x42;
  bytes[1] = 0x4d;
  header.setUint32(2, bytes.length, Endian.little);
  header.setUint32(10, 54, Endian.little);
  header.setUint32(14, 40, Endian.little);
  header.setUint32(18, width, Endian.little);
  header.setUint32(22, height, Endian.little);
  header.setUint16(26, 1, Endian.little);
  header.setUint16(28, 24, Endian.little);
  for (var row = 0; row < height; row++) {
    for (var col = 0; col < width; col++) {
      final offset = 54 + row * stride + col * 3;
      bytes[offset] = 12;
      bytes[offset + 1] = 142;
      bytes[offset + 2] = red;
    }
  }
  return bytes;
}

class _PushObserver extends NavigatorObserver {
  final routes = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    routes.add(route);
    super.didPush(route, previousRoute);
  }
}

Finder _cover(String path) => find.byWidgetPredicate(
  (widget) => widget is LunaCoverFileImage && widget.path == path,
);

Finder _original(String path) => find.byWidgetPredicate(
  (widget) =>
      widget is Image &&
      widget.image is LunaOriginalFileImage &&
      (widget.image as LunaOriginalFileImage).file.path == path,
);

Future<RenderImage> _decodedImage(WidgetTester tester, Finder owner) async {
  final raw = find.descendant(of: owner, matching: find.byType(RawImage));
  await pumpUntilIo(tester, () {
    return raw.evaluate().length == 1 &&
        tester.renderObject<RenderImage>(raw).image != null;
  });
  return tester.renderObject<RenderImage>(raw);
}

final _viewer = find.byType(InteractiveViewer);
final _close = find.bySemanticsLabel('关闭图片');

Future<void> _tapPhoto(
  WidgetTester tester,
  LunaPickedPhoto photo, {
  required int expectedWidth,
}) async {
  final cover = _cover(photo.path);
  expect(cover.hitTestable(), findsOneWidget);
  await tester.tap(cover);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  expect(_viewer, findsOneWidget);
  expect(_close, findsOneWidget);
  final rendered = await _decodedImage(tester, _original(photo.path));
  expect(rendered.image!.width, expectedWidth);
  expect(rendered.image!.height, 13);
  final pixels = await tester.runAsync(() => rendered.image!.toByteData());
  expect(pixels!.getUint8(0), 255 - (expectedWidth - 23) ~/ 7);
  expect(pixels.getUint8(3), 255);
  expect(rendered.fit, BoxFit.contain);
  expect(rendered.size.shortestSide, greaterThan(200));
  expect(tester.takeException(), isNull);
}

Future<void> _closeViewer(WidgetTester tester) async {
  await tester.tap(_close);
  await tester.pumpAndSettle();
  expect(_viewer, findsNothing);
}

void main() {
  late Directory tempDir;
  late List<LunaPickedPhoto> photos;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('luna_photo_viewer_');
    photos = [
      for (var index = 0; index < 3; index++)
        LunaPickedPhoto(
          path:
              (File('${tempDir.path}/photo_$index.bmp')..writeAsBytesSync(
                    _photoBytes(23 + index * 7, 13, 255 - index),
                  ))
                  .path,
          name: 'photo_$index.bmp',
        ),
    ];
    addTearDown(() => tempDir.deleteSync(recursive: true));
  });

  Future<_PushObserver> pumpFeed(
    WidgetTester tester, {
    bool group = true,
    bool isUser = true,
    bool reducedMotion = false,
    String text = '',
    required List<LunaPickedPhoto> attachments,
    ValueChanged<String>? onReply,
  }) async {
    final observer = _PushObserver();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(disableAnimations: reducedMotion),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              LunaGlassPageRoute<void>(
                builder: (_) => Scaffold(
                  body: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () {}, // The real chat pages close the composer.
                    child: LunaChatFeed(
                      conversationId: group ? 'group_chat' : 'chat',
                      groupSpeakerFor: group
                          ? (_) => (name: '小满', avatarPath: '')
                          : null,
                      groupUserName: group ? '我' : null,
                      onReply: onReply ?? (_) {},
                      messages: [
                        LunaChatMessage(
                          id: 'photos',
                          sender: isUser
                              ? LunaMessageSender.user
                              : LunaMessageSender.ai,
                          text: text,
                          photos: attachments,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            child: const Text('聊天'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('聊天'));
    await tester.pumpAndSettle();
    return observer;
  }

  for (final group in [false, true]) {
    for (final isUser in [true, false]) {
      for (final count in [1, 3]) {
        testWidgets('${group ? 'group' : 'private'} ${isUser ? 'user' : 'AI'} '
            '$count photo(s) with text paint and open the matching original', (
          tester,
        ) async {
          tester.view.physicalSize = const Size(390, 760);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final attachments = photos.take(count).toList();
          final observer = await pumpFeed(
            tester,
            group: group,
            isUser: isUser,
            text: '图片和文字一起发送',
            attachments: attachments,
          );
          expect(find.text('图片和文字一起发送'), findsOneWidget);
          expect(find.byType(LunaCoverFileImage), findsNWidgets(count));
          for (final (index, photo) in attachments.indexed) {
            final thumbnail = await _decodedImage(tester, _cover(photo.path));
            expect(thumbnail.fit, BoxFit.cover);
            expect(thumbnail.image!.width, 23 + index * 7);
          }
          if (count == 3) {
            final first = tester.getRect(_cover(attachments[0].path));
            final second = tester.getRect(_cover(attachments[1].path));
            final third = tester.getRect(_cover(attachments[2].path));
            expect(first.top, second.top);
            expect(first.right, lessThan(second.left));
            expect(first.bottom, lessThan(third.top));
          }
          for (final (index, photo) in attachments.indexed) {
            await _tapPhoto(tester, photo, expectedWidth: 23 + index * 7);
            await _closeViewer(tester);
          }
          expect(observer.routes, hasLength(2 + count));
        });
      }
    }
  }

  testWidgets('group avatar clearance does not collapse a compact photo grid', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(200, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpFeed(tester, isUser: false, attachments: photos);
    final first = tester.getRect(_cover(photos[0].path));
    final second = tester.getRect(_cover(photos[1].path));
    final third = tester.getRect(_cover(photos[2].path));
    expect(first.top, second.top);
    expect(first.right, lessThan(second.left));
    expect(first.bottom, lessThan(third.top));
    expect(_cover(photos[1].path).hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('cold original has a nonzero Hero destination before decoding', (
    tester,
  ) async {
    final photo = photos.first;
    await pumpFeed(tester, attachments: [photo]);
    await _decodedImage(tester, _cover(photo.path));
    await tester.tap(_cover(photo.path));
    await tester.pump();

    final viewerHero = find.descendant(
      of: find.byType(InteractiveViewer, skipOffstage: false),
      matching: find.byType(Hero, skipOffstage: false),
      skipOffstage: false,
    );
    expect(tester.getSize(viewerHero).shortestSide, greaterThan(200));
    await tester.pump(const Duration(milliseconds: 350));
    await _decodedImage(tester, _original(photo.path));
    await _closeViewer(tester);
  });

  testWidgets('long press, swipe to quote and zoom do not swallow photo taps', (
    tester,
  ) async {
    final replies = <String>[];
    final photo = photos.first;
    final cover = _cover(photo.path);
    final observer = await pumpFeed(
      tester,
      attachments: [photo],
      onReply: replies.add,
      reducedMotion: true,
    );
    await _decodedImage(tester, cover);
    await tester.longPress(cover);
    await tester.pumpAndSettle();
    expect(find.text('引用'), findsOneWidget);
    expect(_viewer, findsNothing);
    await tester.tap(find.text('引用'));
    await tester.pumpAndSettle();
    expect(replies, ['photos']);

    await tester.drag(cover, const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(replies, ['photos', 'photos']);
    expect(observer.routes, hasLength(2));

    await _tapPhoto(tester, photo, expectedWidth: 23);
    final controller = tester
        .widget<InteractiveViewer>(_viewer)
        .transformationController!;
    expect(controller.value.getMaxScaleOnAxis(), 1);
    final center = tester.getCenter(_viewer);
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(controller.value.getMaxScaleOnAxis(), closeTo(2.5, 0.01));
    await _closeViewer(tester);
  });

  for (final corrupt in [false, true]) {
    testWidgets(
      '${corrupt ? 'corrupt' : 'missing'} file gives a closable error',
      (tester) async {
        final file = File('${tempDir.path}/unavailable.bmp');
        if (corrupt) file.writeAsStringSync('not a photo');
        final photo = LunaPickedPhoto(path: file.path, name: 'unavailable.bmp');
        await pumpFeed(tester, attachments: [photo]);
        await tester.tap(_cover(photo.path));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(_viewer, findsOneWidget);
        await pumpUntilIo(
          tester,
          () => find.text('无法加载原图').evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _closeViewer(tester);
        expect(_cover(photo.path).hitTestable(), findsOneWidget);
      },
    );
  }

  testWidgets(
    'private composer sends local photos and the restored page opens them',
    (tester) async {
      LunaChatStorage.storageDirOverride = tempDir.path;
      LunaChatStorage.openPrivateChatForTest = (path) async =>
          privateChatFixture(path);
      addTearDown(LunaChatStorage.resetForTest);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const media = MethodChannel('com.foryou.app/media');
      var pick = 0;
      messenger.setMockMethodCallHandler(media, (call) async {
        if (call.method != 'pickPhoto') return null;
        final photo = photos[pick++];
        return {'path': photo.path, 'name': photo.name};
      });
      addTearDown(() => messenger.setMockMethodCallHandler(media, null));

      final card = LunaRustBridge.activeCharacterCard.id;
      Future<LunaChatEngine> mount() async {
        final engine = LunaChatEngine();
        unawaited(engine.enterRoleChat(card));
        await tester.pumpWidget(
          MaterialApp(
            home: LunaChatScreen(cardId: card, engine: engine),
          ),
        );
        await waitForComposer(tester);
        await tester.pumpAndSettle();
        return engine;
      }

      var engine = await mount();
      final send = find.byKey(LiquidGlassInputBar.sendButtonKey);
      for (var i = 0; i < 2; i++) {
        if (send.evaluate().isEmpty) {
          await tester.tap(find.byKey(LiquidGlassInputBar.plusButtonKey));
        } else {
          await tester.longPress(send);
        }
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(LiquidGlassInputBar.photoActionKey));
        await pumpUntilIo(
          tester,
          () =>
              tester
                  .widget<LiquidGlassInputBar>(find.byType(LiquidGlassInputBar))
                  .photos
                  .length ==
              i + 1,
        );
        await tester.pumpAndSettle();
      }
      await tester.enterText(find.byType(TextField), '刚刚发送的文字和照片');
      await tester.pumpAndSettle();
      await tester.tap(send);
      await tester.pump();
      final sent = engine.visibleMessagesForCard(card).first;
      expect(sent.text, '刚刚发送的文字和照片');
      expect(sent.photos.map((p) => p.name), photos.take(2).map((p) => p.name));
      expect(sent.photos.first.path, isNot(photos.first.path));

      // Tap the displayed tile during the outgoing bubble entrance, not a
      // synthetic gesture callback or a feed only built after settling.
      await tester.pump(const Duration(milliseconds: 180));
      final sentSecond = sent.photos[1];
      await _tapPhoto(tester, sentSecond, expectedWidth: 30);
      await _closeViewer(tester);

      final history = await readWidgetPrivateHistory(tester);
      expect(
        history!.messagesByConversation.values.single.first.photos,
        sent.photos,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      engine.dispose();
      // Simulate picker cache eviction; history must use its own copies.
      for (final photo in photos) {
        File(photo.path).deleteSync();
      }

      engine = await mount();
      final restored = engine.visibleMessagesForCard(card).first;
      expect(restored.photos, sent.photos);
      await _tapPhoto(tester, restored.photos.first, expectedWidth: 23);
      await _closeViewer(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      engine.dispose();
    },
  );
}
