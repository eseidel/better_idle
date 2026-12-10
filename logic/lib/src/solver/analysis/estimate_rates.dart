/// Rate estimation: computes expected flows per tick for the current state.
///
/// ## Flows, Not Value
///
/// [estimateRates] returns **expected flows per tick**, measured on the
/// engine by `RateOracle` (see measured_rates.dart):
/// - Direct GP per tick (coins from thieving)
/// - Items per tick (including drops from tables)
/// - XP per tick (skill and mastery)
/// - HP loss per tick (for hazard modeling)
///
/// It must NOT encode "sell everything" or any goal policy.
/// Conversion of items → value belongs to [ValueModel].
///
/// ## Drop Handling
///
/// Drops are represented in [Rates.itemFlowsPerTick] rather than immediately
/// turned into GP here. This allows different [ValueModel]s to value items
/// differently (e.g., sell price vs shadow price for crafting chains).
library;

import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/xp.dart';
import 'package:logic/src/solver/analysis/measured_rates.dart';
import 'package:logic/src/solver/analysis/next_decision_delta.dart';
import 'package:logic/src/solver/analysis/wait_for.dart';
import 'package:logic/src/solver/core/value_model.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/township_state.dart' show ticksPerHour;
import 'package:logic/src/township_update.dart';
import 'package:meta/meta.dart';

/// Expected rates (flows) for the current state, used by the planner.
///
/// This class reports **flows** without assuming any particular valuation
/// policy. Use a [ValueModel] to convert flows into a scalar value.
@immutable
class Rates {
  const Rates({
    required this.directGpPerTick,
    required this.itemFlowsPerTick,
    required this.xpPerTickBySkill,
    required this.itemTypesPerTick,
    this.itemsConsumedPerTick = const {},
    this.hpLossPerTick = 0,
    this.masteryXpPerTick = 0,
    this.actionId,
  });

  /// Empty rates with all values at zero.
  static const empty = Rates(
    directGpPerTick: 0,
    itemFlowsPerTick: {},
    xpPerTickBySkill: {},
    itemTypesPerTick: 0,
  );

  /// Direct GP per tick (e.g., thieving gold, not from selling items).
  final double directGpPerTick;

  /// Expected item flows per tick: item name -> expected count per tick.
  /// Includes both action outputs and skill-level/global drops.
  final Map<MelvorId, double> itemFlowsPerTick;

  /// Expected items consumed per tick for consuming actions (firemaking, etc).
  /// Maps item ID to expected consumption rate per tick.
  final Map<MelvorId, double> itemsConsumedPerTick;

  /// Expected XP per tick for each skill from current activity.
  final Map<Skill, double> xpPerTickBySkill;

  /// Expected unique item types generated per tick (for inventory fill).
  /// This is a rough estimate - assumes one item type per action completion.
  final double itemTypesPerTick;

  /// Expected HP loss per tick (for thieving hazard model).
  /// Zero for non-hazardous activities.
  final double hpLossPerTick;

  /// Expected mastery XP per tick for the current action.
  final double masteryXpPerTick;

  /// The name of the action these rates are for (for mastery tracking).
  final ActionId? actionId;

  /// Computes ticks to produce [needed] units at [rate] per tick.
  ///
  /// Returns 0 if already satisfied ([needed] <= 0).
  /// Returns [infTicks] if [rate] is zero or negative (impossible to produce).
  int ticksForRate(num needed, double rate) {
    if (needed <= 0) return 0;
    if (rate <= 0) return infTicks;
    return (needed / rate).ceil();
  }

  /// Computes ticks until inventory fills given current [freeSlots].
  ///
  /// Returns 0 if already full ([freeSlots] <= 0).
  /// Returns [infTicks] if no new item types are being produced.
  int ticksUntilInventoryFull(int freeSlots) {
    if (freeSlots <= 0) return 0;
    if (itemTypesPerTick <= 0) return infTicks;
    return (freeSlots / itemTypesPerTick).floor();
  }
}

/// Computes the expected ticks until death for thieving.
/// Returns null if no HP loss is expected (safe activity or full health regen).
int? ticksUntilDeath(GlobalState state, Rates rates) {
  if (rates.hpLossPerTick <= 0) return null;

  // HP available before death (current HP - 1, since death occurs at 0)
  final hpAvailable = state.playerHp - 1;
  if (hpAvailable <= 0) return 0; // Already at 1 HP, next hit kills

  return (hpAvailable / rates.hpLossPerTick).floor();
}

