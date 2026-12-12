import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:foryou/models/luna_chat_models.dart';
import 'package:foryou/services/luna_chat_storage.dart';
import 'package:foryou/services/luna_group_chats.dart';
import 'package:foryou/services/luna_rust_bridge.dart';
import 'package:foryou/services/rust_bridge/luna_group_bridge.dart';
import 'package:foryou/src/rust/api/provider_config.dart';
import 'package:foryou/theme/luna_responsive.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/foryou_role_deck.dart';
import 'package:foryou/widgets/luna_character_avatar.dart';
import 'package:foryou/widgets/luna_cute_controls.dart';
import 'package:foryou/widgets/luna_destructive_confirmation.dart';
import 'package:foryou/widgets/luna_floating_navigation_dock.dart';
import 'package:foryou/widgets/luna_glass_motion.dart';
import 'package:foryou/widgets/luna_group_avatar.dart';
import 'package:foryou/widgets/luna_icons.dart';
import 'package:foryou/widgets/luna_liquid_droplet_button.dart';

/// Formats a message timestamp into a concise WeChat-style list label:
/// `凌晨H:mm` / `HH:mm` for today, `昨天`, `周一`..`周日`, `M月d日`, or `yyyy/M/d`.
String formatLunaChatListTime(int? sentAtMs, {DateTime? now}) {
  if (sentAtMs == null || sentAtMs <= 0) return '';
  final DateTime time = DateTime.fromMillisecondsSinceEpoch(sentAtMs);
  if (time.year > 9999) return '';
  final DateTime ref = now ?? DateTime.now();
  final DateTime todayStart = DateTime(ref.year, ref.month, ref.day);
  final DateTime msgDay = DateTime(time.year, time.month, time.day);
  final int dayDiff = todayStart.difference(msgDay).inDays;

  String two(int n) => n.toString().padLeft(2, '0');
  if (dayDiff == 0) {
    if (time.hour < 5) {
      return '凌晨${time.hour}:${two(time.minute)}';
    }
    return '${two(time.hour)}:${two(time.minute)}';
  }
  if (dayDiff == 1) return '昨天';
  if (dayDiff > 1 && dayDiff < 7) {
    const List<String> weekdays = <String>[
      '周一',
      '周二',
      '周三',
      '周四',
      '周五',
      '周六',
      '周日',
    ];
    return weekdays[time.weekday - 1];
  }
  if (time.year == ref.year) {
    return '${time.month}月${time.day}日';
  }
  return '${time.year}/${time.month}/${time.day}';
}

/// Conversation summary for a private character on the ForYou tab.
@immutable
class LunaRoleListEntry {
  const LunaRoleListEntry({
    required this.card,
    required this.displayName,
    required this.preview,
    required this.hasDraft,
    required this.lastMessageAtMs,
    required this.conversationSeq,
    required this.isPinned,
    required this.hasMessages,
    this.hasUnread = false,
    this.isTyping = false,
  });

  final CharacterCardDto card;
  final String displayName;
  final String preview;
  final bool hasDraft;
  final int? lastMessageAtMs;
  final int conversationSeq;
  final bool isPinned;
  final bool hasMessages;
  final bool hasUnread;
  final bool isTyping;

  bool get hasChatActivity =>
      hasMessages || hasDraft || hasUnread || isTyping || isPinned;
}

enum _RoleMenuAction { togglePin, clearChat, deleteRole }

enum _GroupMenuAction { togglePin, clearChat, deleteGroup }

typedef _ChatListRow = ({
  String id,
  Key key,
  String displayName,
  String preview,
  int? lastMessageAtMs,
  bool hasDraft,
  bool isPinned,
  bool hasUnread,
  bool hasUnreadMention,
  bool isGroup,
  Widget Function(double size) avatar,
  VoidCallback onTap,
  ValueChanged<BuildContext> onLongPress,
});

/// Tab 1 (`Luna`): chats ordered by pin status, unread status, and recency.
class LunaChatListScreen extends StatefulWidget {
  const LunaChatListScreen({
    super.key,
    required this.conversations,
    required this.conversationPreview,
    required this.draftPreviewFor,
    this.dataReady = true,
    this.isTypingFor,
    this.lastDeliveredReply,
    required this.onOpenRole,
    required this.onCreateRole,
    required this.onTogglePinRole,
    required this.onClearRoleChat,
    required this.onDeleteRole,
    this.groups = const [],
    this.onCreateGroup,
    this.onOpenGroup,
    this.onTogglePinGroup,
    this.onClearGroup,
    this.onDeleteGroup,
  });

