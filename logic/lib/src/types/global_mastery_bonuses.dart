import 'package:collection/collection.dart';
import 'package:logic/src/action_state.dart';
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// The mastery bonuses the player has reached that apply to everything,
/// not only to the action or skill that earned them: every reached mastery
/// pool checkpoint of every skill, and the mastery level bonuses that are
/// not scoped to their action (Firemaking's +0.25% mastery XP for each log
/// at mastery 99).
///
/// Melvor adds both to the skill's provided stats, which feed the player's
/// global modifiers (`SkillWithMastery.addMasteryPoolBonusStats` and
/// `addMasteryLevelBonusStats` in skill.js). Each entry keeps its own scope,
/// so a checkpoint scoped to its skill still applies only there, while
/// Firemaking's 95% checkpoint (+5% mastery XP) speeds every skill and
/// Woodcutting's 50% checkpoint pays more for every log sold.
///
/// Mastery level bonuses scoped to their action are left to the
/// `ModifierProvider`, which resolves the action being asked about.
///
/// Two values are equal when they reach the same bonuses the same number of
/// times, so a modifier table built for one serves the other.
@immutable
class GlobalMasteryBonuses {
  const GlobalMasteryBonuses._(this._reached);

  /// The bonuses reached with [skillState]'s pools and [actionState]'s
  /// mastery levels.
  factory GlobalMasteryBonuses.reached(
    Registries registries, {
    required SkillState Function(Skill) skillState,
    required ActionState Function(ActionId) actionState,
  }) {
    final reached = <(ModifierDataSet, int)>[];
    for (final skillId in registries.masteryPoolBonuses.skillIds) {
      final skill = Skill.fromId(skillId);
      final state = skillState(skill);
      final bonuses = registries.masteryPoolBonuses.forSkill(skillId)!;
      for (final bonus in bonuses.bonuses) {
        final percent = state.masteryPoolPercent(
          registries,
          skill,
          realm: bonus.realm,
        );
        if (bonus.isActiveAt(percent)) reached.add((bonus.modifiers, 1));
      }
    }
    for (final skillId in registries.masteryBonuses.skillIds) {
      final skill = Skill.fromId(skillId);
      for (final bonus
          in registries.masteryBonuses.forSkill(skillId)!.bonuses) {
        if (bonus.autoScopeToAction) continue;
        var count = 0;
        for (final action in registries.allMasteryActionsForSkill(skill)) {
          if (!bonus.matchesCategory(action.categoryId)) continue;
          count += bonus.countAtLevel(actionState(action.id).masteryLevel);
        }
        if (count > 0) reached.add((bonus.modifiers, count));
      }
    }
    return GlobalMasteryBonuses._(reached);
  }

  /// No bonuses reached.
  static const none = GlobalMasteryBonuses._([]);

  /// Each reached bonus's modifiers and how many times it is reached.
  final List<(ModifierDataSet, int)> _reached;

  /// The modifiers of every reached bonus, each counted as often as it is
  /// reached.
  Iterable<ModifierData> get modifiers sync* {
    for (final (set, count) in _reached) {
      for (final modifier in set.modifiers) {
        yield modifier.times(count);
      }
    }
  }

  @override
  bool operator ==(Object other) =>
      other is GlobalMasteryBonuses &&
      const ListEquality<(ModifierDataSet, int)>().equals(
        _reached,
        other._reached,
      );

  @override
  int get hashCode =>
      const ListEquality<(ModifierDataSet, int)>().hash(_reached);
}
