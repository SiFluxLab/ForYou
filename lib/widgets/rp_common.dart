import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:foryou/theme/luna_responsive.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/luna_cute_controls.dart';
import 'package:foryou/widgets/luna_icons.dart';

/// Paper canvas used by both roleplay screens.
///
/// It mirrors [LunaPageBackdrop]'s reading surface (base canvas plus the same
/// ambient top fade) without depending on the chat appearance/Rust bridge, so
/// RP stays self-contained and dark-theme readable.
class RpPaperBackdrop extends StatelessWidget {
  const RpPaperBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bool nested =
        context.getElementForInheritedWidgetOfExactType<LunaBackdropStyle>() !=
        null;
    final Color? inherited = LunaBackdropStyle.solidColorOf(context);
    final Color canvas = inherited ?? Theme.of(context).scaffoldBackgroundColor;
    final bool light = LunaColors.isLight(canvas);
    final Widget content = nested
        ? child
        : DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[LunaDesign.ambientLight(canvas), canvas],
                stops: const <double>[0, .72],
              ),
            ),
            child: child,
          );
    if (nested) return content;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: light ? lunaLightUiOverlayStyle : lunaDarkUiOverlayStyle,
      child: LunaBackdropStyle(
        solidColor: canvas,
        adaptiveGlass: true,
        child: content,
      ),
    );
  }
}

/// Centers a page column and caps it with the shared [LunaResponsive] width.
class RpContentWidth extends StatelessWidget {
  const RpContentWidth({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: LunaResponsive.contentMaxWidth(context),
        ),
        child: child,
      ),
    );
  }
}

/// 48dp paper circle with an InkWell, used for every icon-only control.
class RpRoundIconButton extends StatelessWidget {
  const RpRoundIconButton({
    super.key,
    required this.icon,
    required this.semanticsLabel,
    required this.onTap,
    this.size = 48.0,
    this.tooltip,
  });

  final Widget icon;
  final String semanticsLabel;
  final VoidCallback? onTap;
  final double size;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    final bool enabled = onTap != null;
    Widget button = Semantics(
      button: true,
      enabled: enabled,
      label: semanticsLabel,
      child: Material(
        color: paper.fill,
        shape: CircleBorder(
          side: BorderSide(color: paper.border, width: LunaDesign.ruleWidth),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          splashColor: paper.ink.withAlpha(0x12),
          highlightColor: paper.ink.withAlpha(0x08),
          child: SizedBox.square(
            dimension: size,
            child: Center(child: icon),
          ),
        ),
      ),
    );
    if (tooltip != null && onTap != null) {
      button = Tooltip(message: tooltip!, child: button);
    }
    return button;
  }
}