  final List<LunaConversationSummary> conversations;
  final LunaChatPreview Function(String conversationId) conversationPreview;
  final String? Function(String cardId) draftPreviewFor;

  /// False while the first chat catalog is still loading, so the empty guide
  /// never mistakes a not-yet-loaded list for an empty library.
  final bool dataReady;

  final bool Function(String cardId)? isTypingFor;
  final ({LunaChatMessage message, int atMs})? Function(String conversationId)?
  lastDeliveredReply;
  final ValueChanged<String> onOpenRole;
  final VoidCallback onCreateRole;
  final ValueChanged<String> onTogglePinRole;
  final Future<void> Function(String cardId) onClearRoleChat;
  final Future<void> Function(String cardId) onDeleteRole;
  final Iterable<LunaGroupListEntry> groups;
  final VoidCallback? onCreateGroup;
  final ValueChanged<LunaGroupListEntry>? onOpenGroup;
  final Future<void> Function(String id)? onTogglePinGroup;
  final Future<void> Function(String id)? onClearGroup;
  final Future<void> Function(String id)? onDeleteGroup;

  static const Key screenKey = Key('luna_chat_list_screen');
  static const Key plusButtonKey = Key('luna_home_plus_button');
  static const Key plusMenuKey = Key('luna_home_plus_menu');
  static const Key emptyCardKey = Key('luna_chat_list_empty_card');
  static const Key emptyActionKey = Key('luna_chat_list_empty_action');
  static const Key roleMenuKey = Key('luna_role_context_menu');
  static const Key groupMenuKey = Key('luna_group_context_menu');
  static Key roleTileKey(String cardId) =>
      ValueKey<String>('luna_role_tile_$cardId');
  static Key groupTileKey(String id) => ValueKey<String>('luna_group_tile_$id');

  @override
  State<LunaChatListScreen> createState() => _LunaChatListScreenState();
}

class _LunaChatListScreenState extends State<LunaChatListScreen> {
  final Listenable _pageChanges = Listenable.merge([
    LunaRustBridge.personaLibrary,
    LunaRustBridge.appearanceConfig,
  ]);

  List<LunaRoleListEntry> _buildEntries(PersonaLibraryDto library) {
    final String defaultId = LunaRustBridge.defaultCharacterCardId;
    final Map<String, LunaConversationSummary> convByCard = {};
    for (final conv in widget.conversations) {
      if (conv.isGroup) continue;
      final String cid = conv.characterCardIdOr(defaultId);
      convByCard.putIfAbsent(cid, () => conv);
    }

    final List<({LunaRoleListEntry entry, int cardIndex})> items = [];
    for (int i = 0; i < library.cards.length; i++) {
      final CharacterCardDto card = library.cards[i];
      final LunaConversationSummary? conv = convByCard[card.id];
      final savedPreview = conv == null
          ? null
          : widget.conversationPreview(conv.id);
      var lastMsg = savedPreview?.message;
      var lastTime = savedPreview?.lastAtMs;
      final delivered = conv == null
          ? null
          : widget.lastDeliveredReply?.call(conv.id);
      if (delivered != null) {
        if (lastTime == null || delivered.atMs > lastTime) {
          lastMsg = delivered.message;
          lastTime = delivered.atMs;
        }
      }
      final String? draft = widget.draftPreviewFor(card.id)?.trim();
      final typing = widget.isTypingFor?.call(card.id) == true;
      final bool hasDraft = !typing && draft != null && draft.isNotEmpty;
      final String preview = typing
          ? '对方正在输入...'
          : hasDraft
          ? draft.replaceAll('\n', ' ')
          : _previewForMessage(lastMsg, fallbackDescription: card.description);
      final int seq = conv == null
          ? 0
          : (int.tryParse(conv.id.split('_').last) ?? 0);

      items.add((
        cardIndex: i,
        entry: LunaRoleListEntry(
          card: card,
          displayName: card.displayName,
          preview: preview,
          hasDraft: hasDraft,
          lastMessageAtMs: lastTime,
          conversationSeq: seq,
          isPinned: conv?.isPinned == true,
          hasMessages: lastMsg != null,
          hasUnread: conv?.hasUnread == true,
          isTyping: typing,
        ),
      ));
    }

    items.sort((a, b) {
      if (a.entry.isPinned != b.entry.isPinned) {
        return a.entry.isPinned ? -1 : 1;
      }
      if (a.entry.hasUnread != b.entry.hasUnread) {
        return a.entry.hasUnread ? -1 : 1;
      }
      final int? ta = a.entry.lastMessageAtMs;
      final int? tb = b.entry.lastMessageAtMs;
      if (ta != null && tb != null && ta != tb) return tb.compareTo(ta);
      if (ta != null && tb == null) return -1;
      if (ta == null && tb != null) return 1;
      if (a.entry.hasMessages != b.entry.hasMessages) {
        return a.entry.hasMessages ? -1 : 1;
      }
      if (a.entry.conversationSeq != b.entry.conversationSeq) {
        return b.entry.conversationSeq.compareTo(a.entry.conversationSeq);
      }
      if (a.entry.card.isDefault != b.entry.card.isDefault) {
        return a.entry.card.isDefault ? -1 : 1;
      }
      return a.cardIndex.compareTo(b.cardIndex);
    });

    return [for (final item in items) item.entry];
  }

