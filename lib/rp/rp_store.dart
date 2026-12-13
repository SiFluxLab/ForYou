import 'dart:async';

import 'package:foryou/rp/rp_models.dart';

/// Raised for any recoverable roleplay store failure. Pages render the message
/// in a paper error card with a retry action instead of losing the error.
class RpStoreException implements Exception {
  const RpStoreException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Everything the roleplay screens may ask the backend for.
///
/// The contract mirrors `docs/rp-contract.md`; [FakeRpStore] is the in-memory
/// implementation used by widget tests, and a future `RustRpStore` only has to
/// adapt the generated bindings to this interface. Screens never import Rust.
abstract class RpStore {
  Future<List<RpCharacterCard>> listCards();

  Future<List<RpScene>> listScenes();

  Future<RpScene?> scene(String sceneId);

  Future<RpScene> createScene({
    required String cardId,
    required String title,
    required String world,
  });

  Future<void> deleteScene(String sceneId);

  Future<List<RpTurn>> turns(String sceneId, {String? branchId, int limit = 0});

  Future<RpState> state(String sceneId);

  Future<List<RpLore>> loreList(String sceneId);

  Future<List<RpLore>> searchLore(String sceneId, String query);

  Future<RpLore> saveLore(RpLore lore);

  Future<void> deleteLore(String sceneId, String loreId);

  Future<RpState> patchState(String sceneId, RpStatePatch patch);

  Future<RpRecap?> recap(String sceneId);

  Future<RpCompactResult> compact(String sceneId, {bool force = false});

  Future<RpOutcome> send(
    String sceneId,
    String text, {
    String? directorNote,
    int? requestId,
  });

  Future<RpOutcome> rewrite(
    String sceneId,
    String turnId,
    String instruction, {
    int? requestId,
  });

  Future<String> branch(String sceneId, String fromTurnId);
}

/// Pure in-memory [RpStore] for tests and local previews.
///
/// Every network-shaped call can be delayed and failed deterministically:
/// set [latency], or the relevant `failNext*` counter before acting. Failures
/// leave the scene untouched so the UI's retry action can replay the exact
/// same request.
class FakeRpStore implements RpStore {
  FakeRpStore({
    List<RpCharacterCard>? cards,
    this.latency = Duration.zero,
    this.failureMessage = '模型暂时没有回应，请再试一次。',
    this.failNextSend = 0,
    this.failNextRewrite = 0,
    this.failNextBranch = 0,
    this.failNextCreate = 0,
    this.failNextDelete = 0,
    this.failNextLore = 0,
    this.failNextLoad = 0,
    this.failNextPatch = 0,
    this.failNextCompact = 0,
  }) : cards = List<RpCharacterCard>.unmodifiable(cards ?? defaultCards);

  static const List<RpCharacterCard> defaultCards = <RpCharacterCard>[
    RpCharacterCard(id: 'card-lin', name: '林晚', description: '旧书店的守夜人，说话很轻。'),
    RpCharacterCard(id: 'card-zhou', name: '周叙', description: '总在雨里等你的旧友。'),
    RpCharacterCard(id: 'card-qiao', name: '乔雾', description: '把秘密写在票根背面的旅人。'),
  ];

  /// Candidate cards returned by [listCards].
  final List<RpCharacterCard> cards;

  /// Simulated backend round-trip for every operation.
  Duration latency;

  /// Message thrown by the next injected failure.
  String failureMessage;

  int failNextSend;
  int failNextRewrite;
  int failNextBranch;
  int failNextCreate;
  int failNextDelete;
  int failNextLore;
  int failNextLoad;
  int failNextPatch;
  int failNextCompact;

  /// Director notes received by [send], oldest first. Notes are deliberately
  /// not stored on turns: they only ride along with that one request.
  final List<String> sentDirectorNotes = <String>[];

  final Map<String, RpScene> _scenes = <String, RpScene>{};
  final Map<String, Map<String, List<RpTurn>>> _branches =
      <String, Map<String, List<RpTurn>>>{};
  final Map<String, String> _activeBranch = <String, String>{};
  final Map<String, RpState> _states = <String, RpState>{};
  final Map<String, List<RpLore>> _lore = <String, List<RpLore>>{};
  final Map<String, RpRecap> _recaps = <String, RpRecap>{};

