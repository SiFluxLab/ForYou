import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:foryou/rp/rp_models.dart';
import 'package:foryou/rp/rp_store.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/luna_icons.dart';
import 'package:foryou/widgets/rp_common.dart';
import 'package:foryou/widgets/luna_cute_controls.dart';

/// Stable widget keys shared with the RP widget tests.
abstract final class RpSheetKeys {
  static const Key createTitle = Key('rp_create_title');
  static const Key createWorld = Key('rp_create_world');
  static const Key createSubmit = Key('rp_create_submit');
  static const Key promptField = Key('rp_prompt_field');
  static const Key promptSubmit = Key('rp_prompt_submit');
  static const Key confirmAction = Key('rp_confirm_action');
  static const Key confirmCancel = Key('rp_confirm_cancel');
  static const Key sceneActionOpen = Key('rp_scene_action_open');
  static const Key sceneActionDelete = Key('rp_scene_action_delete');
  static const Key turnActionBranch = Key('rp_turn_action_branch');
  static const Key panelAddLore = Key('rp_panel_add_lore');
  static const Key stateTime = Key('rp_state_time');
  static const Key stateLocation = Key('rp_state_location');
  static const Key stateSave = Key('rp_state_save');
  static const Key stateSaved = Key('rp_state_saved');
  static const Key stateAddCharacter = Key('rp_state_add_character');
  static const Key stateError = Key('rp_state_error');
  static const Key characterName = Key('rp_character_name');
  static const Key characterAffinity = Key('rp_character_affinity');
  static const Key characterStatus = Key('rp_character_status');
  static const Key characterNotes = Key('rp_character_notes');
  static const Key characterPresent = Key('rp_character_present');
  static const Key characterSave = Key('rp_character_save');
  static const Key characterDelete = Key('rp_character_delete');
  static const Key inventoryAdd = Key('rp_inventory_add');
  static const Key threadAdd = Key('rp_thread_add');
  static const Key loreSearch = Key('rp_lore_search');
  static const Key loreSearchClear = Key('rp_lore_search_clear');
  static const Key loreTitle = Key('rp_lore_title');
  static const Key loreKeys = Key('rp_lore_keys');
  static const Key loreContent = Key('rp_lore_content');
  static const Key loreSave = Key('rp_lore_save');

  static Key createCard(String cardId) => Key('rp_create_card_$cardId');
  static Key loreEdit(String loreId) => Key('rp_lore_edit_$loreId');
  static Key loreDelete(String loreId) => Key('rp_lore_delete_$loreId');
  static Key loreToggle(String loreId) => Key('rp_lore_toggle_$loreId');
  static Key loreConstant(String loreId) => Key('rp_lore_constant_$loreId');
  static Key characterEdit(String key) => Key('rp_state_character_$key');
  static Key inventoryEdit(int index) => Key('rp_inventory_edit_$index');
  static Key inventoryDelete(int index) => Key('rp_inventory_delete_$index');
  static Key threadEdit(int index) => Key('rp_thread_edit_$index');
  static Key threadDelete(int index) => Key('rp_thread_delete_$index');
  static Key roster(String group) => Key('rp_roster_$group');
}

Future<T?> _showRpSheet<T>(BuildContext context, Widget child) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: LunaColors.pureBlack.withAlpha(0x66),
    builder: (BuildContext sheetContext) {
      final EdgeInsets insets = MediaQuery.viewInsetsOf(sheetContext);
      final double maxHeight = MediaQuery.sizeOf(sheetContext).height * .88;
      return Padding(
        padding: EdgeInsets.fromLTRB(12, 12, 12, 12 + insets.bottom),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
            child: child,
          ),
        ),
      );
    },
  );
}

