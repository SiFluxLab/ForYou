import 'package:flutter/material.dart';

import 'package:foryou/rp/rp_models.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/luna_icons.dart';
import 'package:foryou/widgets/rp_common.dart';
import 'package:foryou/widgets/luna_cute_controls.dart';

/// Paper scene card shown on [RpHomeScreen].
class RpSceneCard extends StatelessWidget {
  const RpSceneCard({
    super.key,
    required this.scene,
    required this.card,
    required this.preview,
    required this.onOpen,
    required this.onMore,
    required this.onLongPress,
    this.now,
  });

  final RpScene scene;
  final RpCharacterCard? card;
  final String preview;
  final VoidCallback onOpen;
  final VoidCallback onMore;
  final VoidCallback onLongPress;
  final DateTime? now;

  static Key cardKey(String sceneId) => Key('rp_scene_card_$sceneId');
  static Key moreKey(String sceneId) => Key('rp_scene_more_$sceneId');

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    final String name = card?.name ?? '未知角色';
    final String time = formatRpTime(scene.updatedAtMs, now: now);
    final String summary = preview.trim().isEmpty ? '还没有开场，等你写下第一句。' : preview;
    return Semantics(
      button: true,
      label: '场景 ${scene.title}',
      hint: '打开场景；长按查看删除',
      child: LunaPaperCard(
        key: cardKey(scene.id),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onOpen,
            onLongPress: onLongPress,
            splashColor: paper.ink.withAlpha(0x10),
            highlightColor: paper.ink.withAlpha(0x07),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                scene.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: LunaDesign.sectionTitle.copyWith(
                                  color: paper.ink,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                '$name · 第 ${scene.turnCount} 回合',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: LunaDesign.caption.copyWith(
                                  color: paper.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      RpRoundIconButton(
                        key: moreKey(scene.id),
                        size: 48,
                        semanticsLabel: '场景「${scene.title}」的更多操作',
                        tooltip: '更多操作',
                        onTap: onMore,
                        icon: LunaGlyph.more(size: 20, color: paper.ink),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  RpHairline(),
                  const SizedBox(height: 10),
                  Text(
                    summary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: LunaDesign.message.copyWith(
                      color: paper.ink.withAlpha(0xE0),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      if (time.isNotEmpty)
                        Text(
                          time,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: LunaDesign.micro.copyWith(color: paper.muted),
                        ),
                      const Spacer(),
                      Text(
                        '继续',
                        style: LunaDesign.caption.copyWith(
                          color: paper.accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 2),
                      LunaGlyph.chevronRight(size: 14, color: paper.accent),
                    ],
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