/// Small paper text action with a guaranteed 48dp touch height.
class RpTextAction extends StatelessWidget {
  const RpTextAction({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.destructive = false,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onTap;
  final Widget? icon;
  final bool destructive;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    final Color color = destructive ? paper.accent : paper.ink;
    final bool enabled = onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 8 : 12,
                vertical: 8,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    icon!,
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: LunaDesign.body.copyWith(
                        color: enabled ? color : paper.muted,
                        fontWeight: FontWeight.w600,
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

/// Coral-filled primary action. Text color comes from [LunaColors.onFill], so
/// it stays legible in both appearances.
class RpFilledButton extends StatelessWidget {
  const RpFilledButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onTap;
  final Widget? icon;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    final bool enabled = onTap != null;
    final Color fill = enabled ? paper.accent : paper.muted.withAlpha(0x33);
    final Color ink = enabled
        ? LunaColors.onFill(fill)
        : paper.muted.withAlpha(0xCC);
    final Widget labelRow = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (icon != null) ...<Widget>[icon!, const SizedBox(width: 8)],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: LunaDesign.body.copyWith(
              color: ink,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
    final Widget body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        child: labelRow,
      ),
    );
    final Widget button = Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Material(
        color: fill,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: body,
        ),
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

class RpHairline extends StatelessWidget {
  const RpHairline({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Container(
      height: LunaDesign.ruleWidth,
      color: color ?? paper.border,
    );
  }
}

/// Compact paper label, e.g. "已改稿" or "新分支".
class RpBadge extends StatelessWidget {
  const RpBadge({
    super.key,
    required this.label,
    this.icon,
    this.emphasized = false,
  });

  final String label;
  final Widget? icon;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    final Color tint = emphasized ? paper.accent : paper.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tint.withAlpha(0x14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tint.withAlpha(0x33), width: .7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[icon!, const SizedBox(width: 4)],
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: LunaDesign.micro.copyWith(
              color: tint,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Paper switch with a 48dp row target; avoids the Material default accent.
class RpToggle extends StatelessWidget {
  const RpToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.label,
    this.description,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? label;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    final bool enabled = onChanged != null;
    final Color active = paper.accent;
    final Widget track = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: 46,
      height: 28,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: value ? active : paper.muted.withAlpha(0x33),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: value ? active : paper.border,
          width: LunaDesign.ruleWidth,
        ),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 160),
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: value ? LunaColors.onFill(active) : paper.fill,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
    final Widget body = label == null
        ? track
        : Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      label!,
                      style: LunaDesign.body.copyWith(
                        color: paper.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (description != null && description!.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          description!,
                          style: LunaDesign.caption.copyWith(
                            color: paper.muted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              track,
            ],
          );
    return Semantics(
      toggled: value,
      enabled: enabled,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? () => onChanged!(!value) : null,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: body,
            ),
          ),
        ),
      ),
    );
  }
}

/// Paper error panel used inline by the stage feed and by sheet loaders.
/// Errors are never swallowed: callers keep the failed request so [onRetry]
/// can replay the exact same operation.
class RpInlineError extends StatelessWidget {
  const RpInlineError({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel = '重试',
  });

  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
      decoration: BoxDecoration(
        color: paper.fill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: paper.accent.withAlpha(0x55),
          width: LunaDesign.ruleWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: LunaGlyph.warning(size: 18, color: paper.accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: LunaDesign.body.copyWith(color: paper.ink),
                ),
              ),
            ],
          ),
          if (onRetry != null)
            Align(
              alignment: Alignment.centerRight,
              child: RpTextAction(
                label: retryLabel,
                onTap: onRetry,
                icon: LunaGlyph.refresh(size: 16, color: paper.accent),
              ),
            ),
        ],
      ),
    );
  }
}

/// Finite progress ornament: it eases to a resting 82% and stops, so widget
/// tests can `pumpAndSettle` while an injected slow request is still running.
class RpBusyRow extends StatelessWidget {
  const RpBusyRow({super.key, required this.label, this.compact = false});

  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Semantics(
      liveRegion: true,
      label: label,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            width: compact ? 46 : 17,
            height: compact ? 2 : 17,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: .82),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (BuildContext context, double value, Widget? _) {
                if (compact) {
                  return LinearProgressIndicator(
                    value: value,
                    minHeight: 2,
                    borderRadius: BorderRadius.circular(2),
                    color: paper.accent,
                    backgroundColor: paper.muted.withAlpha(0x22),
                  );
                }
                return CircularProgressIndicator(
                  value: value,
                  strokeWidth: 2,
                  color: paper.accent,
                  backgroundColor: paper.muted.withAlpha(0x22),
                );
              },
            ),
          ),
          const SizedBox(width: 9),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: LunaDesign.caption.copyWith(
                color: paper.muted,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Dismissible paper notice used for destructive-action feedback and branch
/// confirmations. It stays until dismissed instead of relying on a timer.
class RpNoticeBanner extends StatelessWidget {
  const RpNoticeBanner({
    super.key,
    required this.message,
    this.isError = false,
    required this.onDismiss,
  });

  final String message;
  final bool isError;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    final Color tint = isError ? paper.accent : paper.muted;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: paper.fill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isError ? paper.accent.withAlpha(0x55) : paper.border,
          width: LunaDesign.ruleWidth,
        ),
      ),
      child: Row(
        children: <Widget>[
          LunaGlyph.warning(size: 18, color: tint),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: LunaDesign.body.copyWith(color: paper.ink),
            ),
          ),
          RpRoundIconButton(
            size: 48,
            semanticsLabel: '关闭提示',
            onTap: onDismiss,
            icon: LunaGlyph.close(size: 16, color: paper.muted),
          ),
        ],
      ),
    );
  }
}