/// Shared paper sheet frame: drag handle, title, close, scrollable body.
class RpSheetShell extends StatelessWidget {
  const RpSheetShell({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.onClose,
    this.footer,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final VoidCallback? onClose;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    final String sub = subtitle?.trim() ?? '';
    return LunaPaperCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: paper.muted.withAlpha(0x55),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          title,
                          style: LunaDesign.sectionTitle.copyWith(
                            color: paper.ink,
                          ),
                        ),
                        if (sub.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 3),
                          Text(
                            sub,
                            style: LunaDesign.caption.copyWith(
                              color: paper.muted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                RpRoundIconButton(
                  size: 48,
                  semanticsLabel: '关闭',
                  tooltip: '关闭',
                  onTap: onClose ?? () => Navigator.of(context).maybePop(),
                  icon: LunaGlyph.close(size: 18, color: paper.ink),
                ),
              ],
            ),
            const SizedBox(height: 4),
            RpHairline(),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(right: 6, bottom: 4),
                child: child,
              ),
            ),
            if (footer != null) ...<Widget>[
              const SizedBox(height: 8),
              RpHairline(),
              const SizedBox(height: 8),
              footer!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Paper text field with a label above it, themed to the Luna palette.
class RpTextField extends StatelessWidget {
  const RpTextField({
    super.key,
    required this.label,
    required this.controller,
    this.fieldKey,
    this.hint = '',
    this.minLines = 1,
    this.maxLines = 1,
    this.onChanged,
    this.autofocus = false,
    this.textInputAction,
  });

  final String label;
  final TextEditingController controller;
  final Key? fieldKey;
  final String hint;
  final int minLines;
  final int maxLines;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final TextInputAction? textInputAction;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          style: LunaDesign.caption.copyWith(
            color: paper.muted,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          key: fieldKey,
          controller: controller,
          minLines: minLines,
          maxLines: maxLines,
          autofocus: autofocus,
          onChanged: onChanged,
          textInputAction: textInputAction,
          cursorColor: paper.accent,
          style: LunaDesign.body.copyWith(color: paper.ink, fontSize: 15.5),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: LunaDesign.body.copyWith(color: paper.muted),
            filled: true,
            fillColor: paper.ink.withAlpha(0x05),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: paper.border,
                width: LunaDesign.ruleWidth,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: paper.accent.withAlpha(0x88),
                width: 1,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Scene creation
// ---------------------------------------------------------------------------

/// Opens the create-scene sheet. Returns the new scene, or null on cancel.
Future<RpScene?> showRpCreateSceneSheet(
  BuildContext context, {
  required RpStore store,
}) {
  return _showRpSheet<RpScene>(context, _CreateSceneSheet(store: store));
}

class _CreateSceneSheet extends StatefulWidget {
  const _CreateSceneSheet({required this.store});

  final RpStore store;

  @override
  State<_CreateSceneSheet> createState() => _CreateSceneSheetState();
}

class _CreateSceneSheetState extends State<_CreateSceneSheet> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _world = TextEditingController();
  List<RpCharacterCard> _cards = const <RpCharacterCard>[];
  String? _selectedCardId;
  bool _loading = true;
  bool _creating = false;
  String? _loadError;
  String? _createError;

  @override
  void initState() {
    super.initState();
    _loadCards();
  }

  @override
  void dispose() {
    _title.dispose();
    _world.dispose();
    super.dispose();
  }

  Future<void> _loadCards() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final List<RpCharacterCard> cards = await widget.store.listCards();
      if (!mounted) return;
      setState(() {
        _cards = cards;
        _loading = false;
        _selectedCardId ??= cards.isEmpty ? null : cards.first.id;
      });
    } on RpStoreException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error.message;
      });
    }
  }

  bool get _canCreate =>
      !_creating && _selectedCardId != null && _title.text.trim().isNotEmpty;

  Future<void> _create() async {
    if (!_canCreate) return;
    setState(() {
      _creating = true;
      _createError = null;
    });
    try {
      final RpScene scene = await widget.store.createScene(
        cardId: _selectedCardId!,
        title: _title.text,
        world: _world.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(scene);
    } on RpStoreException catch (error) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _createError = error.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    Widget body;
    if (_loading) {
      body = const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: RpBusyRow(label: '正在读取角色卡…')),
      );
    } else if (_loadError != null) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: RpInlineError(message: _loadError!, onRetry: _loadCards),
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            '角色卡',
            style: LunaDesign.caption.copyWith(
              color: paper.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          if (_cards.isEmpty)
            Text(
              '还没有可用的角色卡。先在「聊天」里添加一个角色，再回来开场。',
              style: LunaDesign.body.copyWith(color: paper.muted),
            )
          else
            for (final RpCharacterCard card in _cards)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: _CharacterTile(
                  key: RpSheetKeys.createCard(card.id),
                  card: card,
                  selected: _selectedCardId == card.id,
                  onTap: () => setState(() => _selectedCardId = card.id),
                ),
              ),
          const SizedBox(height: 12),
          RpTextField(
            label: '场景标题',
            controller: _title,
            fieldKey: RpSheetKeys.createTitle,
            hint: '例如：雨夜书房',
            maxLines: 1,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          RpTextField(
            label: '世界设定',
            controller: _world,
            fieldKey: RpSheetKeys.createWorld,
            hint: '写下时间、地点、关系和这一场戏的引子…',
            minLines: 3,
            maxLines: 6,
          ),
          if (_createError != null) ...<Widget>[
            const SizedBox(height: 12),
            RpInlineError(
              message: _createError!,
              onRetry: _canCreate ? _create : null,
            ),
          ],
          if (!_canCreate && !_creating) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _selectedCardId == null ? '先选择一张角色卡。' : '填写场景标题后即可创建。',
              style: LunaDesign.micro.copyWith(color: paper.muted),
            ),
          ],
          const SizedBox(height: 12),
          if (_creating)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: RpBusyRow(label: '正在搭起这个场景…'),
            ),
          RpFilledButton(
            key: RpSheetKeys.createSubmit,
            label: '创建并进入',
            expand: true,
            onTap: _canCreate ? _create : null,
            icon: LunaGlyph.plus(
              size: 18,
              color: LunaColors.onFill(paper.accent),
            ),
          ),
        ],
      );
    }
    return RpSheetShell(title: '新建场景', subtitle: '选一张角色卡，写下一个世界。', child: body);
  }
}

class _CharacterTile extends StatelessWidget {
  const _CharacterTile({
    super.key,
    required this.card,
    required this.selected,
    required this.onTap,
  });

  final RpCharacterCard card;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: card.name,
      child: Material(
        color: selected
            ? paper.accent.withAlpha(0x10)
            : paper.ink.withAlpha(0x03),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? paper.accent.withAlpha(0x77) : paper.border,
            width: selected ? 1 : LunaDesign.ruleWidth,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected ? paper.accent : Colors.transparent,
                      border: Border.all(
                        color: selected ? paper.accent : paper.muted,
                        width: 1.2,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: selected
                        ? LunaGlyph.check(
                            size: 12,
                            color: LunaColors.onFill(paper.accent),
                          )
                        : null,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          card.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: LunaDesign.rowTitle.copyWith(color: paper.ink),
                        ),
                        if (card.description.trim().isNotEmpty)
                          Text(
                            card.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: LunaDesign.caption.copyWith(
                              color: paper.muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Prompt / confirmation / turn actions
// ---------------------------------------------------------------------------

/// Asks for a short instruction (rewrite or director note).
Future<String?> showRpPromptSheet(
  BuildContext context, {
  required String title,
  String subtitle = '',
  String hint = '',
  String initialText = '',
  String submitLabel = '确定',
  int maxLines = 4,
}) {
  return _showRpSheet<String>(
    context,
    _PromptSheet(
      title: title,
      subtitle: subtitle,
      hint: hint,
      initialText: initialText,
      submitLabel: submitLabel,
      maxLines: maxLines,
    ),
  );
}

class _PromptSheet extends StatefulWidget {
  const _PromptSheet({
    required this.title,
    required this.subtitle,
    required this.hint,
    required this.initialText,
    required this.submitLabel,
    required this.maxLines,
  });

  final String title;
  final String subtitle;
  final String hint;
  final String initialText;
  final String submitLabel;
  final int maxLines;

  @override
  State<_PromptSheet> createState() => _PromptSheetState();
}

class _PromptSheetState extends State<_PromptSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _canSubmit => _controller.text.trim().isNotEmpty;

  void _submit() {
    if (!_canSubmit) return;
    Navigator.of(context).pop(_controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return RpSheetShell(
      title: widget.title,
      subtitle: widget.subtitle.isEmpty ? null : widget.subtitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          RpTextField(
            label: '内容',
            controller: _controller,
            fieldKey: RpSheetKeys.promptField,
            hint: widget.hint,
            minLines: 2,
            maxLines: widget.maxLines,
            autofocus: true,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 14),
          if (!_canSubmit)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                '写一句内容后即可提交。',
                style: LunaDesign.micro.copyWith(
                  color: LunaPaperStyle.of(context).muted,
                ),
              ),
            ),
          RpFilledButton(
            key: RpSheetKeys.promptSubmit,
            label: widget.submitLabel,
            expand: true,
            onTap: _canSubmit ? _submit : null,
          ),
        ],
      ),
    );
  }
}

