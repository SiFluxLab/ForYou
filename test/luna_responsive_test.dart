import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foryou/models/luna_chat_models.dart';
import 'package:foryou/theme/luna_responsive.dart';
import 'package:foryou/widgets/luna_chat_feed.dart';

void main() {
  group('LunaResponsive breakpoints', () {
    testWidgets('360x800 is compact with a phone gutter', (tester) async {
      _setViewport(tester, const Size(360, 800));
      final metrics = await _measure(tester);
      expect(metrics.breakpoint, LunaBreakpoint.compact);
      // Content max is wider than the viewport, so no cap is applied on phones.
      expect(metrics.contentMaxWidth, 720.0);
      expect(metrics.gutter, 16.0);
      expect(metrics.isWide, isFalse);
    });

    testWidgets('800x1280 is medium and stays single column', (tester) async {
      _setViewport(tester, const Size(800, 1280));
      final metrics = await _measure(tester);
      expect(metrics.breakpoint, LunaBreakpoint.medium);
      expect(metrics.contentMaxWidth, 720.0);
      expect(metrics.gutter, 20.0);
      expect(metrics.isWide, isFalse);
    });

    testWidgets('1280x800 is large, wide and capped at 960', (tester) async {
      _setViewport(tester, const Size(1280, 800));
      final metrics = await _measure(tester);
      expect(metrics.breakpoint, LunaBreakpoint.large);
      expect(metrics.contentMaxWidth, 960.0);
      expect(metrics.gutter, 32.0);
      expect(metrics.isWide, isTrue);
    });

    testWidgets('840x1100 is expanded, wide and capped at 840', (tester) async {
      _setViewport(tester, const Size(840, 1100));
      final metrics = await _measure(tester);
      expect(metrics.breakpoint, LunaBreakpoint.expanded);
      expect(metrics.contentMaxWidth, 840.0);
      expect(metrics.gutter, 28.0);
      expect(metrics.isWide, isTrue);
    });

    testWidgets('short landscape windows compress the chat clearances', (
      tester,
    ) async {
      _setViewport(tester, const Size(900, 420));
      late double top;
      late double bottom;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              top = LunaResponsive.chatTopClearance(context);
              bottom = LunaResponsive.chatBottomClearance(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(top, 72.0);
      expect(bottom, 24.0);
    });
  });

  group('LunaChatFeed wide layout', () {
    testWidgets('1024x1366 centers the conversation column at max 720dp', (
      tester,
    ) async {
      _setViewport(tester, const Size(1024, 1366));
      await _pumpFeed(tester, 'wide');
      await tester.pumpAndSettle();

      final column = find.byKey(LunaChatFeed.contentColumnKey);
      expect(column, findsOneWidget);
      final Rect rect = tester.getRect(column);
      expect(rect.width, lessThanOrEqualTo(720.0));
      expect(rect.width, closeTo(720.0, 1.0));
      expect(rect.center.dx, closeTo(1024 / 2, 0.5));

      final Rect bubble = tester.getRect(
        find.byKey(LunaChatFeed.aiBubbleKey('wide')),
      );
      expect(bubble.width, lessThanOrEqualTo(720.0));
      expect(bubble.left, greaterThanOrEqualTo(rect.left));
    });

    testWidgets('800x600 keeps the legacy full-width column', (tester) async {
      _setViewport(tester, const Size(800, 600));
      await _pumpFeed(tester, 'medium');
      await tester.pumpAndSettle();

      expect(find.byKey(LunaChatFeed.contentColumnKey), findsNothing);
      final Rect feed = tester.getRect(find.byKey(LunaChatFeed.feedListKey));
      expect(feed.width, 800.0);
    });
  });
}

void _setViewport(WidgetTester tester, Size logicalSize) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = logicalSize;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

typedef _ResponsiveMetrics = ({
  LunaBreakpoint breakpoint,
  double contentMaxWidth,
  double gutter,
  bool isWide,
});

Future<_ResponsiveMetrics> _measure(WidgetTester tester) async {
  late LunaBreakpoint breakpoint;
  late double contentMaxWidth;
  late double gutter;
  late bool isWide;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) {
          breakpoint = LunaResponsive.of(context);
          contentMaxWidth = LunaResponsive.contentMaxWidth(context);
          gutter = LunaResponsive.gutter(context);
          isWide = LunaResponsive.isWide(context);
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  return (
    breakpoint: breakpoint,
    contentMaxWidth: contentMaxWidth,
    gutter: gutter,
    isWide: isWide,
  );
}

Future<void> _pumpFeed(WidgetTester tester, String id) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: LunaChatFeed(
        conversationId: id,
        messages: [
          LunaChatMessage(
            id: id,
            sender: LunaMessageSender.ai,
            sentAtMs: 1000,
            text: 'Wide screen bubble',
          ),
        ],
      ),
    ),
  ),
);
