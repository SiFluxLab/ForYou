import 'dart:async';

import 'package:flutter/material.dart';

import 'package:foryou/rp/rp_models.dart';
import 'package:foryou/rp/rp_store.dart';
import 'package:foryou/theme/luna_responsive.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/luna_icons.dart';
import 'package:foryou/widgets/rp_common.dart';
import 'package:foryou/widgets/rp_composer.dart';
import 'package:foryou/widgets/rp_sheets.dart';
import 'package:foryou/widgets/rp_turn_feed.dart';

class _PendingSend {
  const _PendingSend({
    required this.text,
    required this.directorNote,
    required this.fromComposer,
  });

  final String text;
  final String directorNote;
  final bool fromComposer;
}

/// The roleplay stage: header, turn feed, composer and backstage panel.
class RpStageScreen extends StatefulWidget {
  const RpStageScreen({
    super.key,
    required this.store,
    required this.scene,
    this.card,
  });

  final RpStore store;
  final RpScene scene;

  /// Optional cast card already known by the list screen. When omitted the
  /// stage resolves it through [RpStore.listCards].
  final RpCharacterCard? card;

  static const Key screenKey = Key('rp_stage_screen');
  static const Key backButtonKey = Key('rp_stage_back');
  static const Key settingsButtonKey = Key('rp_stage_settings');
  static const Key titleKey = Key('rp_stage_title');
  static const Key metaKey = Key('rp_stage_meta');
  static const Key noticeKey = Key('rp_stage_notice');
  static const Key compactProgressKey = Key('rp_compact_progress');
  static const Key compactErrorKey = Key('rp_compact_error');

  @override
  State<RpStageScreen> createState() => _RpStageScreenState();
}

class _RpStageScreenState extends State<RpStageScreen> {
  final TextEditingController _composer = TextEditingController();
  final FocusNode _composerFocus = FocusNode();
  final ScrollController _scroll = ScrollController();

  List<RpTurn> _turns = const <RpTurn>[];
  RpState _state = const RpState();
  RpCharacterCard? _card;
  String? _branchId;
  bool _loading = true;
  bool _busy = false;
  String? _loadError;
  String? _notice;
  RpStageFailure? _failure;
  RpRecap? _recap;
  bool _compacting = false;
  String? _compactError;
  String _directorNote = '';

  @override
  void initState() {
    super.initState();
    _card = widget.card;
    _load();
  }