/// Destructive confirmation rendered as a paper dialog. Never defaults to true.
Future<bool> showRpConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '删除',
  String cancelLabel = '取消',
}) async {
  final bool? result = await showDialog<bool>(
    context: context,
    barrierColor: LunaColors.pureBlack.withAlpha(0x66),
    builder: (BuildContext dialogContext) {
      final LunaPaperStyle paper = LunaPaperStyle.of(dialogContext);
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: LunaPaperCard(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: paper.accent.withAlpha(0x14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: LunaGlyph.warning(size: 20, color: paper.accent),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        title,
                        style: LunaDesign.sectionTitle.copyWith(
                          color: paper.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  message,
                  style: LunaDesign.body.copyWith(color: paper.muted),
                ),
                const SizedBox(height: 18),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: RpTextAction(
                        key: RpSheetKeys.confirmCancel,
                        label: cancelLabel,
                        onTap: () => Navigator.of(dialogContext).pop(false),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: RpFilledButton(
                        key: RpSheetKeys.confirmAction,
                        label: confirmLabel,
                        expand: true,
                        onTap: () => Navigator.of(dialogContext).pop(true),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  return result ?? false;
}

enum RpSceneAction { open, delete }

Future<RpSceneAction?> showRpSceneActionsSheet(
  BuildContext context, {
  required RpScene scene,
}) {
  return _showRpSheet<RpSceneAction>(
    context,
    RpSheetShell(
      title: scene.title,
      subtitle: '第 ${scene.turnCount} 回合',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _ActionTile(
            key: RpSheetKeys.sceneActionOpen,
            icon: LunaGlyph.chatTab(size: 20),
            label: '打开场景',
            onTap: () => Navigator.of(context).pop(RpSceneAction.open),
          ),
          const SizedBox(height: 4),
          _ActionTile(
            key: RpSheetKeys.sceneActionDelete,
            icon: LunaGlyph.trash(size: 20),
            label: '删除场景',
            subtitle: '会删除这个场景的回合与设定，需要再次确认。',
            destructive: true,
            onTap: () => Navigator.of(context).pop(RpSceneAction.delete),
          ),
        ],
      ),
    ),
  );
}

/// Returns true when the user chose "从这里重开".
Future<bool> showRpTurnActionsSheet(
  BuildContext context, {
  required RpTurn turn,
  required int turnNumber,
}) async {
  final bool? result = await _showRpSheet<bool>(
    context,
    RpSheetShell(
      title: '第 $turnNumber 回合',
      subtitle: turn.isNarration
          ? '旁白'
          : turn.isAssistant
          ? '角色'
          : '你的发言',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            turn.text,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: LunaDesign.body.copyWith(
              color: LunaPaperStyle.of(context).muted,
            ),
          ),
          const SizedBox(height: 12),
          _ActionTile(
            key: RpSheetKeys.turnActionBranch,
            icon: LunaGlyph.refresh(size: 20),
            label: '从这里重开',
            subtitle: '保留到这一回合，从这里另开一条分支。',
            onTap: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    ),
  );
  return result ?? false;
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.subtitle,
    this.destructive = false,
  });

  final Widget icon;
  final String label;
  final String? subtitle;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    final Color color = destructive ? paper.accent : paper.ink;
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                children: <Widget>[
                  SizedBox(width: 24, child: Center(child: icon)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          label,
                          style: LunaDesign.rowTitle.copyWith(color: color),
                        ),
                        if (subtitle != null) ...<Widget>[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            style: LunaDesign.caption.copyWith(
                              color: paper.muted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  LunaGlyph.chevronRight(
                    size: 16,
                    color: paper.muted.withAlpha(0xAA),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// State / lore panel
// ---------------------------------------------------------------------------

Future<void> showRpScenePanel(
  BuildContext context, {
  required RpStore store,
  required RpScene scene,
}) {
  return _showRpSheet<void>(
    context,
    _ScenePanelSheet(store: store, scene: scene),
  );
}

class _ScenePanelSheet extends StatefulWidget {
  const _ScenePanelSheet({required this.store, required this.scene});

  final RpStore store;
  final RpScene scene;

  @override
  State<_ScenePanelSheet> createState() => _ScenePanelSheetState();
}

class _ScenePanelSheetState extends State<_ScenePanelSheet> {
  final TextEditingController _time = TextEditingController();
  final TextEditingController _location = TextEditingController();
  final TextEditingController _loreSearch = TextEditingController();

  RpState _state = const RpState();
  Map<String, RpCharacterState> _characters = <String, RpCharacterState>{};
  Set<String> _removedCharacters = <String>{};
  List<String> _inventory = <String>[];
  List<String> _threads = <String>[];
  List<RpLore> _lore = <RpLore>[];

  bool _loading = true;
  bool _savingState = false;
  bool _searchingLore = false;
  bool _savingLore = false;
  bool _dirty = false;
  bool _suppressDirty = false;
  String _loreQuery = '';
  String? _loadError;
  String? _actionError;
  String? _savedNotice;
  int _searchGeneration = 0;

  @override
  void initState() {
    super.initState();
    _time.addListener(_handleTextChanged);
    _location.addListener(_handleTextChanged);
    _load();
  }

  @override
  void dispose() {
    _time.dispose();
    _location.dispose();
    _loreSearch.dispose();
    super.dispose();
  }

  void _handleTextChanged() {
    if (_suppressDirty || !mounted) return;
    setState(() => _dirty = _computeDirty());
  }

  bool _computeDirty() {
    if (_time.text.trim() != _state.time.trim()) return true;
    if (_location.text.trim() != _state.location.trim()) return true;
    if (_removedCharacters.isNotEmpty) return true;
    if (_characters.length != _state.characters.length) return true;
    for (final MapEntry<String, RpCharacterState> entry
        in _characters.entries) {
      final RpCharacterState? saved = _state.characters[entry.key];
      final RpCharacterState draft = entry.value;
      if (saved == null ||
          saved.name != draft.name ||
          saved.affinity != draft.affinity ||
          saved.status != draft.status ||
          saved.notes != draft.notes ||
          saved.at != draft.at) {
        return true;
      }
    }
    if (!listEquals(_inventory, _state.inventory)) return true;
    if (!listEquals(_threads, _state.plotThreads)) return true;
    return false;
  }

  void _applyState(RpState state) {
    _suppressDirty = true;
    _time.text = state.time;
    _location.text = state.location;
    _characters = Map<String, RpCharacterState>.of(state.characters);
    _removedCharacters = <String>{};
    _inventory = List<String>.of(state.inventory);
    _threads = List<String>.of(state.plotThreads);
    _suppressDirty = false;
    _state = state;
    _dirty = false;
  }

  Future<void> _load({bool showLoading = true}) async {
    if (showLoading) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final RpState state = await widget.store.state(widget.scene.id);
      final List<RpLore> lore = await widget.store.loreList(widget.scene.id);
      if (!mounted) return;
      _searchGeneration++;
      setState(() {
        _applyState(state);
        _lore = lore;
        _loreQuery = '';
        _loreSearch.clear();
        _searchingLore = false;
        _loading = false;
        _loadError = null;
        _actionError = null;
      });
    } on RpStoreException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error.message;
      });
    }
  }

  Future<void> _searchLore(String query) async {
    final int generation = ++_searchGeneration;
    setState(() {
      _loreQuery = query;
      _searchingLore = true;
      _actionError = null;
    });
    try {
      final List<RpLore> results = query.trim().isEmpty
          ? await widget.store.loreList(widget.scene.id)
          : await widget.store.searchLore(widget.scene.id, query);
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _lore = results;
        _searchingLore = false;
      });
    } on RpStoreException catch (error) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _searchingLore = false;
        _actionError = '搜索失败：${error.message}';
      });
    }
  }

  Future<void> _saveState() async {
    if (_savingState) return;
    if (!_dirty) {
      setState(() => _savedNotice = '没有需要保存的改动。');
      return;
    }
    final String location = _location.text.trim();
    final bool locationChanged =
        normalizeRpName(location) != normalizeRpName(_state.location);
    final Map<String, RpCharacterPatch?> patches =
        <String, RpCharacterPatch?>{};
    for (final String key in _removedCharacters) {
      patches[key] = null;
    }
    for (final MapEntry<String, RpCharacterState> entry
        in _characters.entries) {
      String at = entry.value.at.trim();
      if (locationChanged &&
          normalizeRpName(at) == normalizeRpName(_state.location)) {
        at = '';
      }
      patches[entry.key] = RpCharacterPatch(
        name: entry.value.name,
        affinity: entry.value.affinity,
        status: entry.value.status,
        notes: entry.value.notes,
        at: at,
      );
    }
    setState(() {
      _savingState = true;
      _actionError = null;
      _savedNotice = null;
    });
    try {
      final RpState updated = await widget.store.patchState(
        widget.scene.id,
        RpStatePatch(
          time: _time.text.trim(),
          location: location,
          characters: patches,
          inventory: List<String>.of(_inventory),
          plotThreads: List<String>.of(_threads),
        ),
      );
      if (!mounted) return;
      setState(() {
        _applyState(updated);
        _savingState = false;
        _savedNotice = '世界状态已保存，名录也同步更新了。';
      });
    } on RpStoreException catch (error) {
      if (!mounted) return;
      setState(() {
        _savingState = false;
        _actionError = '保存世界状态失败：${error.message}';
      });
    }
  }

  Future<void> _editCharacter([String? key]) async {
    final RpCharacterState? source = key == null ? null : _characters[key];
    final RpCharacterEditResult? result = await showRpCharacterEditorSheet(
      context,
      character: source,
      fallbackLocation: _location.text.trim().isEmpty
          ? _state.location
          : _location.text.trim(),
    );
    if (!mounted || result == null) return;
    setState(() {
      if (result.deleted) {
        if (key != null) {
          _characters.remove(key);
          if (_state.characters.containsKey(key)) _removedCharacters.add(key);
        }
      } else if (result.character case final RpCharacterState character) {
        final String newKey = normalizeRpName(character.name);
        if (newKey.isEmpty) return;
        if (key != null && key != newKey) {
          _characters.remove(key);
          if (_state.characters.containsKey(key)) {
            _removedCharacters.add(key);
          }
        }
        _removedCharacters.remove(newKey);
        _characters[newKey] = character;
      }
      _dirty = _computeDirty();
    });
  }

  Future<void> _editListValue({required bool inventory, int? index}) async {
    final List<String> list = inventory ? _inventory : _threads;
    final String initial = index == null ? '' : list[index];
    final String? value = await showRpPromptSheet(
      context,
      title: index == null
          ? (inventory ? '添加物品' : '添加剧情线')
          : (inventory ? '编辑物品' : '编辑剧情线'),
      hint: inventory ? '例如：一把旧钥匙' : '例如：谁在阁楼里等过你',
      initialText: initial,
      submitLabel: index == null ? '添加' : '保存',
    );
    if (!mounted || value == null) return;
    setState(() {
      if (index == null) {
        list.add(value);
      } else {
        list[index] = value;
      }
      _dirty = _computeDirty();
    });
  }

  Future<void> _deleteListValue({
    required bool inventory,
    required int index,
  }) async {
    final List<String> list = inventory ? _inventory : _threads;
    if (index < 0 || index >= list.length) return;
    final bool confirmed = await showRpConfirmDialog(
      context,
      title: '移除「${list[index]}」？',
      message: inventory ? '这个物品会从世界状态中移除。' : '这条剧情线会从世界状态中移除。',
      confirmLabel: '移除',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      list.removeAt(index);
      _dirty = _computeDirty();
    });
  }

  Future<void> _openLoreEditor([RpLore? lore]) async {
    final RpLore? saved = await showRpLoreEditorSheet(
      context,
      store: widget.store,
      sceneId: widget.scene.id,
      lore: lore,
    );
    if (saved == null || !mounted) return;
    await _searchLore(_loreQuery);
  }

  Future<void> _updateLore(RpLore lore, {bool? enabled, bool? constant}) async {
    if (_savingLore) return;
    setState(() {
      _savingLore = true;
      _actionError = null;
    });
    try {
      final RpLore saved = await widget.store.saveLore(
        lore.copyWith(enabled: enabled, constant: constant),
      );
      if (!mounted) return;
      setState(() {
        _lore = <RpLore>[
          for (final RpLore item in _lore)
            if (item.id == saved.id) saved else item,
        ];
        _savingLore = false;
      });
    } on RpStoreException catch (error) {
      if (!mounted) return;
      setState(() {
        _savingLore = false;
        _actionError = '更新设定失败：${error.message}';
      });
    }
  }

  Future<void> _deleteLore(RpLore lore) async {
    final bool confirmed = await showRpConfirmDialog(
      context,
      title: '删除「${lore.title}」？',
      message: '这条设定会从这个场景里移除，已发送的回合不受影响。',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _savingLore = true;
      _actionError = null;
    });
    try {
      await widget.store.deleteLore(widget.scene.id, lore.id);
      if (!mounted) return;
      await _searchLore(_loreQuery);
      if (mounted) setState(() => _savingLore = false);
    } on RpStoreException catch (error) {
      if (!mounted) return;
      setState(() {
        _savingLore = false;
        _actionError = '删除设定失败：${error.message}';
      });
    }
  }

  Widget _sectionHeader({
    required String label,
    required String actionLabel,
    required Key actionKey,
    required VoidCallback onAdd,
  }) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            label,
            style: LunaDesign.caption.copyWith(
              color: paper.muted,
              fontWeight: FontWeight.w600,
              letterSpacing: .5,
            ),
          ),
        ),
        RpTextAction(
          key: actionKey,
          label: actionLabel,
          icon: LunaGlyph.plus(size: 15, color: paper.accent),
          onTap: onAdd,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    Widget body;
    if (_loading) {
      body = const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: RpBusyRow(label: '正在翻阅设定…')),
      );
    } else if (_loadError != null) {
      body = RpInlineError(message: _loadError!, onRetry: _load);
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (_savedNotice != null)
            Padding(
              key: RpSheetKeys.stateSaved,
              padding: const EdgeInsets.only(bottom: 10),
              child: RpNoticeBanner(
                message: _savedNotice!,
                onDismiss: () => setState(() => _savedNotice = null),
              ),
            ),
          if (_actionError != null) ...<Widget>[
            RpInlineError(
              key: RpSheetKeys.stateError,
              message: _actionError!,
              onRetry: () => _load(showLoading: false),
            ),
            const SizedBox(height: 12),
          ],
          _PanelLabel('世界设定'),
          Text(
            widget.scene.world.trim().isEmpty
                ? '还没有写下世界设定。'
                : widget.scene.world,
            style: LunaDesign.body.copyWith(color: paper.ink),
          ),
          const SizedBox(height: 18),
          _PanelLabel('世界状态'),
          RpTextField(
            label: '时间',
            controller: _time,
            fieldKey: RpSheetKeys.stateTime,
            hint: '例如：傍晚 / 第三日清晨',
          ),
          const SizedBox(height: 10),
          RpTextField(
            label: '地点',
            controller: _location,
            fieldKey: RpSheetKeys.stateLocation,
            hint: '例如：旧书房',
          ),
          const SizedBox(height: 12),
          _sectionHeader(
            label: '角色（好感 / 状态 / 备注 / 是否在场）',
            actionLabel: '添加',
            actionKey: RpSheetKeys.stateAddCharacter,
            onAdd: () => _editCharacter(),
          ),
          if (_characters.isEmpty)
            Text(
              '还没有角色。先添加一个，再写下他/她与你的关系。',
              style: LunaDesign.caption.copyWith(color: paper.muted),
            )
          else
            for (final MapEntry<String, RpCharacterState> entry
                in (_characters.entries.toList()..sort(
                  (
                    MapEntry<String, RpCharacterState> a,
                    MapEntry<String, RpCharacterState> b,
                  ) => a.value.name.compareTo(b.value.name),
                )))
              _DraftCharacterTile(
                key: RpSheetKeys.characterEdit(entry.key),
                character: entry.value,
                onTap: () => _editCharacter(entry.key),
              ),
          const SizedBox(height: 12),
          _sectionHeader(
            label: '物品',
            actionLabel: '添加',
            actionKey: RpSheetKeys.inventoryAdd,
            onAdd: () => _editListValue(inventory: true),
          ),
          if (_inventory.isEmpty)
            Text(
              '还没有物品。',
              style: LunaDesign.caption.copyWith(color: paper.muted),
            )
          else
            for (int i = 0; i < _inventory.length; i++)
              _DraftListTile(
                text: _inventory[i],
                editKey: RpSheetKeys.inventoryEdit(i),
                deleteKey: RpSheetKeys.inventoryDelete(i),
                onEdit: () => _editListValue(inventory: true, index: i),
                onDelete: () => _deleteListValue(inventory: true, index: i),
              ),
          const SizedBox(height: 12),
          _sectionHeader(
            label: '剧情线',
            actionLabel: '添加',
            actionKey: RpSheetKeys.threadAdd,
            onAdd: () => _editListValue(inventory: false),
          ),
          if (_threads.isEmpty)
            Text(
              '还没有剧情线。',
              style: LunaDesign.caption.copyWith(color: paper.muted),
            )
          else
            for (int i = 0; i < _threads.length; i++)
              _DraftListTile(
                text: _threads[i],
                editKey: RpSheetKeys.threadEdit(i),
                deleteKey: RpSheetKeys.threadDelete(i),
                onEdit: () => _editListValue(inventory: false, index: i),
                onDelete: () => _deleteListValue(inventory: false, index: i),
              ),
          const SizedBox(height: 18),
          _PanelLabel('登场名录'),
          _RosterGroup(
            key: RpSheetKeys.roster('characters'),
            label: '人物',
            entries: _state.roster.characters,
          ),
          _RosterGroup(
            key: RpSheetKeys.roster('places'),
            label: '地点',
            entries: _state.roster.places,
          ),
          _RosterGroup(
            key: RpSheetKeys.roster('items'),
            label: '物品',
            entries: _state.roster.items,
          ),
          _RosterGroup(
            key: RpSheetKeys.roster('events'),
            label: '剧情线',
            entries: _state.roster.events,
          ),
          const SizedBox(height: 18),
          _sectionHeader(
            label: '设定集',
            actionLabel: '添加设定',
            actionKey: RpSheetKeys.panelAddLore,
            onAdd: () => _openLoreEditor(),
          ),
          TextField(
            key: RpSheetKeys.loreSearch,
            controller: _loreSearch,
            onChanged: _searchLore,
            cursorColor: paper.accent,
            style: LunaDesign.body.copyWith(color: paper.ink),
            decoration: InputDecoration(
              isDense: true,
              hintText: '搜索标题、关键词或正文…',
              hintStyle: LunaDesign.body.copyWith(color: paper.muted),
              prefixIcon: Padding(
                padding: const EdgeInsets.only(left: 12, right: 8),
                child: LunaGlyph.search(size: 18, color: paper.muted),
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 38,
                minHeight: 38,
              ),
              suffixIcon: _loreQuery.isEmpty
                  ? null
                  : IconButton(
                      key: RpSheetKeys.loreSearchClear,
                      onPressed: () {
                        _loreSearch.clear();
                        _searchLore('');
                      },
                      icon: LunaGlyph.close(size: 16, color: paper.muted),
                    ),
              filled: true,
              fillColor: paper.ink.withAlpha(0x05),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: paper.border,
                  width: LunaDesign.ruleWidth,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: paper.accent.withAlpha(0x88),
                  width: 1,
                ),
              ),
            ),
          ),
          if (_searchingLore)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: RpBusyRow(label: '正在检索设定…', compact: true),
            ),
          if (!_searchingLore && _lore.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: Text(
                _loreQuery.trim().isEmpty
                    ? '还没有设定条目。写一条世界规则、人物秘密或地点说明，之后可以随时开关。'
                    : '没有找到匹配的设定。',
                style: LunaDesign.caption.copyWith(color: paper.muted),
              ),
            )
          else
            for (final RpLore lore in _lore)
              _LoreTile(
                lore: lore,
                busy: _savingLore,
                onToggle: (bool value) => _updateLore(lore, enabled: value),
                onConstant: (bool value) => _updateLore(lore, constant: value),
                onEdit: () => _openLoreEditor(lore),
                onDelete: () => _deleteLore(lore),
              ),
          if (_savingLore) ...<Widget>[
            const SizedBox(height: 8),
            const RpBusyRow(label: '正在保存设定…', compact: true),
          ],
        ],
      );
    }
    return RpSheetShell(
      title: '场景设定',
      subtitle: widget.scene.title,
      footer: _loading
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (_savingState)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: RpBusyRow(label: '正在保存世界状态…'),
                  ),
                RpFilledButton(
                  key: RpSheetKeys.stateSave,
                  label: '保存世界状态',
                  expand: true,
                  onTap: _savingState ? null : _saveState,
                ),
                const SizedBox(height: 4),
                Text(
                  _dirty ? '有未保存的改动。' : '修改时间、角色、物品或剧情线后，点这里保存。',
                  style: LunaDesign.micro.copyWith(color: paper.muted),
                ),
              ],
            ),
      child: body,
    );
  }
}

