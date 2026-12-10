import 'dart:math';

import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/items.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/thieving.dart';
import 'package:logic/src/modifier_rewards.dart' show skillCurrencyReward;
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/types/drop.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:logic/src/types/statistics.dart';
import 'package:meta/meta.dart';

/// [currency] for a successful pickpocket of [action] after the thieving
/// and currency modifiers for that currency: [amount] plus
/// `flatThievingCurrencyGain`, scaled by `currencyGain`, and never below 1
/// (Melvor: `Thieving.modifyCurrencyReward`).
int thievingCurrencyReward(
  ModifierAccessors modifiers,
  ThievingAction action,
  int amount, {
  required Currency currency,
}) {
  final flat = amount + modifiers.flatThievingCurrencyGain(currency: currency);
  final gain = modifiers.currencyGain(
    skillId: action.skill.id,
    actionId: action.id.localId,
    currency: currency,
  );
  return (flat * (1.0 + gain / 100.0)).round().clamp(1, max(1, flat * 10));
}

/// The percent chance a pickpocket of an NPC in the area gives [drop]
/// (Melvor: `Thieving.areaUniqueChance`): the base chance plus
/// `thievingAreaUniqueChance` points, scaled by its `...Percent`.
double thievingAreaDropPercent(
  ThievingAreaDrop drop,
  ModifierAccessors modifiers,
) =>
    (drop.rate * 100 + modifiers.thievingAreaUniqueChance) *
    (1 + modifiers.thievingAreaUniqueChancePercent / 100);

/// The Jester's Hat, which pays GP for each rare item a pickpocket finds.
const jestersHatId = MelvorId('melvorF:Jesters_Hat');

/// GP the worn Jester's Hat pays for finding [item], an area or NPC unique
/// drop of [action] (Thieving.addJesterHatGP): 50% to 300% of the item's GP
/// sale price, rounded down, through [thievingCurrencyReward]. 0 without
/// the hat, or for an item that doesn't sell for GP.
int jesterHatGp(
  StateUpdateBuilder builder,
  ThievingAction action,
  Item item,
  ModifierAccessors modifiers,
  Random random,
) {
  if (item.sellsForCurrency != Currency.gp || item.sellsFor <= 0) return 0;
  if (!builder.state.equipment.hasItemEquipped(jestersHatId)) return 0;
  final percent = 50 + random.nextInt(251);
  final base = item.sellsFor * percent ~/ 100;
  if (base <= 0) return 0;
  return thievingCurrencyReward(modifiers, action, base, currency: Currency.gp);
}

/// How the Leprechaun synergies shape one successful pickpocket
/// (Thieving.actionRewards, thieving2.js).
///
/// - Abyssal Leprechaun + Devil rolls `ABYSSAL_LEPRECHAUN_DEVIL_TABLE`: 50%
///   double Abyssal Pieces, 35% four times the items, 15% neither Abyssal
///   Pieces nor items. It takes the place of Leprechaun + Devil.
/// - Leprechaun + Devil rolls `LEPRECHAUN_DEVIL_TABLE`: 50% double gold,
///   35% four times the items, 15% neither gold nor items.
/// - Ent + Leprechaun on the Lumberjack: no gold, but that many Bird Nests.
/// - Octopus + Leprechaun on the Fisherman: +2 base quantity on every item
///   (its interval penalty is in `GlobalState.intervalWithModifiers`).
@immutable
class PickpocketRewards {
  const PickpocketRewards({
    this.givesGold = true,
    this.goldMultiplier = 1,
    this.givesAbyssalPieces = true,
    this.abyssalPiecesMultiplier = 1,
    this.givesItems = true,
    this.itemMultiplier = 1,
    this.baseQuantityBonus = 0,
    this.birdNests = 0,
  });

