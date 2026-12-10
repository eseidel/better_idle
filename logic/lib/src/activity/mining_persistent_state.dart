import 'dart:math';

import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/mining.dart';
import 'package:logic/src/tick.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:meta/meta.dart';

/// Persistent state for mining rocks across the game.
///
/// This tracks rock HP and respawn timers for each mining action,
/// stored separately from the active activity state. This allows
/// mining rocks to regenerate HP and respawn in the background
/// while performing other activities.
@immutable
class MiningPersistentState {
  const MiningPersistentState({
    this.rockStates = const {},
    this.veinHp = const {},
  });

  const MiningPersistentState.empty() : this();

  factory MiningPersistentState.fromJson(Map<String, dynamic> json) {
    final rockStatesJson = json['rockStates'] as Map<String, dynamic>? ?? {};
    final rockStates = <MelvorId, MiningState>{};
    for (final entry in rockStatesJson.entries) {
      rockStates[MelvorId.fromJson(entry.key)] = MiningState.fromJson(
        entry.value as Map<String, dynamic>,
      );
    }
    final veinHpJson = json['veinHp'] as Map<String, dynamic>? ?? const {};
    return MiningPersistentState(
      rockStates: rockStates,
      veinHp: {
        for (final entry in veinHpJson.entries)
          MelvorId.fromJson(entry.key): entry.value as int,
      },
    );
  }

  /// The most HP a vein rock holds (Melvor: `fixedMaxHP`).
  static const int maxVeinHp = 69696969;

  /// State for each mining rock, keyed by action ID (local part).
  final Map<MelvorId, MiningState> rockStates;

  /// HP of each vein rock ([MiningAction.isVeinRock]), keyed by action ID
  /// (local part). Vein rocks never regenerate or respawn, so they keep
  /// only a count, apart from [rockStates].
  final Map<MelvorId, int> veinHp;

  /// The HP vein rock [actionId] has left.
  int veinHpOf(MelvorId actionId) => veinHp[actionId] ?? 0;

  /// Returns a copy with vein rock [actionId] at [hp], capped at
  /// [maxVeinHp] (Melvor: `Mining.updateRockMaxHP`).
  MiningPersistentState withVeinHp(MelvorId actionId, int hp) =>
      MiningPersistentState(
        rockStates: rockStates,
        veinHp: {...veinHp, actionId: min(max(hp, 0), maxVeinHp)},
      );

  /// Gets the state for a specific rock, or creates empty state if not found.
  MiningState rockState(MelvorId actionId) {
    return rockStates[actionId] ?? const MiningState.empty();
  }

  /// Returns a copy with updated state for a specific rock.
  MiningPersistentState withRockState(MelvorId actionId, MiningState state) {
    return MiningPersistentState(
      rockStates: {...rockStates, actionId: state},
      veinHp: veinHp,
    );
  }

  Map<String, dynamic> toJson() {
    final rockStatesJson = <String, dynamic>{};
    for (final entry in rockStates.entries) {
      rockStatesJson[entry.key.toJson()] = entry.value.toJson();
    }
    return {
      'rockStates': rockStatesJson,
      if (veinHp.isNotEmpty)
        'veinHp': {
          for (final entry in veinHp.entries) entry.key.toJson(): entry.value,
        },
    };
  }
}

/// State for a single mining rock (HP and respawn/regen timers).
@immutable
class MiningState {
  const MiningState({
    this.totalHpLost = 0,
    this.respawnTicksRemaining,
    this.hpRegenTicksRemaining = 0,
  });

  const MiningState.empty() : this();

  factory MiningState.fromJson(Map<String, dynamic> json) {
    return MiningState(
      totalHpLost: json['totalHpLost'] as int? ?? 0,
      respawnTicksRemaining: json['respawnTicksRemaining'] as int?,
      hpRegenTicksRemaining: json['hpRegenTicksRemaining'] as int? ?? 0,
    );
  }

  /// How much HP this mining rock has lost.
  final int totalHpLost;

  /// How many ticks until this mining rock respawns if depleted.
  /// Null if the rock is not depleted.
  final Tick? respawnTicksRemaining;

  /// How many ticks until this mining rock regens 1 HP.
  final Tick hpRegenTicksRemaining;

  /// Gets the current HP of a mining rock, given the modifiers that apply
  /// to [action] (they set its max HP).
  int currentHp(MiningAction action, ModifierAccessors modifiers) {
    return max(0, action.maxHp(modifiers) - totalHpLost);
  }

  /// Returns true if the rock is currently depleted and not yet respawned.
  bool get isDepleted {
    final respawnTicks = respawnTicksRemaining;
    return respawnTicks != null && respawnTicks > 0;
  }

  MiningState copyWith({
    int? totalHpLost,
    Tick? respawnTicksRemaining,
    Tick? hpRegenTicksRemaining,
  }) {
    return MiningState(
      totalHpLost: totalHpLost ?? this.totalHpLost,
      respawnTicksRemaining:
          respawnTicksRemaining ?? this.respawnTicksRemaining,
      hpRegenTicksRemaining:
          hpRegenTicksRemaining ?? this.hpRegenTicksRemaining,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'totalHpLost': totalHpLost,
      if (respawnTicksRemaining != null)
        'respawnTicksRemaining': respawnTicksRemaining,
      'hpRegenTicksRemaining': hpRegenTicksRemaining,
    };
  }
}
