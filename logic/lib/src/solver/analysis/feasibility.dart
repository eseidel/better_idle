/// Feasibility pre-pass: can the solver reach a goal at all?
///
/// Before searching, the solver walks the producer graph to find which skills
/// it can train and which items it can obtain from the current state. A goal
/// that needs a skill it cannot train fails at once with a reason, instead of
/// searching until the node cap.
///
/// An action counts only if some recipe's inputs all come from counted
/// actions or the starting inventory. Items can also come from the shop,
/// combat drops and Farming; the solver does not plan those yet, so they do
/// not make an action count, but failure reasons name them so it is clear
/// whether the game or the solver is the limit.
library;

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/state.dart';
import 'package:meta/meta.dart';

/// A source of items the solver does not plan.
enum UnplannedSource {
  shop('the shop'),
  combat('combat drops'),
  farming('Farming');

  const UnplannedSource(this.description);

  /// How a failure reason names this source.
  final String description;
}

/// The outcome of [checkFeasibility].
@immutable
sealed class Feasibility {
  const Feasibility();
}

/// The solver may be able to reach the goal.
@immutable
class Feasible extends Feasibility {
  const Feasible();
}

/// The solver cannot reach the goal from this state; [reason] says why.
@immutable
class Infeasible extends Feasibility {
  const Infeasible(this.reason);

  final String reason;
}

/// Checks whether the solver can reach [goal] from [state].
///
/// Two checks, in order:
/// 1. Optimistic about levels: can any sequence of actions the solver plans
///    ever train each goal skill? If not, the goal is out of its reach.
/// 2. At current levels: can each goal skill be trained from actions already
///    unlocked? The solver plans a goal skill and its producers, but not
///    training some other skill to unlock an input, so a goal that needs that
///    fails here, naming the item and where it comes from.
Feasibility checkFeasibility(GlobalState state, Goal goal) {
  final subgoals = switch (goal) {
    // Some trainable action always produces something to sell.
    ReachGpGoal() => const <ReachSkillLevelGoal>[],
    ReachSkillLevelGoal() => [goal],
    MultiSkillGoal(:final subgoals) => subgoals,
  };
  final unfinished = subgoals.where((g) => !g.isSatisfied(state)).toList();
  if (unfinished.isEmpty) return const Feasible();

  final eventually = Reachability(state, atCurrentLevels: false);
  for (final subgoal in unfinished) {
    if (eventually.canTrain(subgoal.skill)) continue;
    return Infeasible(
      '${_describe(subgoal)} is unreachable: '
      '${eventually.whyCannotTrain(subgoal.skill)}',
    );
  }

  final now = Reachability(state, atCurrentLevels: true);
  for (final subgoal in unfinished) {
    if (now.canTrain(subgoal.skill)) continue;
    return Infeasible(
      '${_describe(subgoal)} needs another skill trained first, which the '
      'solver does not plan: ${now.whyCannotTrain(subgoal.skill)}',
    );
  }
  return const Feasible();
}

String _describe(ReachSkillLevelGoal goal) =>
    '${goal.skill.name} ${goal.targetLevel}';

/// Which skills the solver can train and which items it can obtain from a
/// state, by a fixed point over the skill actions it plans.
class Reachability {
  /// Computes reachability from [state].
  ///
  /// With [atCurrentLevels], only actions unlocked at the state's levels
  /// count. Without it, once any action of a skill counts, every action of
  /// that skill does, as if the skill could reach any level.
  Reachability(this.state, {required this.atCurrentLevels}) {
    _solve();
  }

  final GlobalState state;

  /// Whether only actions unlocked at current levels count.
  final bool atCurrentLevels;

  Registries get _registries => state.registries;

  final Set<Skill> _trainable = {};
  final Set<MelvorId> _obtainable = {};

  /// Whether some reachable action earns XP in [skill].
  bool canTrain(Skill skill) => _trainable.contains(skill);

  /// Whether some reachable action (or the starting inventory) provides
  /// [itemId].
  bool canObtain(MelvorId itemId) => _obtainable.contains(itemId);

  void _solve() {
    for (final stack in state.inventory.items) {
      _obtainable.add(stack.item.id);
    }
    final pending = [
      for (final skill in Skill.values) ..._registries.actionsForSkill(skill),
    ];
    var changed = true;
    while (changed) {
      changed = false;
      pending.removeWhere((action) {
        if (!_isUsable(action)) return false;
        _trainable.add(action.skill);
        _obtainable.addAll(_outputsOf(action));
        changed = true;
        return true;
      });
    }
  }

  bool _isUnlockedNow(SkillAction action) =>
      action.unlockLevel <= state.skillState(action.skill).skillLevel;

  bool _isUnlocked(SkillAction action) =>
      _isUnlockedNow(action) ||
      (!atCurrentLevels && _trainable.contains(action.skill));

  bool _isUsable(SkillAction action) =>
      _isUnlocked(action) &&
      _recipes(action).any((inputs) => inputs.keys.every(canObtain));

