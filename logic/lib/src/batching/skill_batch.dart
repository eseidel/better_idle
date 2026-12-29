import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/batching/passive_cooking_batch.dart';
import 'package:logic/src/batching/sampler.dart';
import 'package:logic/src/data/modifier_items.dart';
import 'package:logic/src/modifier_rewards.dart';
import 'package:logic/src/thieving_modifiers.dart';

/// The fewest completions worth resolving as a batch. Below this a stretch
/// is stepped one completion at a time, as it is anyway near every event.
const minBatchCompletions = 16;

/// Modifiers a batched completion may read that the batch does not model.
/// Each must be zero, or the completion is stepped.
///
/// The batching tests check that every modifier a stepped completion of each
/// batched skill reads is either here or in [batchedModifiers], so a new one
/// cannot be missed silently.
const zeroOnlyModifiers = {
  'additionalRandomGemChance',
  'additionalItemBasedOnPrimaryQuantityChance',
  'woodcuttingJewelryChance',
  'woodcuttingDrakeNestJewelryChance',
  'additionalRandomAbyssalGemChance',
  'additionalRandomAbyssalGemChancePerInterval',
  'additionalRandomFragmentChance',
  'additionalRandomFiremakingOilChance',
  'summoningSynergy_4_5',
};

/// Modifiers a batched completion reads that the batch models.
const batchedModifiers = {
  // Doubling and quantities.
  'skillItemDoublingChance',
  'globalItemDoublingChance',
  'doubleItemsSkill',
  'bypassDoubleItemsSkill',
  'halveWoodcuttingDoubleChance',
  'fishingMasteryDoublingChance',
  'flatBasePrimaryProductQuantity',
  'flatBasePrimaryProductQuantityChance',
  'basePrimaryProductQuantity',
  'flatAdditionalPrimaryProductQuantity',
  'additionalPrimaryProductChance',
  'additional2PrimaryProductChance',
  'additional3PrimaryProductChance',
  'additional5PrimaryProductChance',
  'additional8PrimaryProductChance',
  // Other drops.
  'additionalRandomSkillItemChance',
  'additionalRandomSkillItemChancePerInterval',
  'flatAdditionalSkillItem',
  'offItemChance',
  'randomProductChance',
  'flatBaseRandomProductQuantity',
  'flatMasteryTokens',
  'allowSignetDrops',
  'skillPetLocationChance',
  // A share of the product's sale price, asked in its sale currency.
  'crafting30CurrencyGainChance',
  'fishingCurrencyGainChance',
  'currencyGainBasedOnProduct',
  'fletchingItemToCurrencyChance',
  // Refused while positive, for an urn.
  'craftingEnchantedUrnChance',
  'woodcuttingArrowShaftChance',
  'elementalRuneChance',
  'elementalRuneQuantity',
  'giveRandomComboRunesRunecrafting',
  'fishingCookedChance',
  'cannotFishJunk',
  'fishingSpecialChance',
  'fishingAdditionalSpecialItemChance',
  'bonusFishingSpecialChance',
  'runecraftingBaseXPForRunes',
  'randomHerblorePotionChance',
  'additionalSameAreaFishChance',
  'meteoriteLocationChance',
  // Currency every completion pays, the same each time.
  'firemakingLogCurrencyGain',
  'currencyGain',
  'flatCurrencyGain',
  // Mining: the rock's HP and damage, gems, gem veins, bars, coal.
  'flatMiningNodeHP',
  'noMiningNodeDamageChance',
  'miningNodeRespawnInterval',
  'miningGemChance',
  'qualitySuperiorGemChance',
  'gemVeinChance',
  'abyssalGemVeinChanceIncrease',
  'miningBarChance',
  'bonusCoalMining',
  // Cooking: burning, perfect cooks, food slots, passive areas.
  'successfulCookChance',
  'cookingSuccessCap',
  'perfectCookChance',
  'additionalPerfectItemChance',
  'flatCoalGainedOnCookingFailure',
  'autoEquipFoodUnlocked',
  'passiveCookingInterval',
  // Thieving: a sure pickpocket's gold, area and NPC drops, sleight of hand.
  'thievingStealth',
  'flatThievingCurrencyGain',
  'minThievingCurrencyGain',
  'thievingAreaUniqueChance',
  'thievingAreaUniqueChancePercent',
  // Thieving, refused while positive: Leprechaun synergies and modifiers
  // that change a common drop.
  'summoningSynergy_Leprechaun_Devil',
  'summoningSynergy_Abyssal_Leprechaun_Devil',
  'summoningSynergy_Ent_Leprechaun',
  'summoningSynergy_Octopus_Leprechaun',
  'thievingAutoSellPrice',
  'flatAdditionalThievingCommonDropQuantity',
  'flatDrakeNestsFromThievingTreant',
  'thievingMinerRandomBarChance',
  'thievingFarmerHerbSackChance',
  'randomBarThievingWitheringRuinsChance',
  // Inputs (effectiveInputs, fixed for the stretch).
  'skillCostReduction',
  'removeSmithingCoalCosts',
  'skillPreservationChance',
  'skillPreservationCap',
  'smithingCoalCost',
  'flatSmithingCoalCost',
  'runecraftingRuneCostReduction',
  'flatSummoningShardCost',
  'flatTier1SummoningShardCost',
  'flatTier2SummoningShardCost',
  'flatTier3SummoningShardCost',
  'nonShardSummoningCostReduction',
  // XP.
  'skillXP',
  'nonCombatSkillXP',
  'abyssalSkillXP',
  'masteryXP',
  'halveMasteryXP',
  'masteryPoolCap',
  'woodcuttingXPAddedAsFiremakingXP',
  'woodcuttingAXPAddedAsFiremakingAXP',
  // Charges.
  'summoningChargePreservationChance',
  'summoningChargePreservationChanceBypass',
  'potionChargePreservationChance',
  'potionCharges',
  'flatPotionCharges',
  'consumablePreservationChance',
  // Interval.
  'skillInterval',
  'flatSkillInterval',
};

/// Whether stretches of [action]'s completions can be batched. The rest step
/// (logic/doc/batching.md): thieving and agility, mining's rocks, alt
/// magic, archaeology.
bool isBatchable(SkillAction action) => switch (action) {
  WoodcuttingTree() ||
  FiremakingAction() ||
  CookingAction() ||
  ThievingAction() ||
  FishingAction() ||
  SmithingAction() ||
  FletchingAction() ||
  CraftingAction() ||
  HerbloreAction() ||
  RunecraftingAction() ||
  SummoningAction() ||
  AstrologyAction() => true,
  MiningAction(:final isVein) => !isVein,
  _ => false,
};

/// Resolves as many completions of [action] as fit in [ticksAvailable] in
/// one step, up to the next event that changes their rates
/// (logic/doc/batching.md). Returns the ticks used, or 0 if the next
/// completion should be stepped instead.
///
/// Only called with the action at the start of a completion. The batch
/// leaves it at the start of the next one, as stepping each completion and
/// restarting would.
Tick batchCompletions(
  StateUpdateBuilder builder,
  SkillAction action,
  Tick ticksAvailable,
  Random random,
) {
  if (!isBatchable(action)) return 0;
  final plan = _BatchPlan.tryCreate(builder, action, ticksAvailable);
  if (plan == null) return 0;
  return plan.apply(builder, Sampler(random));
}

/// One item a completion may give: how often and how many.
class _ItemOdds {
  _ItemOdds(
    this.item, {
    required this.chance,
    required this.count,
    this.doubling = ItemDoubling.none,
  });

  final Item item;

  /// How item doubling treats it.
  final ItemDoubling doubling;

  /// Chance per completion.
  final double chance;

  /// Count each time it drops, before doubling.
  final int count;
}

/// A weighted table a completion rolls on with some chance (fishing junk
/// and specials).
class _TableOdds {
  _TableOdds(this.chance, this.entries, this.items, this.doubling);

  final double chance;

  /// How item doubling treats each draw.
  final ItemDoubling doubling;
  final List<DropTableEntry> entries;

  /// The item of each entry.
  final List<Item> items;
}

