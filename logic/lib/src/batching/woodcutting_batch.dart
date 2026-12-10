import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/batching/sampler.dart';
import 'package:logic/src/data/modifier_items.dart';
import 'package:logic/src/modifier_rewards.dart';

/// The fewest completions worth resolving as a batch. Below this a stretch
/// is stepped one completion at a time, as it is anyway near every event.
const minBatchCompletions = 16;

/// Modifiers a woodcutting completion reads that the batch does not model.
/// Each must be zero, or the completion is stepped.
///
/// The batching test checks that every modifier a stepped woodcutting
/// completion reads is either here or in [batchedWoodcuttingModifiers], so
/// a new one cannot be missed silently.
const zeroOnlyWoodcuttingModifiers = {
  'skillPreservationChance',
  'flatBasePrimaryProductQuantityChance',
  'basePrimaryProductQuantity',
  'additionalRandomGemChance',
  'additionalRandomSkillItemChance',
  'flatAdditionalSkillItem',
  'additionalItemBasedOnPrimaryQuantityChance',
  'woodcuttingJewelryChance',
  'woodcuttingDrakeNestJewelryChance',
  // Landed alongside batching: product currency (#805), Into the Abyss
  // random tables (#865) and abyssal XP shared with Firemaking.
  'currencyGainBasedOnProduct',
  'additionalRandomAbyssalGemChance',
  'additionalRandomAbyssalGemChancePerInterval',
  'additionalRandomFragmentChance',
  'additionalRandomFiremakingOilChance',
  'woodcuttingAXPAddedAsFiremakingAXP',
};

/// Modifiers a woodcutting completion reads that the batch models.
const batchedWoodcuttingModifiers = {
  'skillItemDoublingChance',
  'globalItemDoublingChance',
  'doubleItemsSkill',
  'halveWoodcuttingDoubleChance',
  'flatBasePrimaryProductQuantity',
  'flatAdditionalPrimaryProductQuantity',
  'additionalPrimaryProductChance',
  'additional2PrimaryProductChance',
  'additional3PrimaryProductChance',
  'additional5PrimaryProductChance',
  'additional8PrimaryProductChance',
  'offItemChance',
  'randomProductChance',
  'flatBaseRandomProductQuantity',
  'flatMasteryTokens',
  'skillXP',
  'nonCombatSkillXP',
  'abyssalSkillXP',
  'masteryXP',
  'halveMasteryXP',
  'masteryPoolCap',
  // Inputs cost (effectiveInputs); a tree takes none.
  'skillCostReduction',
  'summoningChargePreservationChance',
  'summoningChargePreservationChanceBypass',
  'potionChargePreservationChance',
  'woodcuttingXPAddedAsFiremakingXP',
  'woodcuttingArrowShaftChance',
  'allowSignetDrops',
  'skillPetLocationChance',
  'potionCharges',
  'flatPotionCharges',
  'skillInterval',
  'flatSkillInterval',
};

/// Resolves as many woodcutting completions of [action] as fit in
/// [ticksAvailable] in one step, up to the next event that changes their
/// rates (logic/doc/batching.md). Returns the ticks used, or 0 if the next
/// completion should be stepped instead.
///
/// Only called with the action at the start of a completion. The batch
/// leaves it there, as stepping each completion and restarting would.
Tick batchWoodcutting(
  StateUpdateBuilder builder,
  WoodcuttingTree action,
  Tick ticksAvailable,
  Random random,
) {
  final plan = _WoodcuttingPlan.tryCreate(builder, action, ticksAvailable);
  if (plan == null) return 0;
  return plan.apply(builder, Sampler(random));
}

/// One item a completion may give: how often and how many.
class _ItemOdds {
  _ItemOdds(this.item, {required this.chance, required this.count});

  final Item item;

  /// Chance per completion (1 for the primary product).
  final double chance;

  /// Count each time it drops, before doubling.
  final int count;
}

class _WoodcuttingPlan {
  _WoodcuttingPlan._({
    required this.action,
    required this.interval,
    required this.completions,
    required this.primary,
    required this.doubling,
    required this.flatAdditional,
    required this.additionalChances,
    required this.drops,
    required this.token,
    required this.tokenCount,
    required this.arrowShafts,
    required this.xp,
    required this.firemakingXp,
    required this.marks,
    required this.pets,
    required this.modifiers,
  });

