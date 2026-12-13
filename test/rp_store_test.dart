import 'package:flutter_test/flutter_test.dart';

import 'package:foryou/rp/rp_models.dart';
import 'package:foryou/rp/rp_store.dart';

void main() {
  group('FakeRpStore', () {
    test(
      'creates a scene, sends turns and keeps director notes transient',
      () async {
        final FakeRpStore store = FakeRpStore();
        final RpScene scene = await store.createScene(
          cardId: 'card-lin',
          title: '雨夜书房',
          world: '一场没停的雨，一间只亮着一盏灯的书房。',
        );
        expect(scene.id, isNotEmpty);
        expect((await store.listScenes()).single.title, '雨夜书房');
        expect((await store.listCards()).length, greaterThanOrEqualTo(2));

        final RpOutcome outcome = await store.send(
          scene.id,
          '我推门进去。',
          directorNote: '让雨声更近一点',
        );
        expect(outcome.turn.kind, RpTurnKind.assistant);
        expect(outcome.narration, isNotNull);
        expect(outcome.choices.length, inInclusiveRange(2, 4));
        expect(outcome.state.place, isNotEmpty);
        expect(store.sentDirectorNotes, <String>['让雨声更近一点']);

        final List<RpTurn> turns = await store.turns(scene.id);
        expect(turns.map((RpTurn turn) => turn.kind), <RpTurnKind>[
          RpTurnKind.user,
          RpTurnKind.narration,
          RpTurnKind.assistant,
        ]);
        expect(turns.first.text, '我推门进去。');
        expect(
          turns.any((RpTurn turn) => turn.text.contains('让雨声更近一点')),
          isFalse,
          reason: 'director notes must not be projected into turn history',
        );
        expect((await store.state(scene.id)).threads, isNotEmpty);
      },
    );

    test(
      'rewrite is an edited projection of the latest assistant turn',
      () async {
        final FakeRpStore store = FakeRpStore();
        final RpScene scene = store.seedScene();
        final RpTurn assistant = store.seedTurn(
          scene.id,
          kind: RpTurnKind.assistant,
          text: '「你来了。」',
          choices: const <RpChoice>[
            RpChoice(id: 'a', label: '坐下'),
            RpChoice(id: 'b', label: '离开'),
          ],
        );
        final RpOutcome rewritten = await store.rewrite(
          scene.id,
          assistant.id,
          '更克制一点',
        );
        expect(rewritten.turn.edited, isTrue);
        expect(rewritten.turn.text, '（改稿）更克制一点');
        expect(rewritten.turn.choices.length, 2);
        final List<RpTurn> turns = await store.turns(scene.id);
        expect(turns.last.edited, isTrue);
        expect(turns.last.text, '（改稿）更克制一点');
      },
    );

    test(
      'branching preserves the old branch and starts a divergent one',
      () async {
        final FakeRpStore store = FakeRpStore();
        final RpScene scene = store.seedScene();
        final RpTurn first = store.seedTurn(
          scene.id,
          kind: RpTurnKind.user,
          text: '第一句',
        );
        store.seedTurn(scene.id, kind: RpTurnKind.assistant, text: '第一答');
        store.seedTurn(scene.id, kind: RpTurnKind.user, text: '第二句');

        final String branchId = await store.branch(scene.id, first.id);
        expect(branchId, isNotEmpty);
        final List<RpTurn> branch = await store.turns(
          scene.id,
          branchId: branchId,
        );
        expect(branch.length, 1);
        final List<RpTurn> original = await store.turns(
          scene.id,
          branchId: 'branch-main',
        );
        expect(original.length, 3);

        await store.send(scene.id, '新分支的第一句');
        final List<RpTurn> diverged = await store.turns(
          scene.id,
          branchId: branchId,
        );
        expect(diverged.length, 4);
        expect(diverged.last.kind, RpTurnKind.assistant);
        expect(diverged[1].text, '新分支的第一句');
      },
    );

    test('injected failures leave the scene untouched for retry', () async {
      final FakeRpStore store = FakeRpStore();
      final RpScene scene = store.seedScene();
      store.seedTurn(scene.id, kind: RpTurnKind.user, text: '开始');
      store.failNextSend = 1;

      await expectLater(
        store.send(scene.id, '这一句会失败'),
        throwsA(isA<RpStoreException>()),
      );
      expect(await store.turns(scene.id), hasLength(1));

      final RpOutcome retried = await store.send(scene.id, '这一句会失败');
      expect(retried.turn.kind, RpTurnKind.assistant);
      expect(await store.turns(scene.id), hasLength(4));

      final RpTurn assistant = (await store.turns(scene.id)).last;
      store.failNextRewrite = 1;
      await expectLater(
        store.rewrite(scene.id, assistant.id, '改稿失败'),
        throwsA(isA<RpStoreException>()),
      );
      expect((await store.turns(scene.id)).last.edited, isFalse);

      store.failNextBranch = 1;
      await expectLater(
        store.branch(scene.id, assistant.id),
        throwsA(isA<RpStoreException>()),
      );
    });

    test('lore CRUD and scene deletion', () async {
      final FakeRpStore store = FakeRpStore();
      final RpScene scene = store.seedScene();
      final RpLore saved = await store.saveLore(
        RpLore(
          id: '',
          sceneId: scene.id,
          title: '暗门',
          keys: const <String>['暗门', '钥匙'],
          content: '书架后面有一道门。',
        ),
      );
      expect(saved.id, isNotEmpty);
      expect(await store.loreList(scene.id), hasLength(1));
      final RpLore updated = await store.saveLore(
        saved.copyWith(enabled: false, content: '改过的内容'),
      );
      expect(updated.id, saved.id);
      expect((await store.loreList(scene.id)).single.enabled, isFalse);
      await store.deleteLore(scene.id, saved.id);
      expect(await store.loreList(scene.id), isEmpty);

      await store.deleteScene(scene.id);
      expect(await store.listScenes(), isEmpty);
      expect(await store.scene(scene.id), isNull);
    });

    test(
      'patchState merges characters by normalised name and rebuilds roster',
      () async {
        final FakeRpStore store = FakeRpStore();
        final RpScene scene = store.seedScene(title: '阁楼');
        final RpState first = await store.patchState(
          scene.id,
          const RpStatePatch(
            time: ' 深夜 ',
            location: '阁楼',
            characters: <String, RpCharacterPatch?>{
              ' 林晚 ': RpCharacterPatch(
                name: '林晚',
                affinity: 35,
                status: '警觉',
                notes: '握着灯',
                at: '阁楼',
              ),
              '周叙': RpCharacterPatch(
                name: '周叙',
                affinity: -20,
                status: '旧友',
                at: '楼下',
              ),
            },
            inventory: <String>['旧钥匙'],
            flags: <String, String?>{'雨': '大', '灯': null},
            plotThreads: <String>['谁在阁楼里等过你'],
          ),
        );
        expect(first.time, '深夜');
        expect(first.location, '阁楼');
        expect(first.characters.length, 2);
        expect(first.characters.containsKey(' 林晚 '), isFalse);
        expect(first.characters['林晚']!.affinity, 35);
        expect(first.characters['林晚']!.notes, '握着灯');
        expect(first.flags, <String, String>{'雨': '大'});
        expect(first.inventory, <String>['旧钥匙']);
        expect(
          first.roster.characters.map((RpRosterEntry entry) => entry.name),
          containsAll(<String>['林晚', '周叙']),
        );
        expect(
          first.roster.places.map((RpRosterEntry entry) => entry.name),
          containsAll(<String>['阁楼', '楼下']),
        );
        expect(
          first.roster.items.map((RpRosterEntry entry) => entry.name),
          contains('旧钥匙'),
        );
        expect(
          first.roster.events.map((RpRosterEntry entry) => entry.name),
          contains('谁在阁楼里等过你'),
        );

        final RpState moved = await store.patchState(
          scene.id,
          const RpStatePatch(
            location: '书房',
            characters: <String, RpCharacterPatch?>{
              '林晚': RpCharacterPatch(status: '放松'),
            },
            inventory: <String>['雨伞'],
            flags: <String, String?>{'灯': '亮'},
          ),
        );
        expect(moved.location, '书房');
        expect(moved.characters['林晚']!.status, '放松');
        expect(moved.characters['林晚']!.at, isEmpty);
        expect(moved.characters['周叙']!.at, isEmpty);
        expect(moved.inventory, <String>['雨伞']);
        expect(moved.flags, <String, String>{'雨': '大', '灯': '亮'});
        expect(
          moved.roster.items.map((RpRosterEntry entry) => entry.name),
          containsAll(<String>['旧钥匙', '雨伞']),
        );

        final RpState deleted = await store.patchState(
          scene.id,
          const RpStatePatch(
            characters: <String, RpCharacterPatch?>{'周叙': null},
          ),
        );
        expect(deleted.characters.containsKey('周叙'), isFalse);

        await expectLater(
          store.patchState(
            scene.id,
            const RpStatePatch(raw: <String, Object?>{'weather': '雨'}),
          ),
          throwsA(
            isA<RpStoreException>().having(
              (RpStoreException error) => error.message,
              'message',
              contains('weather'),
            ),
          ),
        );
      },
    );

    test('patchState failure leaves the previous state intact', () async {
      final FakeRpStore store = FakeRpStore();
      final RpScene scene = store.seedScene();
      final RpState before = await store.state(scene.id);
      store.failNextPatch = 1;
      await expectLater(
        store.patchState(scene.id, const RpStatePatch(time: '白天')),
        throwsA(isA<RpStoreException>()),
      );
      final RpState after = await store.state(scene.id);
      expect(after.time, before.time);
    });

    test(
      'roster caps characters at 100 while keeping the newest names',
      () async {
        final FakeRpStore store = FakeRpStore();
        final RpScene scene = store.seedScene();
        final Map<String, RpCharacterPatch?> characters =
            <String, RpCharacterPatch?>{
              for (int i = 0; i < 105; i++)
                'n$i': RpCharacterPatch(name: '角色$i'),
            };
        final RpState state = await store.patchState(
          scene.id,
          RpStatePatch(characters: characters),
        );
        expect(state.characters.length, 106);
        expect(state.roster.characters.length, 100);
        expect(
          state.roster.characters.map((RpRosterEntry entry) => entry.name),
          contains('角色104'),
        );
      },
    );

    test('searchLore matches title, keys and content', () async {
      final FakeRpStore store = FakeRpStore();
      final RpScene scene = store.seedScene();
      store.seedLore(
        scene.id,
        title: '暗门',
        keys: const <String>['钥匙'],
        content: '书架后面有一道暗门。',
      );
      store.seedLore(scene.id, title: '阁楼', content: '阁楼的窗总是关不严。');
      expect(await store.searchLore(scene.id, '钥匙'), hasLength(1));
      expect(await store.searchLore(scene.id, '阁楼'), hasLength(1));
      expect(await store.searchLore(scene.id, '  '), hasLength(2));
      expect(await store.searchLore(scene.id, '不存在'), isEmpty);
    });

    test(
      'compact skips short prose, then summarises and stores a recap',
      () async {
        final FakeRpStore store = FakeRpStore();
        final RpScene scene = store.seedScene();
        store.seedTurn(scene.id, kind: RpTurnKind.narration, text: '很短。');
        final RpCompactResult skipped = await store.compact(scene.id);
        expect(skipped.compacted, isFalse);
        expect(skipped.message, contains('2000'));
        expect(await store.recap(scene.id), isNull);

        store.seedTurn(
          scene.id,
          kind: RpTurnKind.narration,
          text: List<String>.filled(1100, '雨').join(),
        );
        store.seedTurn(
          scene.id,
          kind: RpTurnKind.assistant,
          text: List<String>.filled(1100, '灯').join(),
        );
        store.failNextCompact = 1;
        await expectLater(
          store.compact(scene.id),
          throwsA(isA<RpStoreException>()),
        );
        expect(await store.recap(scene.id), isNull);

        final RpCompactResult result = await store.compact(scene.id);
        expect(result.compacted, isTrue);
        expect(result.message, '前情提要已整理。');
        expect(result.summary, isNotEmpty);
        final RpRecap? recap = await store.recap(scene.id);
        expect(recap, isNotNull);
        expect(recap!.summary, result.summary);
        expect(recap.coversThrough, result.coversThrough);
      },
    );

    test('formatRpTime is concise and drops invalid timestamps', () {
      final DateTime now = DateTime(2026, 12, 13, 15, 30);
      expect(formatRpTime(0, now: now), isEmpty);
      expect(
        formatRpTime(
          DateTime(2026, 12, 13, 9, 5).millisecondsSinceEpoch,
          now: now,
        ),
        '09:05',
      );
      expect(
        formatRpTime(
          DateTime(2026, 12, 12, 9, 5).millisecondsSinceEpoch,
          now: now,
        ),
        '昨天',
      );
    });
  });
}