/// What a fishing completion catches (`FishingCatchDrop`): the fish (the
/// plan's primary), a junk item or a special item, on one roll.
class _CatchOdds {
  _CatchOdds({
    required this.chances,
    required this.junk,
    required this.special,
    required this.additionalSpecial,
    required this.strengthXp,
  });

  final FishingCatchChances chances;
  final _TableOdds? junk;
  final _TableOdds? special;

  /// fishingAdditionalSpecialItemChance: the chance a special catch brings
  /// one more special item.
  final double additionalSpecial;

  /// The Strength XP of a fish or special catch (Barbarian Fishing),
  /// fractional like the game's.
  final double strengthXp;
}

/// Currency a completion pays, rolled uniformly from [rewards] (a
/// pickpocket's: each roll between the floor and the NPC's maximum, after
/// the modifiers, `Thieving.actionRewards`).
class _CurrencyRoll {
  _CurrencyRoll(this.currency, this.rewards);

  factory _CurrencyRoll.thieving(
    ThievingAction action,
    CurrencyStack drop,
    ModifierAccessors modifiers,
  ) {
    final currency = drop.currency;
    final floor = ThievingAction.currencyFloor(
      drop,
      minPercent: modifiers.minThievingCurrencyGain(currency: currency),
    );
    return _CurrencyRoll(currency, [
      for (var roll = floor; roll <= max(floor, drop.amount); roll++)
        thievingCurrencyReward(modifiers, action, roll, currency: currency),
    ]);
  }

  final Currency currency;

  /// The reward for each roll, all equally likely.
  final List<int> rewards;

  /// The total of [n] rolls.
  int draw(Sampler sampler, int n) {
    if (rewards.length == 1) return n * rewards.single;
    final perRoll = sampler.multinomial(
      n,
      List<double>.filled(rewards.length, 1),
    );
    var total = 0;
    for (var i = 0; i < rewards.length; i++) {
      total += perRoll[i] * rewards[i];
    }
    return total;
  }
}

/// A primary product: always given, with the primary quantity modifiers.
class _PrimaryOdds {
  _PrimaryOdds(this.item, this.count, {this.cooked});

  final Item item;

  /// The count before the quantity modifiers.
  final int count;

  /// The cooked fish fishingCookedChance gives on top, if any.
  final Item? cooked;
}

/// A cook: it succeeds or burns, and a success may be perfect
/// (`completeCookingAction`). Only a success rolls drops.
class _CookOdds {
  _CookOdds({
    required this.success,
    required this.perfect,
    required this.product,
    required this.perfectItem,
    required this.count,
    required this.perfectExtra,
    required this.coal,
    required this.autoEquip,
  });

  /// The chance a cook succeeds rather than burns.
  final double success;

  /// The chance a successful cook is perfect.
  final double perfect;
  final Item product;
  final Item? perfectItem;

  /// The product's count before the quantity modifiers.
  final int count;

  /// additionalPerfectItemChance: one more of a perfect cook.
  final double perfectExtra;

  /// flatCoalGainedOnCookingFailure: coal for each burnt cook.
  final ItemStack? coal;

  /// Whether food the cook makes goes to a food slot holding it.
  final bool autoEquip;
}

/// How the primary quantity modifiers change a primary product
/// (`PrimaryQuantityModifiers`, as odds).
class _PrimaryQuantity {
  _PrimaryQuantity(ModifierAccessors modifiers, SkillAction action)
    : flatBaseChance =
          (_read(modifiers, 'flatBasePrimaryProductQuantityChance', action) /
                  100)
              .clamp(0.0, 1.0),
      basePercent = _read(modifiers, 'basePrimaryProductQuantity', action),
      flatAdditional = max(
        0,
        _read(modifiers, 'flatAdditionalPrimaryProductQuantity', action),
      ).toInt(),
      additionalChances = [
        for (final (amount, name) in const [
          (1, 'additionalPrimaryProductChance'),
          (2, 'additional2PrimaryProductChance'),
          (3, 'additional3PrimaryProductChance'),
          (5, 'additional5PrimaryProductChance'),
          (8, 'additional8PrimaryProductChance'),
        ])
          (amount, (_read(modifiers, name, action) / 100).clamp(0.0, 1.0)),
      ];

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

  final double flatBaseChance;
  final num basePercent;
  final int flatAdditional;
  final List<(int, double)> additionalChances;

  int _base(int count) =>
      basePercent != 0 ? (count * (1 + basePercent / 100)).floor() : count;

  /// The total of [completions] primary stacks of [count], doubled with
  /// [doubling], multiplied by [multiplier] and then doubled, on its own
  /// roll, with [doublingAgain].
  int draw(
    Sampler sampler,
    int completions,
    int count,
    double doubling,
    double doublingAgain, {
    int multiplier = 1,
  }) {
    if (completions == 0) return 0;
    final plusOne = sampler.binomial(completions, flatBaseChance);
    var total = 0;
    for (final (times, base) in [
      (completions - plusOne, _base(count)),
      (plusOne, _base(count + 1)),
    ]) {
      if (times == 0) continue;
      final twice = sampler.binomial(times, doubling);
      for (final (stacks, size) in [
        (times - twice, base * multiplier),
        (twice, 2 * base * multiplier),
      ]) {
        total += size * (stacks + sampler.binomial(stacks, doublingAgain));
      }
    }
    total += flatAdditional * completions;
    for (final (amount, chance) in additionalChances) {
      total += amount * sampler.binomial(completions, chance);
    }
    return total;
  }

  /// The odds of each size one primary stack of [count] can come to, as
  /// [draw] makes it.
  Map<int, double> stackOdds(
    int count,
    double doubling,
    double doublingAgain, {
    int multiplier = 1,
  }) {
    var odds = <int, double>{};
    void add(Map<int, double> into, int size, double p) {
      if (p > 0) into[size] = (into[size] ?? 0) + p;
    }

    for (final (base, p) in [
      (_base(count), 1 - flatBaseChance),
      (_base(count + 1), flatBaseChance),
    ]) {
      for (final (times, q) in [
        (1, (1 - doubling) * (1 - doublingAgain)),
        (2, doubling * (1 - doublingAgain) + (1 - doubling) * doublingAgain),
        (4, doubling * doublingAgain),
      ]) {
        add(odds, base * multiplier * times + flatAdditional, p * q);
      }
    }
    for (final (amount, chance) in additionalChances) {
      if (chance <= 0) continue;
      final next = <int, double>{};
      for (final MapEntry(key: size, value: p) in odds.entries) {
        add(next, size, p * (1 - chance));
        add(next, size + amount, p * chance);
      }
      odds = next;
    }
    return odds;
  }
}

/// What a primary product pays out of its sale price, on top of the item.
class _ProductPayments {
  _ProductPayments({this.fixed, this.byChance, this.sale});

  /// Builds [product]'s payments; [stackOdds] is called only if a fletched
  /// stack can be sold.
  factory _ProductPayments.of(
    ModifierAccessors modifiers,
    SkillAction action,
    Item product,
    Map<int, double> Function() stackOdds,
  ) {
    final saleChance = action is FletchingAction
        ? fletchingSaleChance(modifiers, product) / 100
        : 0.0;
    final odds = productCurrencyOdds(modifiers, action, product);
    return _ProductPayments(
      fixed: productBasedCurrency(modifiers, action, product),
      byChance: odds == null
          ? null
          : ((odds.$1 / 100).clamp(0.0, 1.0), odds.$2),
      sale: saleChance <= 0
          ? null
          : (
              saleChance.clamp(0.0, 1.0),
              [
                for (final MapEntry(key: size, value: p) in stackOdds().entries)
                  (
                    p,
                    fletchingSalePrice(
                      modifiers,
                      action as FletchingAction,
                      ItemStack(product, count: size),
                    ),
                  ),
              ],
            ),
    );
  }

  /// currencyGainBasedOnProduct: paid for every stack.
  final CurrencyStack? fixed;

  /// crafting30CurrencyGainChance or fishingCurrencyGainChance: the chance
  /// a stack pays, and what.
  final (double, CurrencyStack)? byChance;

  /// fletchingItemToCurrencyChance: the chance a stack is sold instead of
  /// kept, and the price of each size it can come to, with its odds.
  final (double, List<(double, CurrencyStack)>)? sale;

