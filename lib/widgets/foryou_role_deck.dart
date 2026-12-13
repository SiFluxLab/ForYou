import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show DragStartBehavior, PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:foryou/theme/foryou_role_art.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/foryou_ticket_material.dart';
import 'package:foryou/widgets/foryou_weather_scene.dart';
import 'package:foryou/widgets/luna_icons.dart';

@immutable
class ForYouRoleTicket {
  const ForYouRoleTicket({
    required this.id,
    required this.interactionKey,
    required this.name,
    required this.preview,
    required this.avatar,
    required this.onOpen,
    required this.onMenu,
    this.time = '',
    this.isGroup = false,
    this.isPinned = false,
    this.hasUnread = false,
    this.hasUnreadMention = false,
    this.hasDraft = false,
  });

  final String id;
  final Key interactionKey;
  final String name;
  final String preview;
  final String time;
  final bool isGroup;
  final bool isPinned;
  final bool hasUnread;
  final bool hasUnreadMention;
  final bool hasDraft;
  final Widget Function(double size) avatar;
  final VoidCallback onOpen;
  final ValueChanged<BuildContext> onMenu;

  String get kind => isGroup ? '群聊' : '角色';

  String get description => [
    kind,
    if (isPinned) '已置顶',
    if (hasUnread) '有未读消息',
    if (hasUnreadMention) '有人@我',
    if (hasDraft) '草稿',
    preview,
    if (time.isNotEmpty) time,
  ].join('，');
}

/// The PageView supplies native drag/trackpad input and snap physics. Its
/// pages are empty and lazy; the foreground and backdrop use the same
/// fractional page to draw only the nearby tickets, in depth order.
class ForYouRoleDeck extends StatefulWidget {
  const ForYouRoleDeck({
    super.key,
    required this.tickets,
    required this.builder,
    this.hasWallpaper = false,
    this.weatherVisible = true,
    this.dark = false,
    this.accent = LunaColors.sakuraPink,
  });

  static const gestureKey = Key('foryou_deck_gestures');
  static const backdropKey = Key('foryou_deck_backdrop');
  static const previousKey = Key('foryou_deck_previous');
  static const nextKey = Key('foryou_deck_next');

  final List<ForYouRoleTicket> tickets;
  final Widget Function(BuildContext, Widget backdrop, Widget deck) builder;
  final bool hasWallpaper;
  final bool weatherVisible;
  final bool dark;
  final Color accent;

  @override
  State<ForYouRoleDeck> createState() => _ForYouRoleDeckState();
}

class _ForYouRoleDeckState extends State<ForYouRoleDeck> {
  // The logical index at this anchor is stored separately. Rebase only at
  // rest, far from the real leading edge; no giant list or timed loop.
  static const _middlePage = 512;
  final _pager = PageController(
    initialPage: _middlePage,
    keepPage: false,
    // Gestures need not span the full width of a desktop-sized deck.
    viewportFraction: .72,
  );
  final _activeBounds = GlobalKey(debugLabel: 'front ticket');
  int _anchorPage = _middlePage;
  int _anchorIndex = 0;
  int _slotOrigin = 0;
  bool _alignPending = false;
  bool _rebasing = false;

  int get _count => widget.tickets.length;

  double get _page => _alignPending || !_pager.hasClients
      ? _anchorPage.toDouble()
      : _pager.page ?? _anchorPage.toDouble();

  int _index(int page) => (_anchorIndex + page - _anchorPage) % _count;