  int _sequence = 0;
  int _branchSequence = 0;
  int _requestSequence = 0;

  int get requestCount => _requestSequence;

  RpScene seedScene({
    String cardId = 'card-lin',
    String title = '雨夜书房',
    String world = '一场没停的雨，一间只亮着一盏灯的书房。',
    int? createdAtMs,
  }) {
    final int now = createdAtMs ?? _nowMs;
    final String id = 'scene-${++_sequence}';
    final RpScene scene = RpScene(
      id: id,
      cardId: cardId,
      title: title,
      world: world,
      createdAtMs: now,
      updatedAtMs: now,
      turnCount: 0,
    );
    _scenes[id] = scene;
    _branches[id] = <String, List<RpTurn>>{'branch-main': <RpTurn>[]};
    _activeBranch[id] = 'branch-main';
    _states[id] = _defaultState(scene);
    _lore[id] = <RpLore>[];
    return scene;
  }

  RpTurn seedTurn(
    String sceneId, {
    required RpTurnKind kind,
    required String text,
    List<RpChoice> choices = const <RpChoice>[],
    bool edited = false,
    int? createdAtMs,
    String? branchId,
  }) {
    final String branch = branchId ?? _activeBranchId(sceneId);
    final RpTurn turn = RpTurn(
      id: 'turn-${++_sequence}',
      sceneId: sceneId,
      branchId: branch,
      kind: kind,
      text: text,
      createdAtMs: createdAtMs ?? _nowMs,
      edited: edited,
      choices: List<RpChoice>.unmodifiable(choices),
    );
    final List<RpTurn> next = <RpTurn>[...?_branches[sceneId]?[branch], turn];
    _writeTurns(sceneId, branch, next);
    return turn;
  }

  void seedState(String sceneId, RpState state) {
    _states[sceneId] = state;
  }

  RpRecap seedRecap(
    String sceneId, {
    String summary = '此前你们在雨里见过一面，旧书房的灯还亮着。',
    int coversThrough = 4,
  }) {
    final RpRecap recap = RpRecap(
      summary: summary,
      coversThrough: coversThrough,
      createdAtMs: _nowMs,
    );
    _recaps[sceneId] = recap;
    return recap;
  }

  RpLore seedLore(
    String sceneId, {
    required String title,
    String content = '',
    List<String> keys = const <String>[],
    bool constant = false,
    bool enabled = true,
  }) {
    final RpLore lore = RpLore(
      id: 'lore-${++_sequence}',
      sceneId: sceneId,
      title: title,
      keys: keys,
      content: content,
      constant: constant,
      enabled: enabled,
    );
    (_lore[sceneId] ??= <RpLore>[]).add(lore);
    return lore;
  }

  @override
  Future<List<RpCharacterCard>> listCards() async {
    await _wait();
    _loadGate();
    return cards;
  }