  /// Pays for [stacks] stacks and returns how many are sold rather than
  /// kept.
  int pay(StateUpdateBuilder builder, Sampler sampler, int stacks) {
    if (fixed case final paid?) {
      builder.addCurrency(paid.currency, paid.amount * stacks);
    }
    if (byChance case (final chance, final paid)) {
      final times = sampler.binomial(stacks, chance);
      if (times > 0) builder.addCurrency(paid.currency, paid.amount * times);
    }
    final (chance, prices) = sale ?? (0.0, const <(double, CurrencyStack)>[]);
    final sold = chance > 0 ? sampler.binomial(stacks, chance) : 0;
    if (sold == 0) return 0;
    final perSize = sampler.multinomial(sold, [for (final (p, _) in prices) p]);
    for (var i = 0; i < prices.length; i++) {
      final price = prices[i].$2;
      if (perSize[i] > 0) {
        builder.addCurrency(price.currency, price.amount * perSize[i]);
      }
    }
    return sold;
  }
}

/// Called with why a batch was refused, for tests and tools that need to
/// know why a resume steps. Null, and free, in play.
void Function(String reason)? debugOnBatchRefused;

Null _refuse(String reason) {
  debugOnBatchRefused?.call(reason);
  return null;
}

/// The rock a batch of mining swings damages: walks the swings one by one,
/// as cheap integer steps, so HP loss and regen land exactly where stepping
/// puts them.
class _RockPlan {
  _RockPlan({
    required this.rock,
    required this.maxHp,
    required this.noDamagePercent,
    required this.firstTicks,
    required this.interval,
  });

  final MiningAction rock;
  final int maxHp;

  /// noMiningNodeDamageChance: the percent chance a swing does no damage.
  final num noDamagePercent;

  final Tick firstTicks;
  final Tick interval;

  /// Whether the first swing could deplete the rock.
  bool firstSwingCouldDeplete(MiningState state) =>
      maxHp - state.totalHpLost <= 1;

  /// Takes up to [cap] swings, drawing each one's damage, and stops before a
  /// swing that could deplete the rock (that one is stepped). Leaves the
  /// rock's HP and regen timer as stepping would and returns the swings
  /// taken: at least one, as [firstSwingCouldDeplete] was checked.
  ///
  /// Stepping resolves a swing, then heals the rock for the swing's ticks if
  /// it had already lost HP when the swing began (the tick loop's
  /// background regen); a rock damaged from full starts its timer.
  int swing(StateUpdateBuilder builder, int cap, Random random) {
    final state = builder.state.miningState.rockState(rock.id.localId);
    var lost = state.totalHpLost;
    var timer = state.hpRegenTicksRemaining;
    var taken = 0;
    while (taken < cap && maxHp - lost > 1) {
      final lostBefore = lost;
      if (noDamagePercent <= 0 ||
          random.nextDouble() * 100 >= noDamagePercent) {
        if (timer == 0) timer = ticksPer1Hp;
        lost++;
      }
      if (lostBefore > 0) {
        // _applyRegenTicks over the swing's ticks.
        var left = taken == 0 ? firstTicks : interval;
        while (lost > 0 && left >= timer) {
          left -= timer;
          lost--;
          timer = ticksPer1Hp;
        }
        timer = lost > 0 ? timer - left : 0;
      }
      taken++;
    }
    builder
      ..updateMiningState(
        rock.id,
        state.copyWith(totalHpLost: lost, hpRegenTicksRemaining: timer),
      )
      // The ticks the swings took include this regen: the tick loop must
      // not heal the rock again for them.
      ..rockRegenApplied = rock.id;
    return taken;
  }
}

class _BatchPlan {
  _BatchPlan._({
    required this.action,
    required this.firstTicks,
    required this.durations,
    required this.completions,
    required this.primaries,
    required this.payments,
    required this.primaryQuantity,
    required this.cookedChance,
    required this.doubling,
    required this.currencyRolls,
    required this.primaryDoublingAgain,
    required this.itemMultiplier,
    required this.drops,
    required this.tables,
    required this.fishingCatch,
    required this.inputs,
    required this.currencyCosts,
    required this.currencyGains,
    required this.preservation,
    required this.token,
    required this.tokenCount,
    required this.arrowShafts,
    required this.pickRolls,
    required this.meteorite,
    required this.namedItems,
    required this.flatItems,
    required this.rockPlan,
    required this.veinRolls,
    required this.xp,
    required this.firemakingXp,
    required this.firemakingAbyssalXp,
    required this.marks,
    required this.pets,
    required this.cook,
    required this.passive,
    required this.modifiers,
  });

  final SkillAction action;

  /// The ticks of the completion already rolled.
  final Tick firstTicks;

  /// The intervals later completions take, each equally likely; one for a
  /// fixed duration.
  final List<Tick> durations;

  /// Completions until the next rate-changing event or the end of the time.
  final int completions;

  final List<_PrimaryOdds> primaries;

  /// What each of [primaries] pays out of its sale price.
  final List<_ProductPayments> payments;
  final _PrimaryQuantity primaryQuantity;

  /// The chance a catch also gives one cooked fish.
  final double cookedChance;

  /// The chance each dropped stack is doubled.
  final double doubling;

  /// Currency every completion rolls for (a pickpocket's gold).
  final List<_CurrencyRoll> currencyRolls;

  /// The chance a primary stack is doubled again, on Fishing mastery's own
  /// roll.
  final double primaryDoublingAgain;

  /// What primary stacks are multiplied by after the doubling roll
  /// ([SkillAction.itemMultiplier]).
  final int itemMultiplier;

  /// Random products, rare drops and mastery-tiered products, each doubled
  /// independently.
  final List<_ItemOdds> drops;
  final List<_TableOdds> tables;

  /// What each fishing completion catches, or null for any other skill.
  final _CatchOdds? fishingCatch;

  /// Items and currencies one unpreserved completion spends.
  final Map<Item, int> inputs;
  final List<CurrencyStack> currencyCosts;

  /// Currency every completion pays (Firemaking's share of the log's price).
  final List<CurrencyStack> currencyGains;
  final double preservation;

  /// The mastery token, never doubled.
  final _ItemOdds? token;
  final int tokenCount;

  /// Arrow Shafts from the logs (a synergy), never doubled.
  final _ItemOdds? arrowShafts;

  /// Bonus items picked at random: runes from crafting runes
  /// (elementalRuneChance) and potions of a random tier
  /// (randomHerblorePotionChance), never doubled.
  final List<PickRoll> pickRolls;

  /// The Meteorite vein Astrology can locate, with the chance per completion.
  final (MiningAction, double)? meteorite;

  /// Items modifiers give by chance (additionalRandomSkillItemChance), never
  /// doubled.
  final List<_ItemOdds> namedItems;

  /// Items modifiers give every completion (flatAdditionalSkillItem,
  /// bonusCoalMining).
  final List<ItemStack> flatItems;

  /// The rock mining swings damage, or null for any other skill.
  final _RockPlan? rockPlan;

  /// The vein rolls each swing makes.
  final List<VeinRoll> veinRolls;

  final XpPerAction xp;
  final double firemakingXp;

  /// Firemaking abyssal XP each completion earns from
  /// `woodcuttingAXPAddedAsFiremakingAXP` (Woodcutting.actionRewards).
  final double firemakingAbyssalXp;
  final List<(MelvorId, double)> marks;
  final List<(MelvorId, double)> pets;

  /// A cook's outcome, for Cooking; null for every other skill.
  final _CookOdds? cook;

  /// The passive cooking areas, run alongside a batch of active cooks.
  final PassiveCookingBatch? passive;
  final ModifierProvider modifiers;