  @override
  void didUpdateWidget(covariant ForYouRoleDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.tickets;
    final after = widget.tickets;
    if (before.length == after.length &&
        Iterable<int>.generate(
          after.length,
        ).every((i) => before[i].interactionKey == after[i].interactionKey)) {
      return;
    }
    final oldPage = _page.round();
    final oldIndex = before.isEmpty
        ? 0
        : (_anchorIndex + oldPage - _anchorPage) % before.length;
    final oldKey = before.isEmpty ? null : before[oldIndex].interactionKey;
    final matching = after.indexWhere(
      (entry) => entry.interactionKey == oldKey,
    );
    _anchorIndex = matching >= 0
        ? matching
        : math.min(oldIndex, math.max(0, after.length - 1));
    _slotOrigin += oldPage - _middlePage;
    _anchorPage = _middlePage;
    if (!_alignPending) {
      _alignPending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _alignPending = false;
        if (_pager.hasClients) _pager.jumpToPage(_anchorPage);
      });
    }
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  bool _onScrollEnd(ScrollEndNotification notification) {
    if (notification.depth != 0 || _rebasing || _alignPending || _count < 2) {
      return false;
    }
    if ((_page - _middlePage).abs() > 64) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !_pager.hasClients ||
            _alignPending ||
            _count < 2 ||
            _pager.position.isScrollingNotifier.value) {
          return;
        }
        final current = _page.round();
        if ((current - _middlePage).abs() <= 64) return;
        _anchorIndex = _index(current);
        // Keep mounted paint layers and semantics at the same relative slots.
        _slotOrigin += current - _middlePage;
        _anchorPage = _middlePage;
        _rebasing = true;
        _pager.jumpToPage(_middlePage);
        _rebasing = false;
      });
    }
    return false;
  }

  void _step(int step, bool reduced) {
    if (_count < 2 || !_pager.hasClients) return;
    final page = _page.round() + step;
    if (reduced) {
      _pager.jumpToPage(page);
    } else {
      _pager.animateToPage(
        page,
        duration: const Duration(milliseconds: 245),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _open() {
    if (_count == 0) return;
    HapticFeedback.selectionClick();
    widget.tickets[_index(_page.round())].onOpen();
  }

  void _menu() {
    final anchor = _activeBounds.currentContext;
    if (anchor != null && _count > 0) {
      widget.tickets[_index(_page.round())].onMenu(anchor);
    }
  }

  bool _hitsFront(Offset globalPosition) {
    final box = _activeBounds.currentContext?.findRenderObject();
    return box is RenderBox &&
        box.hasSize &&
        (Offset.zero & box.size).contains(box.globalToLocal(globalPosition));
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return widget.builder(
      context,
      _count == 0
          ? const SizedBox.shrink()
          : ForYouWeatherScene(
              key: ForYouRoleDeck.backdropKey,
              page: _pager,
              visible: widget.weatherVisible,
              intensity: widget.hasWallpaper ? .52 : 1,
              resolve: () {
                final page = reduced ? _page.roundToDouble() : _page;
                if (_count == 0 || !page.isFinite) {
                  return (
                    from: ForYouWeatherKind.hillLake,
                    to: ForYouWeatherKind.hillLake,
                    progress: 0.0,
                  );
                }
                final previous = page.floor();
                return (
                  from: ForYouWeatherKind
                      .values[_paletteSlot(widget.tickets[_index(previous)])],
                  to:
                      ForYouWeatherKind.values[_paletteSlot(
                        widget.tickets[_index(previous + 1)],
                      )],
                  progress: page - previous,
                );
              },
            ),
      _count == 0
          ? const SizedBox.shrink()
          : LayoutBuilder(
              builder: (context, constraints) =>
                  _buildStage(constraints.biggest, reduced: reduced),
            ),
    );
  }

  Widget _buildStage(Size size, {required bool reduced}) {
    final showRuler = _count > 1 && size.height >= 106;
    final rulerHeight = showRuler ? 48.0 : 0.0;
    final stageHeight = size.height - rulerHeight;
    final ticketHeight = math.min(350.0, stageHeight * .83);
    final pileExtent = ticketHeight / .83;
    final spareHeight = math.max(0.0, stageHeight - pileExtent);
    final pileTop = spareHeight * .42;
    final rulerBottom = spareHeight - pileTop;
    final ticketWidth = math.min(
      size.width * .66,
      math.max(ticketHeight * .70, math.min(size.width * .58, 158.0)),
    );
    // Cache the immutable ticket faces for this layout. Drag frames update
    // transforms and the ruler, not avatar/image or typography widgets.
    final faces = <int, Widget>{};
    Widget face(int index) {
      final cached = faces.remove(index);
      if (cached != null) return faces[index] = cached;
      if (faces.length >= 12) faces.remove(faces.keys.first);
      final ticket = widget.tickets[index];
      return faces[index] = RepaintBoundary(
        child: _TicketFace(
          ticket: ticket,
          width: ticketWidth,
          height: ticketHeight,
          dark: widget.dark,
          accent: widget.accent,
        ),
      );
    }

    bool handleKey(KeyEvent event) {
      if (event is! KeyDownEvent) return false;
      switch (event.logicalKey) {
        case LogicalKeyboardKey.arrowLeft when _count > 1:
          _step(-1, reduced);
          return true;
        case LogicalKeyboardKey.arrowRight when _count > 1:
          _step(1, reduced);
          return true;
        case LogicalKeyboardKey.enter:
        case LogicalKeyboardKey.space:
          _open();
          return true;
        case LogicalKeyboardKey.contextMenu:
          _menu();
          return true;
        default:
          return false;
      }
    }

    return Focus(
      onKeyEvent: (_, event) =>
          handleKey(event) ? KeyEventResult.handled : KeyEventResult.ignored,
      child: Builder(
        builder: (context) => GestureDetector(
          key: ForYouRoleDeck.gestureKey,
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapUp: (details) {
            if (_hitsFront(details.globalPosition)) _open();
          },
          onLongPressStart: (details) {
            if (_hitsFront(details.globalPosition)) _menu();
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_count > 1)
                ExcludeSemantics(
                  child: NotificationListener<ScrollEndNotification>(
                    onNotification: _onScrollEnd,
                    child: ScrollConfiguration(
                      behavior: const _DeckScrollBehavior(),
                      child: PageView.builder(
                        controller: _pager,
                        dragStartBehavior: DragStartBehavior.down,
                        physics: reduced ? const _ReducedMotionPhysics() : null,
                        itemBuilder: (_, _) => const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
              AnimatedBuilder(
                animation: _pager,
                builder: (context, _) {
                  final rawPage = _page;
                  final page = reduced ? rawPage.roundToDouble() : rawPage;
                  final front = page.round();
                  final logicalFront = _index(front);
                  final ticket = widget.tickets[logicalFront];
                  final layers =
                      <int>[
                        if (!reduced && _count > 1)
                          for (
                            var slot = page.floor() - 2;
                            slot <= page.ceil() + 2;
                            slot++
                          )
                            if ((slot - page).abs() <
                                (_count == 2 ? 1.5 : 2.25))
                              slot,
                        if (reduced || _count == 1) front,
                      ]..sort(
                        (a, b) => (b - page).abs().compareTo((a - page).abs()),
                      );
                  return Stack(
                    children: [
                      for (final slot in layers)
                        _placeTicket(
                          index: slot + _slotOrigin,
                          distance: slot - page,
                          rim: !reduced && slot == front
                              ? ForYouTicketMaterial.forPalette(
                                  _paletteSlot(ticket),
                                  dark: widget.dark,
                                )
                              : null,
                          height: pileExtent,
                          topInset: pileTop,
                          width: size.width,
                          ticketWidth: ticketWidth,
                          ticketHeight: ticketHeight,
                          child: slot != front
                              ? ExcludeSemantics(
                                  child: IgnorePointer(
                                    child: Opacity(
                                      opacity:
                                          (1 -
                                                  ((slot - page).abs() -
                                                          (_count == 2
                                                              ? 1.08
                                                              : 1.79)) /
                                                      (_count == 2 ? .42 : .46))
                                              .clamp(0.0, 1.0),
                                      child: face(_index(slot)),
                                    ),
                                  ),
                                )
                              : Listener(
                                  key: ticket.interactionKey,
                                  behavior: HitTestBehavior.translucent,
                                  child: Semantics(
                                    container: true,
                                    button: true,
                                    selected: true,
                                    label: ticket.name,
                                    value: _count > 1
                                        ? '第 ${logicalFront + 1} 张，共 $_count 张。${ticket.description}'
                                        : ticket.description,
                                    increasedValue: _count > 1
                                        ? widget.tickets[_index(front + 1)].name
                                        : null,
                                    decreasedValue: _count > 1
                                        ? widget.tickets[_index(front - 1)].name
                                        : null,
                                    hint: '打开对话；长按管理对话',
                                    onTap: _open,
                                    onLongPress: _menu,
                                    onIncrease: _count > 1
                                        ? () => _step(1, reduced)
                                        : null,
                                    onDecrease: _count > 1
                                        ? () => _step(-1, reduced)
                                        : null,
                                    excludeSemantics: true,
                                    child: IgnorePointer(
                                      child: SizedBox(
                                        key: _activeBounds,
                                        child: face(logicalFront),
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                      if (showRuler)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: rulerBottom,
                          height: rulerHeight,
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _RulerPainter(
                                coordinate: _anchorIndex + page - _anchorPage,
                                count: _count,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              if (showRuler) ...[
                Positioned(
                  bottom: rulerBottom,
                  left: 0,
                  child: _rulerButton(-1, reduced),
                ),
                Positioned(
                  bottom: rulerBottom,
                  right: 0,
                  child: _rulerButton(1, reduced),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _rulerButton(int step, bool reduced) => IconButton(
    key: step < 0 ? ForYouRoleDeck.previousKey : ForYouRoleDeck.nextKey,
    tooltip: step < 0 ? '上一张对话卡' : '下一张对话卡',
    onPressed: () => _step(step, reduced),
    icon: RotatedBox(
      quarterTurns: step < 0 ? 2 : 0,
      child: const LunaGlyph.chevronRight(size: 19, color: Color(0xFFFFF5E8)),
    ),
  );

  Widget _placeTicket({
    required int index,
    required double distance,
    required ForYouTicketMaterial? rim,
    required double height,
    required double topInset,
    required double width,
    required double ticketWidth,
    required double ticketHeight,
    required Widget child,
  }) {
    // Ease the outer fan inward instead of laying out equally spaced slides.
    final depth = distance.abs();
    final spread = distance / (1 + depth * .38);
    final shift =
        spread * math.min(ticketWidth * .41, (width - ticketWidth) * .28);
    final lift = math.min(depth, 2.25) * ticketHeight * .066;
    final tilt = -spread * .34;
    final matrix = Matrix4.identity()
      ..setEntry(3, 2, .0013)
      ..rotateZ(spread * .28)
      ..rotateY(tilt)
      ..rotateX(depth * .043)
      ..scaleByDouble(1 - depth * .056, 1 - depth * .056, 1, 1);
    return Positioned(
      key: ValueKey(index),
      left: (width - ticketWidth) / 2 + shift,
      top: topInset + (height - ticketHeight) * .24 + lift,
      width: ticketWidth,
      height: ticketHeight,
      child: Transform(
        alignment: const Alignment(0, .76),
        transform: matrix,
        child: rim == null
            ? child
            : Stack(
                fit: StackFit.expand,
                children: [
                  child,
                  IgnorePointer(
                    child: CustomPaint(
                      painter: ForYouTicketRimPainter(
                        material: rim,
                        seam: _TicketFace.isCompact(ticketWidth, ticketHeight)
                            ? .59
                            : .62,
                        tilt: tilt,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  int _paletteSlot(ForYouRoleTicket ticket) => ForYouRoleArt.paletteIndex(
    ticket.isGroup ? 'group:${ticket.id}' : ticket.id,
  );
}

class _DeckScrollBehavior extends MaterialScrollBehavior {
  const _DeckScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

class _ReducedMotionPhysics extends ScrollPhysics {
  const _ReducedMotionPhysics({super.parent});

  @override
  _ReducedMotionPhysics applyTo(ScrollPhysics? ancestor) =>
      _ReducedMotionPhysics(parent: buildParent(ancestor));

  @override
  SpringDescription get spring => SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 125),
  );
}

class _TicketFace extends StatelessWidget {
  const _TicketFace({
    required this.ticket,
    required this.width,
    required this.height,
    required this.dark,
    required this.accent,
  });

  final ForYouRoleTicket ticket;
  final double width;
  final double height;
  final bool dark;
  final Color accent;

  static bool isCompact(double width, double height) =>
      height < 180 || width < 132;

  @override
  Widget build(BuildContext context) {
    final material = ForYouTicketMaterial.forPalette(
      ForYouRoleArt.paletteIndex(
        ticket.isGroup ? 'group:${ticket.id}' : ticket.id,
      ),
      dark: dark,
    );
    final lightInk = material.usesLightInk;
    final ink = lightInk ? const Color(0xFFF9F0E5) : const Color(0xFF2D2526);
    final muted = lightInk ? const Color(0xFFE3CFC5) : const Color(0xFF665251);
    final signal = lightInk ? const Color(0xFFFFAD98) : const Color(0xFF9F3B31);
    final previewAccent = LunaColors.accentOnFill(
      accent,
      material.paperContrast,
    );
    final compact = isCompact(width, height);
    final typeScale = MediaQuery.textScalerOf(context);
    final fontLimit = compact ? 1.18 : 1.50;
    final avatarSize = math.min(math.min(width * .54, height * .32), 107.0);
    final seam = compact ? .59 : .62;
    final inset = (width * .093).clamp(6.0, 22.0);
    final bodySize = compact ? 11.0 : 13.5;
    return CustomPaint(
      painter: ForYouTicketSurfacePainter(material: material, seam: seam),
      isComplex: true,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: fontLimit,
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            Positioned(
              top: math.min(height * .066, 16),
              left: inset,
              right: inset,
              height: height * seam - math.min(height * .066, 16) - 4,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  if (height * seam >= 61)
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              avatarSize * .25,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: material.sky.withValues(alpha: .21),
                                offset: const Offset(0, 4),
                                blurRadius: 10,
                              ),
                            ],
                          ),
                          child: ticket.avatar(avatarSize),
                        ),
                      ),
                    ),
                  Text(
                    ticket.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: LunaDesign.sectionTitle.copyWith(
                      fontSize: compact ? 14 : 22,
                      height: 1.12,
                      color: ink,
                    ),
                  ),
                  if (!compact)
                    Text(
                      ticket.kind,
                      maxLines: 1,
                      style: LunaDesign.caption.copyWith(
                        color: muted,
                        fontSize: 11,
                        letterSpacing: 1.5,
                      ),
                    ),
                ],
              ),
            ),
            if (ticket.hasUnread || ticket.isPinned)
              Positioned(
                right: inset,
                top: math.min(height * .066, 16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    if (ticket.isPinned)
                      LunaGlyph.pin(size: compact ? 10 : 13, color: muted),
                    if (ticket.hasUnread)
                      Badge(
                        smallSize: 8,
                        backgroundColor: ticket.isGroup
                            ? previewAccent
                            : signal,
                      ),
                  ],
                ),
              ),
            Positioned(
              top: height * seam + 3,
              bottom: 6,
              left: inset,
              right: inset,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          if (ticket.hasDraft || ticket.hasUnreadMention)
                            TextSpan(
                              text: ticket.hasDraft ? '[草稿] ' : '[有人@我] ',
                              style: TextStyle(
                                color: previewAccent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          TextSpan(text: ticket.preview),
                        ],
                      ),
                      textAlign: TextAlign.center,
                      maxLines: compact || typeScale.scale(bodySize) > 19
                          ? 1
                          : 2,
                      overflow: TextOverflow.ellipsis,
                      style: LunaDesign.body.copyWith(
                        color: ink,
                        fontSize: bodySize,
                        height: 1.26,
                      ),
                    ),
                  ),
                  if (!compact && ticket.time.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      ticket.time,
                      maxLines: 1,
                      style: LunaDesign.caption.copyWith(color: muted),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  const _RulerPainter({required this.coordinate, required this.count});
  final double coordinate;
  final int count;

  @override
  void paint(Canvas canvas, Size size) {
    const minorPerPage = 5;
    final left = 43.0;
    final right = size.width - 43.0;
    if (right <= left) return;
    final step = (size.width / 11).clamp(6.5, 14.0);
    final middle = size.width / 2;
    final midTick = coordinate * minorPerPage;
    final radius = ((right - middle) / step).ceil();
    final first = midTick.floor() - radius;
    final last = midTick.ceil() + radius;
    final painter = Paint()
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    for (var tick = first; tick <= last; tick++) {
      final x = middle + (tick - midTick) * step;
      if (x < left || x > right) continue;
      final strong = tick % minorPerPage == 0;
      final fade =
          ((right - x).abs() / 28).clamp(0.0, 1.0) *
          ((x - left) / 28).clamp(0.0, 1.0);
      painter.color = const Color(0xFFFFF5E8)
          .withValues(alpha: (strong ? .76 : .39) * fade);
      canvas.drawLine(Offset(x, 11), Offset(x, strong ? 23 : 17), painter);
      if (strong) {
        final label = TextPainter(
          text: TextSpan(
            text: '${(tick ~/ minorPerPage) % count + 1}',
            style: TextStyle(
              fontSize: 10,
              color: const Color(0xFFFFF5E8).withValues(alpha: fade),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        label.paint(canvas, Offset(x - label.width / 2, 29));
        label.dispose();
      }
    }
    painter
      ..color = const Color(0xFFFFA591)
      ..strokeWidth = 2;
    canvas.drawLine(Offset(middle, 3), Offset(middle, 25), painter);
  }

  @override
  bool shouldRepaint(_RulerPainter oldDelegate) =>
      coordinate != oldDelegate.coordinate || count != oldDelegate.count;
}
