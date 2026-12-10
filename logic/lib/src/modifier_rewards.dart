import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/modifier_items.dart';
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

  // additionalRandomSkillItemChance and flatAdditionalSkillItem: items the
  // modifiers name, for this skill (Melvor: `rollForAdditionalItems`).
  final skillId = action.skill.id;
  final named = builder.registries.drops.modifierItems;
  final items = builder.registries.items;
  for (final itemId in named.itemsFor(
    additionalRandomSkillItemChanceName,
    skillId,
  )) {
    final chance = modifiers.additionalRandomSkillItemChance(
      skillId: skillId,
      actionId: action.id.localId,
      itemId: itemId,
    );
    if (_rollPercent(random, chance)) {
      give(ItemStack(items.byId(itemId), count: 1));
    }
  }
  for (final itemId in named.itemsFor(flatAdditionalSkillItemName, skillId)) {
    final count = modifiers.flatAdditionalSkillItem(
      skillId: skillId,
      actionId: action.id.localId,
      itemId: itemId,
    );
    if (count > 0) give(ItemStack(items.byId(itemId), count: count));
  }

  if (action is RunecraftingAction) {
    _bonusRunes(builder, action, modifiers, random).forEach(give);
  }

  if (action is MiningAction) {
    give(_miningBar(builder, action, modifiers, random));
    give(_bonusCoal(builder, action, modifiers));
  }

  return allAdded;
}

const _standardRunes = MelvorId('melvorF:StandardRunes');
const _combinationRunes = MelvorId('melvorF:CombinationRunes');

/// elementalRuneChance: crafting standard or combination runes gives, with
/// that chance, elementalRuneQuantity (at least 1) of a random elemental
/// rune, and, if giveRandomComboRunesRunecrafting is set, a second roll of the
/// same chance gives that many of a random combination rune
/// (Melvor: `Runecrafting.actionRewards`).
List<ItemStack> _bonusRunes(
  StateUpdateBuilder builder,
  RunecraftingAction action,
  ModifierAccessors modifiers,
  Random random,
) {
  final chance = modifiers.elementalRuneChance;
  if (chance <= 0 ||
      (action.categoryId != _standardRunes &&
          action.categoryId != _combinationRunes)) {
    return const [];
  }
  final runecrafting = builder.registries.runecrafting;
  final count = max(1, modifiers.elementalRuneQuantity);
  final bonus = <ItemStack>[];
  void roll(MelvorId? Function(Random) pick) {
    if (!_rollPercent(random, chance)) return;
    final id = pick(random);
    if (id == null) return;
    bonus.add(ItemStack(builder.registries.items.byId(id), count: count));
  }

  roll(runecrafting.randomElementalRune);
  if (modifiers.giveRandomComboRunesRunecrafting > 0) {
    roll(runecrafting.randomComboRune);
  }
  return bonus;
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

const _oreCategory = MelvorId('melvorD:Ore');

/// bonusCoalMining: Coal Ore on top of each ore mined, never from essence
/// (Melvor: `Mining.actionRewards`, the Pig + Mole synergy).
ItemStack? _bonusCoal(
  StateUpdateBuilder builder,
  MiningAction action,
  ModifierAccessors modifiers,
) {
  final count = modifiers.bonusCoalMining;
  if (count <= 0 || action.categoryId != _oreCategory) return null;
  return ItemStack(builder.registries.items.byId(smithingCoalId), count: count);
}

/// bonusCoalOnDungeonCompletion: a 1% chance for that much Coal Ore when a
/// dungeon is completed (Melvor: `CombatManager.onDungeonCompletion`). Gives
/// nothing, and draws no randomness, without the modifier.
///
/// Returns false if the coal was lost to a full inventory.
bool rollDungeonCoal(
  StateUpdateBuilder builder,
  ModifierAccessors modifiers,
  Random random,
) {
  final count = modifiers.bonusCoalOnDungeonCompletion;
  if (count <= 0 || !_rollPercent(random, 1)) return true;
  final coal = builder.registries.items.byId(smithingCoalId);
  return builder.addInventory(ItemStack(coal, count: count));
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
