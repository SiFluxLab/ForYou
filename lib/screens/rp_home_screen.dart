import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:foryou/rp/rp_models.dart';
import 'package:foryou/rp/rp_store.dart';
import 'package:foryou/screens/rp_stage_screen.dart';
import 'package:foryou/theme/luna_responsive.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/luna_floating_navigation_dock.dart';
import 'package:foryou/widgets/luna_icons.dart';
import 'package:foryou/widgets/luna_page_route.dart';
import 'package:foryou/widgets/rp_common.dart';
import 'package:foryou/widgets/rp_scene_card.dart';
import 'package:foryou/widgets/rp_sheets.dart';
import 'package:foryou/widgets/luna_cute_controls.dart';

/// Scene list for the "扮演" mode.
///
/// [embedded] is used when the screen lives inside the ForYou home tab: it
/// hides the back button, aligns its top with the chat tab header and leaves
/// room for [LunaFloatingNavigationDock] at the bottom. The standalone route
/// keeps a back button for testing/previewing.
class RpHomeScreen extends StatefulWidget {
  const RpHomeScreen({
    super.key,
    required this.store,
    this.embedded = false,
    this.now,
  });

  final RpStore store;
  final bool embedded;
  final DateTime Function()? now;

  static const Key screenKey = Key('rp_home_screen');
  static const Key createButtonKey = Key('rp_home_create');
  static const Key backButtonKey = Key('rp_home_back');
  static const Key emptyCreateKey = Key('rp_home_empty_create');
  static const Key noticeKey = Key('rp_home_notice');
  static const Key listKey = Key('rp_home_list');

  @override
  State<RpHomeScreen> createState() => _RpHomeScreenState();
}

class _SceneRow {
  const _SceneRow({
    required this.scene,
    required this.card,
    required this.preview,
  });

  final RpScene scene;
  final RpCharacterCard? card;
  final String preview;
}

