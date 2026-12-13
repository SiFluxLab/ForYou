import 'package:flutter/material.dart';

import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/luna_cute_controls.dart';
import 'package:foryou/widgets/luna_glass_motion.dart';
import 'package:foryou/widgets/luna_icons.dart';

typedef ModelPaperGlyph = Widget Function(Color color);

/// The same reading order on an entry, config page, and catalog: an ink glyph,
/// a title and optional supporting copy, with the action at the far edge.
class ModelPaperRow extends StatelessWidget {
  const ModelPaperRow({
    super.key,
    this.rowKey,
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.onTap,
    this.showChevron = true,
    this.chevronTurns,
    this.selected = false,
    this.highlight = false,
    this.menuValue,
  });

  final Key? rowKey;
  final String title;
  final String? subtitle, menuValue;
  final ModelPaperGlyph? icon, trailing;
  final VoidCallback? onTap;
  final bool showChevron, selected, highlight;
  final Animation<double>? chevronTurns;

  @override
  Widget build(BuildContext context) {
    final paper = LunaPaperStyle.of(context);
    final value = menuValue;
    final valueStyle = LunaDesign.caption.copyWith(
      color: highlight ? paper.accent : paper.muted,
      fontWeight: FontWeight.w600,
    );
    final chevron = LunaGlyph.chevronRight(size: 14, color: paper.muted);
    return Semantics(
      selected: selected ? true : null,
      child: InkWell(
        key: rowKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: LayoutBuilder(
              builder: (context, bounds) {
                final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
                // Short values can align on the right; narrow/large-type
                // layouts keep the title intact by dropping the value below.
                final inline = value != null && bounds.maxWidth >= 254 * scale;
                return Row(
                  spacing: 10,
                  children: [
                    if (icon != null)
                      SizedBox.square(
                        dimension: LunaDesign.rowIconSize,
                        child: icon!(highlight ? paper.accent : paper.ink),
                      ),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            title,
                            softWrap: true,
                            style: LunaDesign.rowTitle.copyWith(
                              color: paper.ink,
                            ),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle!,
                              softWrap: true,
                              style: LunaDesign.caption.copyWith(
                                color: paper.muted,
                              ),
                            ),
                          if (value != null && !inline)
                            Text(value, style: valueStyle),
                        ],
                      ),
                    ),
                    if (value != null && inline)
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: bounds.maxWidth * .34,
                        ),
                        child: Text(
                          value,
                          style: valueStyle,
                          textAlign: TextAlign.end,
                        ),
                      ),
                    if (trailing != null) trailing!(paper.accent),
                    if (showChevron)
                      chevronTurns == null
                          ? chevron
                          : RotationTransition(
                              turns: chevronTurns!,
                              child: chevron,
                            ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class ModelPaperSectionTitle extends StatelessWidget {
  const ModelPaperSectionTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final ink = LunaBackdropStyle.pageForegroundOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, LunaDesign.itemGap),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: LunaDesign.body.copyWith(
            color: ink,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class ModelPaperGroup extends StatelessWidget {
  const ModelPaperGroup({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ModelPaperSectionTitle(title),
      LunaPaperCard(child: child),
    ],
  );
}

class ModelPaperRule extends StatelessWidget {
  const ModelPaperRule({super.key, this.indent = 16, this.endIndent = 16});

  final double indent, endIndent;

  @override
  Widget build(BuildContext context) => Divider(
    height: LunaDesign.ruleWidth,
    thickness: LunaDesign.ruleWidth,
    color: LunaPaperStyle.of(context).border,
    indent: indent,
    endIndent: endIndent,
  );
}

enum ModelPaperActionTone { quiet, outlined, primary, destructive }

/// Actual buttons keep focus/keyboard/disabled semantics. The visible styling
/// is local to this family of paper cards, not a second application theme.
class ModelPaperAction extends StatelessWidget {
  const ModelPaperAction({
    super.key,
    this.buttonKey,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.tone = ModelPaperActionTone.quiet,
  });

  final Key? buttonKey;
  final String label;
  final VoidCallback? onPressed;
  final ModelPaperGlyph? icon;
  final bool busy;
  final ModelPaperActionTone tone;

  @override
  Widget build(BuildContext context) {
    final paper = LunaPaperStyle.of(context);
    final enabled = onPressed != null;
    final primary = tone == ModelPaperActionTone.primary;
    final destructive = tone == ModelPaperActionTone.destructive;
    final outlined = tone == ModelPaperActionTone.outlined;
    final warning = LunaColors.accentOnFill(
      lunaSettingsErrorColor(context),
      paper.fill,
    );
    final foreground = primary
        ? LunaColors.onFill(paper.accent)
        : destructive
        ? warning
        : paper.ink;
    final fill = primary
        ? paper.accent
        : destructive
        ? warning.withValues(alpha: .10)
        : Colors.transparent;
    return TextButton(
      key: buttonKey,
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: foreground,
        backgroundColor: fill,
        disabledForegroundColor: paper.muted,
        disabledBackgroundColor: primary
            ? paper.ink.withValues(alpha: .08)
            : Colors.transparent,
        minimumSize: const Size(48, 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        textStyle: LunaDesign.body.copyWith(fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: outlined ? BorderSide(color: paper.border) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 7,
        children: [
          if (busy)
            SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: paper.accent,
              ),
            )
          else if (icon != null)
            icon!(enabled ? foreground : paper.muted),
          Flexible(child: Text(label)),
        ],
      ),
    );
  }
}

class ModelPaperIconButton extends StatelessWidget {
  const ModelPaperIconButton({
    super.key,
    this.buttonKey,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.primary = false,
  });

  final Key? buttonKey;
  final String tooltip;
  final ModelPaperGlyph icon;
  final VoidCallback? onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final paper = LunaPaperStyle.of(context);
    final fill = primary ? paper.accent : Colors.transparent;
    final foreground = onPressed == null
        ? paper.muted.withValues(alpha: .55)
        : primary
        ? LunaColors.onFill(fill)
        : paper.muted;
    return IconButton(
      key: buttonKey,
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: fill,
        foregroundColor: foreground,
        minimumSize: const Size.square(44),
        disabledBackgroundColor: primary ? paper.border : Colors.transparent,
        shape: const CircleBorder(),
      ),
      icon: icon(foreground),
    );
  }
}

enum ModelPaperStatusTone { neutral, success, error }

class ModelPaperStatus extends StatelessWidget {
  const ModelPaperStatus({
    super.key,
    required this.message,
    this.detail,
    this.tone = ModelPaperStatusTone.neutral,
    this.icon,
    this.live = true,
  });

