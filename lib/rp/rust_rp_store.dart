import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:foryou/rp/rp_models.dart';
import 'package:foryou/rp/rp_store.dart';
import 'package:foryou/services/luna_rust_bridge.dart';
import 'package:foryou/src/rust/api/rp.dart' as rust;
import 'package:foryou/src/rust/api/provider_config.dart';

/// Adapter from the generated Rust bridge to the UI-facing [RpStore].
///
/// The screens never import Flutter-Rust-Bridge directly; everything is
/// converted into plain Dart models here so widget tests can use
/// [FakeRpStore] without a native engine.
class RustRpStore implements RpStore {
  RustRpStore({this.cardLoader});

  /// Optional override for tests or previews that need a static card list.
  final List<RpCharacterCard> Function()? cardLoader;

  static String _reason(Object error) {
    if (error is String) return error;
    final text = error.toString();
    return text.isEmpty ? '扮演服务暂时不可用' : text;
  }

  Future<T> _run<T>(Future<T> Function() body) async {
    try {
      return await body();
    } catch (error) {
      throw RpStoreException(_reason(error));
    }
  }

  @override
  Future<List<RpCharacterCard>> listCards() async {
    if (cardLoader != null) return cardLoader!();
    final library = LunaRustBridge.personaLibrary.value;
    return [
      for (final CharacterCardDto card in library.cards)
        RpCharacterCard(
          id: card.id,
          name: card.displayName,
          description: card.description,
          avatarPath: card.avatarPath,
        ),
    ];
  }

  @override
  Future<List<RpScene>> listScenes() => _run(() async {
    final rows = await rust.rpListScenes();
    return [for (final row in rows) _scene(row)];
  });

  @override
  Future<RpScene?> scene(String sceneId) => _run(() async {
    final row = await rust.rpScene(sceneId: sceneId);
    return row == null ? null : _scene(row);
  });

  @override
  Future<RpScene> createScene({
    required String cardId,
    required String title,
    required String world,
  }) => _run(() async {
    final row = await rust.rpCreateScene(
      cardId: cardId,
      title: title,
      world: world,
    );
    return _scene(row);
  });

  @override
  Future<void> deleteScene(String sceneId) =>
      _run(() => rust.rpDeleteScene(sceneId: sceneId));

  @override
  Future<List<RpTurn>> turns(
    String sceneId, {
    String? branchId,
    int limit = 0,
  }) => _run(() async {
    final rows = await rust.rpTurns(
      sceneId: sceneId,
      branchId: branchId,
      limit: limit,
    );
    return [for (final row in rows) _turn(row)];
  });

  @override
  Future<RpState> state(String sceneId) =>
      _run(() async => _state(await rust.rpState(sceneId: sceneId)));

  @override
  Future<List<RpLore>> loreList(String sceneId) => _run(() async {
    final rows = await rust.rpLoreList(sceneId: sceneId);
    return [for (final row in rows) _lore(row)];
  });

  @override
  Future<List<RpLore>> searchLore(String sceneId, String query) =>
      _run(() async {
        final rows = await rust.rpLoreSearch(sceneId: sceneId, query: query);
        return [for (final row in rows) _lore(row)];
      });

  @override
  Future<RpLore> saveLore(RpLore lore) => _run(() async {
    final row = await rust.rpLoreSave(
      lore: rust.RpLoreDto(
        id: lore.id,
        sceneId: lore.sceneId,
        title: lore.title,
        keys: lore.keys,
        content: lore.content,
        constant: lore.constant,
        enabled: lore.enabled,
      ),
    );
    return _lore(row);
  });

  @override
  Future<void> deleteLore(String sceneId, String loreId) =>
      _run(() => rust.rpLoreDelete(sceneId: sceneId, loreId: loreId));

  @override
  Future<RpState> patchState(String sceneId, RpStatePatch patch) =>
      _run(() async {
        final row = await rust.rpPatchState(
          sceneId: sceneId,
          patchJson: jsonEncode(_patchJson(patch)),
        );
        return _state(row);
      });

  @override
  Future<RpRecap?> recap(String sceneId) => _run(() async {
    final row = await rust.rpRecap(sceneId: sceneId);
    if (row == null) return null;
    return RpRecap(
      summary: row.summary,
      coversThrough: row.archivedTurns,
      createdAtMs: 0,
    );
  });

  @override
  Future<RpCompactResult> compact(String sceneId, {bool force = false}) =>
      _run(() async {
        final row = await rust.rpCompact(sceneId: sceneId);
        return RpCompactResult(
          compacted: row.compacted,
          summary: row.summary,
          coversThrough: row.archivedTurns,
          archivedCharacters: row.summary.length,
          message: row.error ?? row.message,
        );
      });