  static String _previewForMessage(
    LunaChatMessage? message, {
    required String fallbackDescription,
  }) {
    if (message == null) {
      final String desc = fallbackDescription.trim();
      return desc.isNotEmpty ? desc : '轻触开始聊天';
    }
    if (message.isRecalled) {
      return '对方撤回了一条消息';
    }
    final cleanText = message.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleanText.isNotEmpty) return cleanText;
    if (message.hasSticker) return '[表情包]';
    if (message.hasPhotos) return '[图片]';
    return '轻触开始聊天';
  }

  List<LunaFluidMenuAction<VoidCallback>> _buildPlusMenuActions(
    BuildContext _,
  ) => [
    LunaFluidMenuAction(
      value: widget.onCreateRole,
      label: '添加角色',
      icon: (color) => LunaGlyph.addPerson(size: 18.5, color: color),
    ),
    if (widget.onCreateGroup case final create?)
      LunaFluidMenuAction(
        value: create,
        label: '发起群聊',
        icon: (color) => LunaGlyph.groupChat(size: 18.5, color: color),
      ),
  ];

  List<_ChatListRow> _mixedRows(List<LunaRoleListEntry> roles) {
    final roleRows = <_ChatListRow>[
      for (final entry in roles)
        (
          id: entry.card.id,
          key: LunaChatListScreen.roleTileKey(entry.card.id),
          displayName: entry.displayName,
          preview: entry.preview,
          lastMessageAtMs: entry.lastMessageAtMs,
          hasDraft: entry.hasDraft,
          isPinned: entry.isPinned,
          hasUnread: entry.hasUnread,
          hasUnreadMention: false,
          isGroup: false,
          avatar: (size) => LunaCharacterAvatar(
            cardId: entry.card.id,
            displayName: entry.displayName,
            avatarPath: entry.card.avatarPath,
            size: size,
            cornerRadius: size * .24,
            adaptiveMonogram: true,
          ),
          onTap: () => widget.onOpenRole(entry.card.id),
          onLongPress: (context) => _openRoleContextMenu(context, entry),
        ),
    ];
    final groupRows = <_ChatListRow>[
      for (final entry in widget.groups)
        (
          id: entry.details.group.groupId,
          key: LunaChatListScreen.groupTileKey(entry.details.group.groupId),
          displayName: entry.details.group.name,
          preview: _groupPreview(entry),
          lastMessageAtMs:
              entry.latest?.sentAtMs.toInt() ??
              entry.details.group.createdAtMs.toInt(),
          hasDraft: false,
          isPinned: entry.isPinned,
          hasUnread: entry.hasUnread,
          hasUnreadMention: entry.hasUnreadMention,
          isGroup: true,
          avatar: (size) =>
              LunaGroupAvatar(members: entry.details.members, size: size),
          onTap: () => widget.onOpenGroup?.call(entry),
          onLongPress: (context) => _openGroupContextMenu(context, entry),
        ),
    ];
    int compare(_ChatListRow a, _ChatListRow b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      if (a.hasUnread != b.hasUnread) return a.hasUnread ? -1 : 1;
      return (b.lastMessageAtMs ?? 0).compareTo(a.lastMessageAtMs ?? 0);
    }

    groupRows.sort(compare);
    // Preserve private chat tie-breakers while inserting group threads by age.
    final rows = <_ChatListRow>[];
    var nextGroup = 0;
    for (final role in roleRows) {
      while (nextGroup < groupRows.length &&
          compare(groupRows[nextGroup], role) < 0) {
        rows.add(groupRows[nextGroup++]);
      }
      rows.add(role);
    }
    return [...rows, ...groupRows.skip(nextGroup)];
  }

  static String _groupPreview(LunaGroupListEntry entry) {
    final message = entry.latest;
    if (message == null) return '轻触进入群聊';
    if (message.isSystemEvent) return message.content;
    final text = LunaGroupBridge.toChatMessage(message);
    final preview = switch (message) {
      _ when message.recalled => '撤回了一条消息',
      _
          when !text.hasText &&
              (message.stickerId != null || message.stickerDesc != null) =>
        '[表情包]',
      _ when !text.hasText && message.photoCount > 0 => '[图片]',
      _ => _previewForMessage(text, fallbackDescription: ''),
    };
    final name = text.isUser
        ? entry.details.effectiveUserName
        : message.senderName;
    return '$name: $preview';
  }

  Future<void> _openGroupContextMenu(
    BuildContext tileContext,
    LunaGroupListEntry entry,
  ) async {
    final box = tileContext.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    HapticFeedback.mediumImpact();
    final choice = await showLunaFluidContextMenu<_GroupMenuAction>(
      tileContext,
      anchor: MatrixUtils.transformRect(
        box.getTransformTo(null),
        Offset.zero & box.size,
      ),
      menuKey: LunaChatListScreen.groupMenuKey,
      actions: [
        LunaFluidMenuAction(
          value: _GroupMenuAction.togglePin,
          label: entry.isPinned ? '取消置顶' : '置顶聊天',
          icon: (color) => LunaGlyph.pin(size: 17.5, color: color),
        ),
        LunaFluidMenuAction(
          value: _GroupMenuAction.clearChat,
          label: '清空群聊记录',
          icon: (color) => LunaGlyph.archive(size: 17.5, color: color),
          destructive: true,
        ),
        LunaFluidMenuAction(
          value: _GroupMenuAction.deleteGroup,
          label: '删除群聊',
          icon: (color) => LunaGlyph.trash(size: 17.5, color: color),
          destructive: true,
        ),
      ],
    );
    if (!mounted || choice == null) return;
    final id = entry.details.group.groupId;
    switch (choice) {
      case _GroupMenuAction.togglePin:
        await widget.onTogglePinGroup?.call(id);
      case _GroupMenuAction.clearChat:
      case _GroupMenuAction.deleteGroup:
        final clear = choice == _GroupMenuAction.clearChat;
        final confirmed = await showLunaDestructiveConfirmation(
          context,
          title: clear ? '清空群聊记录？' : '删除群聊？',
          confirmLabel: clear ? '清空' : '删除',
        );
        if (!mounted || !confirmed) return;
        await (clear ? widget.onClearGroup : widget.onDeleteGroup)?.call(id);
    }
  }

  Future<void> _openRoleContextMenu(
    BuildContext tileContext,
    LunaRoleListEntry entry,
  ) async {
    final RenderObject? box = tileContext.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final Rect anchor = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    HapticFeedback.mediumImpact();

    final _RoleMenuAction? chosen =
        await showLunaFluidContextMenu<_RoleMenuAction>(
          tileContext,
          anchor: anchor,
          menuKey: LunaChatListScreen.roleMenuKey,
          actions: <LunaFluidMenuAction<_RoleMenuAction>>[
            LunaFluidMenuAction<_RoleMenuAction>(
              value: _RoleMenuAction.togglePin,
              label: entry.isPinned ? '取消置顶' : '置顶聊天',
              icon: (color) => LunaGlyph.pin(size: 17.5, color: color),
            ),
            LunaFluidMenuAction<_RoleMenuAction>(
              value: _RoleMenuAction.clearChat,
              label: '清空聊天记录',
              icon: (color) => LunaGlyph.archive(size: 17.5, color: color),
              destructive: true,
            ),
            if (!entry.card.isDefault)
              LunaFluidMenuAction<_RoleMenuAction>(
                value: _RoleMenuAction.deleteRole,
                label: '删除角色',
                icon: (color) => LunaGlyph.trash(size: 17.5, color: color),
                destructive: true,
              ),
          ],
        );
    if (!mounted || chosen == null) return;

    switch (chosen) {
      case _RoleMenuAction.togglePin:
        widget.onTogglePinRole(entry.card.id);
      case _RoleMenuAction.clearChat:
        final bool confirmed = await showLunaDestructiveConfirmation(
          context,
          title: '清空「${entry.displayName}」的聊天记录？',
          message: '将清空与该角色的聊天消息与本地图片，人设、模型和记忆会保留。',
          confirmLabel: '清空',
        );
        if (confirmed && mounted) {
          await widget.onClearRoleChat(entry.card.id);
        }
      case _RoleMenuAction.deleteRole:
        final bool confirmed = await showLunaDestructiveConfirmation(
          context,
          title: '删除「${entry.displayName}」？',
          message: '将永久删除该角色卡、聊天记录、模型配置与记忆。',
          confirmLabel: '删除',
        );
        if (confirmed && mounted) {
          await widget.onDeleteRole(entry.card.id);
        }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    key: LunaChatListScreen.screenKey,
    backgroundColor: Colors.transparent,
    body: LunaPageBackdrop(
      isChat: false,
      adaptiveGlass: true,
      child: ListenableBuilder(
        listenable: _pageChanges,
        builder: (context, _) {
          final roles = _buildEntries(LunaRustBridge.personaLibrary.value);
          final entries = _mixedRows(roles);
          final showEmptyGuide =
              widget.dataReady &&
              !roles.any((role) => role.hasChatActivity) &&
              !entries.any((entry) => entry.isGroup);
          final starter = roles.firstOrNull;
          final hasDeck = entries.isNotEmpty;
          final canvas = LunaBackdropStyle.solidColorOf(context);
          final pageInk = hasDeck
              ? const Color(0xFFFFF5E8)
              : canvas == null
              ? LunaBackdropStyle.glassForegroundOf(context)
              : LunaBackdropStyle.pageForegroundOf(context);
          final paper = LunaPaperStyle.of(context);
          final safe = MediaQuery.paddingOf(context);
          final bottomInset = LunaFloatingNavigationDock.insetOf(context);
          final wordmarkHeight = LunaDesign.pageTitle.fontSize!;

          return ForYouRoleDeck(
            hasWallpaper: canvas == null,
            accent: Color(LunaRustBridge.appearanceConfig.value.accentColor),
            dark: canvas == null
                ? Theme.of(context).brightness == Brightness.dark
                : !LunaColors.isLight(canvas),
            tickets: [
              for (final entry in entries)
                ForYouRoleTicket(
                  id: entry.id,
                  interactionKey: entry.key,
                  name: entry.displayName,
                  preview: entry.preview,
                  time: formatLunaChatListTime(entry.lastMessageAtMs),
                  avatar: entry.avatar,
                  onOpen: entry.onTap,
                  onMenu: entry.onLongPress,
                  isGroup: entry.isGroup,
                  isPinned: entry.isPinned,
                  hasUnread: entry.hasUnread,
                  hasUnreadMention: entry.hasUnreadMention,
                  hasDraft: entry.hasDraft,
                ),
            ],
            builder: (context, backdrop, deck) => LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final height = constraints.maxHeight;
                final centerInset = math.max(
                  0.0,
                  (width -
                          safe.horizontal -
                          LunaDesign.pageInset * 2 -
                          LunaResponsive.feedMaxWidth) /
                      2,
                );
                final left = safe.left + LunaDesign.pageInset + centerInset;
                final right = safe.right + LunaDesign.pageInset + centerInset;
                final header = Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Semantics(
                            header: true,
                            label: 'ForYou 对话',
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: LunaGlyph.wordmark(
                                height: wordmarkHeight,
                                color: pageInk,
                              ),
                            ),
                          ),
                          const SizedBox(height: LunaDesign.itemGap / 2),
                          Text(
                            '和你的角色聊天',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: LunaDesign.body.copyWith(
                              color: pageInk.withValues(alpha: .87),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: LunaDesign.itemGap),
                    LunaBackdropStyle(
                      solidColor: hasDeck ? null : canvas,
                      child: LunaLiquidDropletButton<VoidCallback>(
                        buttonKey: LunaChatListScreen.plusButtonKey,
                        menuKey: LunaChatListScreen.plusMenuKey,
                        size: LunaDesign.navigationButtonSize,
                        menuWidth: 168.0,
                        rimIntensity: 0.70,
                        rimAngleRad: 0.48,
                        rotateIconOnOpen: true,
                        semanticsLabel: '添加角色与更多操作',
                        iconBuilder: (_, color) => LunaGlyph.plus(
                          size: LunaDesign.rowIconSize,
                          color: color,
                        ),
                        actionsBuilder: _buildPlusMenuActions,
                        onSelected: (action) => action(),
                      ),
                    ),
                  ],
                );
                final footer = DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(28),
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        paper.fill.withValues(alpha: .91),
                        paper.fill.withValues(alpha: .78),
                      ],
                    ),
                    border: Border(top: BorderSide(color: paper.border)),
                    boxShadow: [
                      BoxShadow(
                        color: paper.shadow,
                        offset: const Offset(0, -3),
                        blurRadius: 18,
                      ),
                    ],
                  ),
                );
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    IgnorePointer(child: backdrop),
                    if (hasDeck && !showEmptyGuide)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: math.min(bottomInset - 7, height * .31),
                        child: IgnorePointer(child: footer),
                      ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        left,
                        safe.top + 12,
                        right,
                        0,
                      ),
                      child: LayoutBuilder(
                        builder: (context, column) {
                          // Header follows the system text size; use remaining room for
                          // the pile, with scroll fallback for the guide and tiny windows.
                          final subtitleHeight =
                              MediaQuery.textScalerOf(context)
                                  .scale(LunaDesign.body.fontSize!) *
                              LunaDesign.body.height!;
                          final headerEstimate = math.max(
                            LunaDesign.navigationButtonSize,
                            wordmarkHeight +
                                LunaDesign.itemGap / 2 +
                                subtitleHeight,
                          );
                          final available =
                              column.maxHeight -
                              headerEstimate -
                              LunaDesign.itemGap -
                              bottomInset;
                          final deckHeight = showEmptyGuide
                              ? math.max(165.0, available * .64)
                              : math.max(112.0, available);
                          return SingleChildScrollView(
                            primary: false,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                header,
                                const SizedBox(height: LunaDesign.itemGap),
                                if (hasDeck)
                                  SizedBox(height: deckHeight, child: deck),
                                if (showEmptyGuide) ...[
                                  const SizedBox(height: LunaDesign.itemGap),
                                  _ChatListEmptyCard(
                                    key: LunaChatListScreen.emptyCardKey,
                                    starterName: starter?.displayName,
                                    onStart: starter == null
                                        ? widget.onCreateRole
                                        : () => widget.onOpenRole(
                                            starter.card.id,
                                          ),
                                  ),
                                ],
                                SizedBox(height: bottomInset),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    ),
  );
}

