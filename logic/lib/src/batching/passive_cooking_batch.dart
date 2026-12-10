import 'package:logic/logic.dart';

/// The passive cooking areas during a batch of active cooks
/// (logic/doc/batching.md).
///
/// A passive cook is deterministic (`completeCookingAction` with
/// `isPassive`): it spends the recipe's inputs and gives its base product,
/// with no XP, preservation or doubling. So a batch can run the passive
/// areas alongside the active one, as long as every passive cook the batch
/// could reach has its inputs and none of them shares an item with the
/// active recipe.
class PassiveCookingBatch {
  PassiveCookingBatch._(this._areas);

  final List<_PassiveArea> _areas;

  /// Items the passive areas can give.
  Iterable<Item> get products => _areas.map((a) => a.product);

  /// Plans the passive areas of [activity] for up to [maxTicks], or returns
  /// null (and why, through [refuse]) if the batch must step instead.
  static PassiveCookingBatch? tryCreate(
    StateUpdateBuilder builder,
    CookingActivity activity,
    CookingAction active,
    Tick maxTicks, {
    required Null Function(String reason) refuse,
  }) {
    final state = builder.state;
    final registries = builder.registries;
    final activeItems = {
      ...state.effectiveInputs(active).keys,
      active.productId,
      ?active.perfectCookId,
    };
    final areas = <_PassiveArea>[];
    for (final MapEntry(key: area, value: progress)
        in activity.areaProgress.entries) {
      if (area == activity.activeArea) continue;
      final recipe = registries.actionById(progress.recipeId);
      // Stepping skips an area whose recipe cannot start.
      if (recipe is! CookingAction || !state.canStartAction(recipe)) continue;
      final inputs = state.effectiveInputs(recipe);
      if (inputs.keys.any(activeItems.contains) ||
          activeItems.contains(recipe.productId)) {
        return refuse('a passive cook shares an item with the active one');
      }
      final duration = state.passiveCookingTicks(recipe);
      final cooks = _cooksIn(maxTicks, progress.ticksRemaining, duration);
      // Every cook in reach, and the one after, has its inputs, so no area
      // stops partway as it would stepping.
      for (final MapEntry(key: id, value: count) in inputs.entries) {
        final held = state.inventory.countOfItem(registries.items.byId(id));
        if (held < count * (cooks + 1)) {
          return refuse('passive cooking runs out of inputs');
        }
      }
      areas.add(
        _PassiveArea(
          area: area,
          recipe: recipe,
          inputs: {
            for (final MapEntry(:key, :value) in inputs.entries)
              registries.items.byId(key): value,
          },
          product: registries.items.byId(recipe.productId),
          ticksRemaining: progress.ticksRemaining,
          duration: duration,
        ),
      );
    }
    return PassiveCookingBatch._(areas);
  }

  /// Passive cooks that complete in [ticks], the first after
  /// [ticksRemaining] and each later one after [duration].
  static int _cooksIn(Tick ticks, Tick ticksRemaining, Tick duration) =>
      ticks < ticksRemaining ? 0 : 1 + (ticks - ticksRemaining) ~/ duration;

  /// Runs the passive areas for [ticks], as stepping would.
  void apply(StateUpdateBuilder builder, Tick ticks) {
    for (final area in _areas) {
      final cooks = _cooksIn(ticks, area.ticksRemaining, area.duration);
      final ticksRemaining = cooks == 0
          ? area.ticksRemaining - ticks
          : area.duration - (ticks - area.ticksRemaining) % area.duration;
      builder.stats.addSkill(Skill.cooking, SkillStat.passiveTicks, ticks);
      if (cooks > 0) {
        for (final MapEntry(key: item, value: count) in area.inputs.entries) {
          builder
            ..removeInventory(ItemStack(item, count: count * cooks))
            ..stats.addSkill(Skill.cooking, SkillStat.itemsUsed, count * cooks);
        }
        final made = area.recipe.baseQuantity * cooks;
        builder
          ..addInventory(ItemStack(area.product, count: made))
          ..stats.addSkill(Skill.cooking, SkillStat.itemsGained, made)
          ..stats.addSkill(Skill.cooking, SkillStat.passiveActions, cooks);
      }
      builder.updateCookingActivityProgress(
        area.area,
        CookingAreaProgress(
          recipeId: area.recipe.id,
          ticksRemaining: ticksRemaining,
          totalTicks: area.duration,
        ),
      );
    }
  }
}

class _PassiveArea {
  _PassiveArea({
    required this.area,
    required this.recipe,
    required this.inputs,
    required this.product,
    required this.ticksRemaining,
    required this.duration,
  });

  final CookingArea area;
  final CookingAction recipe;
  final Map<Item, int> inputs;
  final Item product;
  final Tick ticksRemaining;
  final Tick duration;
}