class _PanelLabel extends StatelessWidget {
  const _PanelLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        label,
        style: LunaDesign.caption.copyWith(
          color: paper.muted,
          fontWeight: FontWeight.w600,
          letterSpacing: .5,
        ),
      ),
    );
  }
}

class _DraftCharacterTile extends StatelessWidget {
  const _DraftCharacterTile({
    super.key,
    required this.character,
    required this.onTap,
  });

  final RpCharacterState character;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    final String status = character.status.trim();
    final String notes = character.notes.trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: paper.ink.withAlpha(0x03),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: paper.border, width: LunaDesign.ruleWidth),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 10, 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        character.name,
                        style: LunaDesign.rowTitle.copyWith(color: paper.ink),
                      ),
                    ),
                    RpBadge(label: '好感 ${character.affinity}'),
                    const SizedBox(width: 6),
                    RpBadge(
                      label: character.present ? '在场' : '离场',
                      emphasized: character.present,
                    ),
                    const SizedBox(width: 4),
                    LunaGlyph.chevronRight(
                      size: 15,
                      color: paper.muted.withAlpha(0xAA),
                    ),
                  ],
                ),
                if (status.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      '状态：$status',
                      style: LunaDesign.caption.copyWith(color: paper.muted),
                    ),
                  ),
                if (notes.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      notes,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: LunaDesign.caption.copyWith(color: paper.muted),
                    ),
                  ),
                if (character.at.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      '在：${character.at}',
                      style: LunaDesign.micro.copyWith(color: paper.muted),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DraftListTile extends StatelessWidget {
  const _DraftListTile({
    required this.text,
    required this.editKey,
    required this.deleteKey,
    required this.onEdit,
    required this.onDelete,
  });

  final String text;
  final Key editKey;
  final Key deleteKey;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        color: paper.ink.withAlpha(0x03),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: paper.border, width: LunaDesign.ruleWidth),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              text,
              style: LunaDesign.body.copyWith(color: paper.ink),
            ),
          ),
          RpRoundIconButton(
            key: editKey,
            size: 48,
            semanticsLabel: '编辑「$text」',
            onTap: onEdit,
            icon: LunaGlyph.rename(size: 17, color: paper.ink),
          ),
          RpRoundIconButton(
            key: deleteKey,
            size: 48,
            semanticsLabel: '移除「$text」',
            onTap: onDelete,
            icon: LunaGlyph.trash(size: 17, color: paper.accent),
          ),
        ],
      ),
    );
  }
}

