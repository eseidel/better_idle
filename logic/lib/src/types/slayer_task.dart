import 'dart:math';

import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/slayer.dart';
import 'package:meta/meta.dart';

/// The kills a new task in [category] asks for (slayer.js `getTaskLength`),
/// with [level] the Slayer level that scales it (abyssal Slayer for an
/// abyssal category) and [lengthModifier] the `slayerTaskLength` percent.
///
/// A base-game task is its base length plus 4 per roll of 1 to [level]; an
/// abyssal one is 50 to 100% of its base length plus the same.
int rollSlayerTaskLength(
  SlayerTaskCategory category, {
  required int level,
  required num lengthModifier,
  required Random random,
}) {
  final base = category.baseTaskLength;
  final levelKills = 4 * (random.nextDouble() * level + 1).floor();
  final length = category.isAbyssal
      ? (0.5 * base + 0.5 * random.nextDouble() * base + levelKills).floor()
      : base + levelKills;
  // utils.js applyModifier: floor(base * (1 + modifier / 100)).
  return max(1, (length * (1 + lengthModifier / 100)).floor());
}

/// The Slayer XP and abyssal Slayer XP one kill earns, before XP modifiers
/// (`CombatManager.onEnemyDeath`).
@immutable
class SlayerKillXp {
  const SlayerKillXp({this.xp = 0, this.abyssalXp = 0});

  /// The XP for killing a monster of [maxHitpoints] (internal units,
  /// [numberMultiplier] per displayed hit point):
  ///
  /// - in a slayer area, unless dealing Eternal damage, its displayed
  ///   hit points as abyssal XP in an [inAbyssalArea], else half that as
  ///   XP;
  /// - on a task in [taskCategory], its displayed hit points, as abyssal XP
  ///   for an abyssal category.
  factory SlayerKillXp.of({
    required int maxHitpoints,
    required int numberMultiplier,
    required bool inSlayerArea,
    required bool inAbyssalArea,
    required SlayerTaskCategory? taskCategory,
    required DamageType damageType,
  }) {
    // The monster's hit points in displayed units.
    final displayed = maxHitpoints / numberMultiplier;
    var xp = 0.0;
    var abyssalXp = 0.0;
    if (inSlayerArea && damageType != DamageType.eternal) {
      if (inAbyssalArea) {
        abyssalXp += displayed;
      } else {
        xp += displayed / 2;
      }
    }
    if (taskCategory != null) {
      if (taskCategory.isAbyssal) {
        abyssalXp += displayed;
      } else {
        xp += displayed;
      }
    }
    return SlayerKillXp(xp: xp, abyssalXp: abyssalXp);
  }

  /// Slayer XP.
  final double xp;

  /// Abyssal Slayer XP.
  final double abyssalXp;
}

/// An active slayer task — an independent "quest" to kill a specific monster.
///
/// Unlike combat contexts, this persists regardless of what the player is
/// currently fighting. Kills of the assigned monster count toward the task
/// no matter which area the player is in.
@immutable
class SlayerTask {
  const SlayerTask({
    required this.categoryId,
    required this.monsterId,
    required this.killsRequired,
    required this.killsCompleted,
    this.extended = false,
  });

  factory SlayerTask.fromJson(Map<String, dynamic> json) {
    return SlayerTask(
      categoryId: MelvorId.fromJson(json['categoryId'] as String),
      monsterId: MelvorId.fromJson(json['monsterId'] as String),
      killsRequired: json['killsRequired'] as int,
      killsCompleted: json['killsCompleted'] as int,
      extended: json['extended'] as bool? ?? false,
    );
  }

  /// The slayer task category (Easy, Normal, Hard, etc.).
  final MelvorId categoryId;

  /// The ID of the monster to kill for this task.
  final MelvorId monsterId;

  /// Total number of kills required to complete the task.
  final int killsRequired;

  /// Number of kills completed so far.
  final int killsCompleted;

  /// Whether the task has already been extended. A task can be extended
  /// only once (slayer.js `extendTask`).
  final bool extended;

  /// Returns the number of kills remaining.
  int get killsRemaining => killsRequired - killsCompleted;

  /// Returns true if the task is complete.
  bool get isComplete => killsCompleted >= killsRequired;

  /// Returns a new task with an additional kill recorded.
  SlayerTask recordKill() {
    return SlayerTask(
      categoryId: categoryId,
      monsterId: monsterId,
      killsRequired: killsRequired,
      killsCompleted: killsCompleted + 1,
      extended: extended,
    );
  }

  SlayerTask copyWith({
    MelvorId? categoryId,
    MelvorId? monsterId,
    int? killsRequired,
    int? killsCompleted,
    bool? extended,
  }) {
    return SlayerTask(
      categoryId: categoryId ?? this.categoryId,
      monsterId: monsterId ?? this.monsterId,
      killsRequired: killsRequired ?? this.killsRequired,
      killsCompleted: killsCompleted ?? this.killsCompleted,
      extended: extended ?? this.extended,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'categoryId': categoryId.toJson(),
      'monsterId': monsterId.toJson(),
      'killsRequired': killsRequired,
      'killsCompleted': killsCompleted,
      'extended': extended,
    };
  }
}