  /// Rolls the synergies in [modifiers] for pickpocketing [action]. Draws
  /// from [random] only with a Devil synergy active.
  factory PickpocketRewards.roll(
    ModifierAccessors modifiers,
    ThievingAction action,
    Random random,
  ) {
    var givesGold = true;
    var goldMultiplier = 1;
    var givesAbyssalPieces = true;
    var abyssalPiecesMultiplier = 1;
    var givesItems = true;
    var itemMultiplier = 1;
    final abyssalDevil = modifiers.summoningSynergyAbyssalLeprechaunDevil > 0;
    if (abyssalDevil || modifiers.summoningSynergyLeprechaunDevil > 0) {
      // Both tables weigh 50 / 35 / 15.
      final roll = random.nextInt(100);
      if (roll < 50) {
        if (abyssalDevil) {
          abyssalPiecesMultiplier = 2;
        } else {
          goldMultiplier = 2;
        }
      } else if (roll < 85) {
        itemMultiplier = 4;
      } else {
        givesItems = false;
        if (abyssalDevil) {
          givesAbyssalPieces = false;
        } else {
          givesGold = false;
        }
      }
    }
    final id = action.id.localId;
    final nests = id == lumberjackNpcId
        ? modifiers.summoningSynergyEntLeprechaun
        : 0;
    if (nests > 0) givesGold = false;
    final fisherman =
        id == fishermanNpcId && modifiers.summoningSynergyOctopusLeprechaun > 0;
    return PickpocketRewards(
      givesGold: givesGold,
      goldMultiplier: goldMultiplier,
      givesAbyssalPieces: givesAbyssalPieces,
      abyssalPiecesMultiplier: abyssalPiecesMultiplier,
      givesItems: givesItems,
      itemMultiplier: itemMultiplier,
      baseQuantityBonus: fisherman ? 2 : 0,
      birdNests: nests,
    );
  }

  /// No synergy at work.
  static const plain = PickpocketRewards();

  final bool givesGold;
  final int goldMultiplier;
  final bool givesAbyssalPieces;
  final int abyssalPiecesMultiplier;

  /// What the NPC's [currency] drop is multiplied by: 0 when it isn't
  /// given at all.
  int currencyMultiplier(Currency currency) => switch (currency) {
    Currency.gp => givesGold ? goldMultiplier : 0,
    Currency.abyssalPieces => givesAbyssalPieces ? abyssalPiecesMultiplier : 0,
    _ => 1,
  };

  /// Whether the NPC's drops (common, area, NPC unique and general rares)
  /// roll at all.
  final bool givesItems;

  /// Multiplies each of those drops' quantity.
  final int itemMultiplier;

  /// Added to each of those drops' quantity before [itemMultiplier].
  final int baseQuantityBonus;

  /// Bird Nests given on top (Ent + Leprechaun).
  final int birdNests;

  /// Whether the NPC's drops come as they are.
  bool get leavesItems =>
      givesItems && itemMultiplier == 1 && baseQuantityBonus == 0;

  /// [stack], one of the NPC's drops, with the bonus and multiplier.
  ItemStack apply(ItemStack stack) {
    if (baseQuantityBonus == 0 && itemMultiplier == 1) return stack;
    return ItemStack(
      stack.item,
      count: (stack.count + baseQuantityBonus) * itemMultiplier,
    );
  }
}

/// What an NPC's common drop turns into once the thieving modifiers act on it.
class ThievingLootResult {
  const ThievingLootResult({this.item, this.allAdded = true});

  /// The common drop still to be added to the inventory, or null if it was
  /// sold on the spot.
  final ItemStack? item;

  /// False if a bonus item was lost to a full inventory.
  final bool allAdded;
}

/// Whether [applyThievingLoot] leaves every one of [items], an NPC's common
/// drops, as it is: none is sold, none changes count, and no bonus item
/// rolls for [action].
bool thievingLootIsPlain(
  ThievingAction action,
  Iterable<Item> items,
  ModifierAccessors modifiers,
) {
  final id = action.id.localId;
  return items.every(
        (item) =>
            modifiers.thievingAutoSellPrice(currency: item.sellsForCurrency) <=
            0,
      ) &&
      modifiers.flatAdditionalThievingCommonDropQuantity == 0 &&
      (id != blightedTreantNpcId ||
          modifiers.flatDrakeNestsFromThievingTreant <= 0) &&
      (id != minerNpcId || modifiers.thievingMinerRandomBarChance <= 0) &&
      (id != farmerNpcId || modifiers.thievingFarmerHerbSackChance <= 0) &&
      (action.area.id != witheringRuinsAreaId ||
          modifiers.randomBarThievingWitheringRuinsChance <= 0);
}

