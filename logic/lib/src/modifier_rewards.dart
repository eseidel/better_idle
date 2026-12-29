import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/modifier_items.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/types/drop.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/modifier_names.dart';

/// Rolls the extra items skill modifiers hand out on top of an action's own
/// drops, and adds them to the inventory.
///
/// Each roll only consumes randomness when its chance is positive, so a run
/// without the modifier keeps its random sequence.
///
/// [primaryQuantity] is how many of its product the action gave.
///
/// Returns false if any item was lost to a full inventory.
bool rollModifierRewards(
  StateUpdateBuilder builder,
  SkillAction action,
  ModifierAccessors modifiers,
  Random random, {
  int primaryQuantity = 1,
}) {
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
  final registries = builder.registries;
  final skillId = action.skill.id;
  final intervalSeconds = builder.state.displayDurationSeconds(action);
  for (final (item, percent) in namedItemChances(
    registries,
    action,
    modifiers,
    intervalSeconds: intervalSeconds,
  )) {
    if (_rollPercent(random, percent)) give(ItemStack(item, count: 1));
  }
  flatNamedItems(registries, action, modifiers).forEach(give);

  // Into the Abyss's random tables, each asked with the action's full scope
  // (realm, category and subcategories): an abyssal gem, whose chance gains
  // a per-second part scaled by the action's interval, a fragment and a
  // firemaking oil (Melvor: `rollForAdditionalItems`).
  num scoped(String name) => modifiers.actionModifier(
    name,
    skillId: skillId,
    actionId: action.id.localId,
    categoryId: action.categoryId,
  );
  final drops = builder.registries.drops;
  give(
    _rollTable(
      builder,
      drops.randomAbyssalGems,
      scoped('additionalRandomAbyssalGemChance') +
          scoped('additionalRandomAbyssalGemChancePerInterval') *
              intervalSeconds,
      random,
    ),
  );
  give(
    _rollTable(
      builder,
      drops.randomFragments,
      scoped('additionalRandomFragmentChance'),
      random,
    ),
  );
  give(
    _rollTable(
      builder,
      drops.randomFiremakingOils,
      scoped('additionalRandomFiremakingOilChance'),
      random,
    ),
  );

  if (action is HerbloreAction) {
    if (_pick(registries, herblorePotionRoll(action, modifiers), random)
        case final potion?) {
      give(ItemStack(potion.item, count: primaryQuantity));
    }
  }

  if (action is RunecraftingAction) {
    _bonusRunes(builder, action, modifiers, random).forEach(give);
  }

  if (action is WoodcuttingTree) {
    give(woodcuttingArrowShafts(builder, action, modifiers, random));
  }

  if (action is MiningAction) {
    give(_rockAbyssalGem(builder, action, modifiers, random));
    if (miningBarOdds(registries, action, modifiers) case (
      final bar,
      final percent,
    ) when _rollPercent(random, percent)) {
      give(ItemStack(bar, count: 1));
    }
    give(bonusCoal(registries, action, modifiers));
  }

  if (action is FishingAction) {
    give(
      _pick(
        registries,
        sameAreaFishRoll(registries, action, modifiers),
        random,
      ),
    );
  }

  return allAdded;
}

/// additionalRandomSkillItemChance and its per-second form: each item the
/// modifiers name for [action]'s skill, with its percent chance per
/// completion. An item's flat chance and its per-second chance, scaled by
/// [intervalSeconds], add up to one roll.
List<(Item, num)> namedItemChances(
  Registries registries,
  SkillAction action,
  ModifierAccessors modifiers, {
  required double intervalSeconds,
}) {
  final skillId = action.skill.id;
  final named = registries.drops.modifierItems;
  final itemIds = {
    ...named.itemsFor(additionalRandomSkillItemChanceName, skillId),
    ...named.itemsFor(additionalRandomSkillItemChancePerIntervalName, skillId),
  };
  return [
    for (final itemId in itemIds)
      (
        registries.items.byId(itemId),
        modifiers.additionalRandomSkillItemChance(
              skillId: skillId,
              actionId: action.id.localId,
              itemId: itemId,
            ) +
            modifiers.additionalRandomSkillItemChancePerInterval(
                  skillId: skillId,
                  itemId: itemId,
                ) *
                intervalSeconds,
      ),
  ];
}

