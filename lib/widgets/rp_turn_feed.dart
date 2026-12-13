import 'package:flutter/material.dart';

import 'package:foryou/rp/rp_models.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/luna_icons.dart';
import 'package:foryou/widgets/rp_common.dart';
import 'package:foryou/widgets/luna_cute_controls.dart';

/// A recoverable stage error rendered at the end of the feed.
class RpStageFailure {
  const RpStageFailure({
    required this.message,
    this.retryLabel = '重试',
    this.onRetry,
  });

  final String message;
  final String retryLabel;
  final VoidCallback? onRetry;
}

/// The "台上" message flow: right-aligned user bubbles, left-aligned paper
/// character bubbles, full-width narration, grouped consecutive turns and a
/// 2–4 card choice deck at the tail.
class RpTurnFeed extends StatelessWidget {
  const RpTurnFeed({
    super.key,
    required this.scene,
    required this.card,
    required this.turns,
    required this.controller,
    required this.busy,
    required this.failure,
    required this.onChoice,
    required this.onWriteOwn,
    required this.onRewrite,
    required this.onBranch,
    this.recapSummary = '',
    this.recapCoversThrough = 0,
    this.onCompact,
  });

  final RpScene scene;
  final RpCharacterCard? card;
  final List<RpTurn> turns;
  final ScrollController controller;
  final bool busy;
  final RpStageFailure? failure;
  final ValueChanged<RpChoice> onChoice;
  final VoidCallback onWriteOwn;
  final ValueChanged<RpTurn> onRewrite;
  final ValueChanged<RpTurn> onBranch;
  final String recapSummary;
  final int recapCoversThrough;
  final VoidCallback? onCompact;

  static const Key recapKey = Key('rp_recap');
  static const Key recapToggleKey = Key('rp_recap_toggle');
  static const Key recapCompactKey = Key('rp_recap_compact');

  static Key userBubbleKey(String turnId) => Key('rp_user_bubble_$turnId');
  static Key assistantBubbleKey(String turnId) =>
      Key('rp_assistant_bubble_$turnId');
  static Key narrationKey(String turnId) => Key('rp_narration_$turnId');
  static Key rewriteKey(String turnId) => Key('rp_rewrite_$turnId');
  static Key branchKey(String turnId) => Key('rp_branch_$turnId');
  static Key choiceKey(String turnId, String choiceId) =>
      Key('rp_choice_${turnId}_$choiceId');
  static const Key writeOwnKey = Key('rp_write_own');
  static const Key emptyKey = Key('rp_feed_empty');
  static const Key failureKey = Key('rp_feed_failure');
  static const Key busyKey = Key('rp_feed_busy');

