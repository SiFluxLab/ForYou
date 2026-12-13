import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:foryou/luna_home_page.dart';
import 'package:foryou/screens/luna_chat_list_screen.dart';
import 'package:foryou/src/rust/api/provider_config.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/foryou_role_deck.dart';
import 'package:foryou/widgets/foryou_weather_scene.dart';
import 'package:foryou/widgets/liquid_glass_surface.dart';
import 'package:foryou/widgets/luna_chat_feed.dart';
import 'package:foryou/widgets/luna_cover_file_image.dart';
import 'package:foryou/widgets/luna_cute_controls.dart';
import 'package:foryou/widgets/luna_floating_navigation_dock.dart';
import 'package:foryou/widgets/luna_page_route.dart';

import 'support/luna_test_io.dart';

void main() {
  testWidgets('short fractional drag reuses card faces with a large deck', (
    tester,
  ) async {
    var avatarBuilds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ForYouRoleDeck(
            tickets: List.generate(
              200,
              (index) => ForYouRoleTicket(
                id: 'performance-$index',
                interactionKey: ValueKey('front-$index'),
                name: 'Role $index',
                preview: 'A local fixture',
                avatar: (size) {
                  avatarBuilds++;
                  return SizedBox.square(dimension: size);
                },
                onOpen: () {},
                onMenu: (_) {},
              ),
            ),
            builder: (_, backdrop, deck) => Stack(
              fit: StackFit.expand,
              children: [
                backdrop,
                Center(child: SizedBox(width: 370, height: 420, child: deck)),
              ],
            ),
          ),
        ),
      ),
    );
    const front = ValueKey('front-0');
    final card = find.byKey(front);
    expect(avatarBuilds, inInclusiveRange(1, 5));
    final start = tester.getCenter(card);
    final finger = await tester.startGesture(start);
    // Stay inside the same nearby-face window; crossing into another ticket
    // is allowed to mount a new face. Pump at a synthetic 120 Hz interval.
    await finger.moveBy(const Offset(-24, 0));
    await tester.pump(const Duration(microseconds: 8333));
    final warmed = avatarBuilds;
    for (var i = 0; i < 8; i++) {
      await finger.moveBy(const Offset(-3, 0));
      await tester.pump(const Duration(microseconds: 8333));
      expect(avatarBuilds, warmed, reason: 'avatar rebuilt on drag step $i');
    }
    expect(tester.getCenter(card).dx, lessThan(start.dx));
    await finger.cancel();
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dock backdrop stays bounded to the Dock, not the viewport', (
    tester,
  ) async {
    for (final width in [360.0, 1200.0]) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: LunaFloatingNavigationDock(
                destinations: List.generate(
                  3,
                  (index) => LunaDockDestination(
                    key: ValueKey(index),
                    label: 'Tab $index',
                    icon: (_, _) => const SizedBox.square(dimension: 20),
                  ),
                ),
                selectedIndex: 0,
                accentColor: Colors.blue,
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      final dock = find.byKey(LunaFloatingNavigationDock.dockKey);
      final glass = find.descendant(
        of: dock,
        matching: find.byType(LiquidGlassBackdrop),
      );
      final clip = find.ancestor(of: glass, matching: find.byType(ClipPath));
      expect(clip, findsWidgets);
      expect(tester.getSize(glass), tester.getSize(dock));
      final size = tester.getSize(glass);
      expect(size.height, LunaFloatingNavigationDock.barHeight);
      expect(size.width, lessThan(width));
      expect(size.width, lessThanOrEqualTo(376));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'Home weather repaints without widget rebuilds or Dock sampling',
    (tester) async {
      final debugOverride = ForYouWeatherScene.debugDisableAutomaticMotion;
      ForYouWeatherScene.debugDisableAutomaticMotion = false;
      addTearDown(
        () => ForYouWeatherScene.debugDisableAutomaticMotion = debugOverride,
      );
      await tester.pumpWidget(
        MaterialApp(theme: buildLunaTheme(), home: const LunaHomePage()),
      );
      final dock = find.byKey(LunaFloatingNavigationDock.dockKey);
      expect(
        find.descendant(of: dock, matching: find.byType(LiquidGlassBackdrop)),
        findsNothing,
      );
      expect(
        find.descendant(
          of: dock,
          matching: find.byKey(const Key('foryou_weather_dock_surface')),
        ),
        findsOneWidget,
      );
      final weather = find.byType(ForYouWeatherScene);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.descendant(of: weather, matching: find.byType(RepaintBoundary)),
      );
      // Let catalog I/O and glass program loads complete first.
      await pumpUntilIo(
        tester,
        () => tester
            .widget<LunaChatListScreen>(find.byType(LunaChatListScreen))
            .dataReady,
      );
      await tester.runAsync(LiquidGlassShaderCache.preloadAll);
      await tester.pump(const Duration(seconds: 1));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 42));
      }
      boundary.debugResetMetrics();
      final dirtyWidgets = <String>[];
      final previous = debugOnRebuildDirtyWidget;
      try {
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          dirtyWidgets.add(element.widget.runtimeType.toString());
        };
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 42));
        }
      } finally {
        debugOnRebuildDirtyWidget = previous;
      }
      expect(boundary.debugAsymmetricPaintCount, greaterThan(1));
      expect(dirtyWidgets, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Home explicitly closes the weather gate during tab fade-out', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: buildLunaTheme(), home: const LunaHomePage()),
    );
    final weather = find.byType(ForYouWeatherScene, skipOffstage: false);
    expect(weather, findsOneWidget);
    expect(tester.widget<ForYouWeatherScene>(weather).visible, isTrue);

    await tester.tap(find.byKey(LunaHomePage.tabMomentsKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(ForYouWeatherScene), findsOneWidget);
    expect(TickerMode.valuesOf(tester.element(weather)).enabled, isTrue);
    expect(tester.widget<ForYouWeatherScene>(weather).visible, isFalse);

    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(ForYouWeatherScene), findsNothing);
    await tester.tap(find.byKey(LunaHomePage.tabLunaKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.widget<ForYouWeatherScene>(weather).visible, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'a non-opaque route silences real weather while tickers stay on',
    (tester) async {
      final debugOverride = ForYouWeatherScene.debugDisableAutomaticMotion;
      ForYouWeatherScene.debugDisableAutomaticMotion = false;
      addTearDown(
        () => ForYouWeatherScene.debugDisableAutomaticMotion = debugOverride,
      );
      final nav = GlobalKey<NavigatorState>();
      final page = ValueNotifier<double>(0);
      addTearDown(page.dispose);
      var paints = 0;
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          home: SizedBox.expand(
            child: ForYouWeatherScene(
              page: page,
              fps: 24,
              resolve: () {
                paints++;
                return (
                  from: ForYouWeatherKind.hillLake,
                  to: ForYouWeatherKind.blossom,
                  progress: page.value,
                );
              },
            ),
          ),
        ),
      );
      final firstPaint = paints;
      await tester.pump(const Duration(milliseconds: 100));
      expect(paints, greaterThan(firstPaint));

      unawaited(
        nav.currentState!.push<void>(
          PageRouteBuilder<void>(
            opaque: false,
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (_, _, _) => const Center(child: Text('modal')),
          ),
        ),
      );
      await tester.pump();
      final weather = find.byType(ForYouWeatherScene);
      expect(weather, findsOneWidget);
      expect(TickerMode.valuesOf(tester.element(weather)).enabled, isTrue);
      final coveredPaints = paints;
      page.value = .25;
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 120));
      }
      expect(paints, coveredPaints);
      expect(tester.binding.hasScheduledFrame, isFalse);

      nav.currentState!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(paints, greaterThan(coveredPaints));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('settled opaque glass route mutes a retained normal ticker', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    var ticks = 0;
    const counter = ValueKey('foreground-tick-probe');
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        home: LunaRootRouteParallaxHost(
          child: _TickProbe(key: counter, onTick: () => ticks++),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 16));
    expect(ticks, greaterThan(0));
    unawaited(
      nav.currentState!.push(
        LunaGlassPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('cover')),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    final probe = find.byKey(counter, skipOffstage: false);
    expect(probe, findsOneWidget);
    expect(TickerMode.valuesOf(tester.element(probe)).enabled, isFalse);
    final coveredTicks = ticks;
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(ticks, coveredTicks);
    nav.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 16));
    expect(TickerMode.valuesOf(tester.element(probe)).enabled, isTrue);
    expect(ticks, greaterThan(coveredTicks));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('chat without wallpaper confines animated weather to the top', (
    tester,
  ) async {
    final debugOverride = ForYouWeatherScene.debugDisableAutomaticMotion;
    ForYouWeatherScene.debugDisableAutomaticMotion = false;
    addTearDown(
      () => ForYouWeatherScene.debugDisableAutomaticMotion = debugOverride,
    );
    const appearance = AppearanceConfigDto(
      presetId: 'fixture',
      accentColor: 0xFFE380AA,
      chatBgColor: 0xFF202530,
      chatBgImagePath: '',
      settingsBgColor: 0xFFFFEEE0,
      settingsBgImagePath: '',
      userBubbleColor: 0xFF34518F,
      aiBubbleColor: 0xFF295343,
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LunaPageBackdrop(
            isChat: true,
            roleSceneId: 'luna_default',
            preview: appearance,
            child: LunaChatFeed(conversationId: null, messages: []),
          ),
        ),
      ),
    );
    final weather = find.byType(ForYouWeatherScene);
    expect(weather, findsOneWidget);
    final scene = tester.widget<ForYouWeatherScene>(weather);
    expect(scene.chat, isTrue);
    expect(scene.reduceMotion, isFalse);
    final context = tester.element(weather);
    expect(
      tester.getSize(weather).height,
      lessThanOrEqualTo(MediaQuery.sizeOf(context).height * .4),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 42));
      expect(tester.binding.transientCallbackCount, 0);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final scene in ['luna_default', 'group:fixture']) {
    testWidgets('chat $scene keeps its wallpaper and has no recurring paint', (
      tester,
    ) async {
      final debugOverride = ForYouWeatherScene.debugDisableAutomaticMotion;
      ForYouWeatherScene.debugDisableAutomaticMotion = false;
      addTearDown(
        () => ForYouWeatherScene.debugDisableAutomaticMotion = debugOverride,
      );
      final fixtureDir = Directory.systemTemp.createTempSync(
        'foryou_wallpaper_',
      );
      addTearDown(() => fixtureDir.deleteSync(recursive: true));
      final file = File('${fixtureDir.path}/user.png')
        ..writeAsBytesSync(base64Decode(_wallpaperPng));
      final wallpaper = file.path;
      final appearance = AppearanceConfigDto(
        presetId: 'fixture',
        accentColor: 0xFFE380AA,
        chatBgColor: 0xFF202530,
        chatBgImagePath: wallpaper,
        settingsBgColor: 0xFFFFEEE0,
        settingsBgImagePath: '',
        userBubbleColor: 0xFF34518F,
        aiBubbleColor: 0xFF295343,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LunaPageBackdrop(
              isChat: true,
              roleSceneId: scene,
              preview: appearance,
              child: const LunaChatFeed(conversationId: null, messages: []),
            ),
          ),
        ),
      );
      final image = find.byType(LunaCoverFileImage);
      await pumpUntilIo(tester, () => image.evaluate().isNotEmpty);
      await waitForFileImages(tester);
      final paintedImage = find.descendant(
        of: image,
        matching: find.byType(RawImage),
      );
      expect(tester.widget<RawImage>(paintedImage).image, isNotNull);
      final atmosphere = find.byKey(LunaPageBackdrop.roleAtmosphereKey);
      final feed = find.byType(LunaChatFeed);
      expect(tester.widget<LunaCoverFileImage>(image).path, wallpaper);
      expect(atmosphere, findsOneWidget);
      expect(LunaBackdropStyle.scenicOf(tester.element(feed)), isTrue);
      expect(LunaBackdropStyle.solidColorOf(tester.element(feed)), isNull);
      expect(find.byType(ForYouRoleDeck), findsNothing);
      expect(find.byType(ForYouWeatherScene), findsNothing);
      // Give one-shot transitions time to finish, then check an otherwise
      // idle chat schedules no per-vsync animation callbacks or new frames.
      await tester.pump(const Duration(seconds: 2));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.binding.transientCallbackCount, 0);
        expect(tester.binding.hasScheduledFrame, isFalse);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

// Opaque 4×4 image, independent of bundled app artwork.
const _wallpaperPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAAEElEQVR4nGMwipwCRwzEcQDMgxHxEGK4VgAAAABJRU5ErkJggg==';

class _TickProbe extends StatefulWidget {
  const _TickProbe({required super.key, required this.onTick});

  final VoidCallback onTick;

  @override
  State<_TickProbe> createState() => _TickProbeState();
}

class _TickProbeState extends State<_TickProbe>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..addListener(widget.onTick);

  @override
  void initState() {
    super.initState();
    _clock.repeat();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
