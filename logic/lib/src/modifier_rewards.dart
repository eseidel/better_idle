import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/modifier_names.dart';

/// Rolls the extra items skill modifiers hand out on top of an action's own
/// drops, and adds them to the inventory.
///
/// Each roll only consumes randomness when its chance is positive, so a run
/// without the modifier keeps its random sequence.
///
/// Returns false if any item was lost to a full inventory.
bool rollModifierRewards(
  StateUpdateBuilder builder,
  SkillAction action,
  ModifierAccessors modifiers,
  Random random,
) {
  var allAdded = true;

  void give(ItemStack? stack) {
    if (stack != null && !builder.addInventory(stack)) allAdded = false;
  }

  // additionalRandomGemChance: a chance for one random gem from any skill.
  // Gems from this source are never doubled (Melvor: `rollForAdditionalItems`).
  final gemChance = modifiers.additionalRandomGemChance(
    skillId: action.skill.id,
    actionId: action.id.localId,
  );
  if (_rollPercent(random, gemChance)) {
    give(
      builder.registries.drops.randomGems.roll(
        builder.registries.items,
        random,
      ),
    );
  }

  if (action is MiningAction) {
    give(_miningBar(builder, action, modifiers, random));
  }

  return allAdded;
}

/// miningBarChance: a chance to also receive the bar the mined ore smelts
/// into (Melvor: the Mole + Salamander synergy in `Mining.actionRewards`).
ItemStack? _miningBar(
  StateUpdateBuilder builder,
  MiningAction action,
  ModifierAccessors modifiers,
  Random random,
) {
  final registries = builder.registries;
  final barId = registries.smithing.barForOre(action.productId);
  if (barId == null) return null;
  if (!_rollPercent(random, modifiers.miningBarChance)) return null;
  return ItemStack(registries.items.byId(barId), count: 1);
}

/// Rolls a chance given in percent. Skips the random draw when it is not
/// positive.
bool _rollPercent(Random random, num percent) =>
    percent > 0 && random.nextDouble() * 100 < percent;

const _birdNest = MelvorId('melvorD:Bird_Nest');

/// woodcuttingJewelryChance: a chance for a bird nest dropped while
/// woodcutting to be a random ring or necklace instead, in the same quantity
/// (Melvor: `Woodcutting.actionRewards`, the Ent + Monkey synergy).
///
/// Returns [stack] unchanged for any other drop.
ItemStack applyNestJewelry(
  StateUpdateBuilder builder,
  ItemStack stack,
  ModifierAccessors modifiers,
  Random random,
) {
  if (stack.item.id != _birdNest) return stack;
  final jewelry = builder.registries.drops.randomJewelry;
  if (jewelry == null) return stack;
  if (!_rollPercent(random, modifiers.woodcuttingJewelryChance)) return stack;
  final replacement = jewelry.roll(builder.registries.items, random);
  return ItemStack(replacement.item, count: stack.count);
}

/// seedDropConversionChance: a herb seed dropped by a monster may become its
/// herb, with 3 extra (Melvor: `CombatManager.dropEnemyLoot`, Lucky Herb
/// Potion). Applied before loot doubling. Returns [stack] unchanged for any
/// other item.
ItemStack applySeedConversion(
  Registries registries,
  ItemStack stack,
  ModifierAccessors modifiers,
  Random random,
) {
  final herb = registries.farming.herbForSeed(stack.item.id);
  if (herb == null) return stack;
  if (!_rollPercent(random, modifiers.seedDropConversionChance)) return stack;
  return ItemStack(registries.items.byId(herb), count: stack.count + 3);
}
