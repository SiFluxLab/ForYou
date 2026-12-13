import 'package:flutter/material.dart';

import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/luna_glass_motion.dart';

/// Compact two-way mode switch shared by the chat deck and the RP stage.
///
/// It rides above the tab content as a floating capsule so both home layouts
/// keep their own header. The thumb is a spring so switching feels like the
/// rest of ForYou rather than a Material toggle.
class LunaModeSwitch extends StatefulWidget {
  const LunaModeSwitch({
    super.key,
    required this.roleplay,
    required this.onChanged,
    this.enabled = true,
  });

  static const Key switchKey = Key('foryou_mode_switch');
  static const Key chatKey = Key('foryou_mode_chat');
  static const Key roleplayKey = Key('foryou_mode_roleplay');

  final bool roleplay;
  final ValueChanged<bool> onChanged;
  final bool enabled;

  @override
  State<LunaModeSwitch> createState() => _LunaModeSwitchState();
}

class _LunaModeSwitchState extends State<LunaModeSwitch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _position = AnimationController.unbounded(
    vsync: this,
    value: widget.roleplay ? 1 : 0,
  );

  @override
  void didUpdateWidget(covariant LunaModeSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roleplay != widget.roleplay) {
      LunaGlassMotion.settle(
        _position,
        widget.roleplay ? 1 : 0,
        spring: LunaGlassMotion.panel,
        disableAnimations: MediaQuery.disableAnimationsOf(context),
      );
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final paper = LunaPaperStyle.of(context);
    String label(bool roleplay) => roleplay ? '扮演' : '聊天';
    return Semantics(
      container: true,
      label: '首页模式',
      child: Container(
        key: LunaModeSwitch.switchKey,
        height: 34,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: paper.fill,
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: paper.border, width: LunaDesign.ruleWidth),
          boxShadow: [
            BoxShadow(
              color: paper.shadow,
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: AnimatedBuilder(
          animation: _position,
          builder: (context, _) {
            final t = _position.value.clamp(0.0, 1.0);
            return LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth / 2;
                return Stack(
                  children: [
                    Positioned(
                      left: t * width,
                      top: 0,
                      bottom: 0,
                      width: width,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: paper.accent,
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        _segment(label(false), !widget.roleplay, false, paper),
                        _segment(label(true), widget.roleplay, true, paper),
                      ],
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _segment(
    String label,
    bool selected,
    bool roleplay,
    LunaPaperStyle paper,
  ) => Expanded(
    child: Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        key: roleplay ? LunaModeSwitch.roleplayKey : LunaModeSwitch.chatKey,
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled && !selected
            ? () {
                if (roleplay != widget.roleplay) widget.onChanged(roleplay);
              }
            : null,
        child: Center(
          child: Text(
            label,
            style: LunaDesign.caption.copyWith(
              color: selected ? LunaColors.onFill(paper.accent) : paper.muted,
              fontWeight: FontWeight.w600,
              letterSpacing: .2,
            ),
          ),
        ),
      ),
    ),
  );
}
