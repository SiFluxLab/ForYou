import 'package:flutter/material.dart';

import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/luna_icons.dart';
import 'package:foryou/widgets/rp_common.dart';

/// Bottom composer for the roleplay stage.
///
/// It shares the paper language of the chat composer (22 radius, hairline
/// border, coral send circle) but stays independent of the liquid-glass chat
/// pipeline. The director-note button opens a transient note that rides only
/// with the next send.
class RpComposerBar extends StatelessWidget {
  const RpComposerBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.busy,
    required this.directorNote,
    required this.onSend,
    required this.onOpenDirectorNote,
    required this.onClearDirectorNote,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool busy;
  final String directorNote;
  final VoidCallback onSend;
  final VoidCallback onOpenDirectorNote;
  final VoidCallback onClearDirectorNote;

  static const Key fieldKey = Key('rp_composer_field');
  static const Key sendKey = Key('rp_composer_send');
  static const Key directorNoteKey = Key('rp_composer_director_note');
  static const Key clearNoteKey = Key('rp_composer_clear_note');

  void _submit() {
    if (busy) return;
    if (controller.text.trim().isEmpty) {
      focusNode.requestFocus();
      return;
    }
    onSend();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[controller, focusNode]),
      builder: (BuildContext context, Widget? _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    final String note = directorNote.trim();
    return Material(
      color: paper.fill,
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: paper.border, width: LunaDesign.ruleWidth),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (note.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 0),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    decoration: BoxDecoration(
                      color: paper.accent.withAlpha(0x10),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: paper.accent.withAlpha(0x33),
                        width: LunaDesign.ruleWidth,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            LunaGlyph.customize(size: 14, color: paper.accent),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '导演备注 · 只随这一轮发送',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: LunaDesign.micro.copyWith(
                                  color: paper.accent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Semantics(
                              button: true,
                              label: '清除导演备注',
                              child: InkWell(
                                key: clearNoteKey,
                                onTap: onClearDirectorNote,
                                borderRadius: BorderRadius.circular(12),
                                child: SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: Center(
                                    child: LunaGlyph.close(
                                      size: 16,
                                      color: paper.accent,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Text(
                            note,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: LunaDesign.caption.copyWith(
                              color: paper.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (busy)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: RpBusyRow(label: '正在续写，稍候…', compact: true),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    _DirectorNoteButton(
                      active: note.isNotEmpty,
                      onTap: onOpenDirectorNote,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        decoration: BoxDecoration(
                          color: paper.ink.withAlpha(0x06),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: focusNode.hasFocus
                                ? paper.accent.withAlpha(0x77)
                                : paper.border,
                            width: LunaDesign.ruleWidth,
                          ),
                        ),
                        child: TextField(
                          key: fieldKey,
                          controller: controller,
                          focusNode: focusNode,
                          enabled: !busy,
                          readOnly: busy,
                          minLines: 1,
                          maxLines: 5,
                          textInputAction: TextInputAction.newline,
                          keyboardType: TextInputType.multiline,
                          cursorColor: paper.accent,
                          style: LunaDesign.message.copyWith(
                            color: paper.ink,
                            fontSize: 15.5,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: '写下你的行动或对白…',
                            hintStyle: LunaDesign.body.copyWith(
                              color: paper.muted,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 13,
                            ),
                          ),
                          onSubmitted: (_) => _submit(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _SendButton(
                      enabled: !busy,
                      hasText: controller.text.trim().isNotEmpty,
                      busy: busy,
                      onTap: _submit,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DirectorNoteButton extends StatelessWidget {
  const _DirectorNoteButton({required this.active, required this.onTap});

  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Semantics(
      button: true,
      label: '导演备注',
      hint: '只随下一轮发送，不进入历史',
      child: Tooltip(
        message: '导演备注',
        child: Material(
          color: active ? paper.accent.withAlpha(0x14) : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: active ? paper.accent.withAlpha(0x55) : paper.border,
              width: LunaDesign.ruleWidth,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: RpComposerBar.directorNoteKey,
            onTap: onTap,
            child: SizedBox.square(
              dimension: 48,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  LunaGlyph.customize(
                    size: 20,
                    color: active ? paper.accent : paper.muted,
                  ),
                  if (active)
                    Positioned(
                      top: 12,
                      right: 12,
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: paper.accent,
                          shape: BoxShape.circle,
                        ),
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

class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.enabled,
    required this.hasText,
    required this.busy,
    required this.onTap,
  });

  final bool enabled;
  final bool hasText;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    final bool active = enabled && hasText;
    final Color fill = active ? paper.accent : paper.muted.withAlpha(0x1F);
    return Semantics(
      button: true,
      enabled: active,
      label: busy ? '正在续写' : '发送',
      child: Material(
        color: fill,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: RpComposerBar.sendKey,
          onTap: enabled ? onTap : null,
          customBorder: const CircleBorder(),
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: busy
                  ? SizedBox.square(
                      dimension: 16,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(begin: 0, end: .82),
                        duration: const Duration(milliseconds: 900),
                        builder:
                            (BuildContext context, double value, Widget? _) {
                              return CircularProgressIndicator(
                                value: value,
                                strokeWidth: 2,
                                color: paper.accent,
                                backgroundColor: paper.muted.withAlpha(0x22),
                              );
                            },
                      ),
                    )
                  : LunaGlyph.upArrow(
                      size: 20,
                      color: active
                          ? LunaColors.onFill(fill)
                          : paper.muted.withAlpha(0x88),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