class _RpHomeScreenState extends State<RpHomeScreen> {
  List<_SceneRow> _rows = const <_SceneRow>[];
  bool _loading = true;
  bool _hasCards = true;
  String? _loadError;
  String? _notice;
  bool _noticeIsError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant RpHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.store, widget.store)) {
      _load();
    }
  }

  Future<void> _load({bool showLoading = true}) async {
    if (showLoading) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final List<RpCharacterCard> cards = await widget.store.listCards();
      final List<RpScene> scenes = await widget.store.listScenes();
      final Map<String, RpCharacterCard> byId = <String, RpCharacterCard>{
        for (final RpCharacterCard card in cards) card.id: card,
      };
      final List<_SceneRow> rows = await Future.wait(
        scenes.map((RpScene scene) async {
          final List<RpTurn> latest = await widget.store.turns(
            scene.id,
            limit: 1,
          );
          return _SceneRow(
            scene: scene,
            card: byId[scene.cardId],
            preview: latest.isEmpty
                ? ''
                : latest.last.text.replaceAll('\n', ' ').trim(),
          );
        }),
      );
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _hasCards = cards.isNotEmpty;
        _loading = false;
        _loadError = null;
      });
    } on RpStoreException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error.message;
      });
    }
  }

  Future<void> _openCreate() async {
    final RpScene? scene = await showRpCreateSceneSheet(
      context,
      store: widget.store,
    );
    if (!mounted || scene == null) return;
    await _openScene(scene);
  }

  Future<void> _openScene(RpScene scene, [RpCharacterCard? card]) async {
    await Navigator.of(context).push<void>(
      LunaGlassPageRoute<void>(
        builder: (BuildContext context) =>
            RpStageScreen(store: widget.store, scene: scene, card: card),
      ),
    );
    if (!mounted) return;
    await _load(showLoading: false);
  }

  Future<void> _openSceneMenu(RpScene scene) async {
    final RpSceneAction? action = await showRpSceneActionsSheet(
      context,
      scene: scene,
    );
    if (!mounted || action == null) return;
    switch (action) {
      case RpSceneAction.open:
        RpCharacterCard? card;
        for (final _SceneRow row in _rows) {
          if (row.scene.id == scene.id) {
            card = row.card;
            break;
          }
        }
        await _openScene(scene, card);
      case RpSceneAction.delete:
        await _deleteScene(scene);
    }
  }

  Future<void> _deleteScene(RpScene scene) async {
    final bool confirmed = await showRpConfirmDialog(
      context,
      title: '删除「${scene.title}」？',
      message: '这个场景的回合、分支和设定都会从本机移除，无法恢复。',
    );
    if (!confirmed || !mounted) return;
    try {
      await widget.store.deleteScene(scene.id);
      if (!mounted) return;
      setState(() {
        _notice = '已删除「${scene.title}」。';
        _noticeIsError = false;
      });
      await _load(showLoading: false);
    } on RpStoreException catch (error) {
      if (!mounted) return;
      setState(() {
        _notice = '删除失败：${error.message}';
        _noticeIsError = true;
      });
    }
  }

  void _dismissNotice() {
    if (_notice == null) return;
    setState(() {
      _notice = null;
      _noticeIsError = false;
    });
  }

  double get _bottomInset {
    final EdgeInsets safe = MediaQuery.paddingOf(context);
    return widget.embedded
        ? LunaFloatingNavigationDock.insetOf(context) + 16
        : safe.bottom + 24;
  }

  @override
  Widget build(BuildContext context) {
    final EdgeInsets safe = MediaQuery.paddingOf(context);
    final double width = MediaQuery.sizeOf(context).width;
    final double centerInset = math.max(
      0,
      (width -
              safe.horizontal -
              LunaDesign.pageInset * 2 -
              LunaResponsive.feedMaxWidth) /
          2,
    );
    final double left = safe.left + LunaDesign.pageInset + centerInset;
    final double right = safe.right + LunaDesign.pageInset + centerInset;
    final double top = safe.top + (widget.embedded ? 12 : 10);
    return Scaffold(
      key: RpHomeScreen.screenKey,
      backgroundColor: Colors.transparent,
      body: RpPaperBackdrop(
        child: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            children: <Widget>[
              Padding(
                padding: EdgeInsets.fromLTRB(left, top, right, 10),
                child: _Header(
                  embedded: widget.embedded,
                  onCreate: _openCreate,
                ),
              ),
              Expanded(child: _buildBody(context, left, right)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, double left, double right) {
    if (_loading && _rows.isEmpty) {
      return const Center(child: RpBusyRow(label: '正在翻开场景…'));
    }
    if (_loadError != null && _rows.isEmpty) {
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(left, 20, right, 24),
        child: RpInlineError(message: _loadError!, onRetry: _load),
      );
    }
    final List<Widget> children = <Widget>[];
    if (_notice case final String notice) {
      children.add(
        Padding(
          key: RpHomeScreen.noticeKey,
          padding: const EdgeInsets.only(bottom: 12),
          child: RpNoticeBanner(
            message: notice,
            isError: _noticeIsError,
            onDismiss: _dismissNotice,
          ),
        ),
      );
    }
    if (_loadError != null) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: RpInlineError(message: _loadError!, onRetry: _load),
        ),
      );
    }
    if (_rows.isEmpty) {
      children.add(_EmptyHome(hasCards: _hasCards, onCreate: _openCreate));
    } else {
      for (final _SceneRow row in _rows) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: RpSceneCard(
              scene: row.scene,
              card: row.card,
              preview: row.preview,
              now: widget.now?.call(),
              onOpen: () => _openScene(row.scene),
              onMore: () => _openSceneMenu(row.scene),
              onLongPress: () => _openSceneMenu(row.scene),
            ),
          ),
        );
      }
    }
    return ScrollConfiguration(
      behavior: const MaterialScrollBehavior().copyWith(
        overscroll: false,
        scrollbars: false,
      ),
      child: RefreshIndicator(
        color: LunaPaperStyle.of(context).accent,
        backgroundColor: LunaPaperStyle.of(context).fill,
        onRefresh: () => _load(showLoading: false),
        child: ListView(
          key: RpHomeScreen.listKey,
          physics: const AlwaysScrollableScrollPhysics(
            parent: BouncingScrollPhysics(),
          ),
          padding: EdgeInsets.fromLTRB(left, 6, right, _bottomInset),
          children: <Widget>[
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.embedded, required this.onCreate});

  final bool embedded;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        if (!embedded) ...<Widget>[
          RpRoundIconButton(
            key: RpHomeScreen.backButtonKey,
            semanticsLabel: '返回',
            tooltip: '返回',
            onTap: () => Navigator.of(context).maybePop(),
            icon: LunaGlyph.backArrow(size: 20, color: paper.ink),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Semantics(
                header: true,
                label: '扮演',
                child: Text(
                  '扮演',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LunaDesign.pageTitle.copyWith(color: paper.ink),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '把角色卡放进一个世界',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: LunaDesign.body.copyWith(color: paper.muted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        RpRoundIconButton(
          key: RpHomeScreen.createButtonKey,
          size: 48,
          semanticsLabel: '新建场景',
          tooltip: '新建场景',
          onTap: onCreate,
          icon: LunaGlyph.plus(size: 20, color: paper.ink),
        ),
      ],
    );
  }
}

class _EmptyHome extends StatelessWidget {
  const _EmptyHome({required this.hasCards, required this.onCreate});

  final bool hasCards;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return LunaPaperCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: paper.accent.withAlpha(0x14),
              borderRadius: BorderRadius.circular(16),
            ),
            alignment: Alignment.center,
            child: LunaGlyph.scene(size: 24, color: paper.accent),
          ),
          const SizedBox(height: 14),
          Text(
            '还没有场景',
            style: LunaDesign.sectionTitle.copyWith(color: paper.ink),
          ),
          const SizedBox(height: 6),
          Text(
            hasCards
                ? '选一张角色卡，写下一个世界，就能和角色在纸上演一场。每一句话、每一段旁白都会留在这里。'
                : '还没有可用的角色卡。先到「聊天」里添加一个角色，再回来开场。',
            style: LunaDesign.body.copyWith(color: paper.muted),
          ),
          const SizedBox(height: 16),
          RpFilledButton(
            key: RpHomeScreen.emptyCreateKey,
            label: '创建第一个场景',
            onTap: onCreate,
            icon: LunaGlyph.plus(
              size: 18,
              color: LunaColors.onFill(paper.accent),
            ),
          ),
        ],
      ),
    );
  }
}