/// Applies the modifiers that act on an NPC's common drop [stack]
/// (Melvor: `Thieving.actionRewards`):
///
/// - `thievingAutoSellPrice` sells the drop for that many times its sell price
///   in its sale currency, after the skill's currency modifiers, instead of
///   giving the item.
/// - Otherwise `flatAdditionalThievingCommonDropQuantity` adds to its count.
/// - `thievingMinerRandomBarChance` adds a random bar to the Miner's drop.
/// - `thievingFarmerHerbSackChance` adds a Herb Sack to Bob the Farmer's drop.
/// - `flatDrakeNestsFromThievingTreant` adds to a Shadow Drake Nest from the
///   Blighted Treant.
/// - `randomBarThievingWitheringRuinsChance` adds a random abyssal bar to a
///   drop in the Withering Ruins.
///
/// Each roll only consumes randomness when its chance applies, so a run
/// without the modifiers keeps its random sequence.
ThievingLootResult applyThievingLoot(
  StateUpdateBuilder builder,
  ThievingAction action,
  ItemStack stack,
  ModifierAccessors modifiers,
  Random random,
) {
  final registries = builder.registries;
  var allAdded = true;
  void give(ItemStack bonus) {
    if (!builder.addInventory(bonus)) allAdded = false;
  }

  final id = action.id.localId;
  var dropped = stack;
  final drakeNests = modifiers.flatDrakeNestsFromThievingTreant;
  if (drakeNests > 0 &&
      id == blightedTreantNpcId &&
      stack.item.id == shadowDrakeNestItemId) {
    dropped = ItemStack(stack.item, count: stack.count + drakeNests);
  }
  ItemStack? item = dropped;
  // Asked for, and paid in, the drop's own sale currency.
  final currency = stack.item.sellsForCurrency;
  final autoSell = modifiers.thievingAutoSellPrice(currency: currency);
  if (autoSell > 0) {
    final amount = skillCurrencyReward(
      modifiers,
      action,
      stack.item.sellsFor * autoSell,
      currency: currency,
    );
    builder.addCurrency(currency, amount);
    if (currency == Currency.gp) {
      builder.stats.addSkill(action.skill, SkillStat.gpEarned, amount);
    }
    item = null;
  } else {
    final extra = modifiers.flatAdditionalThievingCommonDropQuantity;
    if (extra != 0) {
      item = ItemStack(dropped.item, count: max(1, dropped.count + extra));
    }
  }

  if (id == minerNpcId &&
      _rollPercent(random, modifiers.thievingMinerRandomBarChance)) {
    final bars = registries.smithing.bars;
    give(
      ItemStack(
        registries.items.byId(bars[random.nextInt(bars.length)]),
        count: 1,
      ),
    );
  }
  if (id == farmerNpcId &&
      _rollPercent(random, modifiers.thievingFarmerHerbSackChance)) {
    give(ItemStack(registries.items.byId(herbSackItemId), count: 1));
  }
  final abyssalBars = registries.smithing.abyssalBars;
  if (action.area.id == witheringRuinsAreaId &&
      abyssalBars.isNotEmpty &&
      _rollPercent(random, modifiers.randomBarThievingWitheringRuinsChance)) {
    give(
      ItemStack(
        registries.items.byId(abyssalBars[random.nextInt(abyssalBars.length)]),
        count: 1,
      ),
    );
  }
  return ThievingLootResult(item: item, allAdded: allAdded);
}

bool _rollPercent(Random random, num percent) =>
    percent > 0 && random.nextDouble() * 100 < percent;
