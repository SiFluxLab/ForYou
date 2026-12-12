import 'package:flutter/material.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show PlatformInt64Util;
import 'package:flutter_test/flutter_test.dart';

import 'package:foryou/models/luna_chat_models.dart';
import 'package:foryou/screens/luna_chat_list_screen.dart';
import 'package:foryou/screens/moments_screen.dart';
import 'package:foryou/services/luna_chat_storage.dart';
import 'package:foryou/services/luna_group_chats.dart';
import 'package:foryou/services/luna_rust_bridge.dart';
import 'package:foryou/services/rust_bridge/luna_group_bridge.dart';
import 'package:foryou/src/rust/api/provider_config.dart';
import 'package:foryou/theme/luna_responsive.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/foryou_role_deck.dart';

import 'support/foryou_deck_fixture.dart';

void main() {
  late CharacterCardDto role;

  setUp(() {
    final original = LunaRustBridge.personaLibrary.value;
    role = LunaRustBridge.activeCharacterCard;
    LunaRustBridge.personaLibrary.value = PersonaLibraryDto(
      activeCardId: role.id,
      cards: [role],
    );
    addTearDown(() => LunaRustBridge.personaLibrary.value = original);
  });

  testWidgets('first-run intro opens the built-in role and keeps one menu', (
    tester,
  ) async {
    _setViewport(tester, const Size(360, 740));
    String? opened;
    var createdGroup = false;
    await _pumpPage(
      tester,
      _chatPage(
        onOpenRole: (id) => opened = id,
        onCreateGroup: () => createdGroup = true,
      ),
    );

    expect(find.byKey(LunaChatListScreen.emptyCardKey), findsOneWidget);
    expect(find.byKey(LunaChatListScreen.roleTileKey(role.id)), findsOneWidget);
    await tester.tap(find.byKey(LunaChatListScreen.emptyActionKey));
    expect(opened, role.id);
    expect(find.byKey(LunaChatListScreen.plusMenuKey), findsNothing);

    await tester.tap(find.byKey(LunaChatListScreen.plusButtonKey));
    await tester.pumpAndSettle();
    final menu = find.byKey(LunaChatListScreen.plusMenuKey);
    expect(menu, findsOneWidget);
    expect(
      find.descendant(of: menu, matching: find.text('添加角色')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: menu, matching: find.text('发起群聊')),
      findsOneWidget,
    );
    await tester.tap(find.text('发起群聊'));
    await tester.pumpAndSettle();
    expect(createdGroup, isTrue);
    expect(menu, findsNothing);
  });

  testWidgets('intro can add a role when the library is empty', (tester) async {
    LunaRustBridge.personaLibrary.value = const PersonaLibraryDto(
      activeCardId: '',
      cards: [],
    );
    var created = false;
    await _pumpPage(tester, _chatPage(onCreateRole: () => created = true));

    await tester.tap(find.byKey(LunaChatListScreen.emptyActionKey));
    expect(created, isTrue);
    expect(find.byKey(LunaChatListScreen.plusMenuKey), findsNothing);
  });

  testWidgets('intro waits for the chat catalog to become ready', (
    tester,
  ) async {
    final intro = find.byKey(LunaChatListScreen.emptyCardKey);
    final tile = find.byKey(LunaChatListScreen.roleTileKey(role.id));
    await _pumpPage(tester, _chatPage(dataReady: false));
    expect(intro, findsNothing);
    expect(tile, findsOneWidget);

    await _pumpPage(tester, _chatPage());
    expect(intro, findsOneWidget);
    expect(tile, findsOneWidget);
  });

  testWidgets('a draft, message or existing group suppresses the intro', (
    tester,
  ) async {
    final intro = find.byKey(LunaChatListScreen.emptyCardKey);
    await _pumpPage(tester, _chatPage(draft: '未发送的消息'));
    expect(intro, findsNothing);
    expect(find.text('[草稿] 未发送的消息', findRichText: true), findsOneWidget);

    await _pumpPage(tester, _chatPage(messageFor: role.id));
    expect(intro, findsNothing);
    expect(find.text('消息记录', findRichText: true), findsOneWidget);

    final clock = PlatformInt64Util.from(1000);
    String? openedGroup;
    String? pinnedGroup;
    await _pumpPage(
      tester,
      _chatPage(
        onOpenGroup: (entry) => openedGroup = entry.details.group.groupId,
        onTogglePinGroup: (id) async => pinnedGroup = id,
        groups: [
          (
            details: GroupDetailsDto(
              group: GroupSummaryDto(
                groupId: 'group-id',
                name: '已经创建的群聊',
                announcement: '',
                createdAtMs: clock,
                updatedAtMs: clock,
                memberCount: 0,
                userGroupNickname: '',
              ),
              members: const [],
              effectiveUserName: '我',
            ),
            latest: null,
            isPinned: false,
            hasUnread: false,
            hasUnreadMention: false,
          ),
        ],
      ),
    );
    expect(intro, findsNothing);
    final group = await selectForYouTicket(
      tester,
      LunaChatListScreen.groupTileKey('group-id'),
    );
    await tester.tap(group);
    expect(openedGroup, 'group-id');
    await tester.longPress(group);
    await tester.pumpAndSettle();
    final menu = find.byKey(LunaChatListScreen.groupMenuKey);
    expect(menu, findsOneWidget);
    await tester.tap(find.descendant(of: menu, matching: find.text('置顶聊天')));
    await tester.pumpAndSettle();
    expect(pinnedGroup, 'group-id');
  });

  testWidgets('wide deck and Moments retain centered, bounded layouts', (
    tester,
  ) async {
    _setViewport(tester, const Size(1200, 800));
    await _pumpPage(tester, _chatPage(messageFor: role.id));

    final row = tester.getRect(
      find.byKey(LunaChatListScreen.roleTileKey(role.id)),
    );
    expect(row.width, inInclusiveRange(160.0, 280.0));
    final stage = tester.getRect(find.byKey(ForYouRoleDeck.gestureKey));
    expect(stage.width, LunaResponsive.feedMaxWidth);
    expect(row.center.dx, 600);
    expect(
      tester.getTopRight(find.byKey(LunaChatListScreen.plusButtonKey)).dx,
      closeTo(stage.right, 1),
    );

    await _pumpPage(tester, const MomentsScreen());
    final empty = tester.getRect(find.byKey(MomentsScreen.emptyCardKey));
    expect(empty.width, stage.width);
    expect(empty.center.dx, row.center.dx);
    expect(find.text('动态暂未开放'), findsOneWidget);
    expect(find.text('目前还不能查看或发布角色动态。'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets('a short, narrow viewport supports larger text', (tester) async {
    _setViewport(tester, const Size(320, 360));
    const scaler = TextScaler.linear(2);
    await _pumpPage(tester, _chatPage(messageFor: role.id), textScaler: scaler);
    expect(
      tester.getRect(find.byKey(LunaChatListScreen.roleTileKey(role.id))).top,
      greaterThan(tester.getRect(find.text('和你的角色聊天')).bottom),
    );
    expect(tester.takeException(), isNull);

    await _pumpPage(tester, const MomentsScreen(), textScaler: scaler);
    expect(find.text('动态暂未开放'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

void _setViewport(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> _pumpPage(
  WidgetTester tester,
  Widget page, {
  TextScaler textScaler = TextScaler.noScaling,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildLunaTheme(),
      home: page,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: child!,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

LunaChatListScreen _chatPage({
  bool dataReady = true,
  String? messageFor,
  String? draft,
  Iterable<LunaGroupListEntry> groups = const [],
  ValueChanged<String>? onOpenRole,
  VoidCallback? onCreateRole,
  VoidCallback? onCreateGroup,
  ValueChanged<LunaGroupListEntry>? onOpenGroup,
  Future<void> Function(String)? onTogglePinGroup,
}) => LunaChatListScreen(
  conversations: [
    if (messageFor != null)
      LunaConversationSummary(
        id: 'chat_1',
        title: '消息记录',
        characterCardId: messageFor,
      ),
  ],
  conversationPreview: (_) => LunaChatStorage.previewForMessages(const [
    LunaChatMessage(
      id: 'message_1',
      sender: LunaMessageSender.ai,
      text: '消息记录',
      sentAtMs: 1000,
    ),
  ]),
  draftPreviewFor: (_) => draft,
  dataReady: dataReady,
  onOpenRole: onOpenRole ?? (_) {},
  onCreateRole: onCreateRole ?? () {},
  onTogglePinRole: (_) {},
  onClearRoleChat: (_) async {},
  onDeleteRole: (_) async {},
  groups: groups,
  onCreateGroup: onCreateGroup,
  onOpenGroup: onOpenGroup,
  onTogglePinGroup: onTogglePinGroup,
);