/// flatAdditionalSkillItem: the items every completion of [action] gives,
/// as the modifiers name them for its skill.
List<ItemStack> flatNamedItems(
  Registries registries,
  SkillAction action,
  ModifierAccessors modifiers,
) {
  final skillId = action.skill.id;
  return [
    for (final itemId in registries.drops.modifierItems.itemsFor(
      flatAdditionalSkillItemName,
      skillId,
    ))
      if (modifiers.flatAdditionalSkillItem(
            skillId: skillId,
            actionId: action.id.localId,
            itemId: itemId,
          )
          case final count when count > 0)
        ItemStack(registries.items.byId(itemId), count: count),
  ];
}

const _standardRunes = MelvorId('melvorF:StandardRunes');
const _combinationRunes = MelvorId('melvorF:CombinationRunes');

/// A roll for a bonus item: with `percent` chance, `count` of an item picked
/// uniformly from `items`.
typedef PickRoll = ({num percent, int count, List<MelvorId> items});

/// Rolls [roll]: the chance, then which item.
ItemStack? _pick(Registries registries, PickRoll roll, Random random) {
  if (!_rollPercent(random, roll.percent)) return null;
  final itemId = roll.items[random.nextInt(roll.items.length)];
  return ItemStack(registries.items.byId(itemId), count: roll.count);
}

/// randomHerblorePotionChance: a chance for a random tier of the recipe's
/// potion, as many as the brew gave (Melvor: `Herblore.actionRewards` adds
/// the main brew's `potionQuantity`). The count here is per potion brewed.
PickRoll herblorePotionRoll(
  HerbloreAction action,
  ModifierAccessors modifiers,
) => (
  percent: modifiers.actionModifier(
    'randomHerblorePotionChance',
    skillId: action.skill.id,
    actionId: action.id.localId,
    categoryId: action.categoryId,
  ),
  count: 1,
  items: action.potionIds,
);

/// elementalRuneChance: crafting standard or combination runes gives, with
/// that chance, elementalRuneQuantity (at least 1) of a random elemental
/// rune, and, if giveRandomComboRunesRunecrafting is set, a second roll of the
/// same chance gives that many of a random combination rune
/// (Melvor: `Runecrafting.actionRewards`).
List<PickRoll> bonusRuneRolls(
  Registries registries,
  RunecraftingAction action,
  ModifierAccessors modifiers,
) {
  final chance = modifiers.elementalRuneChance;
  if (chance <= 0 ||
      (action.categoryId != _standardRunes &&
          action.categoryId != _combinationRunes)) {
    return const [];
  }
  final runecrafting = registries.runecrafting;
  final count = max(1, modifiers.elementalRuneQuantity);
  return [
    if (runecrafting.elementalRunes.isNotEmpty)
      (percent: chance, count: count, items: runecrafting.elementalRunes),
    if (modifiers.giveRandomComboRunesRunecrafting > 0 &&
        runecrafting.comboRunes.isNotEmpty)
      (percent: chance, count: count, items: runecrafting.comboRunes),
  ];
}

/// One item from [table] with a [chance] in percent, or null when the
/// expansion that has the table isn't loaded or the roll fails.
ItemStack? _rollTable(
  StateUpdateBuilder builder,
  DropTable? table,
  num chance,
  Random random,
) {
  if (table == null || !_rollPercent(random, chance)) return null;
  return table.roll(builder.registries.items, random);
}

