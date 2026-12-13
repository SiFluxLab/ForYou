import 'package:flutter/foundation.dart';

/// Which voice a single roleplay turn speaks in.
///
/// `narration` is the prose/body voice of the scene and is rendered as a
/// full-width paper block rather than a chat bubble, so the stage keeps the
/// "台上" reading hierarchy described in `docs/rp-contract.md`.
enum RpTurnKind { user, assistant, narration }

/// A character card that can be cast into a roleplay scene.
///
/// This is a deliberately small view of the app's full character card: the RP
/// screens only need a stable id, a display name and an optional avatar.
@immutable
class RpCharacterCard {
  const RpCharacterCard({
    required this.id,
    required this.name,
    this.description = '',
    this.avatarPath = '',
  });

  final String id;
  final String name;
  final String description;
  final String avatarPath;
}

/// A roleplay scene: a character card, a world premise and its turn history.
@immutable
class RpScene {
  const RpScene({
    required this.id,
    required this.cardId,
    required this.title,
    required this.world,
    required this.createdAtMs,
    required this.updatedAtMs,
    this.turnCount = 0,
  });

  final String id;
  final String cardId;
  final String title;
  final String world;
  final int createdAtMs;
  final int updatedAtMs;
  final int turnCount;

  RpScene copyWith({
    String? title,
    String? world,
    int? updatedAtMs,
    int? turnCount,
  }) {
    return RpScene(
      id: id,
      cardId: cardId,
      title: title ?? this.title,
      world: world ?? this.world,
      createdAtMs: createdAtMs,
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      turnCount: turnCount ?? this.turnCount,
    );
  }
}

/// One selectable fork offered by the model at the end of a turn.
@immutable
class RpChoice {
  const RpChoice({required this.id, required this.label});

  final String id;
  final String label;
}

/// One immutable turn in a branch.
@immutable
class RpTurn {
  const RpTurn({
    required this.id,
    required this.sceneId,
    required this.branchId,
    required this.kind,
    required this.text,
    required this.createdAtMs,
    this.edited = false,
    this.choices = const <RpChoice>[],
  });

  final String id;
  final String sceneId;
  final String branchId;
  final RpTurnKind kind;
  final String text;
  final int createdAtMs;
  final bool edited;
  final List<RpChoice> choices;

  bool get isUser => kind == RpTurnKind.user;
  bool get isNarration => kind == RpTurnKind.narration;
  bool get isAssistant => kind == RpTurnKind.assistant;

  RpTurn copyWith({String? text, bool? edited, List<RpChoice>? choices}) {
    return RpTurn(
      id: id,
      sceneId: sceneId,
      branchId: branchId,
      kind: kind,
      text: text ?? this.text,
      createdAtMs: createdAtMs,
      edited: edited ?? this.edited,
      choices: choices ?? this.choices,
    );
  }
}

/// A character's live state in the scene.
///
/// Names are normalised by [normalizeRpName] before they become map keys, so
/// "林晚" and " 林晚 " can never create two entries.
@immutable
class RpCharacterState {
  const RpCharacterState({
    required this.name,
    this.affinity = 0,
    this.status = '',
    this.notes = '',
    this.at = '',
  });

  final String name;
  final int affinity;
  final String status;
  final String notes;

  /// Current location. Empty means "follows the scene location".
  final String at;

  bool get present => at.trim().isNotEmpty;

  RpCharacterState copyWith({
    String? name,
    int? affinity,
    String? status,
    String? notes,
    String? at,
  }) {
    return RpCharacterState(
      name: name ?? this.name,
      affinity: affinity ?? this.affinity,
      status: status ?? this.status,
      notes: notes ?? this.notes,
      at: at ?? this.at,
    );
  }
}

String normalizeRpName(String value) => value.trim().toLowerCase();

/// One auto-registered roster entry with its first-appearance timestamp.
@immutable
class RpRosterEntry {
  const RpRosterEntry({required this.name, required this.firstSeenMs});

  final String name;
  final int firstSeenMs;
}

/// Full name index of every character/place/item/event seen in the scene.
@immutable
class RpRoster {
  const RpRoster({
    this.characters = const <RpRosterEntry>[],
    this.places = const <RpRosterEntry>[],
    this.items = const <RpRosterEntry>[],
    this.events = const <RpRosterEntry>[],
  });

  final List<RpRosterEntry> characters;
  final List<RpRosterEntry> places;
  final List<RpRosterEntry> items;
  final List<RpRosterEntry> events;

  RpRoster copyWith({
    List<RpRosterEntry>? characters,
    List<RpRosterEntry>? places,
    List<RpRosterEntry>? items,
    List<RpRosterEntry>? events,
  }) {
    return RpRoster(
      characters: characters ?? this.characters,
      places: places ?? this.places,
      items: items ?? this.items,
      events: events ?? this.events,
    );
  }
}

/// The backstage world state surfaced in the stage's settings panel.
@immutable
class RpState {
  const RpState({
    this.time = '',
    this.location = '',
    this.characters = const <String, RpCharacterState>{},
    this.inventory = const <String>[],
    this.flags = const <String, String>{},
    this.plotThreads = const <String>[],
    this.roster = const RpRoster(),
  });