  static _BatchPlan? tryCreate(
    StateUpdateBuilder builder,
    SkillAction action,
    Tick ticksAvailable,
  ) {
    final state = builder.state;
    final activity = state.activeActivity;
    final plain = switch (activity) {
      SkillActivity(:final secondaryActionId) => secondaryActionId == null,
      CookingActivity() => true,
      _ => false,
    };
    if (activity == null ||
        !plain ||
        state.isStunned ||
        activity.remainingTicks != activity.totalTicks) {
      return _refuse('not at the start of a plain completion');
    }
    // Stepping restarts the action only while it can start; the bounds below
    // cover what a stretch spends, not what it needed to begin.
    if (!state.canStartAction(action)) {
      return _refuse('the action cannot restart');
    }
    // Background timers (Township's season, farming, ...) can change the
    // rates: the batch ends before the next one.
    final background = builder.ticksUntilNextBackgroundEvent(
      exceptRock: action is MiningAction ? action.id : null,
      exceptPassiveCooking: action is CookingAction,
    );
    var ticks = background == null
        ? ticksAvailable
        : min(ticksAvailable, background);
    // A burning bonfire adds its XP bonus until it burns out, then relights
    // and spends logs: the batch ends when it burns out.
    if (action is FiremakingAction && state.bonfire.isActive) {
      ticks = min(ticks, state.bonfire.ticksRemaining);
    }
    // An oil coating gives its modifiers until it runs out, then re-oils
    // and spends oil: the same.
    if (action is FiremakingAction && state.firemakingOil.isOiling) {
      ticks = min(ticks, state.firemakingOil.ticksRemaining);
    }

    // Gear that spends charges on the action changes from completion to
    // completion; step it.
    for (final item in state.equipment.gearSlots.values) {
      if (item.consumesChargesOn.isNotEmpty &&
          (state.itemCharges[item.id] ?? 0) > 0) {
        return _refuse('gear spends charges');
      }
    }

    final modifiers = state.skillModifiers(action);

    // The intervals: fixed, or each base roll's modified duration.
    final durations = [
      for (
        var base = ticksFromDuration(action.minDuration);
        base <= ticksFromDuration(action.maxDuration);
        base++
      )
        state.intervalWithModifiers(action, base, modifiers),
    ];
    if (action.isFixedDuration && activity.totalTicks != durations.single) {
      return _refuse('interval changed');
    }
    final firstTicks = activity.totalTicks;
    final longest = durations.reduce(max);
    if (firstTicks > ticks) return _refuse('first completion too long');
    var completions = 1 + (ticks - firstTicks) ~/ longest;
    if (completions < minBatchCompletions) {
      return _refuse('too few completions fit');
    }

    final rockPlan = action is MiningAction
        ? _RockPlan(
            rock: action,
            maxHp: action.maxHp(modifiers),
            noDamagePercent: modifiers.noMiningNodeDamageChance(
              categoryId: action.categoryId,
            ),
            firstTicks: firstTicks,
            interval: longest,
          )
        : null;
    if (rockPlan != null &&
        (!action.isFixedDuration ||
            rockPlan.firstSwingCouldDeplete(
              state.miningState.rockState(action.id.localId),
            ))) {
      return _refuse('the next swing could deplete the rock');
    }

    for (final name in zeroOnlyModifiers) {
      if (modifiers.actionModifier(
            name,
            skillId: action.skill.id,
            actionId: action.id.localId,
            categoryId: action.categoryId,
          ) !=
          0) {
        return _refuse('$name is not zero');
      }
    }
    if (_namedItemsNonZero(builder, action, modifiers)) {
      return _refuse('a modifier names items');
    }
    // An urn may come out enchanted, which the batch does not model. Only
    // an urn reads the chance, so the modifier guard cannot catch it.
    if (action is CraftingAction &&
        enchantedUrns.containsKey(action.productId) &&
        modifiers.craftingEnchantedUrnChance > 0) {
      return _refuse('an urn may come out enchanted');
    }

    final registries = builder.registries;
    // A cook rolls no drops, tokens or modifier items; it succeeds or burns.
    _CookOdds? cook;
    PassiveCookingBatch? passive;
    if (action is CookingAction) {
      final perfectId = action.perfectCookId;
      final product = registries.items.byId(action.productId);
      final perfectItem = perfectId == null
          ? null
          : registries.items.byId(perfectId);
      // Food goes to the slot already holding it for the whole batch; food
      // that would take an empty slot is stepped until it has.
      final autoEquip =
          modifiers.autoEquipFoodUnlocked > 0 &&
          state.settings[GameplaySetting.autoEquipFood];
      final equipment = state.equipment;
      if (autoEquip &&
          [product, ?perfectItem].any(
            (food) =>
                equipment.canEquipFood(food) &&
                equipment.foodSlotWithItem(food) < 0,
          )) {
        return _refuse('a cook would fill an empty food slot');
      }
      if (activity is CookingActivity) {
        passive = PassiveCookingBatch.tryCreate(
          builder,
          activity,
          action,
          ticks,
          refuse: _refuse,
        );
        if (passive == null) return null;
      }
      final coal = modifiers.flatCoalGainedOnCookingFailure;
      cook = _CookOdds(
        success: (state.cookingSuccessChance(action) / 100).clamp(0.0, 1.0),
        perfect: (state.cookingPerfectChance(action) / 100).clamp(0.0, 1.0),
        product: product,
        perfectItem: perfectItem,
        count: action.baseQuantity,
        perfectExtra: (modifiers.additionalPerfectItemChance / 100).clamp(
          0.0,
          1.0,
        ),
        coal: coal > 0
            ? ItemStack(registries.items.byId(smithingCoalId), count: coal)
            : null,
        autoEquip: autoEquip,
      );
    }
    if (cook != null &&
        productBasedCurrency(modifiers, action, cook.product) != null) {
      return _refuse('currency from cooked food');
    }
    final stealth = action is ThievingAction
        ? state.thievingStealth(action, modifiers: modifiers)
        : 0;
    if (action is ThievingAction) {
      final refusal = _thievingRefusal(state, action, modifiers, stealth);
      if (refusal != null) return _refuse(refusal);
    }
    final offItem = offItemMultiplier(modifiers);
    final flatProductBonus = modifiers
        .flatBasePrimaryProductQuantity(
          skillId: action.skill.id,
          actionId: action.id.localId,
          categoryId: action.categoryId,
        )
        .floor();

    final primaries = <_PrimaryOdds>[];
    final drops = <_ItemOdds>[];
    final tables = <_TableOdds>[];
    _CatchOdds? fishingCatch;
    final selection = state.actionState(action.id).recipeSelection(action);
    // Rare drops waiting on an item the player has never had.
    final locked = <MelvorId>{};

    _TableOdds tableOf(DropTable table, double chance, ItemDoubling doubling) =>
        _TableOdds(chance, table.entries, [
          for (final entry in table.entries)
            registries.items.byId(entry.itemID),
        ], doubling);
    _TableOdds? table(DropChance drop, double chance) {
      final child = drop.child;
      return child is DropTable
          ? tableOf(child, chance, action.doublingOf(drop))
          : null;
    }

    for (final drop
        in cook == null
            ? registries.drops.allDropsForAction(
                action,
                selection,
                gameModeId: state.gameMode.id,
              )
            // A cook's food is drawn apart (_applyCooks).
            : registries.drops.forSkill(
                action.skill,
                realm: action.placement.realm,
                gameModeId: state.gameMode.id,
              )) {
      switch (drop) {
        case Drop() when drop.runtimeType == Drop:
          final item = registries.items.byId(drop.itemId);
          if (action.recipe.outputs.containsKey(drop.itemId)) {
            if (drop.rate < 1) return _refuse('primary drop is not certain');
            final cookedId = action is FishingAction
                ? registries.cooking.cookedForRaw(drop.itemId)
                : null;
            primaries.add(
              _PrimaryOdds(
                item,
                drop.count + flatProductBonus,
                cooked: cookedId == null
                    ? null
                    : registries.items.byId(cookedId),
              ),
            );
          } else {
            drops.add(
              _ItemOdds(
                item,
                chance: randomProductRate(drop, action, modifiers),
                count: randomProductQuantity(
                  modifiers,
                  action,
                  ItemStack(item, count: drop.count),
                ),
                doubling: action.doublingOf(drop),
              ),
            );
          }
        case RareDrop():
          final required = drop.requiredItemId;
          if (required != null && !state.inventory.hasEverAcquired(required)) {
            locked.add(required);
            continue;
          }
          final rate =
              drop.chance.calculate(
                skillLevel: state.skillState(action.skill).skillLevel,
                totalMastery: builder.totalMasteryLevelForSkill(action.skill),
              ) *
              offItem;
          drops.add(
            _ItemOdds(
              // Signet Ring halves replace the ring while allowed.
              registries.items.byId(
                modifiers.allowSignetDrops > 0
                    ? (drop.altItemId ?? drop.itemId)
                    : drop.itemId,
              ),
              chance: rate.clamp(0.0, 1.0),
              count: drop.count,
            ),
          );
        case TieredDrop():
          // The tier follows the mastery level, which the batch holds. The
          // potion is the primary product.
          final stack = drop.rollWithContext(
            registries.items,
            masteryLevel: builder.currentMasteryLevel(action),
          );
          primaries.add(
            _PrimaryOdds(stack.item, stack.count + flatProductBonus),
          );
        case FishingCatchDrop(:final fish, :final junk, :final special):
          // A missing special table gives the fish, which the batch does
          // not model.
          if (special == null) return _refuse('no special table');
          final fishingAction = action as FishingAction;
          final cookedId = registries.cooking.cookedForRaw(fish.itemId);
          primaries.add(
            _PrimaryOdds(
              registries.items.byId(fish.itemId),
              fish.count + flatProductBonus,
              cooked: cookedId == null ? null : registries.items.byId(cookedId),
            ),
          );
          final chances = fishingCatchChances(fishingAction, modifiers);
          if (junk == null && chances.junk > 0) return _refuse('no junk');
          final strength = fishingAction.strengthXP;
          final strengthPercent = skillXpModifierPercent(
            modifiers,
            Skill.strength,
          );
          fishingCatch = _CatchOdds(
            chances: chances,
            junk: junk == null
                ? null
                : tableOf(junk, chances.junk, ItemDoubling.primary),
            special: tableOf(special, chances.special, ItemDoubling.primary),
            additionalSpecial: fishingAdditionalSpecialChance(modifiers),
            strengthXp: strength > 0
                ? strength * (1 + strengthPercent / 100)
                : 0.0,
          );
        case ThievingAreaDrop():
          drops.add(
            _ItemOdds(
              registries.items.byId(drop.itemId),
              chance: (thievingAreaDropPercent(drop, modifiers) / 100).clamp(
                0.0,
                1.0,
              ),
              count: drop.count,
              doubling: action.doublingOf(drop),
            ),
          );
        case ThievingUniqueDrop():
          drops.add(
            _ItemOdds(
              registries.items.byId(drop.itemId),
              chance: drop.dropChance(stealth).clamp(0.0, 1.0),
              count: drop.count,
              doubling: action.doublingOf(drop),
            ),
          );
        case ThievingLootDrop():
          final odds = table(drop, drop.rate);
          if (odds == null) return _refuse('loot table');
          if (!thievingLootIsPlain(
            action as ThievingAction,
            odds.items,
            modifiers,
          )) {
            return _refuse('a modifier changes the common drops');
          }
          tables.add(odds);
        case MiningGemDrop():
          final odds = table(drop, miningGemRate(drop, modifiers));
          if (odds == null) return _refuse('gem table');
          tables.add(odds);
        case MiningSuperiorGemDrop():
          final odds = table(drop, miningSuperiorGemRate(drop, modifiers));
          if (odds == null) return _refuse('superior gem table');
          tables.add(odds);
        default:
          return _refuse('unsupported drop');
      }
    }

    final tokenOdds = masteryTokenOdds(
      registries,
      action.skill,
      realm: action.placement.realm,
      unlockedActions: builder.unlockedActionsCount(action.skill),
      modifiers: modifiers,
    );
    final token = tokenOdds == null
        ? null
        : _ItemOdds(
            registries.items.byId(tokenOdds.itemId),
            chance: tokenOdds.chance,
            count: 1,
          );

    final shaftChance = action is WoodcuttingTree
        ? modifiers.woodcuttingArrowShaftChance
        : 0;
    final shaftOutput = shaftChance > 0
        ? registries.fletching.arrowShaftsFromLog(
            (action as WoodcuttingTree).productId,
          )
        : null;
    final shafts = shaftOutput == null
        ? null
        : _ItemOdds(
            registries.items.byId(shaftOutput.$1),
            chance: (shaftChance / 100).clamp(0.0, 1.0),
            count: shaftOutput.$2,
          );

    final pickRolls = [
      if (action is RunecraftingAction)
        ...bonusRuneRolls(registries, action, modifiers),
      if (action is HerbloreAction)
        if (herblorePotionRoll(action, modifiers) case final roll
            when roll.percent > 0)
          roll,
      if (action is FishingAction)
        if (sameAreaFishRoll(registries, action, modifiers) case final roll
            when roll.percent > 0)
          roll,
    ];

    final namedItems = [
      for (final (item, percent) in namedItemChances(
        registries,
        action,
        modifiers,
        intervalSeconds: state.displayDurationSeconds(action),
      ))
        if (percent > 0)
          _ItemOdds(item, chance: (percent / 100).clamp(0.0, 1.0), count: 1),
    ];
    final flatItems = [
      ...flatNamedItems(registries, action, modifiers),
      if (action is MiningAction) ?bonusCoal(registries, action, modifiers),
    ];
    if (action is MiningAction) {
      if (miningBarOdds(registries, action, modifiers) case (
        final bar,
        final percent,
      ) when percent > 0) {
        namedItems.add(
          _ItemOdds(bar, chance: (percent / 100).clamp(0.0, 1.0), count: 1),
        );
      }
    }
    // The bench saves cannot reach the abyssal realm, so the batched-vs-
    // stepped tests do not cover abyssal gem veins yet: step those rocks.
    if (action is MiningAction &&
        (action.givesAbyssalGemVeins ||
            action.abyssalGemChancePercent != null)) {
      return _refuse('abyssal gem veins are not tested batched');
    }
    final veinRolls = action is MiningAction
        ? [
            for (final roll in gemVeinRolls(
              registries.mining,
              action,
              modifiers,
            ))
              if (roll.chance > 0 && roll.veins.isNotEmpty) roll,
          ]
        : const <VeinRoll>[];

    final meteoriteRock = registries.mining.meteorite;
    final meteoriteOdds = action is AstrologyAction
        ? meteoriteChance(action, modifiers)
        : 0.0;
    // No constellation the game loads locates starfalls yet; step any that
    // does until the batch models them.
    if (action is AstrologyAction && starfallChance(action, modifiers) > 0) {
      return _refuse('starfalls are not modeled');
    }
    final meteorite = meteoriteRock != null && meteoriteOdds > 0
        ? (meteoriteRock, (meteoriteOdds / 100).clamp(0.0, 1.0))
        : null;

    // fishingCookedChance cooks the catch; the batch cooks only the fish.
    if (fishingCatch != null && modifiers.fishingCookedChance > 0) {
      final others = [
        for (final t in [?fishingCatch.junk, ?fishingCatch.special]) ...t.items,
      ];
      if (others.any((i) => registries.cooking.cookedForRaw(i.id) != null)) {
        return _refuse('a cookable junk or special catch');
      }
    }

    // Every item the batch can give must fit in the bank.
    final possible = {
      for (final roll in pickRolls)
        for (final id in roll.items) registries.items.byId(id),
      for (final p in primaries) ...[p.item, ?p.cooked],
      for (final d in drops)
        if (d.chance > 0) d.item,
      for (final t in [...tables, ?fishingCatch?.junk, ?fishingCatch?.special])
        if (t.chance > 0) ...t.items,
      if (token != null && token.chance > 0) token.item,
      if (shafts != null) shafts.item,
      for (final named in namedItems) named.item,
      for (final stack in flatItems) stack.item,
      if (cook != null) ...[cook.product, ?cook.perfectItem, ?cook.coal?.item],
      ...?passive?.products,
    };
    final newStacks = possible
        .where((item) => state.inventory.countOfItem(item) == 0)
        .length;
    if (newStacks > state.inventoryRemaining) return _refuse('bank too full');
    // A drop that unlocks a locked rare drop changes the odds mid-batch.
    if (possible.any((item) => locked.contains(item.id))) {
      return _refuse('could unlock a rare drop');
    }

    // Inputs: stop while a whole set is left for the next completion, even
    // if none were preserved.
    final inputs = <Item, int>{
      for (final MapEntry(:key, :value)
          in state.effectiveInputs(action).entries)
        registries.items.byId(key): value,
    };
    for (final MapEntry(key: item, value: count) in inputs.entries) {
      completions = min(
        completions,
        state.inventory.countOfItem(item) ~/ count - 1,
      );
    }
    final currencyCosts = state.effectiveCurrencyCosts(action).costs;
    for (final cost in currencyCosts) {
      if (cost.amount <= 0) continue;
      completions = min(
        completions,
        state.currency(cost.currency) ~/ cost.amount - 1,
      );
    }

    final xp = xpPerAction(state, action, modifiers);
    final firemakingXp = action is WoodcuttingTree
        ? firemakingXpPerCut(action, modifiers)
        : 0.0;
    final fmAbyssalPercent = action is WoodcuttingTree
        ? modifiers.woodcuttingAXPAddedAsFiremakingAXP
        : 0;
    final firemakingAbyssalXp = fmAbyssalPercent > 0
        ? modifiedAbyssalXp(
            Skill.firemaking,
            action.placement.abyssalXp * fmAbyssalPercent / 100,
            modifiers,
          )
        : 0.0;

    // Stop one short of every event that changes the rates; the event's
    // completion is stepped.
    completions = _beforeRateChanges(
      builder,
      action,
      xp,
      modifiers,
      completions,
    );
    if (completions < minBatchCompletions) {
      return _refuse('too few completions before a rate change');
    }

    final primaryQuantity = _PrimaryQuantity(modifiers, action);
    final itemMultiplier = action.itemMultiplier(modifiers);
    // Sleight of hand: stealth adds to a pickpocket's doubling chance.
    final doubling = itemDoublingChance(
      action,
      modifiers,
      bonusDoublingPercent: action is ThievingAction
          ? action.sleightOfHandPercent(stealth)
          : 0,
    );
    final primaryDoublingAgain = action is FishingAction
        ? (fishingMasteryDoublingChance(action, modifiers) / 100).clamp(
            0.0,
            1.0,
          )
        : 0.0;
    return _BatchPlan._(
      action: action,
      firstTicks: firstTicks,
      durations: durations,
      completions: completions,
      primaries: primaries,
      payments: [
        for (final p in primaries)
          _ProductPayments.of(
            modifiers,
            action,
            p.item,
            () => primaryQuantity.stackOdds(
              p.count,
              doubling,
              primaryDoublingAgain,
              multiplier: itemMultiplier,
            ),
          ),
      ],
      primaryQuantity: primaryQuantity,
      cookedChance: action is FishingAction
          ? (modifiers.fishingCookedChance / 100).clamp(0.0, 1.0)
          : 0,
      doubling: doubling,
      primaryDoublingAgain: primaryDoublingAgain,
      itemMultiplier: itemMultiplier,
      currencyRolls: [
        if (action is ThievingAction)
          for (final drop in action.currencyDrops)
            _CurrencyRoll.thieving(action, drop, modifiers),
      ],
      drops: drops,
      tables: tables,
      fishingCatch: fishingCatch,
      inputs: inputs,
      currencyCosts: currencyCosts,
      currencyGains: [
        if (action is FiremakingAction)
          if (firemakingLogCurrency(
                modifiers,
                action,
                registries.items.byId(action.logId),
              )
              case final earned when earned.amount > 0)
            earned,
      ],
      preservation: preservationChance(action, modifiers),
      token: token,
      tokenCount: tokenOdds?.count ?? 1,
      arrowShafts: shafts,
      pickRolls: pickRolls,
      meteorite: meteorite,
      namedItems: namedItems,
      flatItems: flatItems,
      rockPlan: rockPlan,
      veinRolls: veinRolls,
      xp: xp,
      firemakingXp: firemakingXp,
      firemakingAbyssalXp: firemakingAbyssalXp,
      // Only a successful cook rolls for marks and pets.
      marks: [
        for (final (id, chance) in markDiscoveryChances(
          state,
          action.skill,
          realm: action.placement.realm,
          intervalSeconds: state.masteryIntervalSeconds(action, modifiers),
        ))
          (id, chance * (cook?.success ?? 1)),
      ],
      pets: [
        for (final (id, chance) in state.skillPetChances(
          action.skill,
          intervalSeconds: state.displayDurationSeconds(action),
          realm: action.placement.realm,
        ))
          (id, chance * (cook?.success ?? 1)),
      ],
      cook: cook,
      passive: passive,
      modifiers: modifiers,
    );
  }

