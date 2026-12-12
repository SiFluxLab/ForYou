import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:foryou/services/luna_rust_bridge.dart';
import 'package:foryou/widgets/liquid_glass_surface.dart';
import 'package:foryou/widgets/luna_glass_motion.dart';

/// Fullscreen glass route with synchronized page parallax and edge-swipe
/// velocity carried into the shared navigation spring.
class LunaGlassPageRoute<T> extends PageRoute<T> {
  LunaGlassPageRoute({required this.builder, super.settings});

  final WidgetBuilder builder;

  double? _popVelocity;
  bool _backActive = false;
  bool _edgeDragActive = false;
  bool _ownsUserGesture = false;
  SwipeEdge? _backSwipeEdge;
  bool _observesSystemBack = false;

  bool get _reduceMotion {
    final nav = navigator;
    return nav != null &&
        (MediaQuery.maybeDisableAnimationsOf(nav.context) ?? false);
  }

  bool get _canStartBackGesture {
    final nav = navigator;
    return nav != null &&
        isCurrent &&
        !nav.userGestureInProgress &&
        popDisposition == RoutePopDisposition.pop &&
        popGestureEnabled &&
        !_reduceMotion &&
        !(MediaQuery.maybeOf(nav.context)?.accessibleNavigation ?? false);
  }