/// Adjusts rates to account for death cycle overhead in thieving.
///
/// For activities with HP loss, the long-run effective rate is reduced
/// because time is "lost" to death and restart. This function computes
/// the steady-state rate assuming auto-restart after death.
///
/// Returns the original rates if no death risk, or adjusted rates if
/// death will occur.
Rates deathCycleAdjustedRates(
  GlobalState state,
  Rates rates, {
  int restartOverheadTicks = 0,
}) {
  if (rates.hpLossPerTick <= 0) return rates; // No death risk

  final ticksToDeath = ticksUntilDeath(state, rates);
  if (ticksToDeath == null || ticksToDeath <= 0) return Rates.empty; // Dead

  final ticksPerCycle = ticksToDeath + restartOverheadTicks;
  final cycleRatio = ticksToDeath / ticksPerCycle; // Fraction of cycle alive

  // Adjust all flow rates by the cycle ratio
  return Rates(
    directGpPerTick: rates.directGpPerTick * cycleRatio,
    itemFlowsPerTick: rates.itemFlowsPerTick.map(
      (k, v) => MapEntry(k, v * cycleRatio),
    ),
    itemsConsumedPerTick: rates.itemsConsumedPerTick.map(
      (k, v) => MapEntry(k, v * cycleRatio),
    ),
    xpPerTickBySkill: rates.xpPerTickBySkill.map(
      (k, v) => MapEntry(k, v * cycleRatio),
    ),
    itemTypesPerTick: rates.itemTypesPerTick * cycleRatio,
    hpLossPerTick: rates.hpLossPerTick, // Keep original for death calculations
    masteryXpPerTick: rates.masteryXpPerTick * cycleRatio,
    actionId: rates.actionId,
  );
}

/// Computes ticks until the next skill level for the current activity's skill.
/// Returns null if no XP is being gained or already at max level.
int? ticksUntilNextSkillLevel(GlobalState state, Rates rates) {
  // The activity's skill, not background XP such as Township's.
  final actionId = rates.actionId;
  if (actionId == null) return null;
  final action = state.registries.actionById(actionId);
  if (action is! SkillAction) return null;
  final skill = action.skill;
  final xpRate = rates.xpPerTickBySkill[skill] ?? 0;

  if (xpRate <= 0) return null;

  final skillState = state.skillState(skill);
  final currentLevel = skillState.skillLevel;

  // Check if at max level
  if (currentLevel >= maxLevel) return null;

  final currentXp = skillState.xp;
  final nextLevelXp = startXpForLevel(currentLevel + 1);
  final xpNeeded = nextLevelXp - currentXp;

  if (xpNeeded <= 0) return 0; // Already have enough XP

  return (xpNeeded / xpRate).ceil();
}

/// Computes ticks until the next mastery level for the current action.
/// Returns null if no mastery XP is being gained or already at max level.
int? ticksUntilNextMasteryLevel(GlobalState state, Rates rates) {
  if (rates.masteryXpPerTick <= 0 || rates.actionId == null) return null;

  final actionState = state.actionState(rates.actionId!);
  final currentLevel = actionState.masteryLevel;

  // Check if at max mastery level (99)
  if (currentLevel >= 99) return null;

  final currentXp = actionState.masteryXp;
  final nextLevelXp = startXpForLevel(currentLevel + 1);
  final xpNeeded = nextLevelXp - currentXp;

  if (xpNeeded <= 0) return 0; // Already have enough XP

  return (xpNeeded / rates.masteryXpPerTick).ceil();
}

/// Expected rates for doing [actionId] from [state], whatever is active.
///
/// Measured on the engine by [RateOracle] and cached; non-skill actions
/// (combat) have no rates here.
Rates estimateRatesForAction(GlobalState state, ActionId actionId) {
  final action = state.registries.actionById(actionId);
  if (action is! SkillAction) return Rates.empty;
  return RateOracle.of(state.registries).ratesFor(state, action);
}

/// [itemId] made per tick by [action] from [state], as an output or a drop,
/// at its measured rates.
double outputPerTick(GlobalState state, SkillAction action, MelvorId itemId) {
  final rates = RateOracle.of(state.registries).ratesFor(state, action);
  return rates.itemFlowsPerTick[itemId] ?? 0;
}