  /// Why a pickpocket of [action] must step, or null if it can batch: only
  /// one that cannot fail, whose rewards no synergy or worn item reshapes.
  static String? _thievingRefusal(
    GlobalState state,
    ThievingAction action,
    ModifierProvider modifiers,
    int stealth,
  ) {
    // A failure stuns and damages the player, which changes everything
    // after it.
    if (thievingSuccessChance(stealth, action.perception) < 1) {
      return 'a pickpocket can fail';
    }
    if (!action.allowsDamageType(state.playerDamageType)) {
      return 'the NPC is out of reach';
    }
    if (modifiers.summoningSynergyLeprechaunDevil > 0 ||
        modifiers.summoningSynergyAbyssalLeprechaunDevil > 0) {
      return 'a Devil synergy rolls each pickpocket';
    }
    // Draws nothing without a Devil synergy.
    final pickpocket = PickpocketRewards.roll(modifiers, action, Random(0));
    if (!pickpocket.leavesItems || pickpocket.birdNests > 0) {
      return 'a Leprechaun synergy changes the rewards';
    }
    if (state.equipment.hasItemEquipped(jestersHatId)) {
      return "the Jester's Hat pays for rare finds";
    }
    if (thievingEasterEggFor(state, action) != null) {
      return 'the easter egg can drop';
    }
    return null;
  }