  @override
  void install() {
    super.install();
    // The system channel dispatches to binding observers, not to routes. Like
    // WidgetsApp's ordinary system back, this observer targets the root
    // navigator. A nested navigator can instead handle the normal pop via
    // NavigatorPopHandler, whose PopScope vetoes this route's preview.
    final nav = navigator!;
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        identical(Navigator.maybeOf(nav.context, rootNavigator: true), nav)) {
      _LunaPredictiveBackObserver.instance.addRoute(this);
      _observesSystemBack = true;
    }
  }

  @override
  bool get opaque => true;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  // MaterialPageRoute (including MaterialApp's home) only links its secondary
  // animation to a custom route with a delegate. The home parallax host reads
  // the animation directly; no additional Material transition is needed.
  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? _keepUnderlyingTransition
      : null;

  static Widget? _keepUnderlyingTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    bool allowSnapshotting,
    Widget? child,
  ) => null;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 350);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 320);

  @override
  AnimationController createAnimationController() {
    return AnimationController(
      value: 0.0,
      duration: transitionDuration,
      reverseDuration: reverseTransitionDuration,
      debugLabel: debugLabel,
      vsync: navigator!,
    );
  }

  bool _startSystemBack(PredictiveBackEvent event) {
    if (event.isButtonEvent || !_canStartBackGesture) return false;
    _backSwipeEdge = event.swipeEdge;
    handleStartBackGesture(progress: 1.0 - event.progress);
    return true;
  }

  @override
  void handleStartBackGesture({double progress = 1.0}) {
    if (!_canStartBackGesture) return;
    _backSwipeEdge ??= SwipeEdge.left;
    _backActive = true;
    _startUserGesture();
    handleUpdateBackGestureProgress(progress: progress);
  }

  @override
  void handleUpdateBackGestureProgress({required double progress}) {
    if (!_backActive || !isCurrent) return;
    // Like Flutter's predictive transitions builder, the observer passes
    // visibility rather than drag progress. The same animation also drives
    // the destination route's secondary animation while the finger moves.
    controller!.value = progress.clamp(0.0, 1.0);
  }

  @override
  void handleCancelBackGesture() {
    if (!_backActive) return;
    _backActive = false;
    unawaited(_restoreAfterGesture());
  }

  @override
  void handleCommitBackGesture() {
    if (!_backActive) return;
    _backActive = false;
    unawaited(_commitGesture());
  }

  void _startUserGesture() {
    _ownsUserGesture = true;
    navigator!.didStartUserGesture();
  }

  void _stopUserGesture() {
    if (!_ownsUserGesture) return;
    _ownsUserGesture = false;
    navigator?.didStopUserGesture();
  }

  Future<void> _commitGesture({double? velocity}) async {
    try {
      final nav = navigator;
      if (nav != null && isCurrent) {
        _popVelocity = velocity;
        // A PopScope, local history entry or nested NavigatorPopHandler can be
        // added during a drag. Let Navigator recheck and handle it normally.
        await nav.maybePop<T>();
      }
    } finally {
      _popVelocity = null;
      if (isActive) {
        await _restoreAfterGesture(velocity: velocity);
      } else {
        _stopUserGesture();
      }
    }
  }

  Future<void> _restoreAfterGesture({double? velocity}) async {
    if (!isActive) {
      _stopUserGesture();
      return;
    }
    try {
      await LunaGlassMotion.settle(
        controller!,
        1,
        spring: LunaGlassMotion.navigation,
        velocity: velocity,
        disableAnimations: _reduceMotion,
      ).orCancel;
    } on TickerCanceled {
      // The route can be popped or removed before the spring settles.
    } finally {
      if (isActive && controller!.isCompleted) _backSwipeEdge = null;
      _stopUserGesture();
    }
  }

  @override
  void dispose() {
    if (_observesSystemBack) {
      _LunaPredictiveBackObserver.instance.removeRoute(this);
    }
    _stopUserGesture();
    super.dispose();
  }

  @override
  TickerFuture didPush() {
    super.didPush();
    return LunaGlassMotion.settle(
      controller!,
      1,
      spring: LunaGlassMotion.navigation,
      disableAnimations: _reduceMotion,
    );
  }

  @override
  bool didPop(T? result) {
    final c = controller!;
    final velocity = _popVelocity ?? c.velocity;
    final wasDismissed = c.isDismissed;
    _popVelocity = null;
    final popped = super.didPop(result);
    if (popped) {
      _backActive = _edgeDragActive = false;
      // At 100% progress Flutter can finalize the route during super.didPop.
      if (!wasDismissed) {
        LunaGlassMotion.settle(
          c,
          0,
          spring: LunaGlassMotion.navigation,
          velocity: velocity,
          reverse: true,
          disableAnimations: _reduceMotion,
        );
      }
      _stopUserGesture();
    }
    return popped;
  }

  bool _handleEdgeDragStart() {
    if (!_canStartBackGesture) return false;
    _edgeDragActive = true;
    _startUserGesture();
    return true;
  }

  void _handleEdgeDragUpdate(double deltaFraction) {
    if (!_edgeDragActive || !isCurrent) return;
    final c = controller!;
    c.value = (c.value - deltaFraction).clamp(0.0, 1.0);
  }

  void _handleEdgeDragEnd(double velocityPxPerSec, double screenWidth) {
    if (!_edgeDragActive) return;
    _edgeDragActive = false;
    final double normVel = (-velocityPxPerSec / math.max(screenWidth, 1.0))
        .clamp(-8.0, 8.0);
    final bool shouldPop = velocityPxPerSec > 320.0 || controller!.value < 0.58;
    if (shouldPop) {
      unawaited(_commitGesture(velocity: normVel));
    } else {
      unawaited(_restoreAfterGesture(velocity: normVel));
    }
  }

  void _handleEdgeDragCancel() {
    if (!_edgeDragActive) return;
    _edgeDragActive = false;
    unawaited(_restoreAfterGesture());
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return builder(context);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final Listenable combined = Listenable.merge(<Listenable>[
      animation,
      secondaryAnimation,
    ]);

    bool isActivelySliding() {
      final double a = animation.value;
      final double s = secondaryAnimation.value;
      return (a > 0.004 && a < 0.996) || (s > 0.004 && s < 0.996);
    }

    final Widget syncedPage = LiquidGlassTransformScope(
      repaint: combined,
      isFastTransition: isActivelySliding,
      child: _EdgeSwipeBackHost(
        onDragStart: _handleEdgeDragStart,
        onDragUpdate: _handleEdgeDragUpdate,
        onDragEnd: _handleEdgeDragEnd,
        onDragCancel: _handleEdgeDragCancel,
        child: child,
      ),
    );

    return AnimatedBuilder(
      animation: combined,
      child: syncedPage,
      builder: (BuildContext context, Widget? pageChild) {
        final double t = animation.value.clamp(0.0, 1.0);
        final double s = secondaryAnimation.value.clamp(0.0, 1.0);
        final double screenW = MediaQuery.sizeOf(context).width;
        final swipeEdge = _backSwipeEdge;
        final double back = swipeEdge == null ? 0.0 : 1.0 - t;
        final double direction = swipeEdge == SwipeEdge.right ? -1.0 : 1.0;
        final double enterX =
            direction * (1.0 - t) * screenW * (swipeEdge == null ? 1.0 : 0.96);
        final double parallaxX = -s * screenW * 0.26;
        final double totalX = enterX + parallaxX;

        final bool showIncomingShadow = t > 0.004 && t < 0.996;
        final bool showOutgoingDim = s > 0.004;
        final double dimAlpha = (s * 0.44).clamp(0.0, 0.44);
        final double edgeOpacity = showIncomingShadow
            ? (math.sin(t * math.pi) * 0.85).clamp(0.0, 1.0)
            : 0.0;

        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Transform.scale(
              alignment: direction > 0
                  ? Alignment.centerRight
                  : Alignment.centerLeft,
              scale: 1.0 - 0.05 * back,
              child: Transform.translate(
                offset: Offset(totalX, 0.0),
                child: pageChild,
              ),
            ),
            if (showOutgoingDim)
              IgnorePointer(
                child: ColoredBox(color: Color.fromRGBO(0, 0, 0, dimAlpha)),
              ),
            if (edgeOpacity > 0.01 && enterX > 0.5)
              Positioned(
                left: enterX - 28.0,
                top: 0.0,
                bottom: 0.0,
                width: 28.0,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: <Color>[
                          const Color(0x00000000),
                          Color.fromRGBO(0, 0, 0, 0.58 * edgeOpacity),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _LunaPredictiveBackObserver with WidgetsBindingObserver {
  static final instance = _LunaPredictiveBackObserver();

  final _routes = <LunaGlassPageRoute<dynamic>>{};
  LunaGlassPageRoute<dynamic>? _gestureRoute;
  bool _registered = false;
  bool _awaitingEnd = false;

  void addRoute(LunaGlassPageRoute<dynamic> route) {
    if (!_registered) {
      WidgetsBinding.instance.addObserver(this);
      _registered = true;
    }
    _routes.add(route);
  }

  void removeRoute(LunaGlassPageRoute<dynamic> route) {
    _routes.remove(route);
    if (identical(_gestureRoute, route)) _gestureRoute = null;
    _unregisterIfIdle();
  }

  void _unregisterIfIdle() {
    // Removing the observer mid-gesture would make Flutter treat its commit as
    // an ordinary back and potentially pop the new top route instead.
    if (_registered && !_awaitingEnd && _routes.isEmpty) {
      WidgetsBinding.instance.removeObserver(this);
      _registered = false;
    }
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    _gestureRoute = null;
    _awaitingEnd = true;
    for (final route in _routes.toList().reversed) {
      if (route._startSystemBack(backEvent)) {
        if (_routes.contains(route)) _gestureRoute = route;
        return true;
      }
    }
    _awaitingEnd = false;
    _unregisterIfIdle();
    return false;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) =>
      _gestureRoute?.handleUpdateBackGestureProgress(
        progress: 1.0 - backEvent.progress,
      );

  LunaGlassPageRoute<dynamic>? _endGesture() {
    final route = _gestureRoute;
    _gestureRoute = null;
    _awaitingEnd = false;
    // Flutter 3.47.9 retains the active observer list after a terminal event.
    // Remove this claim once dispatch has returned so a later commit without
    // a start (e.g. a back button) can fall back to the binding's normal pop.
    scheduleMicrotask(() {
      if (!_registered || _awaitingEnd) return;
      final binding = WidgetsBinding.instance;
      binding.removeObserver(this);
      _registered = _routes.isNotEmpty;
      if (_registered) binding.addObserver(this);
    });
    return route;
  }

  @override
  void handleCancelBackGesture() => _endGesture()?.handleCancelBackGesture();

  @override
  void handleCommitBackGesture() => _endGesture()?.handleCommitBackGesture();
}

/// Wraps the root [LunaHomePage] so it responds smoothly with `-26%` leftward
/// parallax & soft OLED dimming whenever a fullscreen [LunaGlassPageRoute]
/// glides over it (instead of sitting frozen behind the incoming route).
class LunaRootRouteParallaxHost extends StatelessWidget {
  const LunaRootRouteParallaxHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ModalRoute<dynamic>? route = ModalRoute.of(context);
    final Animation<double>? secondary = route?.secondaryAnimation;
    if (secondary == null) return child;

    return AnimatedBuilder(
      animation: secondary,
      child: LiquidGlassTransformScope(
        repaint: secondary,
        isFastTransition: () =>
            secondary.value > 0.004 && secondary.value < 0.996,
        child: child,
      ),
      builder: (BuildContext context, Widget? content) {
        final double s = secondary.value.clamp(0.0, 1.0);
        final double screenW = MediaQuery.sizeOf(context).width;
        final double shiftX = -s * screenW * 0.24;
        final double dimAlpha = (s * 0.44).clamp(0.0, 0.44);
        final Color bg = Color(
          LunaRustBridge.appearanceConfig.value.settingsBgColor,
        );
        return ColoredBox(
          color: bg,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Transform.translate(offset: Offset(shiftX, 0.0), child: content),
              IgnorePointer(
                child: ColoredBox(color: Color.fromRGBO(0, 0, 0, dimAlpha)),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _EdgeSwipeBackHost extends StatefulWidget {
  const _EdgeSwipeBackHost({
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onDragCancel,
    required this.child,
  });

  final bool Function() onDragStart;
  final ValueChanged<double> onDragUpdate;
  final void Function(double velocityPxPerSec, double screenWidth) onDragEnd;
  final VoidCallback onDragCancel;
  final Widget child;

  @override
  State<_EdgeSwipeBackHost> createState() => _EdgeSwipeBackHostState();
}

class _EdgeSwipeBackHostState extends State<_EdgeSwipeBackHost> {
  static const double _edgeWidth = 28.0;
  bool _dragging = false;

  void _handleDragStart(DragStartDetails details) {
    _dragging = widget.onDragStart();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    final double width = math.max(MediaQuery.sizeOf(context).width, 1.0);
    widget.onDragUpdate(details.delta.dx / width);
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final double width = math.max(MediaQuery.sizeOf(context).width, 1.0);
    widget.onDragEnd(details.primaryVelocity ?? 0.0, width);
  }

  void _handleDragCancel() {
    if (!_dragging) return;
    _dragging = false;
    widget.onDragCancel();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // Android owns the system gesture inset. Keep the custom edge swipe on
    // other platforms and in the remainder of the strip on Android.
    final inset = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? media.systemGestureInsets.left
        : 0.0;
    final showEdge =
        _dragging ||
        (!media.disableAnimations &&
            !media.accessibleNavigation &&
            inset < _edgeWidth);
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        widget.child,
        if (showEdge)
          Positioned(
            left: inset,
            top: 0.0,
            bottom: 0.0,
            width: math.max(0.0, _edgeWidth - inset),
            child: GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: _handleDragStart,
              onHorizontalDragUpdate: _handleDragUpdate,
              onHorizontalDragEnd: _handleDragEnd,
              onHorizontalDragCancel: _handleDragCancel,
            ),
          ),
      ],
    );
  }
}
