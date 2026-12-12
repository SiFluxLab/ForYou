import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:foryou/luna_chat_engine.dart';
import 'package:foryou/models/luna_chat_models.dart';
import 'package:foryou/screens/settings_screen.dart';
import 'package:foryou/services/luna_chat_sounds.dart';
import 'package:foryou/services/luna_rust_bridge.dart';
import 'package:foryou/src/rust/api/chat_completion.dart';
import 'package:foryou/src/rust/api/provider_config.dart';
import 'package:foryou/theme/luna_theme.dart';
import 'package:foryou/widgets/luna_glass_switch.dart';

const _channel = MethodChannel('com.foryou.app/chat_sounds');

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  late Map<String, bool> settings;
  late List<String> played;
  late bool resumed;
  late LunaChatSounds sounds;

  setUp(() {
    settings = {'enabled': false, 'send': true, 'receive': true};
    played = [];
    resumed = true;
    sounds = LunaChatSounds(isResumed: () => resumed);
    messenger.setMockMethodCallHandler(_channel, (call) async {
      switch (call.method) {
        case 'getSettings':
          return settings;
        case 'setSettings':
          settings = Map<String, bool>.from(call.arguments as Map);
          return true;
        case 'play':
          played.add(call.arguments as String);
          return null;
        default:
          fail('Unexpected call ${call.method}');
      }
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  testWidgets('defaults off, master and independent switches survive reload', (
    tester,
  ) async {
    void play(LunaChatSound kind) =>
        sounds.onMessage(kind, isVisible: () => true);
    await sounds.load();
    play(LunaChatSound.send);
    play(LunaChatSound.receive);
    expect(played, isEmpty);

    expect(
      await sounds.save(
        const LunaChatSoundPreferences(enabled: true, send: false),
      ),
      isTrue,
    );
    play(LunaChatSound.send);
    play(LunaChatSound.receive);
    expect(played, ['receive']);

    sounds = LunaChatSounds(isResumed: () => resumed);
    await sounds.load();
    expect(sounds.preferences.value?.enabled, isTrue);
    expect(sounds.preferences.value?.send, isFalse);
    expect(
      await sounds.save(
        const LunaChatSoundPreferences(enabled: true, receive: false),
      ),
      isTrue,
    );
    play(LunaChatSound.send);
    play(LunaChatSound.receive);
    expect(played, ['receive', 'send']);
    expect(
      await sounds.save(const LunaChatSoundPreferences(receive: false)),
      isTrue,
    );
    await tester.pump(const Duration(seconds: 2));
    play(LunaChatSound.send);
    expect(played, ['receive', 'send']);
  });

  testWidgets('route, background, failed or stale commits never replay', (
    tester,
  ) async {
    settings['enabled'] = true;
    sounds = LunaChatSounds(isResumed: () => resumed);
    await sounds.load();
    final view = LunaChatSoundVisibility();
    final owner = Object();
    bool visible = true;
    view.attach('chat', owner, () => visible);

    void play(Future<bool> commit) => sounds.onMessage(
      LunaChatSound.send,
      isVisible: view.capture('chat') ?? () => false,
      committed: commit,
    );

    final covered = Completer<bool>();
    play(covered.future);
    visible = false;
    covered.complete(true);
    await tester.pump();
    visible = true;

    final background = Completer<bool>();
    play(background.future);
    view.setForeground(false);
    view.setForeground(true);
    background.complete(true);
    await tester.pump();

    resumed = false;
    play(Future.value(true));
    await tester.pump();
    resumed = true;
    play(Future.value(false));
    final stale = Completer<bool>();
    play(stale.future);
    await tester.pump(const Duration(seconds: 1));
    stale.complete(true);
    await tester.pump();
    expect(played, isEmpty);

    play(Future.value(true));
    play(Future.value(true));
    await tester.pump();
    expect(played, ['send']);
  });

  testWidgets('missing native channel is silent and disables preferences', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(_channel, (_) async {
      throw MissingPluginException();
    });
    await sounds.load();
    expect(sounds.preferences.value, isNull);
    expect(
      await sounds.save(const LunaChatSoundPreferences(enabled: true)),
      isFalse,
    );
    sounds.onMessage(LunaChatSound.receive, isVisible: () => true);
    expect(played, isEmpty);
  });

  test(
    'reply coalescer ignores nonmessages but consumes hidden first message',
    () {
      var clips = 0;
      void play() => clips++;
      final hiddenTurn = LunaChatReplySound();
      hiddenTurn.onDelivery(isMessage: true);
      hiddenTurn.onDelivery(isMessage: true, play: play);
      expect(clips, 0);
      final liveTurn = LunaChatReplySound();
      liveTurn.onDelivery(isMessage: false, play: play);
      liveTurn.onDelivery(isMessage: true, play: play);
      liveTurn.onDelivery(isMessage: true, play: play);
      expect(clips, 1);
    },
  );

  testWidgets('settings master gates both switches and retains their choices', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLunaTheme(),
        home: const SettingsScreen(embeddedInTab: true),
      ),
    );
    final master = find.byKey(SettingsScreen.soundMasterKey);
    final send = find.byKey(SettingsScreen.soundSendKey);
    final receive = find.byKey(SettingsScreen.soundReceiveKey);
    await tester.scrollUntilVisible(master, 250);
    await tester.pumpAndSettle();
    LunaGlassSwitch read(Finder finder) =>
        tester.widget<LunaGlassSwitch>(finder);
    expect(read(master).value, isFalse);
    expect(read(send).onChanged, isNull);
    expect(read(receive).onChanged, isNull);
    await tester.tap(master);
    await tester.pumpAndSettle();
    expect(settings['enabled'], isTrue);
    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(settings['send'], isFalse);
    expect(settings['receive'], isTrue);
    await tester.ensureVisible(master);
    await tester.tap(master);
    await tester.pumpAndSettle();
    expect(read(master).value, isFalse);
    expect(read(send).onChanged, isNull);
    expect(settings['send'], isFalse);
  });

  testWidgets('private send and multi-segment reply sound once per live turn', (
    tester,
  ) async {
    settings['enabled'] = true;
    sounds = LunaChatSounds(isResumed: () => resumed);
    final engine = LunaChatEngine(
      chatSounds: sounds,
      chatCompletion:
          ({
            required messages,
            required conversationId,
            required retainedStart,
            required cardId,
            required requestId,
            required interactionContext,
            timeContext,
            systemPromptOverride,
          }) async => const ChatReplyResultDto(
            ok: true,
            statusCode: 200,
            latencyMs: 25,
            replyText: '',
            errorMessage: '',
            segments: ['你好', '再聊一句'],
            postImageSegments: [],
            silentCompletion: false,
            typingRhythm: ReplyTypingRhythm.steady,
            memoryUnavailable: false,
            usedModel: 'fixture',
            reasoningEffort: ReasoningEffort.off,
          ),
    );
    var disposed = false;
    addTearDown(() {
      if (!disposed) engine.dispose();
    });
    final id = LunaRustBridge.activeCharacterCard.id;
    await engine.enterRoleChat(id);
    final owner = Object();
    bool visible = true;
    engine.chatSoundVisibility.attach(id, owner, () => visible);
    bool submit(String text) => engine.sendMessage(
      cardId: id,
      scope: engine.composerScopeForCard(id),
      message: LunaOutgoingMessage(text: text),
      photos: const [],
      quoteId: null,
    );
    Future<void> deliver(int replies) async {
      for (
        var i = 0;
        i < 250 &&
            engine.visibleMessagesForCard(id).where((m) => !m.isUser).length <
                replies;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        engine.visibleMessagesForCard(id).where((m) => !m.isUser),
        hasLength(replies),
      );
    }

    expect(submit(' '), isFalse);
    expect(played, isEmpty);
    expect(submit('一'), isTrue);
    expect(played, ['send']);
    await deliver(2);
    expect(played, ['send', 'receive']);

    expect(submit('二'), isTrue);
    visible = false;
    await deliver(4);
    visible = true;
    expect(played, ['send', 'receive', 'send']);
    engine.dispose();
    disposed = true;
    await tester.pump();
  });
}