  final WoodcuttingTree action;
  final Tick interval;

  /// Completions until the next rate-changing event or the end of the time.
  final int completions;

  /// The logs, always given.
  final _ItemOdds primary;

  /// The chance each dropped stack is doubled.
  final double doubling;

  /// Primary products added after doubling: a flat amount, and (amount,
  /// chance) pairs.
  final int flatAdditional;
  final List<(int, double)> additionalChances;

  /// Nests and rare drops, each doubled independently.
  final List<_ItemOdds> drops;

  /// The mastery token, never doubled.
  final _ItemOdds? token;
  final int tokenCount;

  /// Arrow Shafts from the logs (a synergy), never doubled.
  final _ItemOdds? arrowShafts;

  final XpPerAction xp;
  final int firemakingXp;
  final List<(MelvorId, double)> marks;
  final List<(MelvorId, double)> pets;
  final ModifierProvider modifiers;

  static _WoodcuttingPlan? tryCreate(
    StateUpdateBuilder builder,
    WoodcuttingTree action,
    Tick ticksAvailable,
  ) {
    final state = builder.state;
    final activity = state.activeActivity;
    if (activity is! SkillActivity ||
        activity.secondaryActionId != null ||
        state.isStunned ||
        !action.isFixedDuration ||
        action.recipe.inputs.isNotEmpty) {
      return null;
    }
    final registries = builder.registries;
    final interval = state.rollDurationWithModifiers(
      action,
      Random(0), // Fixed duration: no randomness is drawn.
      registries.shop,
    );
    // The current completion must have started with today's interval, and
    // not have begun.
    if (activity.totalTicks != interval ||
        activity.remainingTicks != interval) {
      return null;
    }
    var completions = ticksAvailable ~/ interval;
    if (completions < minBatchCompletions) return null;

    // Gear that spends charges on woodcutting changes from completion to
    // completion; step it.
    for (final item in state.equipment.gearSlots.values) {
      if (item.consumesChargesOn.isNotEmpty &&
          (state.itemCharges[item.id] ?? 0) > 0) {
        return null;
      }
    }

    final modifiers = state.createActionModifierProvider(
      action,
      conditionContext: ConditionContext.empty,
      consumesOnType: null,
    );
    // Asked in the log's sale currency, as the completion asks
    // currencyGainBasedOnProduct.
    final saleCurrency = registries.items
        .byId(action.productId)
        .sellsForCurrency;
    for (final name in zeroOnlyWoodcuttingModifiers) {
      if (modifiers.actionModifier(
            name,
            skillId: action.skill.id,
            actionId: action.id.localId,
            categoryId: action.categoryId,
            currency: saleCurrency,
          ) !=
          0) {
        return null;
      }
    }
    if (_namedItemsNonZero(builder, action, modifiers)) return null;

    // The odds, read as rollAndCollectDrops does.
    var doubling = action.doublingChance(modifiers);
    if (modifiers.halveWoodcuttingDoubleChance > 0) doubling /= 2;
    doubling = doubling.clamp(0.0, 1.0);
    final flatProductBonus = modifiers
        .flatBasePrimaryProductQuantity(
          skillId: action.skill.id,
          actionId: action.id.localId,
          categoryId: action.categoryId,
        )
        .floor();
    num read(String name) => modifiers.actionModifier(
      name,
      skillId: action.skill.id,
      actionId: action.id.localId,
      categoryId: action.categoryId,
    );
    final offItem = 1.0 + modifiers.offItemChance / 100.0;

    _ItemOdds? primary;
    final drops = <_ItemOdds>[];
    final selection = state.actionState(action.id).recipeSelection(action);
    var supported = true;
    // Rare drops waiting on an item the player has never had.
    final locked = <MelvorId>{};
    for (final drop in registries.drops.allDropsForAction(action, selection)) {
      if (drop.runtimeType == Drop) {
        final simple = drop as Drop;
        final item = registries.items.byId(simple.itemId);
        if (action.recipe.outputs.containsKey(simple.itemId)) {
          if (primary != null || simple.rate < 1) {
            supported = false;
            break;
          }
          primary = _ItemOdds(
            item,
            chance: 1,
            count: simple.count + flatProductBonus,
          );
          continue;
        }
        final bonus = modifiers.randomProductChance(
          itemId: simple.itemId,
          skillId: action.skill.id,
        );
        final rate = ((simple.rate + bonus / 100.0) * offItem).clamp(0.0, 1.0);
        drops.add(
          _ItemOdds(
            item,
            chance: rate,
            count: randomProductQuantity(
              modifiers,
              action,
              ItemStack(item, count: simple.count),
            ),
          ),
        );
      } else if (drop is RareDrop) {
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
      } else {
        supported = false;
        break;
      }
    }
    final logs = primary;
    if (!supported || logs == null) return null;

    final tokenDrop = registries.drops.masteryTokenForSkill(action.skill);
    final token = tokenDrop == null
        ? null
        : _ItemOdds(
            registries.items.byId(tokenDrop.itemId),
            chance:
                (tokenDrop.dropChance(
                          builder.unlockedActionsCount(action.skill),
                        ) *
                        offItem)
                    .clamp(0.0, 1.0),
            count: 1,
          );

    final shaftChance = modifiers.woodcuttingArrowShaftChance;
    final shaftOutput = shaftChance > 0
        ? registries.fletching.arrowShaftsFromLog(action.productId)
        : null;
    final shafts = shaftOutput == null
        ? null
        : _ItemOdds(
            registries.items.byId(shaftOutput.$1),
            chance: (shaftChance / 100).clamp(0.0, 1.0),
            count: shaftOutput.$2,
          );

    // Every item the batch can give must fit in the bank.
    final possible = {
      logs.item,
      for (final d in drops)
        if (d.chance > 0) d.item,
      if (token != null && token.chance > 0) token.item,
      if (shafts != null) shafts.item,
    };
    final newStacks = possible
        .where((item) => state.inventory.countOfItem(item) == 0)
        .length;
    if (newStacks > state.inventoryRemaining) return null;
    // A drop that unlocks a locked rare drop changes the odds mid-batch.
    if (possible.any((item) => locked.contains(item.id))) return null;

    final xp = xpPerAction(state, action, modifiers);
    final fmPercent = modifiers.woodcuttingXPAddedAsFiremakingXP;
    final firemakingXp = fmPercent > 0
        ? (xp.xp * fmPercent / 100.0).round()
        : 0;

    // Stop one short of every event that changes the rates; the event's
    // completion is stepped.
    completions = _beforeRateChanges(
      builder,
      action,
      xp,
      modifiers,
      completions,
    );
    if (completions < minBatchCompletions) return null;

    return _WoodcuttingPlan._(
      action: action,
      interval: interval,
      completions: completions,
      primary: logs,
      doubling: doubling,
      flatAdditional: max(
        0,
        read('flatAdditionalPrimaryProductQuantity'),
      ).toInt(),
      additionalChances: [
        for (final (amount, name) in const [
          (1, 'additionalPrimaryProductChance'),
          (2, 'additional2PrimaryProductChance'),
          (3, 'additional3PrimaryProductChance'),
          (5, 'additional5PrimaryProductChance'),
          (8, 'additional8PrimaryProductChance'),
        ])
          (amount, (read(name) / 100).clamp(0.0, 1.0)),
      ],
      drops: drops,
      token: token,
      tokenCount: 1 + max(0, modifiers.flatMasteryTokens),
      arrowShafts: shafts,
      xp: xp,
      firemakingXp: firemakingXp,
      marks: markDiscoveryChances(
        state,
        action.skill,
        realm: action.placement.realm,
        intervalSeconds: action.masteryActionTime,
      ),
      pets: state.skillPetChances(
        action.skill,
        intervalSeconds: state.displayDurationSeconds(action),
      ),
      modifiers: modifiers,
    );
  }