  final String message;
  final String? detail;
  final ModelPaperStatusTone tone;
  final ModelPaperGlyph? icon;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final paper = LunaPaperStyle.of(context);
    final base = switch (tone) {
      ModelPaperStatusTone.error => lunaSettingsErrorColor(context),
      ModelPaperStatusTone.success => paper.accent,
      ModelPaperStatusTone.neutral => paper.ink,
    };
    final fill = Color.alphaBlend(base.withValues(alpha: .07), paper.fill);
    final ink = LunaColors.accentOnFill(base, fill);
    final leading =
        icon?.call(ink) ??
        switch (tone) {
          ModelPaperStatusTone.error => LunaGlyph.warning(size: 18, color: ink),
          ModelPaperStatusTone.success => LunaGlyph.check(size: 18, color: ink),
          ModelPaperStatusTone.neutral => LunaGlyph.info(size: 18, color: ink),
        };
    return Semantics(
      liveRegion: live,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: fill,
          border: Border.all(color: paper.border, width: LunaDesign.ruleWidth),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 9,
          children: [
            Padding(padding: const EdgeInsets.only(top: 1), child: leading),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Text(message, style: LunaDesign.body.copyWith(color: ink)),
                  if (detail != null)
                    Text(
                      detail!,
                      style: LunaDesign.caption.copyWith(
                        color: LunaColors.accentOnFill(paper.muted, fill),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

InputDecoration modelPaperInputDecoration(
  BuildContext context, {
  String? hint,
  Widget? prefixIcon,
  Widget? suffixIcon,
  bool invalid = false,
}) {
  final paper = LunaPaperStyle.of(context);
  final fill = Color.alphaBlend(paper.ink.withValues(alpha: .045), paper.fill);
  final warning = LunaColors.accentOnFill(
    lunaSettingsErrorColor(context),
    fill,
  );
  OutlineInputBorder outline(
    Color color, [
    double width = LunaDesign.ruleWidth,
  ]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: color, width: width),
  );
  return InputDecoration(
    filled: true,
    fillColor: fill,
    border: outline(paper.border),
    enabledBorder: outline(invalid ? warning : paper.border),
    disabledBorder: outline(paper.border),
    focusedBorder: outline(
      invalid ? warning : LunaColors.accentOnFill(paper.accent, fill),
      1.5,
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
    hintText: hint,
    hintStyle: LunaDesign.body.copyWith(
      color: LunaColors.accentOnFill(paper.muted, fill),
    ),
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
  );
}

class ModelPaperDialog extends StatelessWidget {
  const ModelPaperDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
  });

  final String title;
  final Widget content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final paper = LunaPaperStyle.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: LunaPaperCard(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: LunaDesign.sectionTitle.copyWith(color: paper.ink),
                ),
              ),
              content,
              Wrap(alignment: WrapAlignment.end, spacing: 6, children: actions),
            ],
          ),
        ),
      ),
    );
  }
}

Future<bool> confirmModelPaperRemoval(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String? message,
}) async =>
    await showLunaGlassPopup<bool>(
      context,
      builder: (context) => ModelPaperDialog(
        title: title,
        content: message == null ? const SizedBox.shrink() : Text(message),
        actions: [
          ModelPaperAction(
            label: '取消',
            onPressed: () => Navigator.pop(context, false),
          ),
          ModelPaperAction(
            label: confirmLabel,
            tone: ModelPaperActionTone.destructive,
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    ) ==
    true;