  @override
  Widget build(BuildContext context) {
    final String? latestAssistantId = turns
        .where((RpTurn turn) => turn.isAssistant)
        .lastOrNull
        ?.id;
    final RpTurn? last = turns.lastOrNull;
    final bool offerChoices =
        !busy &&
        failure == null &&
        last != null &&
        last.isAssistant &&
        last.choices.isNotEmpty;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double bubbleMax = constraints.maxWidth * .80;
        final List<Widget> children = <Widget>[const SizedBox(height: 12)];
        if (recapSummary.trim().isNotEmpty) {
          children.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: RpRecapBlock(
                summary: recapSummary,
                coversThrough: recapCoversThrough,
                onCompact: onCompact,
              ),
            ),
          );
        }
        if (turns.isEmpty) {
          children.add(
            _EmptyStage(cardName: card?.name ?? '', onWrite: onWriteOwn),
          );
        } else {
          for (int i = 0; i < turns.length; i++) {
            final RpTurn turn = turns[i];
            final RpTurn? previous = i == 0 ? null : turns[i - 1];
            final bool groupStart =
                previous == null ||
                previous.kind != turn.kind ||
                turn.isNarration ||
                previous.isNarration;
            children.add(
              Padding(
                padding: EdgeInsets.only(top: groupStart ? 16 : 6),
                child: switch (turn.kind) {
                  RpTurnKind.user => _UserTurn(
                    key: userBubbleKey(turn.id),
                    turn: turn,
                    maxWidth: bubbleMax,
                    onLongPress: () => onBranch(turn),
                  ),
                  RpTurnKind.assistant => _AssistantTurn(
                    key: assistantBubbleKey(turn.id),
                    turn: turn,
                    cardName: card?.name ?? '角色',
                    showName: groupStart,
                    maxWidth: bubbleMax,
                    showRewrite: turn.id == latestAssistantId,
                    onRewrite: () => onRewrite(turn),
                    onLongPress: () => onBranch(turn),
                  ),
                  RpTurnKind.narration => _NarrationTurn(
                    key: narrationKey(turn.id),
                    turn: turn,
                    onLongPress: () => onBranch(turn),
                  ),
                },
              ),
            );
          }
        }
        if (offerChoices) {
          children.add(
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: RpChoiceDeck(
                turn: last,
                choices: last.choices,
                onChoice: onChoice,
                onWriteOwn: onWriteOwn,
              ),
            ),
          );
        }
        if (busy) {
          children.add(
            const Padding(
              key: busyKey,
              padding: EdgeInsets.fromLTRB(4, 18, 4, 4),
              child: RpBusyRow(label: '正在续写这一回合…'),
            ),
          );
        }
        if (failure case final RpStageFailure error) {
          children.add(
            Padding(
              key: failureKey,
              padding: const EdgeInsets.only(top: 16),
              child: RpInlineError(
                message: error.message,
                retryLabel: error.retryLabel,
                onRetry: error.onRetry,
              ),
            ),
          );
        }
        children.add(const SizedBox(height: 28));
        return ListView(
          key: const Key('rp_turn_feed'),
          controller: controller,
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: children,
        );
      },
    );
  }
}

/// Collapsible "story so far" paper block pinned at the head of the feed.
class RpRecapBlock extends StatefulWidget {
  const RpRecapBlock({
    super.key,
    required this.summary,
    this.coversThrough = 0,
    this.onCompact,
  });

  final String summary;
  final int coversThrough;
  final VoidCallback? onCompact;

  @override
  State<RpRecapBlock> createState() => _RpRecapBlockState();
}

