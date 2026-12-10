import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/types/modifier_names.dart';

/// HP that eating one [food] restores, or 0 if it isn't food: its healing
/// times [numberMultiplier] (`GlobalState.numberMultiplier`).
///
/// `foodHealingValue` is a percent bonus scoped to the Cooking recipe that
/// makes the food (so Shrimp's mastery bonus also covers Perfect Shrimp),
/// and [efficiency] (auto-eat's) then scales the heal, never below 1 HP.
/// Melvor: `Player.eatFood` and `Player.getFoodHealing`.
int foodHealAmount(
  Item food,
  ModifierAccessors modifiers,
  CookingRegistry cooking, {
  required int numberMultiplier,
  int efficiency = 100,
}) {
  final base = food.healsFor(numberMultiplier);
  if (base == null || base <= 0) return 0;
  final recipe = cooking.actionForFood(food.id);
  final bonus = modifiers.actionModifier(
    'foodHealingValue',
    skillId: Skill.cooking.id,
    actionId: recipe?.id.localId,
    categoryId: null,
  );
  final healing = (base * (100 + bonus) / 100).floor();
  return max((healing * efficiency / 100).floor(), 1);
}
