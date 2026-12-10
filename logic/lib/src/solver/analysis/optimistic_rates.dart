/// Optimistic per-action rates for lower bounds on skill goals.
///
/// Used by [SkillGoalLp]. Every assumption errs fast,
/// so a bound built from these never exceeds what a plan can achieve:
///
/// - Every tool upgrade whose skill requirement the cap meets is owned,
///   whatever it costs.
/// - Thieving succeeds as often as it would at the cap with full mastery.
/// - Nothing is level-gated except the goal skills' own actions, which the
///   callers filter.
///
/// Mastery and other modifiers that speed actions up are ignored, so the
/// bounds are admissible for the solver's action model only up to those.
library;

import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/solver/analysis/skill_goal_lp.dart' show SkillGoalLp;
import 'package:logic/src/tick.dart';
import 'package:logic/src/types/stunned.dart';

/// Optimistic rates for actions toward a set of skill targets.
class OptimisticRates {
  OptimisticRates(this.registries, this.targets);

  final Registries registries;

  /// Target level for each goal skill.
  final Map<Skill, int> targets;

  /// Level cap for unlocks and tools: the target for a goal skill (actions
  /// at the target itself earn nothing toward it), else no cap.
  int cap(Skill skill) => targets[skill] ?? 100;

  late final Map<MelvorId, List<SkillAction>> _producerIndex = () {
    final index = <MelvorId, List<SkillAction>>{};
    for (final skill in Skill.values) {
      for (final action in registries.actionsForSkill(skill)) {
        for (final itemId in action.recipe.outputs.keys) {
          index.putIfAbsent(itemId, () => []).add(action);
        }
      }
    }
    return index;
  }();

  /// Actions whose recipe outputs [itemId].
  List<SkillAction> producers(MelvorId itemId) =>
      _producerIndex[itemId] ?? const [];

  /// Expected ticks per successful completion of [action], or null if it
  /// can never succeed.
  double? ticksPerSuccess(SkillAction action) {
    final ticks = actionTicks(action);
    final chance = successChance(action);
    if (ticks <= 0 || chance <= 0) return null;
    return ticks / chance;
  }

  /// Mean ticks per action with the best tools the cap allows.
  double actionTicks(SkillAction action) {
    final base = ticksFromDuration(action.meanDuration).toDouble();
    return base * (1 + _bestToolModifier(action.skill));
  }

  /// Sum of the skill-interval modifiers (negative percent) of every shop
  /// upgrade for [skill] whose requirement on that skill the cap meets.
  double _bestToolModifier(Skill skill) {
    final shop = registries.shop;
    var total = 0;
    for (final purchase in shop.purchasesAffectingSkill(skill)) {
      final needs = shop
          .skillLevelRequirements(purchase)
          .where((r) => r.skill == skill)
          .fold(0, (level, r) => max(level, r.level));
      if (needs >= cap(skill)) continue;
      total += purchase.contains.modifiers.skillIntervalForSkill(skill.id);
    }
    return total / 100.0;
  }

  /// Chance an action completes; below 1 only for Thieving, where a failure
  /// also costs the stun. Folded into ticks: expected ticks per success.
  double successChance(SkillAction action) {
    if (action is! ThievingAction) return 1;
    final level = min(cap(Skill.thieving) - 1, 99);
    final success = thievingSuccessChance(
      calculateStealth(level, 99),
      action.perception,
    );
    if (success <= 0) return 0;
    // Expected ticks per success = (duration + failure * stun) / success,
    // expressed as an effective success chance on the duration alone.
    final duration = actionTicks(action);
    final failure = 1 - success;
    return success * duration / (duration + failure * stunnedDurationTicks);
  }
}