  /// Whether any modifier naming specific items gives something here.
  static bool _namedItemsNonZero(
    StateUpdateBuilder builder,
    SkillAction action,
    ModifierProvider modifiers,
  ) {
    final named = builder.registries.drops.modifierItems;
    final skillId = action.skill.id;
    const name = additionalItemBasedOnPrimaryQuantityChanceName;
    for (final itemId in named.itemsFor(name, skillId)) {
      final value = modifiers.getModifier(
        name,
        skillId: skillId,
        actionId: action.id.localId,
        itemId: itemId,
      );
      if (value != 0) return true;
    }
    return false;
  }

  /// The veins [n] swings find for [roll]: how many, then each one's size
  /// and vein together, then the HP each (size, vein) pair adds.
  void _findVeins(
    StateUpdateBuilder builder,
    Sampler sampler,
    int n,
    VeinRoll roll,
  ) {
    final found = sampler.binomial(n, (roll.chance / 100).clamp(0.0, 1.0));
    if (found == 0) return;
    final cells = [
      for (final size in veinSizeOdds(roll.sizes))
        for (final vein in roll.veins) (size, vein),
    ];
    final counts = sampler.multinomial(found, [
      for (final ((sizeWeight, _, _), (_, veinWeight)) in cells)
        (sizeWeight * veinWeight).toDouble(),
    ]);
    for (var i = 0; i < cells.length; i++) {
      if (counts[i] == 0) continue;
      final ((_, low, high), (vein, _)) = cells[i];
      builder.findVein(
        vein,
        sampler.sumOfUniformInts(counts[i], low, high),
        skill: Skill.mining,
        count: counts[i],
      );
    }
  }