  @override
  Future<List<RpScene>> listScenes() async {
    await _wait();
    _loadGate();
    final List<RpScene> list = _scenes.values.toList(growable: false);
    list.sort((RpScene a, RpScene b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return list;
  }

  @override
  Future<RpScene?> scene(String sceneId) async {
    await _wait();
    _loadGate();
    return _scenes[sceneId];
  }

  @override
  Future<RpScene> createScene({
    required String cardId,
    required String title,
    required String world,
  }) async {
    await _wait();
    if (failNextCreate > 0) {
      failNextCreate--;
      throw RpStoreException(failureMessage);
    }
    final String cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      throw const RpStoreException('场景需要一个标题。');
    }
    final RpCharacterCard? card = _cardById(cardId);
    if (card == null) {
      throw const RpStoreException('找不到这张角色卡。');
    }
    final int now = _nowMs;
    final String id = 'scene-${++_sequence}';
    final RpScene scene = RpScene(
      id: id,
      cardId: card.id,
      title: cleanTitle,
      world: world.trim(),
      createdAtMs: now,
      updatedAtMs: now,
      turnCount: 0,
    );
    _scenes[id] = scene;
    _branches[id] = <String, List<RpTurn>>{'branch-main': <RpTurn>[]};
    _activeBranch[id] = 'branch-main';
    _states[id] = _defaultState(scene);
    _lore[id] = <RpLore>[];
    return scene;
  }

  @override
  Future<void> deleteScene(String sceneId) async {
    await _wait();
    if (failNextDelete > 0) {
      failNextDelete--;
      throw RpStoreException(failureMessage);
    }
    if (!_scenes.containsKey(sceneId)) {
      throw const RpStoreException('这个场景已经不在了。');
    }
    _scenes.remove(sceneId);
    _branches.remove(sceneId);
    _activeBranch.remove(sceneId);
    _states.remove(sceneId);
    _lore.remove(sceneId);
    _recaps.remove(sceneId);
  }

  @override
  Future<List<RpTurn>> turns(
    String sceneId, {
    String? branchId,
    int limit = 0,
  }) async {
    await _wait();
    _loadGate();
    final String branch = branchId ?? _activeBranchId(sceneId);
    final List<RpTurn>? source = _branches[sceneId]?[branch];
    if (source == null) {
      throw const RpStoreException('这个分支已经不在了。');
    }
    final int start = limit > 0 && source.length > limit
        ? source.length - limit
        : 0;
    return List<RpTurn>.unmodifiable(source.sublist(start));
  }

  @override
  Future<RpState> state(String sceneId) async {
    await _wait();
    _loadGate();
    final RpScene? scene = _scenes[sceneId];
    if (scene == null) throw const RpStoreException('场景不存在。');
    return _states[sceneId] ?? _defaultState(scene);
  }

  @override
  Future<List<RpLore>> loreList(String sceneId) async {
    await _wait();
    _loadGate();
    return List<RpLore>.unmodifiable(_lore[sceneId] ?? const <RpLore>[]);
  }

  @override
  Future<List<RpLore>> searchLore(String sceneId, String query) async {
    await _wait();
    _loadGate();
    final String needle = query.trim().toLowerCase();
    final List<RpLore> source = _lore[sceneId] ?? const <RpLore>[];
    if (needle.isEmpty) return List<RpLore>.unmodifiable(source);
    return List<RpLore>.unmodifiable(
      source.where((RpLore lore) {
        return lore.title.toLowerCase().contains(needle) ||
            lore.content.toLowerCase().contains(needle) ||
            lore.keys.any((String key) => key.toLowerCase().contains(needle));
      }),
    );
  }

  @override
  Future<RpLore> saveLore(RpLore lore) async {
    await _wait();
    if (failNextLore > 0) {
      failNextLore--;
      throw RpStoreException(failureMessage);
    }
    if (!_scenes.containsKey(lore.sceneId)) {
      throw const RpStoreException('场景不存在。');
    }
    final List<RpLore> list = _lore[lore.sceneId] ??= <RpLore>[];
    final String id = lore.id.trim().isEmpty ? 'lore-${++_sequence}' : lore.id;
    final RpLore saved = lore.copyWith(id: id);
    final int index = list.indexWhere((RpLore item) => item.id == id);
    if (index >= 0) {
      list[index] = saved;
    } else {
      list.add(saved);
    }
    _touchScene(lore.sceneId);
    return saved;
  }

  @override
  Future<void> deleteLore(String sceneId, String loreId) async {
    await _wait();
    if (failNextLore > 0) {
      failNextLore--;
      throw RpStoreException(failureMessage);
    }
    final List<RpLore>? list = _lore[sceneId];
    if (list == null) return;
    list.removeWhere((RpLore item) => item.id == loreId);
    _touchScene(sceneId);
  }

  @override
  Future<RpState> patchState(String sceneId, RpStatePatch patch) async {
    await _wait();
    if (failNextPatch > 0) {
      failNextPatch--;
      throw RpStoreException(failureMessage);
    }
    final RpScene? scene = _scenes[sceneId];
    if (scene == null) throw const RpStoreException('场景不存在。');
    const Set<String> allowed = <String>{
      'time',
      'location',
      'characters',
      'inventory',
      'flags',
      'plot_threads',
      'plotThreads',
      'roster',
    };
    final List<String> unknown = patch.raw.keys
        .where((String key) => !allowed.contains(key))
        .toList(growable: false);
    if (unknown.isNotEmpty) {
      throw RpStoreException('未知状态字段：${unknown.join('、')}');
    }
    final RpState previous = _states[sceneId] ?? _defaultState(scene);
    final String location = (patch.location ?? previous.location).trim();
    final bool locationChanged =
        patch.location != null &&
        normalizeRpName(patch.location!) != normalizeRpName(previous.location);
    final Map<String, RpCharacterState> characters =
        Map<String, RpCharacterState>.of(previous.characters);
    final Set<String> explicit = <String>{};
    for (final MapEntry<String, RpCharacterPatch?> entry
        in patch.characters.entries) {
      final String key = normalizeRpName(entry.key);
      if (key.isEmpty) continue;
      explicit.add(key);
      final RpCharacterPatch? change = entry.value;
      if (change == null) {
        characters.remove(key);
        continue;
      }
      final RpCharacterState? old = characters[key];
      final String name = (change.name ?? '').trim().isNotEmpty
          ? change.name!.trim()
          : old?.name ?? entry.key.trim();
      characters[key] = RpCharacterState(
        name: name,
        affinity: (change.affinity ?? old?.affinity ?? 0).clamp(-100, 100),
        status: change.status ?? old?.status ?? '',
        notes: change.notes ?? old?.notes ?? '',
        at: change.at ?? old?.at ?? '',
      );
    }
    if (locationChanged) {
      for (final String key in characters.keys.toList(growable: false)) {
        final RpCharacterPatch? change = patch.characters[key];
        if (!explicit.contains(key) || (change != null && change.at == null)) {
          characters[key] = characters[key]!.copyWith(at: '');
        }
      }
    }
    final Map<String, String> flags = Map<String, String>.of(previous.flags);
    for (final MapEntry<String, String?> entry in patch.flags.entries) {
      if (entry.value == null) {
        flags.remove(entry.key);
      } else {
        flags[entry.key] = entry.value!;
      }
    }
    final List<String> threads = List<String>.unmodifiable(
      patch.plotThreads ?? previous.plotThreads,
    );
    final RpState merged = RpState(
      time: (patch.time ?? previous.time).trim(),
      location: location,
      characters: Map<String, RpCharacterState>.unmodifiable(characters),
      inventory: List<String>.unmodifiable(
        patch.inventory ?? previous.inventory,
      ),
      flags: Map<String, String>.unmodifiable(flags),
      plotThreads: threads,
      roster: previous.roster,
    );
    final RpState next = RpState(
      time: merged.time,
      location: merged.location,
      characters: merged.characters,
      inventory: merged.inventory,
      flags: merged.flags,
      plotThreads: merged.plotThreads,
      roster: _rebuildRoster(previous.roster, merged),
    );
    _states[sceneId] = next;
    _touchScene(sceneId);
    return next;
  }

  @override
  Future<RpRecap?> recap(String sceneId) async {
    await _wait();
    _loadGate();
    return _recaps[sceneId];
  }

  @override
  Future<RpCompactResult> compact(String sceneId, {bool force = false}) async {
    final String leaf = _activeBranchId(sceneId);
    await _wait();
    if (failNextCompact > 0) {
      failNextCompact--;
      throw RpStoreException(failureMessage);
    }
    if (_activeBranchId(sceneId) != leaf) {
      throw const RpStoreException('场景分支已变化，这次前情整理已丢弃。');
    }
    final String branch = leaf;
    final List<RpTurn> turns = _branches[sceneId]?[branch] ?? <RpTurn>[];
    final List<RpTurn> prose = turns
        .where((RpTurn turn) => !turn.isUser)
        .toList(growable: false);
    final int characters = prose.fold<int>(
      0,
      (int total, RpTurn turn) => total + turn.text.length,
    );
    final RpRecap? existing = _recaps[sceneId];
    if (!force && characters < 2000) {
      return RpCompactResult(
        compacted: false,
        summary: existing?.summary ?? '',
        coversThrough: existing?.coversThrough ?? 0,
        archivedCharacters: 0,
        message: '正文还不够长（$characters/2000 字），先继续这一场。',
      );
    }
    final List<RpTurn> covered = prose.length > 6
        ? prose.sublist(0, prose.length - 6)
        : const <RpTurn>[];
    final int archived = covered.fold<int>(
      0,
      (int total, RpTurn turn) => total + turn.text.length,
    );
    final String summary = prose.isEmpty
        ? '这一场还没有正文。'
        : '此前 ${turns.length} 回合：${prose.take(6).map((RpTurn turn) => _shorten(turn.text, 34)).join(' / ')}';
    final RpRecap recap = RpRecap(
      summary: summary,
      coversThrough: turns.length,
      createdAtMs: _nowMs,
    );
    _recaps[sceneId] = recap;
    return RpCompactResult(
      compacted: true,
      summary: summary,
      coversThrough: turns.length,
      archivedCharacters: archived,
      message: '前情提要已整理。',
    );
  }

  @override
  Future<RpOutcome> send(
    String sceneId,
    String text, {
    String? directorNote,
    int? requestId,
  }) async {
    _requestSequence++;
    await _wait();
    if (failNextSend > 0) {
      failNextSend--;
      throw RpStoreException(failureMessage);
    }
    final String clean = text.trim();
    if (clean.isEmpty) {
      throw const RpStoreException('先写一句话再送入场景。');
    }
    final RpScene? scene = _scenes[sceneId];
    final RpCharacterCard? card = scene == null
        ? null
        : _cardById(scene.cardId);
    if (scene == null || card == null) {
      throw const RpStoreException('场景已经失效，请返回列表重新打开。');
    }
    final String branch = _activeBranchId(sceneId);
    final List<RpTurn> current = _branches[sceneId]?[branch] ?? <RpTurn>[];
    final int now = _nowMs;
    final String note = directorNote?.trim() ?? '';
    if (note.isNotEmpty) sentDirectorNotes.add(note);

    final RpTurn userTurn = RpTurn(
      id: 'turn-${++_sequence}',
      sceneId: sceneId,
      branchId: branch,
      kind: RpTurnKind.user,
      text: clean,
      createdAtMs: now,
    );
    final String narration = _narrationFor(card, clean, current.length);
    final RpTurn narrationTurn = RpTurn(
      id: 'turn-${++_sequence}',
      sceneId: sceneId,
      branchId: branch,
      kind: RpTurnKind.narration,
      text: narration,
      createdAtMs: now + 1,
    );
    final List<RpChoice> choices = _choicesFor(current.length);
    final RpTurn assistantTurn = RpTurn(
      id: 'turn-${++_sequence}',
      sceneId: sceneId,
      branchId: branch,
      kind: RpTurnKind.assistant,
      text: _replyFor(card, clean, current.length),
      createdAtMs: now + 2,
      choices: choices,
    );
    _writeTurns(sceneId, branch, <RpTurn>[
      ...current,
      userTurn,
      narrationTurn,
      assistantTurn,
    ]);

    final RpState previous = _states[sceneId] ?? _defaultState(scene);
    final String location = previous.location.isEmpty
        ? _defaultPlace(scene)
        : previous.location;
    final Map<String, RpCharacterState> characters =
        Map<String, RpCharacterState>.of(previous.characters);
    final String characterKey = normalizeRpName(card.name);
    characters[characterKey] =
        (characters[characterKey] ??
                RpCharacterState(name: card.name, at: location))
            .copyWith(at: characters[characterKey]?.at ?? location);
    final List<String> threads = List<String>.unmodifiable(
      <String>[
        ...previous.plotThreads,
        if (previous.plotThreads.isEmpty ||
            previous.plotThreads.last != _shorten(clean, 22))
          _shorten(clean, 22),
      ].take(50),
    );
    final RpState mergedState = RpState(
      time: previous.time.isEmpty ? '傍晚' : previous.time,
      location: location,
      characters: Map<String, RpCharacterState>.unmodifiable(characters),
      inventory: previous.inventory,
      flags: previous.flags,
      plotThreads: threads,
      roster: previous.roster,
    );
    final RpState nextState = RpState(
      time: mergedState.time,
      location: mergedState.location,
      characters: mergedState.characters,
      inventory: mergedState.inventory,
      flags: mergedState.flags,
      plotThreads: mergedState.plotThreads,
      roster: _rebuildRoster(previous.roster, mergedState),
    );
    _states[sceneId] = nextState;
    return RpOutcome(
      turn: assistantTurn,
      narration: narration,
      choices: choices,
      state: nextState,
      usedModel: 'fake-rp',
    );
  }

  @override
  Future<RpOutcome> rewrite(
    String sceneId,
    String turnId,
    String instruction, {
    int? requestId,
  }) async {
    _requestSequence++;
    await _wait();
    if (failNextRewrite > 0) {
      failNextRewrite--;
      throw RpStoreException(failureMessage);
    }
    final String clean = instruction.trim();
    if (clean.isEmpty) {
      throw const RpStoreException('写一句改稿方向再让角色重演。');
    }
    final String branch = _activeBranchId(sceneId);
    final List<RpTurn> current = _branches[sceneId]?[branch] ?? <RpTurn>[];
    final int index = current.indexWhere((RpTurn turn) => turn.id == turnId);
    if (index < 0) {
      throw const RpStoreException('找不到要改写的回合。');
    }
    final RpTurn source = current[index];
    if (!source.isAssistant) {
      throw const RpStoreException('只有角色的回合可以改稿。');
    }
    final RpTurn edited = source.copyWith(text: '（改稿）$clean', edited: true);
    final List<RpTurn> next = List<RpTurn>.of(current)..[index] = edited;
    _writeTurns(sceneId, branch, next);
    return RpOutcome(
      turn: edited,
      narration: null,
      choices: edited.choices,
      state: _states[sceneId] ?? const RpState(),
      usedModel: 'fake-rp',
    );
  }

  @override
  Future<String> branch(String sceneId, String fromTurnId) async {
    _requestSequence++;
    await _wait();
    if (failNextBranch > 0) {
      failNextBranch--;
      throw RpStoreException(failureMessage);
    }
    final String active = _activeBranchId(sceneId);
    final List<RpTurn> current = _branches[sceneId]?[active] ?? <RpTurn>[];
    final int index = current.indexWhere(
      (RpTurn turn) => turn.id == fromTurnId,
    );
    if (index < 0) {
      throw const RpStoreException('找不到这个回合。');
    }
    final String branchId = 'branch-${++_branchSequence}';
    final List<RpTurn> prefix = List<RpTurn>.unmodifiable(
      current.sublist(0, index + 1),
    );
    (_branches[sceneId] ??= <String, List<RpTurn>>{})[branchId] = prefix;
    _activeBranch[sceneId] = branchId;
    _touchScene(sceneId, turnCount: prefix.length);
    return branchId;
  }

  RpCharacterCard? _cardById(String id) {
    for (final RpCharacterCard card in cards) {
      if (card.id == id) return card;
    }
    return null;
  }

  String _activeBranchId(String sceneId) {
    if (!_scenes.containsKey(sceneId)) {
      throw const RpStoreException('场景不存在。');
    }
    return _activeBranch[sceneId] ?? 'branch-main';
  }

  void _writeTurns(String sceneId, String branch, List<RpTurn> turns) {
    final Map<String, List<RpTurn>> branches = _branches[sceneId] ??=
        <String, List<RpTurn>>{};
    branches[branch] = List<RpTurn>.unmodifiable(turns);
    _activeBranch[sceneId] = branch;
    _touchScene(sceneId, turnCount: turns.length);
  }

  void _touchScene(String sceneId, {int? turnCount}) {
    final RpScene? scene = _scenes[sceneId];
    if (scene == null) return;
    _scenes[sceneId] = scene.copyWith(
      updatedAtMs: _nowMs,
      turnCount: turnCount ?? scene.turnCount,
    );
  }

  Future<void> _wait() async {
    if (latency > Duration.zero) {
      await Future<void>.delayed(latency);
    }
  }

  void _loadGate() {
    if (failNextLoad <= 0) return;
    failNextLoad--;
    throw RpStoreException(failureMessage);
  }

  int get _nowMs => DateTime.now().millisecondsSinceEpoch;

  RpState _defaultState(RpScene scene) {
    final RpCharacterCard? card = _cardById(scene.cardId);
    final String place = _defaultPlace(scene);
    final RpCharacterState? character = card == null
        ? null
        : RpCharacterState(name: card.name, at: place);
    return RpState(
      time: '傍晚',
      location: place,
      characters: character == null
          ? const <String, RpCharacterState>{}
          : <String, RpCharacterState>{
              normalizeRpName(character.name): character,
            },
      roster: RpRoster(
        characters: card == null
            ? const <RpRosterEntry>[]
            : <RpRosterEntry>[
                RpRosterEntry(name: card.name, firstSeenMs: scene.createdAtMs),
              ],
        places: <RpRosterEntry>[
          RpRosterEntry(name: place, firstSeenMs: scene.createdAtMs),
        ],
      ),
    );
  }

  RpRoster _rebuildRoster(RpRoster previous, RpState state) {
    return RpRoster(
      characters: _mergeRosterNames(previous.characters, <String>[
        for (final RpCharacterState character in state.characters.values)
          character.name,
      ], 100),
      places: _mergeRosterNames(previous.places, <String>[
        state.location,
        for (final RpCharacterState character in state.characters.values)
          if (character.at.trim().isNotEmpty) character.at,
      ], 100),
      items: _mergeRosterNames(previous.items, state.inventory, 60),
      events: _mergeRosterNames(previous.events, state.plotThreads, 30),
    );
  }

  List<RpRosterEntry> _mergeRosterNames(
    List<RpRosterEntry> previous,
    List<String> names,
    int capacity,
  ) {
    final Map<String, RpRosterEntry> byKey = <String, RpRosterEntry>{
      for (final RpRosterEntry entry in previous)
        normalizeRpName(entry.name): entry,
    };
    for (final String raw in names) {
      final String name = raw.trim();
      if (name.isEmpty) continue;
      final String key = normalizeRpName(name);
      byKey.putIfAbsent(
        key,
        () => RpRosterEntry(name: name, firstSeenMs: _nowMs),
      );
    }
    final List<RpRosterEntry> ordered = byKey.values.toList(growable: false)
      ..sort((RpRosterEntry a, RpRosterEntry b) {
        final int byTime = a.firstSeenMs.compareTo(b.firstSeenMs);
        return byTime != 0 ? byTime : a.name.compareTo(b.name);
      });
    if (ordered.length <= capacity) {
      return List<RpRosterEntry>.unmodifiable(ordered);
    }
    return List<RpRosterEntry>.unmodifiable(
      ordered.sublist(ordered.length - capacity),
    );
  }

  String _defaultPlace(RpScene scene) {
    final String firstLine = scene.world
        .split('\n')
        .map((String line) => line.trim())
        .firstWhere((String line) => line.isNotEmpty, orElse: () => '');
    return firstLine.isEmpty ? '未定之地' : _shorten(firstLine, 16);
  }

  String _narrationFor(RpCharacterCard card, String text, int turnIndex) {
    const List<String> beats = <String>[
      '窗外的雨声停了一拍。',
      '灯芯轻轻一响，影子在纸页上晃了晃。',
      '远处有谁把门带上，走廊重新安静下来。',
      '茶已经凉了，杯沿还留着一点温度。',
    ];
    return '${beats[turnIndex % beats.length]}${card.name}听完你的话，没有急着回应。';
  }

  String _replyFor(RpCharacterCard card, String text, int turnIndex) {
    if (turnIndex == 0) {
      return '「${_shorten(text, 40)}」\n\n${card.name}把这句话在舌尖停了一瞬，才轻声应下。';
    }
    return '${card.name}看了你一会儿，指尖在桌沿轻轻一叩。\n\n「${_shorten(text, 40)}……我记住了。」';
  }

  List<RpChoice> _choicesFor(int turnIndex) {
    const List<List<RpChoice>> pools = <List<RpChoice>>[
      <RpChoice>[
        RpChoice(id: 'approach', label: '再靠近一点'),
        RpChoice(id: 'ask', label: '问他在想什么'),
        RpChoice(id: 'wait', label: '什么都不说，等一等'),
      ],
      <RpChoice>[
        RpChoice(id: 'tease', label: '笑着打趣他'),
        RpChoice(id: 'change', label: '换个话题'),
        RpChoice(id: 'leave', label: '起身要走'),
      ],
    ];
    return List<RpChoice>.unmodifiable(pools[turnIndex % pools.length]);
  }

  String _shorten(String text, int max) {
    final String single = text.replaceAll('\n', ' ').trim();
    if (single.length <= max) return single;
    return '${single.substring(0, max)}…';
  }
}