/// An abyssal rock's own abyssal gem: its chance plus the abyssalGemChance
/// modifier's points, and additionalAbyssalGemChance for a second gem
/// (Melvor: `Mining.getRockAbyssalGemChance`, `addRandomAbyssalGemReward`).
/// Not doubled.
ItemStack? _rockAbyssalGem(
  StateUpdateBuilder builder,
  MiningAction action,
  ModifierAccessors modifiers,
  Random random,
) {
  final base = action.abyssalGemChancePercent;
  final table = builder.registries.drops.randomAbyssalGems;
  if (base == null || table == null) return null;
  if (!_rollPercent(random, base + modifiers.abyssalGemChance)) return null;
  final count = _rollPercent(random, modifiers.additionalAbyssalGemChance)
      ? 2
      : 1;
  final gem = table.roll(builder.registries.items, random);
  return ItemStack(gem.item, count: count);
}

List<ItemStack> _bonusRunes(
  StateUpdateBuilder builder,
  RunecraftingAction action,
  ModifierAccessors modifiers,
  Random random,
) => [
  for (final roll in bonusRuneRolls(builder.registries, action, modifiers))
    ?_pick(builder.registries, roll, random),
];

/// miningBarChance: the bar smelted from [action]'s ore and the percent
/// chance a swing gives one, or null for an ore no bar is made from
/// (Melvor: the Mole + Salamander synergy in `Mining.actionRewards`).
(Item, num)? miningBarOdds(
  Registries registries,
  MiningAction action,
  ModifierAccessors modifiers,
) {
  final barId = registries.smithing.barForOre(action.productId);
  if (barId == null) return null;
  return (registries.items.byId(barId), modifiers.miningBarChance);
}

/// fletchingItemToCurrencyChance: a chance for a fletched [product] to be
/// sold on the spot for 150% of its sale price, in its sale currency and
/// after the skill's currency modifiers, instead of being added (Melvor:
/// `Fletching.actionRewards`). The chance is asked for the product's sale
/// currency.
///
/// Returns the currency to pay, or null if the product is kept.
CurrencyStack? fletchingSaleCurrency(
  ModifierAccessors modifiers,
  FletchingAction action,
  ItemStack product,
  Random random,
) {
  final chance = fletchingSaleChance(modifiers, product.item);
  if (!_rollPercent(random, chance)) {
    return null;
  }
  return fletchingSalePrice(modifiers, action, product);
}

/// The percent chance a fletched [product] is sold on the spot (see
/// [fletchingSaleCurrency]).
num fletchingSaleChance(ModifierAccessors modifiers, Item product) =>
    modifiers.fletchingItemToCurrencyChance(currency: product.sellsForCurrency);

/// What selling a fletched [product] on the spot pays (see
/// [fletchingSaleCurrency]).
CurrencyStack fletchingSalePrice(
  ModifierAccessors modifiers,
  FletchingAction action,
  ItemStack product,
) {
  final currency = product.item.sellsForCurrency;
  final base = product.item.sellsFor * product.count * 1.5;
  return CurrencyStack(
    currency,
    base > 0
        ? skillCurrencyReward(modifiers, action, base, currency: currency)
        : 0,
  );
}

/// The percent chance a completion of [action] pays part of [product]'s
/// sale price, and that part (see [rollProductCurrency]).
(num, double) _productCurrencyOdds(
  ModifierAccessors modifiers,
  SkillAction action,
  Item product,
) {
  final currency = product.sellsForCurrency;
  return switch (action) {
    CraftingAction() => (
      modifiers.crafting30CurrencyGainChance(currency: currency),
      0.3,
    ),
    FishingAction() => (
      modifiers.fishingCurrencyGainChance(currency: currency),
      1.0,
    ),
    _ => (0, 0.0),
  };
}

/// The percent chance a completion of [action] pays part of [product]'s
/// sale price, and what it pays then (see [rollProductCurrency]); null if
/// it never does.
(num percent, CurrencyStack paid)? productCurrencyOdds(
  ModifierAccessors modifiers,
  SkillAction action,
  Item product,
) {
  final (chance, share) = _productCurrencyOdds(modifiers, action, product);
  if (chance <= 0) return null;
  final currency = product.sellsForCurrency;
  return (
    chance,
    CurrencyStack(
      currency,
      skillCurrencyReward(
        modifiers,
        action,
        product.sellsFor * share,
        currency: currency,
      ),
    ),
  );
}