  final String time;
  final String location;
  final Map<String, RpCharacterState> characters;
  final List<String> inventory;
  final Map<String, String> flags;
  final List<String> plotThreads;
  final RpRoster roster;

  /// Compatibility view for the v1 state DTO.
  String get place => location;

  /// Compatibility view for the v1 state DTO.
  List<String> get present => <String>[
    for (final RpCharacterState character in characters.values)
      if (character.present) character.name,
  ];

  /// Compatibility view for the v1 state DTO.
  List<String> get threads => plotThreads;

  bool get isEmpty =>
      time.trim().isEmpty &&
      location.trim().isEmpty &&
      characters.isEmpty &&
      inventory.isEmpty &&
      flags.isEmpty &&
      plotThreads.isEmpty;
}

/// One character merge instruction. `null` entries in
/// [RpStatePatch.characters] delete the character. Unspecified fields keep
/// their previous value.
@immutable
class RpCharacterPatch {
  const RpCharacterPatch({
    this.name,
    this.affinity,
    this.status,
    this.notes,
    this.at,
  });

  final String? name;
  final int? affinity;
  final String? status;
  final String? notes;
  final String? at;
}

/// Patch semantics for [RpStore.patchState].
///
/// - time/location replace the whole field when non-null;
/// - characters merge by normalised name, null deletes;
/// - inventory/plotThreads replace the whole list when non-null;
/// - flags merge by key, null deletes;
/// - [raw] is only for future backends: unknown keys are rejected with an
///   [RpStoreException] instead of being silently ignored.
@immutable
class RpStatePatch {
  const RpStatePatch({
    this.time,
    this.location,
    this.characters = const <String, RpCharacterPatch?>{},
    this.inventory,
    this.flags = const <String, String?>{},
    this.plotThreads,
    this.raw = const <String, Object?>{},
  });

  final String? time;
  final String? location;
  final Map<String, RpCharacterPatch?> characters;
  final List<String>? inventory;
  final Map<String, String?> flags;
  final List<String>? plotThreads;
  final Map<String, Object?> raw;
}

/// A retrievable lore entry bound to a scene.
@immutable
class RpLore {
  const RpLore({
    required this.id,
    required this.sceneId,
    required this.title,
    required this.keys,
    required this.content,
    this.constant = false,
    this.enabled = true,
  });

  final String id;
  final String sceneId;
  final String title;
  final List<String> keys;
  final String content;
  final bool constant;
  final bool enabled;

  RpLore copyWith({
    String? id,
    String? title,
    List<String>? keys,
    String? content,
    bool? constant,
    bool? enabled,
  }) {
    return RpLore(
      id: id ?? this.id,
      sceneId: sceneId,
      title: title ?? this.title,
      keys: keys ?? this.keys,
      content: content ?? this.content,
      constant: constant ?? this.constant,
      enabled: enabled ?? this.enabled,
    );
  }
}

/// The result of one model turn: the assistant turn, optional narration, the
/// offered choices, and the refreshed world state.
@immutable
class RpOutcome {
  const RpOutcome({
    required this.turn,
    this.narration,
    this.choices = const <RpChoice>[],
    this.state = const RpState(),
    this.error,
    this.usedModel = '',
  });

  final RpTurn turn;
  final String? narration;
  final List<RpChoice> choices;
  final RpState state;
  final String? error;
  final String usedModel;
}

/// A compressed "story so far" summary. [coversThrough] is the number of
/// turns the summary covers.
@immutable
class RpRecap {
  const RpRecap({
    required this.summary,
    required this.coversThrough,
    required this.createdAtMs,
  });

  final String summary;
  final int coversThrough;
  final int createdAtMs;
}

/// Result of a compression pass. `compacted == false` means the body was still
/// too short and [message] explains why.
@immutable
class RpCompactResult {
  const RpCompactResult({
    required this.compacted,
    required this.summary,
    required this.coversThrough,
    required this.archivedCharacters,
    required this.message,
  });

  final bool compacted;
  final String summary;
  final int coversThrough;
  final int archivedCharacters;
  final String message;
}

/// Human time label shared by the scene list and the stage header.
String formatRpTime(int ms, {DateTime? now}) {
  if (ms <= 0) return '';
  final DateTime time = DateTime.fromMillisecondsSinceEpoch(ms);
  final DateTime ref = now ?? DateTime.now();
  final DateTime today = DateTime(ref.year, ref.month, ref.day);
  final DateTime day = DateTime(time.year, time.month, time.day);
  final int diff = today.difference(day).inDays;
  String two(int n) => n.toString().padLeft(2, '0');
  if (diff == 0) return '${two(time.hour)}:${two(time.minute)}';
  if (diff == 1) return '昨天';
  if (diff > 1 && diff < 7) {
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
  if (time.year == ref.year) return '${time.month}月${time.day}日';
  return '${time.year}/${time.month}/${time.day}';
}
