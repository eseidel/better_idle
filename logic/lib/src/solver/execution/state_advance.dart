/// State advancement for the solver.
///
/// Provides O(1) expected-value advancement for planning.
library;

import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/solver/analysis/estimate_rates.dart';
import 'package:logic/src/solver/analysis/measured_rates.dart';
import 'package:logic/src/solver/analysis/next_decision_delta.dart'
    show infTicks;
import 'package:logic/src/solver/analysis/wait_for.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/inventory.dart';

// ---------------------------------------------------------------------------
// Debug invariant assertions
// ---------------------------------------------------------------------------

/// Asserts that the game state is valid (debug only).
///
/// Checks:
/// - GP is non-negative
/// - All inventory item counts are non-negative
/// - Player HP is non-negative
///
/// These assertions catch bugs early: if the solver or simulator produces
/// invalid states, this will fail fast with a clear error message.
void assertValidState(GlobalState state) {
  assert(state.gp >= 0, 'Negative GP: ${state.gp}');
  assert(state.playerHp >= 0, 'Negative HP: ${state.playerHp}');
  for (final stack in state.inventory.items) {
    assert(stack.count >= 0, 'Negative inventory count for ${stack.item.name}');
  }
  for (final entry in state.skillStates.entries) {
    assert(
      entry.value.xp >= 0,
      'Negative XP for ${entry.key}: ${entry.value.xp}',
    );
  }
}

/// Asserts that delta ticks are non-negative (debug only).
void assertNonNegativeDelta(int deltaTicks, String context) {
  assert(deltaTicks >= 0, 'Negative deltaTicks ($deltaTicks) in $context');
}

/// Asserts that progress is monotonic between two states (debug only).
///
/// XP should never decrease, GP can decrease (via purchases).
void assertMonotonicProgress(
  GlobalState before,
  GlobalState after,
  String context,
) {
  for (final skill in before.skillStates.keys) {
    final beforeXp = before.skillState(skill).xp;
    final afterXp = after.skillState(skill).xp;
    assert(
      afterXp >= beforeXp,
      'XP decreased for $skill ($beforeXp -> $afterXp) in $context',
    );
  }
}

/// Result of advancing expected state.
typedef AdvanceResult = ({GlobalState state, int deaths});

/// Checks if an activity can be modeled with expected-value rates.
/// Returns true for non-combat skill activities (including consuming actions).
bool _isRateModelable(GlobalState state) {
  final activeActionId = state.currentActionId;
  if (activeActionId == null) return false;

  final action = state.registries.actionById(activeActionId);

  // Only skill actions (non-combat) are rate-modelable
  if (action is! SkillAction) return false;

  return true;
}

/// Whole units expected from [perTick] over [ticks]. The small allowance
/// keeps `ticksForRate`'s ceil and this floor consistent: producing for the
/// ticks a quantity needs yields that quantity despite rounding error.
int _expectedCount(double perTick, int ticks) =>
    (perTick * ticks + 1e-6).floor();

/// The fractional amount expected from [perTick] over [ticks], for skill XP
/// (fractional like the game's). The same allowance as [_expectedCount]
/// keeps the ticks `ticksForRate` asks for from landing a hair short.
double _expectedAmount(double perTick, int ticks) => perTick * ticks + 1e-6;

