# Rate Estimation

Rate estimation calculates the expected output per tick for each action. This is the foundation for comparing actions and computing heuristics.

## The Rates Structure

```dart
class Rates {
  final double directGpPerTick;           // Coins from actions (thieving)
  final Map<MelvorId, double> itemFlowsPerTick;  // Items produced
  final Map<MelvorId, double> itemsConsumedPerTick;  // Inputs consumed
  final Map<Skill, double> xpPerTickBySkill;  // XP by skill
  final double masteryXpPerTick;          // Mastery XP
  final double hpLossPerTick;             // HP damage (thieving)
  final double itemTypesPerTick;          // For inventory estimation
  final ActionId? actionId;               // Action these rates are for
}
```

## Design Principle: Flows, Not Value

`estimateRates` returns **expected flows per tick**:
- Direct GP per tick (coins from thieving)
- Items per tick (including drops from tables)
- XP per tick (skill and mastery)
- HP loss per tick (for hazard modeling)

It must NOT encode "sell everything" or any goal policy. Conversion of items → value belongs to `ValueModel`.

Drops are represented in `itemFlowsPerTick` rather than immediately turned into GP. This allows different `ValueModel`s to value items differently.

## Measured, Not Modelled

`estimateRatesForAction` asks `RateOracle` (`analysis/measured_rates.dart`),
which plays the action on the engine and divides what changed by the ticks
that passed. Nothing about the game's rules is written twice: cooking burns,
thieving stealth and stuns, preservation, doubling, mining rock depletion and
every interval modifier come from the engine.

A measurement:

1. Starts from a canonical copy of the state: skill XP at the start of its
   level, mastery XP in the middle of its mastery band, only the action's
   inputs in the bank (enough for the window), full health, no Township.
2. Plays 8 chunks of 25 completions with a fixed seed, each from the
   canonical state, so XP gained inside the measurement doesn't level the
   skill and blur the rate into the next level's. A chunk that stops early
   (a death, a full bank) counts the ticks it ran.
3. Divides XP, mastery XP, GP, items made and used, and HP lost by ticks.
   Items seen fewer than 25 times (bird nests, gems) take the drop tables'
   expectation per successful completion instead, so their value doesn't
   swing with the seed.

Results are cached per registries by `RateKey`: the action and recipe, the
skill level, the mastery band (5 levels), the mastery pool checkpoint, shop
purchases, and the identity of the collections that make modifiers (gear,
pets, astrology, agility, potions, summoning, Township). Township's income is
added analytically by `estimateRates`.

## Rates Change as You Train

A rate holds for one level and one mastery band. `advanceUntil`
(`execution/state_advance.dart`) projects a stretch of training segment by
segment, re-measuring at each level and band, so a macro earns the faster
rates it grows into (thieving success and cooking burns both improve with
mastery). Consuming macros do the same over a cycle of consuming plus making
the inputs through their whole chain.

## estimateRates() Functions

```dart
/// Estimates rates for the currently active action
Rates estimateRates(GlobalState state)

/// Estimates rates for a specific action (regardless of active action)
Rates estimateRatesForAction(GlobalState state, ActionId actionId)
```

### Returns

`Rates` object with all flow rates normalized to per-tick values. Returns `Rates.empty` if no action is active or action is not a `SkillAction`.

### Example

For "Cut Oak Logs" with a 30-tick duration:
- Base XP: 37.5 per action
- Logs: 1 per action
- With iron axe: 27-tick duration

```dart
rates.xpPerTickBySkill[Skill.woodcutting] = 37.5 / 27  // ~1.39 XP/tick
rates.itemFlowsPerTick[oakLogsId] = 1 / 27  // ~0.037 logs/tick
```

## Utility Functions

### Death Cycle Modeling

```dart
/// Computes ticks until death for thieving
int? ticksUntilDeath(GlobalState state, Rates rates)

/// Adjusts rates to account for death cycle overhead
Rates deathCycleAdjustedRates(GlobalState state, Rates rates, {int restartOverheadTicks = 0})
```

### Level-Up Timing

```dart
/// Computes ticks until next skill level
int? ticksUntilNextSkillLevel(GlobalState state, Rates rates)

/// Computes ticks until next mastery level
int? ticksUntilNextMasteryLevel(GlobalState state, Rates rates)
```

## Rate Caching

`RateOracle` caches measurements (above). The A* heuristic's `RateCache`
separately caches the best unlocked rate by skill levels and tool tiers.

## Value Model Layer

Rates are converted to scalar values by `ValueModel`:

```dart
abstract class ValueModel {
  double valuePerTick(GlobalState state, Rates rates);
  double itemValue(GlobalState state, MelvorId itemId);
}

class SellEverythingForGpValueModel extends ValueModel {
  double valuePerTick(GlobalState state, Rates rates) {
    var value = rates.directGpPerTick;
    // Add value from items produced
    for (final entry in rates.itemFlowsPerTick.entries) {
      value += entry.value * itemValue(state, entry.key);
    }
    // Subtract value from items consumed (opportunity cost)
    for (final entry in rates.itemsConsumedPerTick.entries) {
      value -= entry.value * itemValue(state, entry.key);
    }
    return value;
  }

  double itemValue(GlobalState state, MelvorId itemId) {
    return state.registries.items.byId(itemId).sellsFor.toDouble();
  }
}

/// Stub for future shadow-pricing implementation
class ShadowPriceValueModel extends ValueModel { ... }

// Default instance used throughout solver
const defaultValueModel = SellEverythingForGpValueModel();
```

This separation keeps rate calculation mechanical while valuation is goal-dependent.
