import 'package:logic/src/data/achievements.dart';
import 'package:logic/src/state.dart';

/// The achievement triggers that fired between [before] and [after].
///
/// Cheap enough to run after every state update: each check starts with an
/// identity or length comparison and only looks deeper when that part of
/// the state actually changed.
Set<AchievementTrigger> achievementTriggersBetween(
  GlobalState before,
  GlobalState after,
) {
  final triggers = <AchievementTrigger>{};

  if (!identical(before.skillStates, after.skillStates)) {
    for (final MapEntry(key: skill, value: skillState)
        in after.skillStates.entries) {
      final old = before.skillStates[skill];
      if (identical(old, skillState)) continue;
      final oldLevel = old?.skillLevel ?? 1;
      final newLevel = skillState.skillLevel;
      if (newLevel <= oldLevel) continue;
      triggers.add(AchievementTrigger.skillLevel);
      if (oldLevel < 99 && newLevel >= 99) {
        triggers.add(AchievementTrigger.skill99);
      }
    }
  }

  if (!identical(before.actionStates, after.actionStates)) {
    for (final MapEntry(key: id, value: actionState)
        in after.actionStates.entries) {
      final old = before.actionStates[id];
      if (identical(old, actionState)) continue;
      if (actionState.masteryLevel >= 99 && (old?.masteryLevel ?? 1) < 99) {
        triggers.add(AchievementTrigger.mastery99);
        break;
      }
    }
  }

  if (before.inventory.foundItemCount != after.inventory.foundItemCount) {
    triggers.add(AchievementTrigger.itemFound);
  }

  final oldKills = before.statistics.monsterKills;
  final newKills = after.statistics.monsterKills;
  if (!identical(oldKills, newKills)) {
    triggers.add(AchievementTrigger.monsterKill);
    if (oldKills.length != newKills.length) {
      triggers.add(AchievementTrigger.newMonster);
    }
  }

  if (!identical(
        before.statistics.killedByMonster,
        after.statistics.killedByMonster,
      ) ||
      before.gravestone != after.gravestone) {
    triggers.add(AchievementTrigger.playerDied);
  }

  if (before.unlockedPets.length != after.unlockedPets.length) {
    triggers.add(AchievementTrigger.pet);
  }

  if (before.inventoryCapacity != after.inventoryCapacity) {
    triggers.add(AchievementTrigger.bankSlots);
  }

  return triggers;
}

/// Achievements [state] meets but has not yet earned.
///
/// Only those that [triggers] could earn are checked; pass null to check
/// every achievement (on load, or for a new save).
List<Achievement> newlyMetAchievements(
  GlobalState state, {
  Set<AchievementTrigger>? triggers,
}) {
  final registry = state.registries.achievements;
  final candidates = triggers == null
      ? registry.all
      : {for (final t in triggers) ...registry.triggeredBy(t)};
  return [
    for (final achievement in candidates)
      if (!state.earnedAchievements.contains(achievement.id) &&
          achievement.isMet(state))
        achievement,
  ];
}

/// The result of [checkAchievements].
typedef AchievementCheck = ({GlobalState state, List<Achievement> earned});

/// Records every achievement [state] newly meets as earned.
///
/// [triggers] limits the check as in [newlyMetAchievements]. Returns [state]
/// itself when nothing was earned.
AchievementCheck checkAchievements(
  GlobalState state, {
  Set<AchievementTrigger>? triggers,
}) {
  if (triggers != null && triggers.isEmpty) return (state: state, earned: []);
  final earned = newlyMetAchievements(state, triggers: triggers);
  if (earned.isEmpty) return (state: state, earned: earned);
  return (
    state: state.copyWith(
      earnedAchievements: {
        ...state.earnedAchievements,
        for (final achievement in earned) achievement.id,
      },
    ),
    earned: earned,
  );
}

/// Checks the achievements that the change from [before] to [after] could
/// have earned, and records them on [after].
AchievementCheck checkAchievementsAfter(
  GlobalState before,
  GlobalState after,
) => checkAchievements(
  after,
  triggers: achievementTriggersBetween(before, after),
);