  /// How many of [completions] can run before one changes the rates: a
  /// skill, mastery or Summoning level, a mastery pool checkpoint, the
  /// potion, a tablet or the equipped consumable running out.
  static int _beforeRateChanges(
    StateUpdateBuilder builder,
    SkillAction action,
    XpPerAction xp,
    ModifierProvider modifiers,
    int completions,
  ) {
    var limit = completions;
    final state = builder.state;
    final registries = builder.registries;

    // XP is fractional, so this works on any number.
    void before(num current, num perCompletion, int? threshold) {
      if (perCompletion <= 0 || threshold == null) return;
      // Completions that keep current + k * perCompletion below threshold,
      // which levels count as reached within levelXpTolerance.
      final reach = threshold - levelXpTolerance;
      final k = ((reach - current) / perCompletion).ceil() - 1;
      limit = min(limit, max(0, k));
    }

    int? nextLevelXp(int level, int cap) =>
        level < min(cap, maxLevel) ? startXpForLevel(level + 1) : null;

    final skillState = state.skillState(action.skill);
    before(
      skillState.xp,
      xp.xp,
      nextLevelXp(skillState.skillLevel, skillState.levelCap),
    );
    final actionState = state.actionState(action.id);
    before(
      actionState.masteryXp,
      xp.masteryXp,
      nextLevelXp(actionState.masteryLevel, masteryLevelCap),
    );

    // The next mastery pool checkpoint.
    final realm = action.placement.realm;
    final maxPool = maxMasteryPoolXpForSkill(
      registries,
      action.skill,
      realm: realm,
    );
    final percent = skillState.masteryPoolPercent(
      registries,
      action.skill,
      realm: realm,
    );
    int? nextCheckpoint;
    for (final bonus
        in registries.masteryPoolBonuses.forSkill(action.skill.id)?.bonuses ??
            const <MasteryPoolBonus>[]) {
      if (bonus.realm != realm || bonus.percent <= percent) continue;
      final xpAt = (bonus.percent * maxPool / 100).ceil();
      nextCheckpoint = nextCheckpoint == null
          ? xpAt
          : min(nextCheckpoint, xpAt);
    }
    before(skillState.masteryPoolXpIn(realm), xp.masteryPoolXp, nextCheckpoint);

    // Summoning XP from tablets can unlock familiars' marks; a Summoning
    // action's own XP is the skill's above.
    final summoning = state.skillState(Skill.summoning);
    before(
      summoning.xp,
      _summoningXpPerCompletion(builder, action),
      nextLevelXp(summoning.skillLevel, summoning.levelCap),
    );

    // The potion: each completion spends at most one charge, and the batch
    // stops before the potion runs out.
    final skillId = action.skill.id;
    final potion = state.selectedPotionForSkill(skillId);
    if (potion != null) {
      final bottles = state.potionAutoReuses(skillId)
          ? state.inventory.countOfItem(potion)
          : 0;
      final charges =
          state.potionChargesLeftForSkill(skillId) +
          bottles * state.potionMaxCharges(potion, modifiers);
      limit = min(limit, max(0, charges - 1));
    }

    // Tablets: each completion spends at most two charges of each.
    for (final slot in const [EquipmentSlot.summon1, EquipmentSlot.summon2]) {
      if (state.equipment.gearInSlot(slot) == null) continue;
      final count = state.equipment.summonCounts[slot] ?? 0;
      limit = min(limit, max(0, count ~/ 2 - 1));
    }

    // The consumable: each completion spends at most one.
    if (builder.consumableFiresForAction(action)) {
      final count = state.equipment.summonCounts[EquipmentSlot.consumable] ?? 0;
      limit = min(limit, max(0, count - 1));
    }
    // An Alchemist's Bag: each completion spends at most one for the charge
    // and one for a bottle drunk.
    if (potion != null &&
        builder.consumableFires(ConsumesOnType.potionChargeUsed)) {
      final count = state.equipment.summonCounts[EquipmentSlot.consumable] ?? 0;
      limit = min(limit, max(0, count ~/ 2 - 1));
    }
    return limit;
  }

  /// Summoning XP one completion grants through its tablets, an upper
  /// bound (a relevant tablet with an active synergy).
  static double _summoningXpPerCompletion(
    StateUpdateBuilder builder,
    SkillAction action,
  ) {
    final seconds = action.meanDuration.inMilliseconds / 1000.0;
    var total = 0.0;
    for (final slot in const [EquipmentSlot.summon1, EquipmentSlot.summon2]) {
      final tablet = builder.state.equipment.gearInSlot(slot);
      if (tablet == null) continue;
      final summoningAction = builder.registries.summoning.actionForTablet(
        tablet.id,
      );
      if (summoningAction == null) continue;
      final level = summoningAction.unlockLevel;
      total += seconds * level * 10 / (level + 10) * 2;
    }
    return total;
  }