/// O(1) expected-value fast-forward for rate-modelable activities.
/// Updates gold and skill XP based on expected rates without full simulation.
///
/// For thieving (activities with death risk), uses a continuous model that
/// incorporates death cycles into the effective rates. This avoids discrete
/// death events that would require activity restarts and cause solver churn.
///
/// Returns the new state and the number of expected deaths.
AdvanceResult advanceExpected(GlobalState state, int deltaTicks) {
  assertNonNegativeDelta(deltaTicks, 'advanceExpected');
  assertValidState(state);

  if (deltaTicks <= 0) return (state: state, deaths: 0);

  final rawRates = estimateRates(state);

  // For activities with death risk, use cycle-adjusted rates.
  // This models the long-run average including death/restart cycles,
  // avoiding discrete death events that would stop the activity.
  final ticksToDeath = ticksUntilDeath(state, rawRates);
  final hasDeathRisk = ticksToDeath != null && ticksToDeath > 0;

  // Use cycle-adjusted rates if there's death risk, otherwise raw rates
  final rates = hasDeathRisk
      ? deathCycleAdjustedRates(state, rawRates)
      : rawRates;

  // GP is NOT updated from item production. Items stay as items in inventory
  // until explicitly sold via SellItems interaction.
  //
  // For affordability checks during planning, use effectiveCredits(state,
  // policy) which computes: state.gp + sellableValue(inventory).
  //
  // This ensures GlobalState.gp always represents actual GP, matching
  // execution.
  final newGp = state.gp;

  // Compute expected skill XP gains
  final newSkillStates = Map<Skill, SkillState>.from(state.skillStates);
  for (final entry in rates.xpPerTickBySkill.entries) {
    final skill = entry.key;
    final xpPerTick = entry.value;
    if (xpPerTick > 0 && deltaTicks > 0) {
      final xpGain = _expectedAmount(xpPerTick, deltaTicks);
      final current = state.skillState(skill);
      final newXp = current.xp + xpGain;
      newSkillStates[skill] = current.copyWith(xp: newXp);
    }
  }

  // Compute expected mastery XP gains, fractional like the game's.
  var newActionStates = state.actionStates;
  if (rates.masteryXpPerTick > 0 && rates.actionId != null) {
    final masteryXpGain = rates.masteryXpPerTick * deltaTicks;
    if (masteryXpGain > 0) {
      final actionId = rates.actionId!;
      final currentActionState = state.actionState(actionId);
      final newMasteryXp = currentActionState.masteryXp + masteryXpGain;
      newActionStates = Map.from(state.actionStates);
      newActionStates[actionId] = currentActionState.copyWith(
        masteryXp: newMasteryXp,
      );
    }
  }

  // Estimate expected deaths during this period (for tracking/display)
  final expectedDeaths = hasDeathRisk ? deltaTicks ~/ ticksToDeath : 0;

  // Build currencies map with updated GP
  final newCurrencies = Map<Currency, int>.from(state.currencies);
  newCurrencies[Currency.gp] = newGp;

  // Update inventory with expected item gains
  // This is important for consuming skills where items need to be tracked
  // Skip items not in the registry (e.g., skill drops like Ash)
  final itemRegistry = state.registries.items;
  var newInventory = state.inventory;
  for (final entry in rates.itemFlowsPerTick.entries) {
    final itemId = entry.key;
    final flowRate = entry.value;
    final expectedCount = _expectedCount(flowRate, deltaTicks);
    if (expectedCount > 0) {
      final item = itemRegistry.byId(itemId);
      newInventory = newInventory.adding(ItemStack(item, count: expectedCount));
    }
  }

  // Subtract consumed items
  for (final entry in rates.itemsConsumedPerTick.entries) {
    final itemId = entry.key;
    final consumeRate = entry.value;
    final consumedCount = _expectedCount(consumeRate, deltaTicks);
    if (consumedCount > 0) {
      final item = itemRegistry.byId(itemId);
      newInventory = newInventory.removing(
        ItemStack(item, count: consumedCount),
      );
    }
  }

  // Note: HP is not tracked in the continuous model - death cycles are
  // absorbed into the rate adjustment. Activity continues without stopping.
  final newState = state.copyWith(
    currencies: newCurrencies,
    skillStates: newSkillStates,
    actionStates: newActionStates,
    inventory: newInventory,
  );

  assertValidState(newState);
  assertMonotonicProgress(state, newState, 'advanceExpected');

  return (state: newState, deaths: expectedDeaths);
}

/// Advances the game state deterministically by a given number of ticks.
///
/// Always uses O(1) expected-value advance, never falls back to stochastic
/// simulation. Use this for planning/solver where deterministic state
/// projection is required.
///
/// For non-rate-modelable activities (combat), returns the state unchanged
/// with zero deaths - the caller should handle these cases explicitly.
AdvanceResult advanceDeterministic(GlobalState state, int deltaTicks) {
  assertNonNegativeDelta(deltaTicks, 'advanceDeterministic');
  assertValidState(state);

  if (deltaTicks <= 0) return (state: state, deaths: 0);

  final AdvanceResult result;
  if (_isRateModelable(state)) {
    result = advanceExpected(state, deltaTicks);
  } else {
    // For non-rate-modelable activities, return unchanged state.
    // The caller should handle combat/complex activities explicitly.
    result = (state: state, deaths: 0);
  }

  assertValidState(result.state);
  assertMonotonicProgress(state, result.state, 'advanceDeterministic');
  return result;
}

/// Result of [advanceUntil]: the projected state, the ticks it took and the
/// expected deaths on the way.
typedef IntegratedAdvance = ({GlobalState state, int ticks, int deaths});

/// Most segments [advanceUntil] takes before finishing at the last rates.
const int maxAdvanceSegments = 400;

/// Advances [state] on its active action until [waitFor] holds, measuring
/// rates afresh each time the action's skill level or mastery band changes,
/// so a long stretch earns the faster rates it grows into (thieving stealth
/// and cooking success climb with mastery, #388, #302).
///
/// Returns null if [waitFor] can't be reached at the current rates.
IntegratedAdvance? advanceUntil(GlobalState state, WaitFor waitFor) {
  var current = state;
  var ticks = 0;
  var deaths = 0;
  for (var segment = 0; ; segment++) {
    final rates = estimateRates(current);
    final remaining = waitFor.estimateTicks(current, rates);
    if (remaining <= 0) break;
    if (remaining >= infTicks) return null;
    final step = segment + 1 >= maxAdvanceSegments
        ? remaining
        : min(remaining, _ticksUntilRatesChange(current, rates));
    final advanced = advanceDeterministic(current, step);
    current = advanced.state;
    deaths += advanced.deaths;
    ticks += step;
    if (step == remaining) break;
  }
  return (state: current, ticks: ticks, deaths: deaths);
}

/// Ticks until the active action's measured rates may change: the next
/// skill level or the next mastery band. At least one tick.
int _ticksUntilRatesChange(GlobalState state, Rates rates) {
  var ticks = ticksUntilNextSkillLevel(state, rates) ?? infTicks;
  final actionId = rates.actionId;
  if (actionId != null && rates.masteryXpPerTick > 0) {
    final mastery = state.actionState(actionId);
    final bandXp = RateKey.nextMasteryBandXp(mastery.masteryLevel);
    if (bandXp != null) {
      final needed = bandXp - mastery.masteryXp;
      ticks = min(ticks, (needed / rates.masteryXpPerTick).ceil());
    }
  }
  return max(1, ticks);
}