class _ChatListEmptyCard extends StatelessWidget {
  const _ChatListEmptyCard({
    super.key,
    required this.starterName,
    required this.onStart,
  });

  final String? starterName;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final paper = LunaPaperStyle.of(context);
    final name = starterName;
    return LunaPaperCard(
      padding: const EdgeInsets.all(LunaDesign.sectionGap + LunaDesign.itemGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: LunaDesign.navigationButtonSize,
            height: LunaDesign.navigationButtonSize,
            decoration: BoxDecoration(
              color: paper.ink.withValues(alpha: .06),
              borderRadius: BorderRadius.circular(14),
            ),
            alignment: Alignment.center,
            child: LunaGlyph.chatTab(
              size: LunaDesign.rowIconSize + 4,
              color: paper.ink,
            ),
          ),
          const SizedBox(height: LunaDesign.sectionGap),
          Text(
            '还没有对话',
            style: LunaDesign.sectionTitle.copyWith(color: paper.ink),
          ),
          const SizedBox(height: LunaDesign.itemGap),
          Text(
            name == null ? '添加一个角色，就能开始聊天。' : '给「$name」发条消息，或选一个你想聊的角色。',
            style: LunaDesign.body.copyWith(color: paper.muted),
          ),
          const SizedBox(height: LunaDesign.sectionGap),
          FilledButton(
            key: LunaChatListScreen.emptyActionKey,
            onPressed: () {
              HapticFeedback.selectionClick();
              onStart();
            },
            style: FilledButton.styleFrom(
              backgroundColor: paper.accent,
              foregroundColor: LunaColors.onFill(paper.accent),
              minimumSize: const Size(48, 44),
              textStyle: LunaDesign.body.copyWith(fontWeight: FontWeight.w600),
            ),
            child: Text(name == null ? '添加角色开始' : '开始聊天'),
          ),
        ],
      ),
    );
  }
}