  @override
  Future<RpOutcome> send(
    String sceneId,
    String text, {
    String? directorNote,
    int? requestId,
  }) => _run(() async {
    final row = await rust.rpSend(
      sceneId: sceneId,
      text: text,
      directorNote: directorNote,
      requestId: requestId,
    );
    return _outcome(row);
  });

  @override
  Future<RpOutcome> rewrite(
    String sceneId,
    String turnId,
    String instruction, {
    int? requestId,
  }) => _run(() async {
    final row = await rust.rpRewrite(
      sceneId: sceneId,
      turnId: turnId,
      instruction: instruction,
      requestId: requestId,
    );
    return _outcome(row);
  });

  @override
  Future<String> branch(String sceneId, String fromTurnId) =>
      _run(() => rust.rpBranch(sceneId: sceneId, fromTurnId: fromTurnId));

  // ---- DTO → UI model -----------------------------------------------------

  static RpScene _scene(rust.RpSceneDto row) => RpScene(
    id: row.id,
    cardId: row.cardId,
    title: row.title,
    world: row.world,
    createdAtMs: row.createdAtMs.toInt(),
    updatedAtMs: row.updatedAtMs.toInt(),
    turnCount: row.turnCount,
  );

  static RpTurn _turn(rust.RpTurnDto row) => RpTurn(
    id: row.id,
    sceneId: row.sceneId,
    branchId: row.branchId,
    kind: switch (row.kind) {
      'user' => RpTurnKind.user,
      'narration' => RpTurnKind.narration,
      _ => RpTurnKind.assistant,
    },
    text: row.text,
    createdAtMs: row.createdAtMs.toInt(),
    edited: row.edited,
  );

  static RpState _state(rust.RpStateDto row) => RpState(
    time: row.time,
    location: row.location,
    characters: {
      for (final character in row.characters)
        normalizeRpName(character.name): RpCharacterState(
          name: character.name,
          affinity: character.affinity,
          status: character.status,
          notes: character.notes,
          at: character.at,
        ),
    },
    inventory: row.inventory,
    flags: {for (final flag in row.flags) flag.name: flag.value},
    plotThreads: row.plotThreads,
    roster: RpRoster(
      characters: _roster(row.roster.characters),
      places: _roster(row.roster.places),
      items: _roster(row.roster.items),
      events: _roster(row.roster.events),
    ),
  );

  static List<RpRosterEntry> _roster(List<rust.RpRosterEntryDto> rows) => [
    for (final row in rows)
      RpRosterEntry(name: row.name, firstSeenMs: row.firstSeenAtMs.toInt()),
  ];

  static RpLore _lore(rust.RpLoreDto row) => RpLore(
    id: row.id,
    sceneId: row.sceneId,
    title: row.title,
    keys: row.keys,
    content: row.content,
    constant: row.constant,
    enabled: row.enabled,
  );

  static RpOutcome _outcome(rust.RpOutcomeDto row) => RpOutcome(
    turn: _turn(row.turn),
    narration: row.narration,
    choices: [
      for (final choice in row.choices)
        RpChoice(id: choice.id, label: choice.label),
    ],
    state: _state(row.state),
    error: row.error,
    usedModel: row.usedModel,
  );

  static Map<String, Object?> _patchJson(RpStatePatch patch) => {
    if (patch.time != null) 'time': patch.time,
    if (patch.location != null) 'location': patch.location,
    if (patch.characters.isNotEmpty)
      'characters': {
        for (final entry in patch.characters.entries)
          entry.key: entry.value == null
              ? null
              : {
                  if (entry.value!.name != null) 'name': entry.value!.name,
                  if (entry.value!.affinity != null)
                    'affinity': entry.value!.affinity,
                  if (entry.value!.status != null)
                    'status': entry.value!.status,
                  if (entry.value!.notes != null) 'notes': entry.value!.notes,
                  if (entry.value!.at != null) 'at': entry.value!.at,
                },
      },
    if (patch.inventory != null) 'inventory': patch.inventory,
    if (patch.flags.isNotEmpty)
      'flags': {
        for (final entry in patch.flags.entries) entry.key: entry.value,
      },
    if (patch.plotThreads != null) 'plot_threads': patch.plotThreads,
    ...patch.raw,
  };
}

/// Persists the home mode through the RP backend so it survives restarts.
class RustRpMode {
  static const chat = 'chat';
  static const roleplay = 'roleplay';

  final ValueNotifier<String> mode = ValueNotifier<String>(chat);

  Future<void> load() async {
    try {
      final stored = await rust.rpModeGet();
      mode.value = stored == roleplay ? roleplay : chat;
    } catch (_) {
      mode.value = chat;
    }
  }

  Future<void> set(bool roleplay) async {
    final next = roleplay ? RustRpMode.roleplay : RustRpMode.chat;
    if (mode.value == next) return;
    mode.value = next;
    try {
      await rust.rpModeSet(mode: next);
    } catch (_) {
      // The switch is a preference; a storage failure must not bounce the UI.
    }
  }
}
