import 'dart:math';

import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/thieving.dart';
import 'package:logic/src/modifier_rewards.dart' show skillCurrencyReward;
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:logic/src/types/statistics.dart';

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

/// What an NPC's common drop turns into once the thieving modifiers act on it.
class ThievingLootResult {
  const ThievingLootResult({this.item, this.allAdded = true});

  /// The common drop still to be added to the inventory, or null if it was
  /// sold on the spot.
  final ItemStack? item;

  /// False if a bonus item was lost to a full inventory.
  final bool allAdded;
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

  ItemStack? item = stack;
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
      item = ItemStack(stack.item, count: max(1, stack.count + extra));
    }
  }

  final id = action.id.localId;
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
  return ThievingLootResult(item: item, allAdded: allAdded);
}

bool _rollPercent(Random random, num percent) =>
    percent > 0 && random.nextDouble() * 100 < percent;