/// The currency a completion of [action] may pay on top of its [product],
/// in the product's sale currency and after the skill's currency
/// modifiers, each chance asked for that currency:
///
/// - `crafting30CurrencyGainChance`: 30% of a crafted item's sale price
///   (Melvor: `Crafting.actionRewards`).
/// - `fishingCurrencyGainChance`: a caught fish's sale price (Melvor:
///   `Fishing.actionRewards`).
///
/// Either is one item's price, whatever the quantity. Returns null when
/// nothing is paid; rolls only when the chance is positive.
CurrencyStack? rollProductCurrency(
  ModifierAccessors modifiers,
  SkillAction action,
  Item product,
  Random random,
) {
  final odds = productCurrencyOdds(modifiers, action, product);
  if (odds == null || !_rollPercent(random, odds.$1)) return null;
  return odds.$2;
}

/// currencyGainBasedOnProduct: that percent of one [product]'s sale price,
/// rounded down, in its sale currency and after the skill's currency
/// modifiers, whatever the quantity made (Melvor:
/// `Skill.addCurrencyFromPrimaryProductGain`). The modifier is asked with
/// the action's full scope and the product's currency. Returns null when
/// nothing is paid.
CurrencyStack? productBasedCurrency(
  ModifierAccessors modifiers,
  SkillAction action,
  Item product,
) {
  final currency = product.sellsForCurrency;
  final percent = modifiers.actionModifier(
    'currencyGainBasedOnProduct',
    skillId: action.skill.id,
    actionId: action.id.localId,
    categoryId: action.categoryId,
    currency: currency,
  );
  if (percent <= 0) return null;
  final amount = skillCurrencyReward(
    modifiers,
    action,
    (product.sellsFor * percent / 100).floor(),
    currency: currency,
  );
  return amount > 0 ? CurrencyStack(currency, amount) : null;
}

/// [amount] of [currency] earned by [action] after the skill's currency
/// modifiers: raised by `currencyGain`, rounded down, then `flatCurrencyGain`
/// added, never below 0 (Melvor: `Skill.modifyCurrencyReward`).
int skillCurrencyReward(
  ModifierAccessors modifiers,
  SkillAction action,
  num amount, {
  required Currency currency,
}) {
  final gain = modifiers.currencyGain(
    skillId: action.skill.id,
    actionId: action.id.localId,
    currency: currency,
  );
  final reward =
      (amount * (1 + gain / 100)).floor() +
      modifiers.flatCurrencyGain(currency: currency);
  return max(reward, 0);
}

/// The currency burning [action]'s log earns (Melvor:
/// `Firemaking.actionRewards`): `firemakingLogCurrencyGain` percent of the
/// log's sale price, in its sale currency, then the skill's currency
/// modifiers.
CurrencyStack firemakingLogCurrency(
  ModifierAccessors modifiers,
  FiremakingAction action,
  Item log,
) {
  final currency = log.sellsForCurrency;
  final base =
      log.sellsFor *
      modifiers.firemakingLogCurrencyGain(currency: currency) /
      100;
  return CurrencyStack(
    currency,
    skillCurrencyReward(modifiers, action, base, currency: currency),
  );
}

/// additionalSameAreaFishChance: a chance for one more fish, picked at
/// random from the fishing area's fish (Melvor: `Fishing.actionRewards`).
PickRoll sameAreaFishRoll(
  Registries registries,
  FishingAction action,
  ModifierAccessors modifiers,
) {
  final fish = [
    for (final id in action.area.fishIDs)
      if (registries.fishing.byId(id) case final fish?) fish.productId,
  ];
  return (
    percent: fish.isEmpty ? 0 : modifiers.additionalSameAreaFishChance,
    count: 1,
    items: fish,
  );
}

/// woodcuttingArrowShaftChance: a chance for the Arrow Shafts a fletcher
/// makes from the tree's logs, in the amount one fletch of those logs gives
/// (Melvor: `Woodcutting.addArrowShaftReward`, a synergy). Not doubled.
ItemStack? woodcuttingArrowShafts(
  StateUpdateBuilder builder,
  WoodcuttingTree tree,
  ModifierAccessors modifiers,
  Random random,
) {
  if (!_rollPercent(random, modifiers.woodcuttingArrowShaftChance)) return null;
  final shafts = builder.registries.fletching.arrowShaftsFromLog(
    tree.productId,
  );
  if (shafts == null) return null;
  return ItemStack(builder.registries.items.byId(shafts.$1), count: shafts.$2);
}

