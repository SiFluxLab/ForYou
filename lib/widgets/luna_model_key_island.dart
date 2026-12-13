import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:foryou/services/luna_model_keys.dart';
import 'package:foryou/services/luna_rust_bridge.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/luna_cute_controls.dart';
import 'package:foryou/widgets/luna_model_config_paper.dart';
import 'package:foryou/widgets/luna_icons.dart';
import 'package:foryou/widgets/luna_glass_motion.dart';
import 'package:foryou/widgets/luna_text_menu.dart';

class LunaModelKeyIsland extends StatefulWidget {
  const LunaModelKeyIsland({
    super.key,
    required this.scope,
    this.cardId,
    required this.controller,
    required this.fieldKey,
    this.enabled = true,
  });

  static const toggleKey = Key('luna_model_keys_toggle');
  static const saveKey = Key('luna_model_keys_save');

  final LunaModelKeyScope scope;
  final String? cardId;
  final TextEditingController controller;
  final Key fieldKey;
  final bool enabled;

  @override
  State<LunaModelKeyIsland> createState() => _LunaModelKeyIslandState();
}

class _LunaModelKeyIslandState extends State<LunaModelKeyIsland>
    with SingleTickerProviderStateMixin {
  LunaPaperStyle get _paper => LunaPaperStyle.of(context);
  TextStyle get _labelStyle => LunaDesign.rowTitle.copyWith(color: _paper.ink);

  late final AnimationController _motion;
  final _keyFocus = FocusNode();
  bool _open = false;
  bool _busy = false;
  bool _readFailed = false;
  bool _obscure = true;

  late final _cardId = widget.cardId ?? LunaRustBridge.activeCharacterCard.id;
  bool get _isImage => widget.scope == LunaModelKeyScope.image;
  bool get _editable => widget.enabled && !_busy;

  @override
  void initState() {
    super.initState();
    _motion = AnimationController(vsync: this)
      ..addStatusListener(_releaseClosedMenu);
    unawaited(_load());
  }

  void _releaseClosedMenu(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !_open) setState(() {});
  }

  Future<void> _load() async {
    try {
      await LunaRustBridge.loadModelKeys(widget.scope);
      if (mounted && _readFailed) setState(() => _readFailed = false);
    } catch (_) {
      if (mounted) setState(() => _readFailed = true);
    }
  }

  @override
  void dispose() {
    _keyFocus.dispose();
    _motion
      ..removeStatusListener(_releaseClosedMenu)
      ..dispose();
    super.dispose();
  }

  void _expand(bool open) {
    if (!_editable || _open == open) return;
    if (!open) _keyFocus.unfocus();
    if (open && _readFailed) unawaited(_load());
    setState(() {
      _open = open;
      if (!open) _obscure = true;
    });
    LunaGlassMotion.settle(
      _motion,
      open ? 1 : 0,
      reverse: !open,
      disableAnimations: MediaQuery.disableAnimationsOf(context),
    );
  }

  Future<void> _edit(
    Future<void> Function() action, {
    required String failure,
    bool close = false,
  }) async {
    if (!_editable) return;
    HapticFeedback.selectionClick();
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        showLunaToast(
          context,
          error is StateError ? error.message : failure,
          isError: true,
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && close && widget.controller.text.trim().isEmpty) {
      _expand(false);
    }
  }

  Future<void> _save() async {
    final value = widget.controller.text;
    if (value.trim().isEmpty) return;
    await _edit(
      () async {
        await LunaRustBridge.saveModelKey(widget.scope, _cardId, value);
        if (mounted && widget.controller.text == value) {
          widget.controller.clear();
        }
      },
      failure: '无法保存密钥',
      close: true,
    );
  }

  Future<void> _select(String? slot) => _edit(
    () => LunaRustBridge.selectModelKey(widget.scope, _cardId, slot),
    failure: '无法切换密钥',
    close: true,
  );

  Future<void> _confirmRemove(LunaModelKeySelection keys, int index) async {
    final confirmed = await confirmModelPaperRemoval(
      context,
      title: '删除此密钥？',
      confirmLabel: '删除',
    );
    if (!mounted || !confirmed) return;
    final current = LunaRustBridge.modelKeySelection(widget.scope, _cardId);
    if (!identical(current?.previews, keys.previews)) return;
    await _edit(
      () => LunaRustBridge.removeModelKey(
        widget.scope,
        _cardId,
        keys.slotIds[index],
      ),
      failure: '无法删除密钥',
    );
  }

  Widget _choice(LunaModelKeySelection keys, int? index) {
    final selected = keys.activeIndex == index;
    final preview = index == null ? '复用文本密钥' : keys.previews[index];
    return Row(
      children: [
        Expanded(
          child: ModelPaperRow(
            title: preview,
            selected: selected,
            showChevron: false,
            trailing: selected
                ? (color) => LunaGlyph.check(size: 16, color: color)
                : null,
            onTap: _editable
                ? () => _select(index == null ? null : keys.slotIds[index])
                : null,
          ),
        ),
        if (index != null)
          ModelPaperIconButton(
            tooltip: '删除密钥',
            onPressed: _editable ? () => _confirmRemove(keys, index) : null,
            icon: (color) => LunaGlyph.trash(size: 16, color: color),
          )
        else
          const SizedBox(width: 48),
      ],
    );
  }

  Widget _menu(LunaModelKeySelection? keys) {
    final rows = (keys?.previews.length ?? 0) + (_isImage ? 1 : 0);
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final maxVisibleHeight =
        math.max(52.0, 24 + 42 * scale) * math.min(rows, 4);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const ModelPaperRule(),
        if (keys != null && rows != 0)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxVisibleHeight),
            child: ListView.builder(
              primary: false,
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const BouncingScrollPhysics(),
              itemCount: rows,
              itemBuilder: (context, index) => _choice(
                keys,
                _isImage && index == 0 ? null : index - (_isImage ? 1 : 0),
              ),
            ),
          ),
        if (keys != null && rows != 0) const ModelPaperRule(),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: widget.fieldKey,
                  focusNode: _keyFocus,
                  controller: widget.controller,
                  enabled: _open && _editable,
                  contextMenuBuilder: buildLunaTextMenu,
                  obscureText: _obscure,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  style: _labelStyle,
                  cursorColor: _paper.accent,
                  decoration: modelPaperInputDecoration(context, hint: '输入新密钥'),
                  onSubmitted: (_) => _save(),
                ),
              ),
              ModelPaperIconButton(
                tooltip: _obscure ? '显示密钥' : '隐藏密钥',
                onPressed: _editable
                    ? () => setState(() => _obscure = !_obscure)
                    : null,
                icon: (color) =>
                    LunaGlyph.eye(size: 17, obscured: _obscure, color: color),
              ),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: widget.controller,
                builder: (context, value, _) => ModelPaperIconButton(
                  buttonKey: LunaModelKeyIsland.saveKey,
                  tooltip: '保存密钥',
                  onPressed: _editable && value.text.trim().isNotEmpty
                      ? _save
                      : null,
                  icon: (color) => LunaGlyph.plus(size: 17, color: color),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: LunaRustBridge.modelKeyPool(widget.scope),
      builder: (context, _) {
        final keys = LunaRustBridge.modelKeySelection(widget.scope, _cardId);
        final active = keys?.activeIndex;
        final preview = switch ((active, _readFailed)) {
          (final int index, _) => keys!.previews[index],
          (_, true) => '读取失败',
          _ => _isImage ? '复用文本密钥' : '未设置',
        };
        return LunaPaperCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                expanded: _open,
                child: ModelPaperRow(
                  rowKey: LunaModelKeyIsland.toggleKey,
                  icon: (color) => LunaGlyph.key(color: color),
                  title: 'API 密钥',
                  menuValue: preview,
                  chevronTurns: _motion.drive(Tween(begin: 0.0, end: .25)),
                  onTap: _editable
                      ? () {
                          HapticFeedback.selectionClick();
                          _expand(!_open);
                        }
                      : null,
                ),
              ),
              if (_open || !_motion.isDismissed)
                SizeTransition(
                  sizeFactor: _motion,
                  alignment: Alignment.topCenter,
                  child: ExcludeSemantics(
                    excluding: !_open,
                    child: IgnorePointer(
                      ignoring: !_open,
                      child: RepaintBoundary(child: _menu(keys)),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
