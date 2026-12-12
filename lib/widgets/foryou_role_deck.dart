import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show DragStartBehavior, PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:foryou/theme/foryou_role_art.dart';
import 'package:foryou/theme/luna_theme.dart';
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
      AnimatedBuilder(
        animation: _pager,
        builder: (context, _) {
          if (_count == 0) return const SizedBox.shrink();
          final page = reduced ? _page.roundToDouble() : _page;
          final first = _palette(widget.tickets[_index(page.floor())]);
          final next = _palette(widget.tickets[_index(page.floor() + 1)]);
          final t = page - page.floor();
          final top = Color.lerp(first.sky, next.sky, t)!;
          final horizon = Color.lerp(first.horizon, next.horizon, t)!;
          final alpha = widget.hasWallpaper ? .78 : .97;
          return RepaintBoundary(
            child: DecoratedBox(
              key: ForYouRoleDeck.backdropKey,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, .54, 1],
                  colors: [
                    top.withValues(alpha: alpha),
                    Color.lerp(top, horizon, .77)!.withValues(alpha: alpha),
                    horizon.withValues(alpha: alpha * .88),
                  ],
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, -.13),
                    radius: .92,
                    colors: [
                      horizon.withValues(
                        alpha: widget.hasWallpaper ? .05 : .24,
                      ),
                      top.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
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
    color: const Color(0xFFFFF5E8),
    iconSize: 19,
    icon: Icon(step < 0 ? Icons.chevron_left : Icons.chevron_right),
  );

  Widget _placeTicket({
    required int index,
    required double distance,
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
    final matrix = Matrix4.identity()
      ..setEntry(3, 2, .0013)
      ..rotateZ(spread * .28)
      ..rotateY(-spread * .34)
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
        child: child,
      ),
    );
  }

  _DeckPalette _palette(ForYouRoleTicket ticket) =>
      _palettes[ForYouRoleArt.paletteIndex(
        ticket.isGroup ? 'group:${ticket.id}' : ticket.id,
      )];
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

class _DeckPalette {
  const _DeckPalette(this.sky, this.horizon, this.paper, this.edge);
  final Color sky;
  final Color horizon;
  final Color paper;
  final Color edge;

  (Color, Color) paperColors(bool dark) => dark
      ? (
          Color.lerp(const Color(0xFF342C36), sky, .38)!,
          Color.lerp(const Color(0xFF24202C), sky, .34)!,
        )
      : (
          Color.lerp(paper, const Color(0xFFFFFCF2), .52)!,
          Color.lerp(paper, edge, .42)!,
        );

  // Use the least favorable paper stop for the preview text. The white gloss
  // only improves dark ink contrast; account for its peak with light ink.
  Color paperContrast(bool dark) {
    final (top, bottom) = paperColors(dark);
    return dark ? Color.alphaBlend(const Color(0x2AFFFFFF), top) : bottom;
  }
}

final _palettes = [
  _DeckPalette(
    ForYouRoleArt.skies[0],
    ForYouRoleArt.horizons[0],
    const Color(0xFFF9E7D2),
    const Color(0xFFE6BDA1),
  ),
  _DeckPalette(
    ForYouRoleArt.skies[1],
    ForYouRoleArt.horizons[1],
    const Color(0xFFE5EEF2),
    const Color(0xFFB2C7DD),
  ),
  _DeckPalette(
    ForYouRoleArt.skies[2],
    ForYouRoleArt.horizons[2],
    const Color(0xFFEBEFDB),
    const Color(0xFFBBCDAA),
  ),
  _DeckPalette(
    ForYouRoleArt.skies[3],
    ForYouRoleArt.horizons[3],
    const Color(0xFFF1E7ED),
    const Color(0xFFD6BDD4),
  ),
];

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

  @override
  Widget build(BuildContext context) {
    final palette =
        _palettes[ForYouRoleArt.paletteIndex(
          ticket.isGroup ? 'group:${ticket.id}' : ticket.id,
        )];
    final ink = dark ? const Color(0xFFF9F0E5) : const Color(0xFF2D2526);
    final muted = dark ? const Color(0xFFE3CFC5) : const Color(0xFF665251);
    final signal = dark ? const Color(0xFFFFAD98) : const Color(0xFF9F3B31);
    final previewAccent = LunaColors.accentOnFill(
      accent,
      palette.paperContrast(dark),
    );
    final compact = height < 180 || width < 132;
    final typeScale = MediaQuery.textScalerOf(context);
    final fontLimit = compact ? 1.18 : 1.50;
    final avatarSize = math.min(math.min(width * .54, height * .32), 107.0);
    final seam = compact ? .59 : .62;
    final inset = (width * .093).clamp(6.0, 22.0);
    final bodySize = compact ? 11.0 : 13.5;
    return CustomPaint(
      painter: _TicketPaper(palette, seam, dark),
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
                                color: palette.sky.withValues(alpha: .21),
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

class _TicketPaper extends CustomPainter {
  const _TicketPaper(this.palette, this.seam, this.dark);
  final _DeckPalette palette;
  final double seam;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = math.min(24.0, size.shortestSide * .115);
    final edge = math.min(7.0, r * .43);
    final y = size.height * seam;
    final w = size.width;
    final h = size.height;
    final outline = Path()
      ..moveTo(r, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, y - edge)
      ..cubicTo(
        w - edge * 1.36,
        y - edge,
        w - edge * 1.36,
        y + edge,
        w,
        y + edge,
      )
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, y + edge)
      ..cubicTo(edge * 1.36, y + edge, edge * 1.36, y - edge, 0, y - edge)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..close();
    final (top, bottom) = palette.paperColors(dark);
    canvas.drawShadow(outline, const Color(0x9F24121B), 6, false);
    canvas.drawPath(
      outline,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, bottom],
        ).createShader(rect),
    );
    canvas.save();
    canvas.clipPath(outline);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: const Alignment(-1, .45),
          end: const Alignment(1, -.4),
          colors: const [
            Color(0x00FFFFFF),
            Color(0x2AFFFFFF),
            Color(0x00FFFFFF),
          ],
          stops: const [.26, .48, .77],
        ).createShader(rect),
    );
    final grain = Paint()
      ..strokeWidth = .7
      ..strokeCap = StrokeCap.round;
    // Fixed pseudo-random fibres: no texture asset or animation.
    for (var i = 1; i <= 210; i++) {
      final dx = ((i * 71 + i * i * 13) % 997) / 997 * w;
      final dy = ((i * 197 + i * i * 31) % 991) / 991 * h;
      grain.color = i.isEven
          ? const Color(0x12FFFFFF)
          : const Color(0x0F70414A);
      canvas.drawLine(
        Offset(dx, dy),
        Offset(dx + .5 + (i % 6) * .22, dy + .2),
        grain,
      );
    }
    canvas.restore();
    canvas.drawPath(
      outline,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = top.withValues(alpha: .83),
    );
    final perforation = Paint()
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round
      ..color = dark ? const Color(0x73EEE0F3) : const Color(0x637C6260);
    for (var x = edge + 5; x < w - edge - 5; x += 7) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(w - edge - 5, x + 3.5), y),
        perforation,
      );
    }
  }

  @override
  bool shouldRepaint(_TicketPaper oldDelegate) =>
      palette != oldDelegate.palette ||
      seam != oldDelegate.seam ||
      dark != oldDelegate.dark;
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