  @override
  void dispose() {
    _composer.dispose();
    _composerFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool showLoading = true}) async {
    if (showLoading && _turns.isEmpty) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    final bool jump = _turns.isEmpty;
    try {
      final List<RpTurn> turns = await widget.store.turns(
        widget.scene.id,
        branchId: _branchId,
      );
      final RpState state = await widget.store.state(widget.scene.id);
      final RpRecap? recap = await widget.store.recap(widget.scene.id);
      RpCharacterCard? card = _card;
      if (card == null) {
        final List<RpCharacterCard> cards = await widget.store.listCards();
        for (final RpCharacterCard candidate in cards) {
          if (candidate.id == widget.scene.cardId) {
            card = candidate;
            break;
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _turns = turns;
        _state = state;
        _recap = recap;
        _card = card;
        _loading = false;
        _loadError = null;
        _failure = null;
      });
      _afterContentChanged(jump: jump);
    } on RpStoreException catch (error) {
      if (!mounted) return;
      if (_turns.isEmpty) {
        setState(() {
          _loading = false;
          _loadError = error.message;
        });
      } else {
        setState(() {
          _failure = RpStageFailure(
            message: '读取失败：${error.message}',
            onRetry: () => _load(showLoading: false),
          );
        });
      }
    }
  }

  void _afterContentChanged({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final double target = _scroll.position.maxScrollExtent;
      if (jump) {
        _scroll.jumpTo(target);
      } else {
        unawaited(
          _scroll.animateTo(
            target,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    });
  }

  Future<void> _sendPayload(_PendingSend pending) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await widget.store.send(
        widget.scene.id,
        pending.text,
        directorNote: pending.directorNote.trim().isEmpty
            ? null
            : pending.directorNote.trim(),
      );
      if (!mounted) return;
      if (pending.fromComposer) _composer.clear();
      setState(() {
        _busy = false;
        _directorNote = '';
        _failure = null;
      });
      await _load(showLoading: false);
      _afterContentChanged();
    } on RpStoreException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failure = RpStageFailure(
          message: '发送失败：${error.message}',
          onRetry: () => _sendPayload(pending),
        );
      });
    }
  }

  void _submitComposer() {
    final String text = _composer.text.trim();
    if (text.isEmpty) {
      _composerFocus.requestFocus();
      return;
    }
    unawaited(
      _sendPayload(
        _PendingSend(
          text: text,
          directorNote: _directorNote,
          fromComposer: true,
        ),
      ),
    );
  }

  void _sendChoice(RpChoice choice) {
    _composerFocus.unfocus();
    unawaited(
      _sendPayload(
        _PendingSend(
          text: choice.label,
          directorNote: _directorNote,
          fromComposer: false,
        ),
      ),
    );
  }

  Future<void> _openDirectorNote() async {
    final String? note = await showRpPromptSheet(
      context,
      title: '导演备注',
      subtitle: '只随下一轮发送，不进入历史。',
      hint: '例如：让雨声更近一点，角色别马上回答。',
      initialText: _directorNote,
      submitLabel: '保存备注',
    );
    if (!mounted || note == null) return;
    setState(() => _directorNote = note);
    _composerFocus.requestFocus();
  }

  void _clearDirectorNote() {
    if (_directorNote.isEmpty) return;
    setState(() => _directorNote = '');
  }

  Future<void> _rewrite(RpTurn turn) async {
    final String? instruction = await showRpPromptSheet(
      context,
      title: '改稿',
      subtitle: '让角色重演最近这条回合。',
      hint: '例如：更克制一点，不要直接告白。',
      submitLabel: '开始改稿',
    );
    if (!mounted || instruction == null) return;
    await _performRewrite(turn, instruction);
  }

  Future<void> _performRewrite(RpTurn turn, String instruction) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await widget.store.rewrite(widget.scene.id, turn.id, instruction);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = '这一回合已改稿。';
      });
      await _load(showLoading: false);
      _afterContentChanged();
    } on RpStoreException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failure = RpStageFailure(
          message: '改稿失败：${error.message}',
          onRetry: () => _performRewrite(turn, instruction),
        );
      });
    }
  }

  Future<void> _branchFrom(RpTurn turn) async {
    final int number =
        _turns.indexWhere((RpTurn item) => item.id == turn.id) + 1;
    final bool chosen = await showRpTurnActionsSheet(
      context,
      turn: turn,
      turnNumber: number <= 0 ? _turns.length : number,
    );
    if (!mounted || !chosen) return;
    await _performBranch(turn);
  }

  Future<void> _performBranch(RpTurn turn) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      final String branchId = await widget.store.branch(
        widget.scene.id,
        turn.id,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _branchId = branchId;
        _notice = '已从这一回合重开，后续会写进新分支。';
      });
      await _load(showLoading: false);
      _afterContentChanged(jump: true);
    } on RpStoreException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failure = RpStageFailure(
          message: '开分支失败：${error.message}',
          onRetry: () => _performBranch(turn),
        );
      });
    }
  }

  Future<void> _compact() async {
    if (_compacting) return;
    setState(() {
      _compacting = true;
      _compactError = null;
    });
    try {
      final RpCompactResult result = await widget.store.compact(
        widget.scene.id,
      );
      final RpRecap? recap = await widget.store.recap(widget.scene.id);
      if (!mounted) return;
      setState(() {
        _compacting = false;
        _recap = recap ?? _recap;
        _notice = result.message;
        _compactError = null;
      });
    } on RpStoreException catch (error) {
      if (!mounted) return;
      setState(() {
        _compacting = false;
        _compactError = '整理前情失败：${error.message}';
      });
    }
  }

  Future<void> _openPanel() async {
    await showRpScenePanel(context, store: widget.store, scene: widget.scene);
    if (!mounted) return;
    await _load(showLoading: false);
  }

  void _focusComposer() {
    _composerFocus.requestFocus();
    _afterContentChanged();
  }

  void _dismissNotice() {
    if (_notice == null) return;
    setState(() => _notice = null);
  }

  String get _recapSummary {
    final String summary = _recap?.summary.trim() ?? '';
    if (summary.isNotEmpty) return summary;
    if (_state.plotThreads.isNotEmpty) {
      return '到目前为止：${_state.plotThreads.join('；')}';
    }
    final String world = widget.scene.world.trim();
    return world.isEmpty ? '这一场还没有写下的前情。' : world;
  }

  String get _meta {
    final List<String> parts = <String>[
      if (_state.time.trim().isNotEmpty) _state.time.trim(),
      if (_state.place.trim().isNotEmpty) _state.place.trim(),
    ];
    if (_branchId != null) parts.add('新分支');
    if (parts.isEmpty) return '时间与地点尚未记录';
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final EdgeInsets safe = MediaQuery.paddingOf(context);
    final EdgeInsets page = LunaResponsive.pagePadding(context);
    return Scaffold(
      key: RpStageScreen.screenKey,
      backgroundColor: Colors.transparent,
      body: RpPaperBackdrop(
        child: SafeArea(
          top: false,
          bottom: false,
          child: Column(
            children: <Widget>[
              _StageHeader(
                scene: widget.scene,
                meta: _meta,
                top: safe.top + 8,
                pageLeft: page.left,
                pageRight: page.right,
                onBack: () => Navigator.of(context).maybePop(),
                onSettings: _openPanel,
              ),
              if (_notice case final String notice)
                Padding(
                  key: RpStageScreen.noticeKey,
                  padding: EdgeInsets.fromLTRB(page.left, 10, page.right, 0),
                  child: RpContentWidth(
                    child: RpNoticeBanner(
                      message: notice,
                      onDismiss: _dismissNotice,
                    ),
                  ),
                ),
              Expanded(child: RpContentWidth(child: _buildFeed(context))),
              if (_compacting)
                Padding(
                  key: RpStageScreen.compactProgressKey,
                  padding: EdgeInsets.fromLTRB(page.left, 6, page.right, 6),
                  child: RpContentWidth(
                    child: const RpBusyRow(
                      label: '正在整理前情，收拢成一张提要…',
                      compact: true,
                    ),
                  ),
                ),
              if (_compactError case final String error)
                Padding(
                  key: RpStageScreen.compactErrorKey,
                  padding: EdgeInsets.fromLTRB(page.left, 6, page.right, 6),
                  child: RpContentWidth(
                    child: RpInlineError(message: error, onRetry: _compact),
                  ),
                ),
              RpContentWidth(
                child: RpComposerBar(
                  controller: _composer,
                  focusNode: _composerFocus,
                  busy: _busy,
                  directorNote: _directorNote,
                  onSend: _submitComposer,
                  onOpenDirectorNote: _openDirectorNote,
                  onClearDirectorNote: _clearDirectorNote,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFeed(BuildContext context) {
    if (_loading && _turns.isEmpty) {
      return const Center(child: RpBusyRow(label: '正在搭起舞台…'));
    }
    if (_loadError != null && _turns.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: RpInlineError(message: '场景读取失败：$_loadError', onRetry: _load),
      );
    }
    return RpTurnFeed(
      scene: widget.scene,
      card: _card,
      turns: _turns,
      controller: _scroll,
      busy: _busy,
      failure: _failure,
      onChoice: _sendChoice,
      onWriteOwn: _focusComposer,
      onRewrite: _rewrite,
      onBranch: _branchFrom,
      recapSummary: _recapSummary,
      recapCoversThrough: _recap?.coversThrough ?? 0,
      onCompact: _compacting ? null : _compact,
    );
  }
}

class _StageHeader extends StatelessWidget {
  const _StageHeader({
    required this.scene,
    required this.meta,
    required this.top,
    required this.pageLeft,
    required this.pageRight,
    required this.onBack,
    required this.onSettings,
  });

  final RpScene scene;
  final String meta;
  final double top;
  final double pageLeft;
  final double pageRight;
  final VoidCallback onBack;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Material(
      color: paper.fill,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: paper.border,
              width: LunaDesign.ruleWidth,
            ),
          ),
        ),
        padding: EdgeInsets.fromLTRB(pageLeft, top, pageRight, 10),
        child: RpContentWidth(
          child: Row(
            children: <Widget>[
              RpRoundIconButton(
                key: RpStageScreen.backButtonKey,
                semanticsLabel: '返回场景列表',
                tooltip: '返回',
                onTap: onBack,
                icon: LunaGlyph.backArrow(size: 20, color: paper.ink),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Semantics(
                      header: true,
                      label: scene.title,
                      child: Text(
                        scene.title,
                        key: RpStageScreen.titleKey,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: LunaDesign.sectionTitle.copyWith(
                          color: paper.ink,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      key: RpStageScreen.metaKey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LunaDesign.caption.copyWith(color: paper.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              RpRoundIconButton(
                key: RpStageScreen.settingsButtonKey,
                semanticsLabel: '场景设定',
                tooltip: '场景设定',
                onTap: onSettings,
                icon: LunaGlyph.scene(size: 20, color: paper.ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