class _RpRecapBlockState extends State<RpRecapBlock> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Container(
      key: RpTurnFeed.recapKey,
      decoration: BoxDecoration(
        color: paper.fill,
        borderRadius: BorderRadius.circular(LunaDesign.cardRadius),
        border: Border.all(color: paper.border, width: LunaDesign.ruleWidth),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(LunaDesign.cardRadius),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Semantics(
              button: true,
              expanded: _expanded,
              label: '前情提要',
              child: InkWell(
                key: RpTurnFeed.recapToggleKey,
                onTap: () => setState(() => _expanded = !_expanded),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
                    child: Row(
                      children: <Widget>[
                        LunaGlyph.archive(size: 18, color: paper.muted),
                        const SizedBox(width: 8),
                        Text(
                          '前情提要',
                          style: LunaDesign.caption.copyWith(
                            color: paper.ink,
                            fontWeight: FontWeight.w600,
                            letterSpacing: .4,
                          ),
                        ),
                        if (widget.coversThrough > 0) ...<Widget>[
                          const SizedBox(width: 8),
                          RpBadge(label: '已整理 ${widget.coversThrough} 回合'),
                        ],
                        const Spacer(),
                        if (_expanded)
                          LunaGlyph.upArrow(size: 15, color: paper.muted)
                        else
                          LunaGlyph.downArrow(size: 15, color: paper.muted),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    widget.summary,
                    key: const Key('rp_recap_summary'),
                    maxLines: _expanded ? null : 3,
                    overflow: _expanded
                        ? TextOverflow.visible
                        : TextOverflow.ellipsis,
                    style: LunaDesign.body.copyWith(
                      color: paper.ink.withAlpha(0xD8),
                      height: 1.55,
                    ),
                  ),
                  if (_expanded && widget.onCompact != null) ...<Widget>[
                    const SizedBox(height: 4),
                    RpTextAction(
                      key: RpTurnFeed.recapCompactKey,
                      label: '整理前情',
                      icon: LunaGlyph.refresh(size: 15, color: paper.accent),
                      onTap: widget.onCompact,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UserTurn extends StatelessWidget {
  const _UserTurn({
    super.key,
    required this.turn,
    required this.maxWidth,
    required this.onLongPress,
  });

  final RpTurn turn;
  final double maxWidth;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    final Color fill = paper.accent;
    final Color ink = LunaColors.onFill(fill);
    return Semantics(
      label: '你的发言',
      hint: '长按可以从这里重开',
      child: Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Material(
            color: fill,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(
                color: LunaColors.bubbleBorder(fill, isUser: true),
                width: LunaDesign.ruleWidth,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onLongPress: onLongPress,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(15, 11, 15, 12),
                child: Text(
                  turn.text,
                  style: LunaDesign.message.copyWith(color: ink),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AssistantTurn extends StatelessWidget {
  const _AssistantTurn({
    super.key,
    required this.turn,
    required this.cardName,
    required this.showName,
    required this.maxWidth,
    required this.showRewrite,
    required this.onRewrite,
    required this.onLongPress,
  });

  final RpTurn turn;
  final String cardName;
  final bool showName;
  final double maxWidth;
  final bool showRewrite;
  final VoidCallback onRewrite;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    final String initial = cardName.trim().isEmpty
        ? '角'
        : cardName.trim().characters.first;
    return Semantics(
      label: '$cardName 的发言',
      hint: '长按可以从这里重开',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (showName)
            Container(
              width: 30,
              height: 30,
              margin: const EdgeInsets.only(top: 4, right: 8),
              decoration: BoxDecoration(
                color: paper.accent.withAlpha(0x18),
                shape: BoxShape.circle,
                border: Border.all(
                  color: paper.accent.withAlpha(0x44),
                  width: LunaDesign.ruleWidth,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                initial,
                style: LunaDesign.caption.copyWith(
                  color: paper.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          else
            const SizedBox(width: 38),
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: LunaPaperCard(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onLongPress: onLongPress,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(15, 11, 15, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          if (showName) ...<Widget>[
                            Text(
                              cardName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: LunaDesign.caption.copyWith(
                                color: paper.muted,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 5),
                          ],
                          Text(
                            turn.text,
                            style: LunaDesign.message.copyWith(
                              color: paper.ink,
                            ),
                          ),
                          if (showRewrite || turn.edited) ...<Widget>[
                            const SizedBox(height: 8),
                            RpHairline(),
                            const SizedBox(height: 2),
                            Wrap(
                              spacing: 4,
                              runSpacing: 2,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: <Widget>[
                                if (showRewrite)
                                  RpTextAction(
                                    key: RpTurnFeed.rewriteKey(turn.id),
                                    label: '改稿',
                                    compact: true,
                                    icon: LunaGlyph.rename(
                                      size: 15,
                                      color: paper.accent,
                                    ),
                                    onTap: onRewrite,
                                  ),
                                if (turn.edited)
                                  const RpBadge(label: '已改稿', emphasized: true),
                                Text(
                                  formatRpTime(turn.createdAtMs),
                                  maxLines: 1,
                                  style: LunaDesign.micro.copyWith(
                                    color: paper.muted,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NarrationTurn extends StatelessWidget {
  const _NarrationTurn({
    super.key,
    required this.turn,
    required this.onLongPress,
  });

  final RpTurn turn;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Semantics(
      label: '旁白',
      hint: '长按可以从这里重开',
      child: LunaPaperCard(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onLongPress: onLongPress,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 16, 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      RpBadge(
                        label: '旁白',
                        icon: LunaGlyph.scene(size: 12, color: paper.muted),
                      ),
                      const Spacer(),
                      Text(
                        formatRpTime(turn.createdAtMs),
                        maxLines: 1,
                        style: LunaDesign.micro.copyWith(color: paper.muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Container(
                          width: 2,
                          decoration: BoxDecoration(
                            color: paper.accent.withAlpha(0x66),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(
                            turn.text,
                            style: LunaDesign.body.copyWith(
                              color: paper.ink.withAlpha(0xF0),
                              fontSize: 15.5,
                              height: 1.62,
                              letterSpacing: .2,
                            ),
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

/// 2–4 choices plus a "write your own" exit, shown at the tail of the feed.
class RpChoiceDeck extends StatelessWidget {
  const RpChoiceDeck({
    super.key,
    required this.turn,
    required this.choices,
    required this.onChoice,
    required this.onWriteOwn,
  });

  final RpTurn turn;
  final List<RpChoice> choices;
  final ValueChanged<RpChoice> onChoice;
  final VoidCallback onWriteOwn;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    final bool largeText = MediaQuery.textScalerOf(context).scale(16) > 21;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              '接下来',
              style: LunaDesign.caption.copyWith(
                color: paper.muted,
                fontWeight: FontWeight.w600,
                letterSpacing: .6,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '选一句，或自己写',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: LunaDesign.micro.copyWith(color: paper.muted),
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final bool twoColumns = !largeText && constraints.maxWidth >= 520;
            final double width = twoColumns
                ? (constraints.maxWidth - 10) / 2
                : constraints.maxWidth;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: <Widget>[
                for (final RpChoice choice in choices)
                  SizedBox(
                    width: width,
                    child: _ChoiceCard(
                      key: RpTurnFeed.choiceKey(turn.id, choice.id),
                      label: choice.label,
                      onTap: () => onChoice(choice),
                    ),
                  ),
                SizedBox(
                  width: width,
                  child: _WriteOwnCard(onTap: onWriteOwn),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Semantics(
      button: true,
      label: label,
      hint: '作为下一条发言发送',
      child: Material(
        color: paper.fill,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: paper.accent.withAlpha(0x55),
            width: LunaDesign.ruleWidth,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      label,
                      style: LunaDesign.body.copyWith(
                        color: paper.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  LunaGlyph.chevronRight(size: 16, color: paper.accent),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WriteOwnCard extends StatelessWidget {
  const _WriteOwnCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: paper.border, width: LunaDesign.ruleWidth),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: RpTurnFeed.writeOwnKey,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: <Widget>[
                LunaGlyph.keyboard(size: 18, color: paper.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '自己写下一句',
                    style: LunaDesign.body.copyWith(color: paper.muted),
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

class _EmptyStage extends StatelessWidget {
  const _EmptyStage({required this.cardName, required this.onWrite});

  final String cardName;
  final VoidCallback onWrite;

  @override
  Widget build(BuildContext context) {
    final LunaPaperStyle paper = LunaPaperStyle.of(context);
    final String who = cardName.trim().isEmpty ? '角色' : cardName;
    return Center(
      key: RpTurnFeed.emptyKey,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.only(top: 28),
          child: LunaPaperCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: paper.accent.withAlpha(0x14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: LunaGlyph.scene(size: 22, color: paper.accent),
                ),
                const SizedBox(height: 14),
                Text(
                  '场景刚刚开场',
                  style: LunaDesign.sectionTitle.copyWith(color: paper.ink),
                ),
                const SizedBox(height: 6),
                Text(
                  '写下第一句话，$who 才会开口。旁白、对白和分岔都会留在这张纸上。',
                  style: LunaDesign.body.copyWith(color: paper.muted),
                ),
                const SizedBox(height: 16),
                RpFilledButton(
                  label: '写下第一句',
                  onTap: onWrite,
                  icon: LunaGlyph.keyboard(
                    size: 18,
                    color: LunaColors.onFill(paper.accent),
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
