import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foryou/widgets/luna_page_route.dart';

const _android = TargetPlatformVariant(<TargetPlatform>{
  TargetPlatform.android,
});
const _rootBody = ValueKey('root body');
const _pageBody = ValueKey('glass page body');

Future<Object?> _sendBack(
  WidgetTester tester,
  String method, [
  Object? args,
]) async {
  const channel = SystemChannels.backGesture;
  final reply = await tester.binding.defaultBinaryMessenger
      .handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, args)),
        null,
      );
  return channel.codec.decodeEnvelope(reply!);
}

Map<String, Object> _touchEvent(double progress, {int edge = 0}) => {
  'progress': progress,
  'swipeEdge': edge,
  'touchOffset': <double>[edge == 0 ? 40 : 760, 300],
};

class _BackObserver extends NavigatorObserver {
  int starts = 0;
  int stops = 0;
  final List<Route<dynamic>> pops = [];

  @override
  void didStartUserGesture(
    Route<dynamic> route,
    Route<dynamic>? previousRoute,
  ) {
    starts++;
  }

  @override
  void didStopUserGesture() => stops++;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      pops.add(route);
}

Future<({NavigatorState nav, _BackObserver observer})> _mountApp(
  WidgetTester tester, {
  bool reduceMotion = false,
  bool accessibleNavigation = false,
  double systemEdgeInset = 0,
}) async {
  final navigatorKey = GlobalKey<NavigatorState>();
  final observer = _BackObserver();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigatorKey,
      navigatorObservers: [observer],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: reduceMotion,
          accessibleNavigation: accessibleNavigation,
          systemGestureInsets: EdgeInsets.only(left: systemEdgeInset),
        ),
        child: child!,
      ),
      home: const LunaRootRouteParallaxHost(
        child: Scaffold(
          body: Center(child: Text('Home', key: _rootBody)),
        ),
      ),
    ),
  );
  return (nav: navigatorKey.currentState!, observer: observer);
}

Future<LunaGlassPageRoute<void>> _pushGlass(
  WidgetTester tester,
  NavigatorState nav, {
  WidgetBuilder? builder,
}) async {
  final route = LunaGlassPageRoute<void>(
    builder:
        builder ??
        (_) => const Scaffold(
          body: Center(child: Text('Glass', key: _pageBody)),
        ),
  );
  unawaited(nav.push(route));
  await tester.pumpAndSettle();
  return route;
}

