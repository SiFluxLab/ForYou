import 'package:flutter/material.dart';

import 'package:foryou/theme/luna_responsive.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/luna_cute_controls.dart';
import 'package:foryou/widgets/luna_floating_navigation_dock.dart';
import 'package:foryou/widgets/luna_icons.dart';

/// Honest placeholder until viewing and publishing role updates is supported.
class MomentsScreen extends StatelessWidget {
  const MomentsScreen({super.key});

  static const Key screenKey = Key('luna_moments_screen');
  static const Key emptyCardKey = Key('luna_moments_empty_card');

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    final bottomClearance = LunaFloatingNavigationDock.insetOf(context);

    return Scaffold(
      key: screenKey,
      backgroundColor: Colors.transparent,
      body: LunaPageBackdrop(
        isChat: false,
        adaptiveGlass: true,
        child: Builder(
          builder: (context) {
            final paper = LunaPaperStyle.of(context);
            final pageInk = LunaBackdropStyle.solidColorOf(context) == null
                ? LunaBackdropStyle.glassForegroundOf(context)
                : LunaBackdropStyle.pageForegroundOf(context);
            return SingleChildScrollView(
              primary: false,
              padding: EdgeInsets.fromLTRB(
                safe.left + LunaDesign.pageInset,
                safe.top + 12,
                safe.right + LunaDesign.pageInset,
                bottomClearance,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: LunaResponsive.feedMaxWidth,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          '朋友圈',
                          style: LunaDesign.pageTitle.copyWith(color: pageInk),
                        ),
                      ),
                      const SizedBox(height: LunaDesign.sectionGap),
                      LunaPaperCard(
                        key: emptyCardKey,
                        padding: const EdgeInsets.all(
                          LunaDesign.sectionGap + LunaDesign.itemGap,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: LunaDesign.navigationButtonSize,
                              height: LunaDesign.navigationButtonSize,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: paper.ink.withValues(alpha: .06),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: LunaGlyph.momentsTab(
                                size: LunaDesign.rowIconSize + 4,
                                color: paper.ink,
                              ),
                            ),
                            const SizedBox(height: LunaDesign.sectionGap),
                            Text(
                              '动态暂未开放',
                              style: LunaDesign.sectionTitle.copyWith(
                                color: paper.ink,
                              ),
                            ),
                            const SizedBox(height: LunaDesign.itemGap),
                            Text(
                              '目前还不能查看或发布角色动态。',
                              style: LunaDesign.body.copyWith(color: paper.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