  /// Draws and applies [completions] completions, or fewer if a mark or pet
  /// is found first, and returns the ticks they took.
  Tick apply(StateUpdateBuilder builder, Sampler sampler) {
    // Marks and pets are drawn first: the first find ends the batch, on the
    // completion that finds it.
    var n = completions;
    final found = <(MelvorId, bool)>[];
    final firsts = <(MelvorId, bool, int)>[
      for (final (id, chance) in marks)
        (id, true, sampler.geometric(chance, cap: completions) + 1),
      for (final (id, chance) in pets)
        (id, false, sampler.geometric(chance, cap: completions) + 1),
    ];
    for (final (_, _, at) in firsts) {
      n = min(n, at);
    }
    // Mining stops before a swing that could deplete the rock.
    n = rockPlan?.swing(builder, n, sampler.random) ?? n;
    for (final (id, isMark, at) in firsts) {
      if (at == n && at <= completions) found.add((id, isMark));
    }

    // Inputs: the completions preservation does not save spend them.
    final spent = inputs.isEmpty && currencyCosts.isEmpty
        ? 0
        : sampler.binomial(n, 1 - preservation);
    for (final MapEntry(key: item, value: count) in inputs.entries) {
      if (spent > 0) {
        builder.removeInventory(ItemStack(item, count: count * spent));
      }
      builder.stats
        ..addSkill(action.skill, SkillStat.itemsUsed, count * spent)
        ..addSkill(action.skill, SkillStat.itemsPreserved, count * (n - spent));
    }
    for (final cost in currencyCosts) {
      if (spent > 0) builder.addCurrency(cost.currency, -cost.amount * spent);
    }
    for (final gain in currencyGains) {
      builder.addCurrency(gain.currency, gain.amount * n);
    }
    for (final roll in currencyRolls) {
      final amount = roll.draw(sampler, n);
      builder.addCurrency(roll.currency, amount);
      if (roll.currency == Currency.gp) {
        builder.stats.addSkill(action.skill, SkillStat.gpEarned, amount);
      }
    }

    // A fishing completion catches the fish, junk or a special item.
    final catchOdds = fishingCatch;
    final catches = catchOdds == null
        ? null
        : sampler.multinomial(n, [
            for (final kind in FishingCatch.values)
              catchOdds.chances.chanceOf(kind),
          ]);
    int caught(FishingCatch kind) => catches![kind.index];
    // The completions that give the primary products.
    final primaryTimes = catches == null ? n : caught(FishingCatch.fish);

    // Cooks that burn give only coal, and no XP. The completion that found
    // a mark or pet succeeded; the batch ignores the tiny bias that a find
    // makes the earlier cooks a little likelier to have burnt.
    final rewarded = switch (cook) {
      null => n,
      final cook when found.isEmpty => sampler.binomial(n, cook.success),
      final cook => 1 + sampler.binomial(n - 1, cook.success),
    };
    if (cook case final cook?) {
      _applyCooks(builder, sampler, cook, rewarded, n);
    }

    // Primary products, what they pay of their sale price, and one cooked
    // fish on top of some catches.
    for (var i = 0; i < primaries.length; i++) {
      final primary = primaries[i];
      final sold = payments[i].pay(builder, sampler, primaryTimes);
      _give(
        builder,
        primary.item,
        primaryQuantity.draw(
          sampler,
          primaryTimes - sold,
          primary.count,
          doubling,
          primaryDoublingAgain,
          multiplier: itemMultiplier,
        ),
      );
      if (primary.cooked case final cookedItem?) {
        // Not counted as gained, as stepping does not.
        final cooked = sampler.binomial(primaryTimes, cookedChance);
        if (cooked > 0) {
          builder.addInventory(ItemStack(cookedItem, count: cooked));
        }
      }
    }

    for (final drop in drops) {
      final times = sampler.binomial(rewarded, drop.chance);
      if (times == 0) continue;
      if (drop.doubling == ItemDoubling.none) {
        _give(builder, drop.item, drop.count * times);
        continue;
      }
      final twice = sampler.binomial(times, doubling);
      final multiplier = drop.doubling == ItemDoubling.primary
          ? itemMultiplier
          : 1;
      _give(builder, drop.item, drop.count * (times + twice) * multiplier);
    }
    for (final table in tables) {
      _drawTable(
        builder,
        sampler,
        table,
        sampler.binomial(rewarded, table.chance),
      );
    }
    if (catchOdds != null) {
      // Junk and special items are doubled, then doubled again by Fishing
      // mastery, as the fish is.
      for (final (kind, table) in [
        (FishingCatch.junk, catchOdds.junk),
        (FishingCatch.special, catchOdds.special),
      ]) {
        if (table == null) continue;
        _drawTable(
          builder,
          sampler,
          table,
          caught(kind),
          doublingAgain: primaryDoublingAgain,
        );
      }
      // One more special item, never doubled.
      final special = catchOdds.special;
      final extra = sampler.binomial(
        caught(FishingCatch.special),
        catchOdds.additionalSpecial,
      );
      if (special != null && extra > 0) {
        final perEntry = sampler.multinomial(extra, [
          for (final entry in special.entries) entry.weight.toDouble(),
        ]);
        for (var i = 0; i < perEntry.length; i++) {
          _give(builder, special.items[i], perEntry[i]);
        }
      }
    }
    final shafts = arrowShafts;
    if (shafts != null) {
      final times = sampler.binomial(n, shafts.chance);
      if (times > 0) {
        builder.addInventory(
          ItemStack(shafts.item, count: times * shafts.count),
        );
      }
    }
    for (final roll in pickRolls) {
      final times = sampler.binomial(n, (roll.percent / 100).clamp(0.0, 1.0));
      if (times == 0) continue;
      final perRune = sampler.multinomial(
        times,
        List<double>.filled(roll.items.length, 1),
      );
      for (var i = 0; i < perRune.length; i++) {
        if (perRune[i] == 0) continue;
        // A random potion comes in the brew's quantity, rolled as the brew's
        // own is; the others are never doubled.
        final count = action is HerbloreAction
            ? primaryQuantity.draw(
                sampler,
                perRune[i],
                primaries.single.count,
                doubling,
                primaryDoublingAgain,
                multiplier: itemMultiplier,
              )
            : perRune[i];
        builder.addInventory(
          ItemStack(
            builder.registries.items.byId(roll.items[i]),
            count: count * roll.count,
          ),
        );
      }
    }
    for (final named in namedItems) {
      final times = sampler.binomial(rewarded, named.chance);
      if (times > 0) {
        builder.addInventory(ItemStack(named.item, count: times * named.count));
      }
    }
    for (final stack in flatItems) {
      builder.addInventory(
        ItemStack(stack.item, count: stack.count * rewarded),
      );
    }
    for (final roll in veinRolls) {
      _findVeins(builder, sampler, n, roll);
    }
    if (meteorite case (final rock, final chance)) {
      final found = sampler.binomial(n, chance);
      if (found > 0) {
        builder.findVein(
          rock,
          sampler.sumOfUniformInts(found, meteoriteHp.min, meteoriteHp.max),
          skill: Skill.astrology,
          count: found,
        );
      }
    }
    final tokenOdds = token;
    if (tokenOdds != null) {
      final times = sampler.binomial(rewarded, tokenOdds.chance);
      if (times > 0) {
        builder.addInventory(
          ItemStack(tokenOdds.item, count: times * tokenCount),
        );
      }
    }

    // The time the completions took: the one already rolled, then a roll
    // for each of the rest.
    var ticks = firstTicks;
    if (durations.length == 1) {
      ticks += (n - 1) * durations.single;
    } else {
      final perDuration = sampler.multinomial(
        n - 1,
        List<double>.filled(durations.length, 1),
      );
      for (var i = 0; i < durations.length; i++) {
        ticks += perDuration[i] * durations[i];
      }
    }

    final junk = catches == null ? 0 : caught(FishingCatch.junk);
    builder.addActionXp(action, xp, times: rewarded - junk);
    if (junk > 0) {
      builder.addActionXp(action, junkCatchXp(xp, modifiers), times: junk);
    }
    if (catchOdds != null && catchOdds.strengthXp > 0) {
      builder.addSkillXp(Skill.strength, catchOdds.strengthXp * (n - junk));
    }
    builder
      ..consumeSummonChargesForSkill(action, sampler.random, completions: n)
      ..consumeConsumableForAction(
        action,
        sampler.random,
        modifiers: modifiers,
        completions: n,
      )
      ..addActionTicks(action.id, ticks);
    final potionEvent = consumesOnTypeForAction(action);
    if (potionEvent != null) {
      builder.consumePotionCharge(
        potionEvent,
        action,
        sampler.random,
        modifiers: modifiers,
        completions: n,
      );
    }
    if (firemakingXp > 0) {
      builder.addSkillXp(Skill.firemaking, firemakingXp * n);
    }
    if (firemakingAbyssalXp > 0) {
      builder.addSkillAbyssalXp(Skill.firemaking, firemakingAbyssalXp * n);
    }
    if (action case final SummoningAction summoning) {
      builder.markTabletCrafted(summoning.productId);
    }
    builder.stats.addSkill(action.skill, SkillStat.actions, n);
    for (final (id, isMark) in found) {
      if (isMark) {
        builder.addSummoningMark(id);
      } else {
        builder.unlockPet(id);
      }
    }
    passive?.apply(builder, ticks);
    // The next completion starts with its own roll, as a restart rolls.
    if (durations.length > 1) {
      builder.restartCurrentAction(action, random: sampler.random);
    }
    return ticks;
  }

  /// Gives [times] draws from [table]: each stack's quantity is rolled,
  /// then the stack may be doubled, then doubled again on its own
  /// [doublingAgain] roll.
  void _drawTable(
    StateUpdateBuilder builder,
    Sampler sampler,
    _TableOdds table,
    int times, {
    double doublingAgain = 0,
  }) {
    if (times == 0) return;
    final perEntry = sampler.multinomial(times, [
      for (final entry in table.entries) entry.weight.toDouble(),
    ]);
    for (var i = 0; i < perEntry.length; i++) {
      final m = perEntry[i];
      if (m == 0) continue;
      final entry = table.entries[i];
      int sum(int stacks) => sampler.sumOfUniformInts(
        stacks,
        entry.minQuantity,
        entry.maxQuantity,
      );
      final doubled = table.doubling == ItemDoubling.none
          ? 0
          : sampler.binomial(m, doubling);
      final multiplier = table.doubling == ItemDoubling.primary
          ? itemMultiplier
          : 1;
      var count = 0;
      for (final (stacks, size) in [(m - doubled, 1), (doubled, 2)]) {
        final again = sampler.binomial(stacks, doublingAgain);
        count += size * sum(stacks - again) + 2 * size * sum(again);
      }
      _give(builder, table.items[i], count * multiplier);
    }
  }

  /// Gives [successes] of [completions] cooks' products, and coal for the
  /// rest.
  void _applyCooks(
    StateUpdateBuilder builder,
    Sampler sampler,
    _CookOdds cook,
    int successes,
    int completions,
  ) {
    final perfect = cook.perfectItem == null
        ? 0
        : sampler.binomial(successes, cook.perfect);
    void give(Item food, int count) {
      if (count > 0 &&
          cook.autoEquip &&
          builder.state.equipment.canEquipFood(food)) {
        builder
          ..autoEquipFood(ItemStack(food, count: count))
          ..stats.addSkill(action.skill, SkillStat.itemsGained, count);
      } else {
        _give(builder, food, count);
      }
    }

    give(
      cook.product,
      primaryQuantity.draw(
        sampler,
        successes - perfect,
        cook.count,
        doubling,
        0,
      ),
    );
    if (cook.perfectItem case final perfectItem? when perfect > 0) {
      give(
        perfectItem,
        primaryQuantity.draw(sampler, perfect, cook.count, doubling, 0) +
            sampler.binomial(perfect, cook.perfectExtra),
      );
    }
    final burnt = completions - successes;
    if (burnt == 0) return;
    builder.stats.addSkill(action.skill, SkillStat.failures, burnt);
    if (cook.coal case final coal?) {
      // Not counted as gained, as stepping does not.
      builder.addInventory(ItemStack(coal.item, count: coal.count * burnt));
    }
  }

  void _give(StateUpdateBuilder builder, Item item, int count) {
    if (count <= 0) return;
    builder
      ..addInventory(ItemStack(item, count: count))
      ..stats.addSkill(action.skill, SkillStat.itemsGained, count);
  }
}
