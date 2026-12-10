import 'dart:math';

import 'package:collection/collection.dart';
import 'package:logic/src/data/combat.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

/// A [CombatEvent] in progress: the stage reached, the enemy passives the
/// player has picked, and the slayer areas still to clear this stage.
///
/// Melvor keeps this on `CombatManager` (`activeEvent`, `eventProgress`,
/// `eventPassives`, `eventPassivesBeingSelected`, `activeEventAreas`).
@immutable
class CombatEventState {
  const CombatEventState({
    required this.eventId,
    required this.stage,
    this.passiveIds = const [],
    this.offeredPassiveIds = const [],
    this.areaLengths = const {},
  });

  /// Starts [event] at its first stage (`CombatManager.startEvent`).
  factory CombatEventState.start(CombatEvent event, Random random) =>
      CombatEventState(eventId: event.id, stage: -1).nextStage(event, random);

  factory CombatEventState.fromJson(Map<String, dynamic> json) {
    List<MelvorId> ids(String key) => [
      for (final raw in json[key] as List<dynamic>? ?? const [])
        MelvorId.fromJson(raw as String),
    ];
    return CombatEventState(
      eventId: MelvorId.fromJson(json['eventId'] as String),
      stage: json['stage'] as int,
      passiveIds: ids('passives'),
      offeredPassiveIds: ids('offeredPassives'),
      areaLengths: {
        for (final MapEntry(:key, :value)
            in (json['areas'] as Map<String, dynamic>? ?? const {}).entries)
          MelvorId.fromJson(key): value as int,
      },
    );
  }

  static CombatEventState? maybeFromJson(dynamic json) => json == null
      ? null
      : CombatEventState.fromJson(json as Map<String, dynamic>);

  /// The fewest and most monsters a stage rolls for each area, inclusive
  /// (`rollInteger(5, 8)` in `CombatManager.increaseEventProgress`).
  static const minAreaLength = 5;
  static const maxAreaLength = 8;

  /// How many passives each stage offers to pick from.
  static const offeredPassiveCount = 3;

  final MelvorId eventId;

  /// The stage being fought, from 0. Melvor: `eventProgress`.
  final int stage;

  /// The passives the player has picked; every event monster gets them.
  final List<MelvorId> passiveIds;

  /// The passives offered for this stage. Empty once one is picked; areas
  /// can't be fought until then.
  final List<MelvorId> offeredPassiveIds;

  /// The slayer areas left to clear this stage, each with how many regular
  /// monsters it holds.
  final Map<MelvorId, int> areaLengths;

  /// Whether the player must pick one of [offeredPassiveIds] before
  /// fighting.
  bool get isChoosingPassive => offeredPassiveIds.isNotEmpty;

  /// Whether only one area is left this stage, the one the boss closes.
  /// Melvor: `CombatManager.atLastEventDungeon`.
  bool get atLastArea => areaLengths.length == 1;

  /// Whether the slayer area [areaId] can be fought this stage.
  bool isAreaActive(MelvorId areaId) => areaLengths.containsKey(areaId);

  /// Whether [passiveId] has been picked this event.
  bool hasPassive(MelvorId passiveId) => passiveIds.contains(passiveId);

  /// The monsters a fight in [areaId] goes through: its length in monsters
  /// drawn at random from [areaMonsterIds], then the stage's boss when it is
  /// the last area. Melvor draws each as it spawns
  /// (`CombatManager.selectEventArea`, `loadNextEnemy`); drawing them all at
  /// the start is equivalent.
  List<MelvorId> rollAreaMonsters(
    CombatEvent event,
    MelvorId areaId,
    List<MelvorId> areaMonsterIds,
    Random random,
  ) {
    final length = areaLengths[areaId];
    if (length == null) {
      throw StateError('$areaId is not an active area of $eventId');
    }
    return [
      for (var i = 0; i < length; i++)
        areaMonsterIds[random.nextInt(areaMonsterIds.length)],
      if (atLastArea) event.bossForStage(stage),
    ];
  }

  /// This event with [passiveId] picked from the ones on offer
  /// (`CombatManager.onPassiveSelection`).
  CombatEventState choosePassive(MelvorId passiveId) {
    if (!offeredPassiveIds.contains(passiveId)) {
      throw ArgumentError.value(passiveId, 'passiveId', 'is not on offer');
    }
    return copyWith(
      passiveIds: [...passiveIds, passiveId],
      offeredPassiveIds: const [],
    );
  }

  /// This event with [areaId] cleared.
  CombatEventState clearArea(MelvorId areaId) =>
      copyWith(areaLengths: {...areaLengths}..remove(areaId));

  /// Whether finishing this stage finishes the event.
  bool isLastStage(CombatEvent event) => stage == event.stageCount - 1;

  /// The next stage: every area active again with a new length, and new
  /// passives on offer (`CombatManager.increaseEventProgress`). Callers
  /// finish the event instead of moving past its last stage.
  CombatEventState nextStage(CombatEvent event, Random random) {
    final available = [
      for (final id in event.passiveSelectionIds)
        if (!passiveIds.contains(id)) id,
    ];
    final areaLengths = {
      for (final areaId in event.slayerAreaIds)
        areaId:
            minAreaLength + random.nextInt(maxAreaLength - minAreaLength + 1),
    };
    final offered = (available..shuffle(random))
        .take(offeredPassiveCount)
        .toList();
    return copyWith(
      stage: stage + 1,
      areaLengths: areaLengths,
      offeredPassiveIds: offered,
    );
  }

  CombatEventState copyWith({
    int? stage,
    List<MelvorId>? passiveIds,
    List<MelvorId>? offeredPassiveIds,
    Map<MelvorId, int>? areaLengths,
  }) => CombatEventState(
    eventId: eventId,
    stage: stage ?? this.stage,
    passiveIds: passiveIds ?? this.passiveIds,
    offeredPassiveIds: offeredPassiveIds ?? this.offeredPassiveIds,
    areaLengths: areaLengths ?? this.areaLengths,
  );

  Map<String, dynamic> toJson() => {
    'eventId': eventId.toJson(),
    'stage': stage,
    'passives': [for (final id in passiveIds) id.toJson()],
    'offeredPassives': [for (final id in offeredPassiveIds) id.toJson()],
    'areas': {
      for (final MapEntry(:key, :value) in areaLengths.entries)
        key.toJson(): value,
    },
  };

  @override
  bool operator ==(Object other) =>
      other is CombatEventState &&
      other.eventId == eventId &&
      other.stage == stage &&
      const ListEquality<MelvorId>().equals(other.passiveIds, passiveIds) &&
      const ListEquality<MelvorId>().equals(
        other.offeredPassiveIds,
        offeredPassiveIds,
      ) &&
      const MapEquality<MelvorId, int>().equals(other.areaLengths, areaLengths);

  @override
  int get hashCode => Object.hash(
    eventId,
    stage,
    Object.hashAll(passiveIds),
    Object.hashAll(offeredPassiveIds),
    Object.hashAll(areaLengths.entries.map((e) => Object.hash(e.key, e.value))),
  );
}