class _RosterGroup extends StatelessWidget {
  const _RosterGroup({super.key, required this.label, required this.entries});

  final String label;
  final List<RpRosterEntry> entries;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                label,
                style: LunaDesign.caption.copyWith(
                  color: paper.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${entries.length}',
                style: LunaDesign.micro.copyWith(color: paper.muted),
              ),
            ],
          ),
          const SizedBox(height: 5),
          if (entries.isEmpty)
            Text('暂无', style: LunaDesign.caption.copyWith(color: paper.muted))
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final RpRosterEntry entry in entries)
                  _RosterChip(name: entry.name),
              ],
            ),
        ],
      ),
    );
  }
}

class _RosterChip extends StatelessWidget {
  const _RosterChip({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 230),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: paper.ink.withAlpha(0x05),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: paper.border, width: LunaDesign.ruleWidth),
        ),
        child: Text(name, style: LunaDesign.caption.copyWith(color: paper.ink)),
      ),
    );
  }
}

class _LoreTile extends StatelessWidget {
  const _LoreTile({
    required this.lore,
    required this.busy,
    required this.onToggle,
    required this.onConstant,
    required this.onEdit,
    required this.onDelete,
  });

  final RpLore lore;
  final bool busy;
  final ValueChanged<bool> onToggle;
  final ValueChanged<bool> onConstant;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 8),
      decoration: BoxDecoration(
        color: paper.ink.withAlpha(0x03),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: paper.border, width: LunaDesign.ruleWidth),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  lore.title,
                  style: LunaDesign.rowTitle.copyWith(color: paper.ink),
                ),
              ),
              RpRoundIconButton(
                key: RpSheetKeys.loreEdit(lore.id),
                size: 48,
                semanticsLabel: '编辑设定「${lore.title}」',
                tooltip: '编辑',
                onTap: onEdit,
                icon: LunaGlyph.rename(size: 17, color: paper.ink),
              ),
              RpRoundIconButton(
                key: RpSheetKeys.loreDelete(lore.id),
                size: 48,
                semanticsLabel: '删除设定「${lore.title}」',
                tooltip: '删除',
                onTap: onDelete,
                icon: LunaGlyph.trash(size: 17, color: paper.accent),
              ),
            ],
          ),
          if (lore.content.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 8, bottom: 2),
              child: Text(
                lore.content,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: LunaDesign.caption.copyWith(color: paper.muted),
              ),
            ),
          if (lore.keys.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: <Widget>[
                  for (final String key in lore.keys)
                    RpBadge(
                      label: key.length > 18 ? '${key.substring(0, 18)}…' : key,
                    ),
                ],
              ),
            ),
          const SizedBox(height: 2),
          Row(
            children: <Widget>[
              Expanded(
                child: RpToggle(
                  key: RpSheetKeys.loreToggle(lore.id),
                  value: lore.enabled,
                  onChanged: busy ? null : onToggle,
                  label: '启用',
                ),
              ),
              Expanded(
                child: RpToggle(
                  key: RpSheetKeys.loreConstant(lore.id),
                  value: lore.constant,
                  onChanged: busy ? null : onConstant,
                  label: '常驻',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class RpCharacterEditResult {
  const RpCharacterEditResult({
    required this.originalKey,
    this.character,
    this.deleted = false,
  });

  final String? originalKey;
  final RpCharacterState? character;
  final bool deleted;
}

Future<RpCharacterEditResult?> showRpCharacterEditorSheet(
  BuildContext context, {
  RpCharacterState? character,
  String fallbackLocation = '',
}) {
  return _showRpSheet<RpCharacterEditResult>(
    context,
    _CharacterEditorSheet(
      character: character,
      fallbackLocation: fallbackLocation,
    ),
  );
}

class _CharacterEditorSheet extends StatefulWidget {
  const _CharacterEditorSheet({
    required this.character,
    required this.fallbackLocation,
  });

  final RpCharacterState? character;
  final String fallbackLocation;

  @override
  State<_CharacterEditorSheet> createState() => _CharacterEditorSheetState();
}

class _CharacterEditorSheetState extends State<_CharacterEditorSheet> {
  late final TextEditingController _name = TextEditingController(
    text: widget.character?.name ?? '',
  );
  late final TextEditingController _status = TextEditingController(
    text: widget.character?.status ?? '',
  );
  late final TextEditingController _notes = TextEditingController(
    text: widget.character?.notes ?? '',
  );
  late double _affinity = (widget.character?.affinity ?? 0).toDouble();
  late bool _present = widget.character?.present ?? true;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _status.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _save() {
    final String name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '角色需要一个名字。');
      return;
    }
    final String at = _present
        ? (widget.character?.at.trim().isNotEmpty == true
              ? widget.character!.at.trim()
              : widget.fallbackLocation.trim().isEmpty
              ? '场景'
              : widget.fallbackLocation.trim())
        : '';
    Navigator.of(context).pop(
      RpCharacterEditResult(
        originalKey: widget.character == null
            ? null
            : normalizeRpName(widget.character!.name),
        character: RpCharacterState(
          name: name,
          affinity: _affinity.round().clamp(-100, 100),
          status: _status.text.trim(),
          notes: _notes.text.trim(),
          at: at,
        ),
      ),
    );
  }

  Future<void> _delete() async {
    final bool confirmed = await showRpConfirmDialog(
      context,
      title: '删除「${widget.character!.name}」？',
      message: '这个角色会从世界状态和名录中移除。',
    );
    if (!confirmed || !mounted) return;
    Navigator.of(context).pop(
      RpCharacterEditResult(
        originalKey: normalizeRpName(widget.character!.name),
        deleted: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return RpSheetShell(
      title: widget.character == null ? '添加角色' : '编辑角色',
      subtitle: '好感范围 -100 到 100，备注不会直接展示在台上。',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          RpTextField(
            label: '名字',
            controller: _name,
            fieldKey: RpSheetKeys.characterName,
            hint: '例如：林晚',
            onChanged: (_) => setState(() => _error = null),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Text(
                '好感',
                style: LunaDesign.caption.copyWith(
                  color: paper.muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                '${_affinity.round()}',
                style: LunaDesign.body.copyWith(
                  color: paper.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: paper.accent,
              inactiveTrackColor: paper.border,
              thumbColor: paper.accent,
              overlayColor: paper.accent.withAlpha(0x18),
              valueIndicatorColor: paper.accent,
              valueIndicatorTextStyle: LunaDesign.caption.copyWith(
                color: LunaColors.onFill(paper.accent),
              ),
            ),
            child: Slider(
              key: RpSheetKeys.characterAffinity,
              value: _affinity,
              min: -100,
              max: 100,
              divisions: 40,
              label: '${_affinity.round()}',
              onChanged: (double value) => setState(() => _affinity = value),
            ),
          ),
          RpTextField(
            label: '状态',
            controller: _status,
            fieldKey: RpSheetKeys.characterStatus,
            hint: '例如：戒备 / 松了一口气',
          ),
          const SizedBox(height: 12),
          RpTextField(
            label: '备注',
            controller: _notes,
            fieldKey: RpSheetKeys.characterNotes,
            hint: '只给导演看的笔记…',
            minLines: 2,
            maxLines: 4,
          ),
          RpToggle(
            key: RpSheetKeys.characterPresent,
            value: _present,
            onChanged: (bool value) => setState(() => _present = value),
            label: '在场',
            description: _present ? '会出现在当前场景里。' : '暂时离场，仍保留状态。',
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              _error!,
              style: LunaDesign.caption.copyWith(color: paper.accent),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              if (widget.character != null) ...<Widget>[
                Expanded(
                  child: RpTextAction(
                    key: RpSheetKeys.characterDelete,
                    label: '删除角色',
                    destructive: true,
                    onTap: _delete,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                flex: 2,
                child: RpFilledButton(
                  key: RpSheetKeys.characterSave,
                  label: '保存角色',
                  expand: true,
                  onTap: _save,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<RpLore?> showRpLoreEditorSheet(
  BuildContext context, {
  required RpStore store,
  required String sceneId,
  RpLore? lore,
}) {
  return _showRpSheet<RpLore>(
    context,
    _LoreEditorSheet(store: store, sceneId: sceneId, lore: lore),
  );
}

class _LoreEditorSheet extends StatefulWidget {
  const _LoreEditorSheet({
    required this.store,
    required this.sceneId,
    this.lore,
  });

  final RpStore store;
  final String sceneId;
  final RpLore? lore;

  @override
  State<_LoreEditorSheet> createState() => _LoreEditorSheetState();
}

class _LoreEditorSheetState extends State<_LoreEditorSheet> {
  late final TextEditingController _title = TextEditingController(
    text: widget.lore?.title ?? '',
  );
  late final TextEditingController _keys = TextEditingController(
    text: widget.lore?.keys.join('，') ?? '',
  );
  late final TextEditingController _content = TextEditingController(
    text: widget.lore?.content ?? '',
  );
  late bool _constant = widget.lore?.constant ?? false;
  late bool _enabled = widget.lore?.enabled ?? true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _keys.dispose();
    _content.dispose();
    super.dispose();
  }

  bool get _canSave =>
      !_saving &&
      _title.text.trim().isNotEmpty &&
      _content.text.trim().isNotEmpty;

  Future<void> _save() async {
    if (!_canSave) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final List<String> keys = _keys.text
        .split(RegExp('[,，]'))
        .map((String key) => key.trim())
        .where((String key) => key.isNotEmpty)
        .toList(growable: false);
    final RpLore draft = RpLore(
      id: widget.lore?.id ?? '',
      sceneId: widget.sceneId,
      title: _title.text.trim(),
      keys: keys,
      content: _content.text.trim(),
      constant: _constant,
      enabled: _enabled,
    );
    try {
      final RpLore saved = await widget.store.saveLore(draft);
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on RpStoreException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return RpSheetShell(
      title: widget.lore == null ? '添加设定' : '编辑设定',
      subtitle: '只对这个世界生效，可随时关闭。',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          RpTextField(
            label: '标题',
            controller: _title,
            fieldKey: RpSheetKeys.loreTitle,
            hint: '例如：旧书房的暗门',
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          RpTextField(
            label: '关键词（用逗号分隔）',
            controller: _keys,
            fieldKey: RpSheetKeys.loreKeys,
            hint: '暗门，钥匙，地下室',
          ),
          const SizedBox(height: 12),
          RpTextField(
            label: '内容',
            controller: _content,
            fieldKey: RpSheetKeys.loreContent,
            hint: '写下角色和世界需要记住的事实…',
            minLines: 3,
            maxLines: 6,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          RpToggle(
            value: _constant,
            onChanged: (bool value) => setState(() => _constant = value),
            label: '常驻设定',
            description: '每一轮都随场景一起送入。',
          ),
          RpToggle(
            value: _enabled,
            onChanged: (bool value) => setState(() => _enabled = value),
            label: '启用',
            description: '关闭后保留内容，但不参与这一场。',
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 8),
            RpInlineError(message: _error!),
          ],
          if (!_canSave && !_saving) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              '填写标题和内容后即可保存。',
              style: LunaDesign.micro.copyWith(color: paper.muted),
            ),
          ],
          const SizedBox(height: 10),
          if (_saving)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: RpBusyRow(label: '正在保存设定…'),
            ),
          RpFilledButton(
            key: RpSheetKeys.loreSave,
            label: '保存设定',
            expand: true,
            onTap: _canSave ? _save : null,
          ),
        ],
      ),
    );
  }
}