/// Completions of [action] to make [quantity] of [itemId]: by the recipe
/// when it outputs the item, else at the measured rate (a drop, such as a
/// herb from thieving). One per item when it makes none.
int actionsToProduce(
  GlobalState state,
  SkillAction action,
  MelvorId itemId,
  int quantity,
) {
  final perAction =
      action.recipe.outputs[itemId]?.toDouble() ??
      outputPerTick(state, action, itemId) *
          state.meanDurationWithModifiers(action);
  return perAction > 0 ? (quantity / perAction).ceil() : quantity;
}

/// Ticks for [actionId] to make [quantity] more of [itemId] from [state], at
/// its measured output rate; [infTicks] if it makes none.
int ticksToProduce(
  GlobalState state,
  ActionId actionId,
  MelvorId itemId,
  num quantity,
) {
  final rates = estimateRatesForAction(state, actionId);
  return rates.ticksForRate(quantity, rates.itemFlowsPerTick[itemId] ?? 0);
}

/// Estimates expected rates (flows) for the current state.
///
/// Combines the active action's item flows, XP and direct GP with
/// background income that accrues whatever the player is doing: Township's
/// hourly GP and Township XP.
///
/// Note: This function reports **flows** without assuming any valuation
/// policy. Use a [ValueModel] to convert flows into a scalar value.
Rates estimateRates(GlobalState state) =>
    _withBackgroundIncome(state, _activityRates(state));

/// Adds Township's expected hourly income to [rates].
Rates _withBackgroundIncome(GlobalState state, Rates rates) {
  final income = townshipIncomePerUpdate(
    state.township,
    state.registries.township,
    modifiers: state.townshipModifiers,
  );
  if (income.gp <= 0 && income.xp <= 0) return rates;
  final xpPerTickBySkill = Map<Skill, double>.from(rates.xpPerTickBySkill);
  if (income.xp > 0) {
    xpPerTickBySkill.update(
      Skill.town,
      (xp) => xp + income.xp / ticksPerHour,
      ifAbsent: () => income.xp / ticksPerHour,
    );
  }
  return Rates(
    directGpPerTick: rates.directGpPerTick + income.gp / ticksPerHour,
    itemFlowsPerTick: rates.itemFlowsPerTick,
    itemsConsumedPerTick: rates.itemsConsumedPerTick,
    xpPerTickBySkill: xpPerTickBySkill,
    itemTypesPerTick: rates.itemTypesPerTick,
    hpLossPerTick: rates.hpLossPerTick,
    masteryXpPerTick: rates.masteryXpPerTick,
    actionId: rates.actionId,
  );
}

/// The active action's expected rates, or zero rates if there is none.
Rates _activityRates(GlobalState state) {
  final activeActionId = state.currentActionId;
  if (activeActionId == null) return Rates.empty;
  return estimateRatesForAction(state, activeActionId);
}

/// Finds the best action from [actionIds] that maximizes a rate function.
///
/// This is a generic helper for "find best action by rate" patterns.
/// Returns null if no actions match the criteria.
///
/// Parameters:
/// - [state]: Current game state
/// - [actionIds]: Candidate action IDs to consider
/// - [rateExtractor]: Function to extract the rate to maximize from [Rates]
/// - [skill]: Filter actions to this skill (optional)
/// - [canStartAction]: Additional filter for action viability (optional)
ActionId? findBestActionByRate(
  GlobalState state,
  Iterable<ActionId> actionIds, {
  required double Function(Rates) rateExtractor,
  Skill? skill,
  bool Function(GlobalState, Action)? canStartAction,
}) {
  final registries = state.registries;
  ActionId? best;
  double bestRate = 0;

  for (final actionId in actionIds) {
    final action = registries.actionById(actionId);

    // Filter by skill if specified
    if (skill != null) {
      if (action is! SkillAction || action.skill != skill) continue;
    }

    // Check if action can be started (if filter specified)
    if (canStartAction != null && !canStartAction(state, action)) continue;

    final rates = estimateRatesForAction(state, actionId);
    final rate = rateExtractor(rates);
    if (rate > bestRate) {
      bestRate = rate;
      best = actionId;
    }
  }

  return best;
}

/// Estimates the number of ticks for an action to satisfy a wait condition.
///
/// This is a helper for the common pattern of:
/// `estimateRatesForAction(state, actionId)` -> `waitFor.estimateTicks()`
int estimateTicksForActionWait(
  GlobalState state,
  ActionId actionId,
  WaitFor waitFor,
) {
  final rates = estimateRatesForAction(state, actionId);
  return waitFor.estimateTicks(state, rates);
}