  /// Whether any modifier naming specific items gives something here.
  static bool _namedItemsNonZero(
    StateUpdateBuilder builder,
    WoodcuttingTree action,
    ModifierProvider modifiers,
  ) {
    final named = builder.registries.drops.modifierItems;
    final skillId = action.skill.id;
    for (final name in const [
      additionalRandomSkillItemChanceName,
      additionalRandomSkillItemChancePerIntervalName,
      flatAdditionalSkillItemName,
      additionalItemBasedOnPrimaryQuantityChanceName,
    ]) {
      for (final itemId in named.itemsFor(name, skillId)) {
        final value = modifiers.getModifier(
          name,
          skillId: skillId,
          actionId: action.id.localId,
          itemId: itemId,
        );
        if (value != 0) return true;
      }
    }
    return false;
  }

  /// How many of [completions] can run before one changes the rates: a
  /// skill, mastery or Summoning level, a mastery pool checkpoint, the potion
  /// or a tablet running out.
  static int _beforeRateChanges(
    StateUpdateBuilder builder,
    WoodcuttingTree action,
    XpPerAction xp,
    ModifierProvider modifiers,
    int completions,
  ) {
    var limit = completions;
    final state = builder.state;
    final registries = builder.registries;

    void before(int current, int perCompletion, int? threshold) {
      if (perCompletion <= 0 || threshold == null) return;
      // Completions that keep current + k * perCompletion below threshold.
      final k = (threshold - current - 1) ~/ perCompletion;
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

    // Summoning XP from tablets can unlock familiars' marks.
    final summoning = state.skillState(Skill.summoning);
    final summoningXp = _summoningXpPerCompletion(builder, action);
    before(
      summoning.xp,
      summoningXp,
      nextLevelXp(summoning.skillLevel, summoning.levelCap),
    );

    // The potion: each completion spends at most one charge.
    final potionId = state.selectedPotions[action.skill.id];
    if (potionId != null) {
      final potion = registries.items.byId(potionId);
      final charges =
          state.inventory.countOfItem(potion) *
              state.potionMaxCharges(potion, modifiers) -
          state.potionChargesUsedForSkill(action.skill.id);
      limit = min(limit, max(0, charges - 1));
    }

    // Tablets: each completion spends at most two charges of each.
    for (final slot in const [EquipmentSlot.summon1, EquipmentSlot.summon2]) {
      if (state.equipment.gearInSlot(slot) == null) continue;
      final count = state.equipment.summonCounts[slot] ?? 0;
      limit = min(limit, max(0, count ~/ 2 - 1));
    }
    return limit;
  }

  /// Summoning XP one completion grants through its tablets, an upper
  /// bound (a relevant tablet with an active synergy).
  static int _summoningXpPerCompletion(
    StateUpdateBuilder builder,
    WoodcuttingTree action,
  ) {
    final seconds = action.meanDuration.inMilliseconds / 1000.0;
    var total = 0;
    for (final slot in const [EquipmentSlot.summon1, EquipmentSlot.summon2]) {
      final tablet = builder.state.equipment.gearInSlot(slot);
      if (tablet == null) continue;
      final summoningAction = builder.registries.summoning.actionForTablet(
        tablet.id,
      );
      if (summoningAction == null) continue;
      final level = summoningAction.unlockLevel;
      total += (seconds * level * 10 / (level + 10) * 2).round();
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
    for (final (id, isMark, at) in firsts) {
      if (at == n && at <= completions) found.add((id, isMark));
    }

    // Logs: doubling, then the additions doubling skips.
    final doubled = sampler.binomial(n, doubling);
    var logs = primary.count * (n + doubled) + flatAdditional * n;
    for (final (amount, chance) in additionalChances) {
      logs += amount * sampler.binomial(n, chance);
    }
    _give(builder, primary.item, logs);

    for (final drop in drops) {
      final times = sampler.binomial(n, drop.chance);
      if (times == 0) continue;
      final twice = sampler.binomial(times, doubling);
      _give(builder, drop.item, drop.count * (times + twice));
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
    final tokenOdds = token;
    if (tokenOdds != null) {
      final times = sampler.binomial(n, tokenOdds.chance);
      if (times > 0) {
        builder.addInventory(
          ItemStack(tokenOdds.item, count: times * tokenCount),
        );
      }
    }

    builder
      ..addActionXp(action, xp, times: n)
      ..consumeSummonChargesForSkill(action, sampler.random, completions: n)
      ..addActionTicks(action.id, n * interval);
    final potionEvent = consumesOnTypeForSkill(action.skill);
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
    builder.stats.addSkill(action.skill, SkillStat.actions, n);
    for (final (id, isMark) in found) {
      if (isMark) {
        builder.addSummoningMark(id);
      } else {
        builder.unlockPet(id);
      }
    }
    return n * interval;
  }

  void _give(StateUpdateBuilder builder, Item item, int count) {
    if (count <= 0) return;
    builder
      ..addInventory(ItemStack(item, count: count))
      ..stats.addSkill(action.skill, SkillStat.itemsGained, count);
  }
}