const _oreCategory = MelvorId('melvorD:Ore');

/// bonusCoalMining: Coal Ore on top of each ore mined, never from essence
/// (Melvor: `Mining.actionRewards`, the Pig + Mole synergy).
ItemStack? bonusCoal(
  Registries registries,
  MiningAction action,
  ModifierAccessors modifiers,
) {
  final count = modifiers.bonusCoalMining;
  if (count <= 0 || action.categoryId != _oreCategory) return null;
  return ItemStack(registries.items.byId(smithingCoalId), count: count);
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

/// noCombatDropChance (Ring of Deception): whether a kill or a completion
/// gives no items this time. Its currency is still paid (Melvor:
/// `CombatManager.rewardForEnemyDeath`, `increaseDungeonProgress`,
/// `increaseStrongholdProgress`). Draws nothing without the modifier.
bool rollNoCombatDrops(ModifierAccessors modifiers, Random random) =>
    _rollPercent(random, modifiers.noCombatDropChance);

/// The quantity of a monster's [bones] drop before loot doubling:
/// doubleBoneDrops doubles real bones, and doubleSoulDrops doubles a soul
/// that many times (Melvor: `CombatManager.dropEnemyBones`).
int boneDropQuantity(Item bones, int quantity, ModifierAccessors modifiers) {
  if (bones.isBone && modifiers.doubleBoneDrops > 0) return quantity * 2;
  if (bones.isSoul && modifiers.doubleSoulDrops > 0) {
    return quantity * pow(2, modifiers.doubleSoulDrops).toInt();
  }
  return quantity;
}

/// The percent chance a monster's [bones] drop is doubled: combat loot
/// doubling, plus doubleSoulDropChance for a soul (Melvor:
/// `CombatManager.dropEnemyBones`).
num boneDropDoublingPercent(
  Item bones,
  num lootDoublingPercent,
  ModifierAccessors modifiers,
) => bones.isSoul
    ? lootDoublingPercent + modifiers.doubleSoulDropChance
    : lootDoublingPercent;

/// Rolls a chance given in percent. Skips the random draw when it is not
/// positive.
bool _rollPercent(Random random, num percent) =>
    percent > 0 && random.nextDouble() * 100 < percent;

const _birdNest = MelvorId('melvorD:Bird_Nest');
const _shadowDrakeNest = MelvorId('melvorItA:Shadow_Drake_Nest');

/// woodcuttingJewelryChance: a chance for a bird nest dropped while
/// woodcutting to be a random ring or necklace instead, in the same quantity
/// (Melvor: `Woodcutting.actionRewards`, the Ent + Monkey synergy).
/// A Shadow Drake Nest does the same with woodcuttingDrakeNestJewelryChance.
///
/// Returns [stack] unchanged for any other drop.
ItemStack applyNestJewelry(
  StateUpdateBuilder builder,
  ItemStack stack,
  ModifierAccessors modifiers,
  Random random,
) {
  final chance = switch (stack.item.id) {
    _birdNest => modifiers.woodcuttingJewelryChance,
    _shadowDrakeNest => modifiers.woodcuttingDrakeNestJewelryChance,
    _ => 0,
  };
  final jewelry = builder.registries.drops.randomJewelry;
  if (jewelry == null) return stack;
  if (!_rollPercent(random, chance)) return stack;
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

/// The modifiers on how much of an action's primary product it gives, read
/// once per completion (Melvor: `Skill.modifyPrimaryProductQuantity`).
///
/// The quantity is built in two steps around doubling: [beforeDoubling]
/// (base quantity, the random flat addition, the percentage change) and
/// [afterDoubling] (additions that doubling does not touch).
class PrimaryQuantityModifiers {
  /// Reads the modifiers for [action] from [modifiers].
  ///
  /// [extraAdditionalChances] are further `(quantity, percent)` chances to add
  /// to the product after doubling, for a source the action's own modifiers
  /// do not cover (a perfect cook's `additionalPerfectItemChance`).
  PrimaryQuantityModifiers(
    ModifierAccessors modifiers,
    SkillAction action, {
    List<(int, num)> extraAdditionalChances = const [],
  }) : _flatBaseChance = _read(
         modifiers,
         'flatBasePrimaryProductQuantityChance',
         action,
       ),
       _basePercent = _read(modifiers, 'basePrimaryProductQuantity', action),
       _flatAdditional = max(
         0,
         _read(modifiers, 'flatAdditionalPrimaryProductQuantity', action),
       ),
       _additionalChances = [
         (1, _read(modifiers, 'additionalPrimaryProductChance', action)),
         (2, _read(modifiers, 'additional2PrimaryProductChance', action)),
         (3, _read(modifiers, 'additional3PrimaryProductChance', action)),
         (5, _read(modifiers, 'additional5PrimaryProductChance', action)),
         (8, _read(modifiers, 'additional8PrimaryProductChance', action)),
         ...extraAdditionalChances,
       ];

  // The typed accessors only take the scope fields the base game uses, so
  // one an expansion scopes by category or action would be missed.
  static num _read(
    ModifierAccessors modifiers,
    String name,
    SkillAction action,
  ) => modifiers.actionModifier(
    name,
    skillId: action.skill.id,
    actionId: action.id.localId,
    categoryId: action.categoryId,
  );

  final num _flatBaseChance;
  final num _basePercent;
  final num _flatAdditional;
  final List<(int, num)> _additionalChances;

  /// [quantity] with the base quantity changes applied, before doubling.
  int beforeDoubling(int quantity, Random random) {
    var result = quantity;
    if (_rollPercent(random, _flatBaseChance)) result++;
    if (_basePercent != 0) {
      result = (result * (1 + _basePercent / 100)).floor();
    }
    return result;
  }

  /// [quantity], already doubled, with the additions doubling skips.
  int afterDoubling(int quantity, Random random) {
    var result = quantity + _flatAdditional.toInt();
    for (final (extra, chance) in _additionalChances) {
      if (_rollPercent(random, chance)) result += extra;
    }
    return result;
  }
}

/// flatBaseRandomProductQuantity: more of a random product (a bird nest, a
/// stardust) per drop, for the skill and item the modifier names. A random
/// product is at least one (Melvor: `getRandomProductInfo`).
int randomProductQuantity(
  ModifierAccessors modifiers,
  SkillAction action,
  ItemStack stack,
) {
  final bonus = modifiers.flatBaseRandomProductQuantity(
    skillId: action.skill.id,
    itemId: stack.item.id,
  );
  return max(1, stack.count + bonus);
}

/// additionalItemBasedOnPrimaryQuantityChance: for each item the modifier
/// names, a chance to get as many of it as the action produced of its primary
/// product (Melvor: `Woodcutting.actionRewards`, the Magic tree's stardust).
///
/// Returns false if any item was lost to a full inventory.
bool rollItemsBasedOnPrimaryQuantity(
  StateUpdateBuilder builder,
  SkillAction action,
  ModifierAccessors modifiers,
  Random random,
  int primaryQuantity,
) {
  if (primaryQuantity <= 0) return true;
  var allAdded = true;
  final skillId = action.skill.id;
  final items = builder.registries.items;
  for (final itemId in builder.registries.drops.modifierItems.itemsFor(
    additionalItemBasedOnPrimaryQuantityChanceName,
    skillId,
  )) {
    final chance = modifiers.additionalItemBasedOnPrimaryQuantityChance(
      skillId: skillId,
      actionId: action.id.localId,
      itemId: itemId,
    );
    if (_rollPercent(random, chance) &&
        !builder.addInventory(
          ItemStack(items.byId(itemId), count: primaryQuantity),
        )) {
      allAdded = false;
    }
  }
  return allAdded;
}