  /// Explains why no reachable action trains [skill].
  String whyCannotTrain(Skill skill) {
    final actions = _registries.actionsForSkill(skill);
    if (actions.isEmpty) {
      return 'the solver has no actions that train ${skill.name}';
    }
    final unlocked = actions.where(_isUnlockedNow).toList();
    if (unlocked.isEmpty) {
      final level = state.skillState(skill).skillLevel;
      return 'no ${skill.name} action is unlocked at level $level';
    }
    // Explain the first unlocked action; the others are blocked the same way
    // or by inputs further along the same chain.
    final action = unlocked.first;
    final missing = _recipes(
      action,
    ).first.keys.firstWhere((id) => !canObtain(id));
    final itemName = _registries.items.byId(missing).name;
    return '${action.name} needs $itemName, '
        '${_describeSources(_registries, missing)}';
  }
}

/// The input sets an action can run on: its alternative recipes if it has
/// them, else its base inputs.
Iterable<Map<MelvorId, int>> _recipes(SkillAction action) {
  final recipe = action.recipe;
  if (!recipe.hasAlternatives) return [recipe.inputs];
  return recipe.alternatives!.map((r) => r.inputs);
}

/// Items an action yields: its outputs and its drops.
Iterable<MelvorId> _outputsOf(SkillAction action) sync* {
  yield* action.recipe.outputs.keys;
  for (final drop in action.rewardsForSelection(const NoSelectedRecipe())) {
    yield* drop.expectedItems.keys;
  }
}

/// Names where [itemId] comes from, for a failure reason.
String _describeSources(Registries registries, MelvorId itemId) {
  final producers = producersOf(registries, itemId);
  final unplanned = unplannedSourcesFor(registries, itemId);
  final names = [
    for (final action in producers.take(3))
      '${action.name} (${action.skill.name} ${action.unlockLevel})',
    for (final source in unplanned) source.description,
  ];
  if (names.isEmpty) return 'which nothing produces';
  final from = 'which comes from ${names.join(' or ')}';
  return producers.isEmpty ? '$from, which the solver does not plan' : from;
}

/// The skill actions that yield [itemId] as an output or a drop: the
/// production graph's edges into an item. Actions whose recipe outputs the
/// item come first, then those that only drop it (an ore a thieving target
/// drops now and then); each lowest unlock level first.
List<SkillAction> producersOf(Registries registries, MelvorId itemId) =>
    _sourceIndex(registries).producers[itemId] ?? const [];

/// Whether [action] makes [itemId], as an output or a drop.
bool producesItem(Registries registries, SkillAction action, MelvorId itemId) =>
    producersOf(registries, itemId).contains(action);

/// The shop purchases that sell [itemId] on its own: one item for currency
/// (and maybe other items), with nothing else in the box. These are the
/// stage LP's buy columns (Leather for Crafting, shards for Summoning).
List<ShopPurchase> shopSourcesOf(Registries registries, MelvorId itemId) =>
    _sourceIndex(registries).shop[itemId] ?? const [];

/// The sources the solver does not plan that provide [itemId].
Set<UnplannedSource> unplannedSourcesFor(
  Registries registries,
  MelvorId itemId,
) => _sourceIndex(registries).unplanned[itemId] ?? const {};

/// Where each item comes from: the actions the solver plans that produce it
/// (lowest level first), and the sources the solver does not plan.
typedef _SourceIndex = ({
  Map<MelvorId, List<SkillAction>> producers,
  Map<MelvorId, List<ShopPurchase>> shop,
  Map<MelvorId, Set<UnplannedSource>> unplanned,
});

final Expando<_SourceIndex> _sourceIndexes = Expando();

/// The source index for [registries], built once.
_SourceIndex _sourceIndex(Registries registries) =>
    _sourceIndexes[registries] ??= _buildSourceIndex(registries);

_SourceIndex _buildSourceIndex(Registries registries) {
  final producers = <MelvorId, List<SkillAction>>{};
  for (final skill in Skill.values) {
    for (final action in registries.actionsForSkill(skill)) {
      for (final itemId in _outputsOf(action).toSet()) {
        producers.putIfAbsent(itemId, () => []).add(action);
      }
    }
  }
  for (final MapEntry(key: itemId, value: list) in producers.entries) {
    int rank(SkillAction a) => a.recipe.outputs.containsKey(itemId) ? 0 : 1;
    list.sort(
      (a, b) => rank(a) != rank(b)
          ? rank(a).compareTo(rank(b))
          : a.unlockLevel.compareTo(b.unlockLevel),
    );
  }

  final unplanned = <MelvorId, Set<UnplannedSource>>{};
  void add(MelvorId itemId, UnplannedSource source) =>
      unplanned.putIfAbsent(itemId, () => {}).add(source);
  final shop = <MelvorId, List<ShopPurchase>>{};
  for (final purchase in registries.shop.all) {
    for (final item in purchase.contains.items) {
      add(item.itemId, UnplannedSource.shop);
    }
    final contents = purchase.contains;
    if (contents.items.length == 1 &&
        contents.modifiers.modifiers.isEmpty &&
        contents.itemCharges == null &&
        !contents.lootBox) {
      shop.putIfAbsent(contents.items.single.itemId, () => []).add(purchase);
    }
  }
  for (final monster in registries.combat.monsters) {
    final bones = monster.bones;
    if (bones != null) add(bones.itemId, UnplannedSource.combat);
    final loot = monster.lootTable?.expectedItems.keys ?? const <MelvorId>[];
    for (final itemId in loot) {
      add(itemId, UnplannedSource.combat);
    }
  }
  for (final crop in registries.farmingCrops) {
    add(crop.productId, UnplannedSource.farming);
  }
  return (producers: producers, shop: shop, unplanned: unplanned);
}