void main() {
  testWidgets(
    'system back channel follows initial and changing progress, then springs back',
    (tester) async {
      final (:nav, :observer) = await _mountApp(tester);
      final route = await _pushGlass(tester, nav);
      final page = find.byKey(_pageBody);
      final atRest = tester.getCenter(page).dx;
      final root = find.byKey(_rootBody, skipOffstage: false);
      final rootAtRest = tester.getCenter(root).dx;

      expect(
        await _sendBack(tester, 'startBackGesture', _touchEvent(.2)),
        isTrue,
      );
      await tester.pump();
      expect(nav.userGestureInProgress, isTrue);
      expect(route.animation!.value, closeTo(.8, .0001));
      final atStart = tester.getCenter(page).dx;
      expect(atStart, greaterThan(atRest));

      await _sendBack(tester, 'updateBackGestureProgress', _touchEvent(.6));
      await tester.pump();
      final during = tester.getCenter(page).dx;
      expect(during, greaterThan(atStart));
      expect(tester.getCenter(root).dx, greaterThan(rootAtRest));

      await _sendBack(tester, 'updateBackGestureProgress', _touchEvent(.35));
      await tester.pump();
      final beforeCancel = tester.getCenter(page).dx;
      expect(beforeCancel, inExclusiveRange(atStart, during));
      await _sendBack(tester, 'cancelBackGesture');
      await tester.pump();
      expect(tester.getCenter(page).dx, closeTo(beforeCancel, .001));
      await tester.pump(const Duration(milliseconds: 65));
      expect(tester.getCenter(page).dx, inExclusiveRange(atRest, beforeCancel));
      await tester.pumpAndSettle();
      expect(tester.getCenter(page).dx, closeTo(atRest, .001));
      expect(route.isCurrent, isTrue);
      expect(nav.userGestureInProgress, isFalse);
      expect((observer.starts, observer.stops), (1, 1));
      expect(observer.pops, isEmpty);
    },
    variant: _android,
  );

  testWidgets(
    'right-edge system commit continues the same animation and pops only the captured route',
    (tester) async {
      final (:nav, :observer) = await _mountApp(tester);
      final underneath = await _pushGlass(
        tester,
        nav,
        builder: (_) => const Scaffold(body: Text('Underneath')),
      );
      final route = await _pushGlass(tester, nav);
      final page = find.byKey(_pageBody);
      final atRest = tester.getCenter(page).dx;

      expect(
        await _sendBack(tester, 'startBackGesture', _touchEvent(0, edge: 1)),
        isTrue,
      );
      await _sendBack(
        tester,
        'updateBackGestureProgress',
        _touchEvent(.4, edge: 1),
      );
      await tester.pump();
      final beforeCommit = tester.getCenter(page).dx;
      expect(beforeCommit, lessThan(atRest));
      expect(underneath.secondaryAnimation!.value, closeTo(.6, .001));

      await _sendBack(tester, 'commitBackGesture');
      await tester.pump();
      expect(tester.getCenter(page).dx, closeTo(beforeCommit, .001));
      await tester.pump(const Duration(milliseconds: 65));
      expect(tester.getCenter(page).dx, lessThan(beforeCommit));
      await tester.pumpAndSettle();
      expect(observer.pops, [route]);
      expect(underneath.isCurrent, isTrue);
      expect(nav.userGestureInProgress, isFalse);
      expect((observer.starts, observer.stops), (1, 1));

      expect(
        await _sendBack(tester, 'startBackGesture', _touchEvent(0)),
        isTrue,
      );
      await _sendBack(tester, 'updateBackGestureProgress', _touchEvent(1));
      await tester.pump();
      expect(underneath.animation!.value, 0);
      await _sendBack(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(observer.pops, [route, underneath]);
      expect(find.byKey(_rootBody), findsOneWidget);
      expect(nav.userGestureInProgress, isFalse);
      expect((observer.starts, observer.stops), (2, 2));
    },
    variant: _android,
  );

  testWidgets(
    'PopScope and local history handle the normal commit without a preview',
    (tester) async {
      final (:nav, :observer) = await _mountApp(tester);
      final allowPop = ValueNotifier<bool>(false);
      addTearDown(allowPop.dispose);
      final popResults = <bool>[];
      final route = await _pushGlass(
        tester,
        nav,
        builder: (_) => ValueListenableBuilder<bool>(
          valueListenable: allowPop,
          builder: (_, canPop, _) => PopScope<void>(
            canPop: canPop,
            onPopInvokedWithResult: (didPop, _) {
              popResults.add(didPop);
              if (!didPop) allowPop.value = true;
            },
            child: const Scaffold(
              body: Center(child: Text('Glass', key: _pageBody)),
            ),
          ),
        ),
      );

      expect(
        await _sendBack(tester, 'startBackGesture', _touchEvent(.2)),
        isFalse,
      );
      await _sendBack(tester, 'updateBackGestureProgress', _touchEvent(.6));
      await _sendBack(tester, 'cancelBackGesture');
      expect(popResults, isEmpty);
      expect(route.animation!.value, 1);
      expect(
        await _sendBack(tester, 'startBackGesture', _touchEvent(.2)),
        isFalse,
      );
      await _sendBack(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(popResults, [false]);
      expect(route.isCurrent, isTrue);

      var historyRemovals = 0;
      route.addLocalHistoryEntry(
        LocalHistoryEntry(onRemove: () => historyRemovals++),
      );
      await tester.pump();
      expect(
        await _sendBack(tester, 'startBackGesture', _touchEvent(.2)),
        isFalse,
      );
      await _sendBack(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(historyRemovals, 1);
      expect(route.isCurrent, isTrue);
      expect(observer.starts, 0);

      expect(
        await _sendBack(tester, 'startBackGesture', _touchEvent(.2)),
        isTrue,
      );
      await _sendBack(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(popResults.last, isTrue);
      expect(observer.pops, [route]);
    },
    variant: _android,
  );

  testWidgets(
    'a late PopScope veto rolls back; a new top route is not popped on stale commit',
    (tester) async {
      final (:nav, :observer) = await _mountApp(tester);
      final allowPop = ValueNotifier<bool>(true);
      addTearDown(allowPop.dispose);
      final popResults = <bool>[];
      final route = await _pushGlass(
        tester,
        nav,
        builder: (_) => ValueListenableBuilder<bool>(
          valueListenable: allowPop,
          builder: (_, canPop, _) => PopScope<void>(
            canPop: canPop,
            onPopInvokedWithResult: (didPop, _) => popResults.add(didPop),
            child: const Scaffold(
              body: Center(child: Text('Glass', key: _pageBody)),
            ),
          ),
        ),
      );

      expect(
        await _sendBack(tester, 'startBackGesture', _touchEvent(.4)),
        isTrue,
      );
      allowPop.value = false;
      await tester.pump();
      await _sendBack(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(popResults, [false]);
      expect(route.animation!.value, 1);
      expect(route.isCurrent, isTrue);

      allowPop.value = true;
      await tester.pump();
      expect(
        await _sendBack(tester, 'startBackGesture', _touchEvent(.4)),
        isTrue,
      );
      final newTop = await _pushGlass(
        tester,
        nav,
        builder: (_) => const Scaffold(body: Text('New top')),
      );
      await _sendBack(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(newTop.isCurrent, isTrue);
      expect(route.animation!.value, 1);
      expect(nav.userGestureInProgress, isFalse);
      expect(observer.pops, isEmpty);
      expect((observer.starts, observer.stops), (2, 2));
    },
    variant: _android,
  );

  testWidgets(
    'nested navigator gets the normal back instead of both routes claiming the system swipe',
    (tester) async {
      final (:nav, :observer) = await _mountApp(tester);
      final nestedKey = GlobalKey<NavigatorState>();
      final route = await _pushGlass(
        tester,
        nav,
        builder: (_) => NavigatorPopHandler<void>(
          onPopWithResult: (_) => nestedKey.currentState!.pop(),
          child: Navigator(
            key: nestedKey,
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('Nested home')),
            ),
          ),
        ),
      );
      await _pushGlass(tester, nestedKey.currentState!);
      expect(
        await _sendBack(tester, 'startBackGesture', _touchEvent(.4)),
        isFalse,
      );
      await _sendBack(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(find.text('Nested home'), findsOneWidget);
      expect(route.isCurrent, isTrue);
      expect(observer.pops, isEmpty);
      expect(observer.starts, 0);
    },
    variant: _android,
  );

  testWidgets(
    'a late commit cannot pop the new top after the captured route is disposed',
    (tester) async {
      final (:nav, :observer) = await _mountApp(tester);
      final route = await _pushGlass(tester, nav);
      expect(
        await _sendBack(tester, 'startBackGesture', _touchEvent(.4)),
        isTrue,
      );

      nav.removeRoute(route);
      final replacement = MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Replacement')),
      );
      unawaited(nav.push(replacement));
      await tester.pumpAndSettle();
      expect(route.navigator, isNull);
      expect(nav.userGestureInProgress, isFalse);

      await _sendBack(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(replacement.isCurrent, isTrue);
      expect(observer.pops, isEmpty);
      expect((observer.starts, observer.stops), (1, 1));
    },
    variant: _android,
  );

  testWidgets(
    'a commit without a start after cancellation still handles ordinary back',
    (tester) async {
      final (:nav, :observer) = await _mountApp(tester);
      final route = await _pushGlass(tester, nav);
      expect(
        await _sendBack(tester, 'startBackGesture', _touchEvent(.4)),
        isTrue,
      );
      await _sendBack(tester, 'cancelBackGesture');
      await tester.pumpAndSettle();
      expect(route.isCurrent, isTrue);

      await _sendBack(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(observer.pops, [route]);
      expect((observer.starts, observer.stops), (1, 1));
    },
    variant: _android,
  );

  for (final mode in ['button', 'reduced motion', 'accessible navigation']) {
    testWidgets('$mode uses a normal back without claiming predictive motion', (
      tester,
    ) async {
      final (:nav, :observer) = await _mountApp(
        tester,
        reduceMotion: mode == 'reduced motion',
        accessibleNavigation: mode == 'accessible navigation',
      );
      final route = await _pushGlass(tester, nav);
      final event = mode == 'button'
          ? <String, Object>{
              'progress': 0.0,
              'swipeEdge': 0,
              'touchOffset': <double>[0, 0],
            }
          : _touchEvent(.4);
      expect(await _sendBack(tester, 'startBackGesture', event), isFalse);
      await _sendBack(tester, 'updateBackGestureProgress', _touchEvent(.7));
      expect(route.animation!.value, 1);
      await _sendBack(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(observer.pops, [route]);
      expect(observer.starts, 0);
    }, variant: _android);
  }

  testWidgets(
    'custom edge strip stays outside Android gesture inset and cannot double-start',
    (tester) async {
      final (:nav, :observer) = await _mountApp(tester, systemEdgeInset: 18);
      final route = await _pushGlass(tester, nav);
      await tester.dragFrom(const Offset(5, 300), const Offset(500, 0));
      await tester.pumpAndSettle();
      expect(route.isCurrent, isTrue);
      expect(observer.starts, 0);

      final pointer = await tester.startGesture(const Offset(22, 300));
      await pointer.moveBy(const Offset(45, 0));
      await pointer.moveBy(const Offset(390, 0));
      await tester.pump();
      expect(nav.userGestureInProgress, isTrue);
      expect(route.animation!.value, lessThan(.58));
      expect(
        await _sendBack(tester, 'startBackGesture', _touchEvent(.2)),
        isFalse,
      );
      await _sendBack(tester, 'cancelBackGesture');
      await pointer.up();
      await tester.pumpAndSettle();
      expect(observer.pops, [route]);
      expect((observer.starts, observer.stops), (1, 1));
    },
    variant: _android,
  );
}
