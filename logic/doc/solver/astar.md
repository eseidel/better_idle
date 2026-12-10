# A* Search Algorithm

The solver uses A* search to find the minimum-tick plan to reach a goal.

## Key Pipeline Invariant

**Watch lists affect only waiting, never imply we should take an action.**

An upgrade being "watched" (for affordability timing) does NOT mean we should buy it. Only upgrades in `Candidates.buyUpgrades` are actionable.

## Algorithm Overview

```
0. Check feasibility; fail at once with a reason if the goal is out of reach
1. Initialize open set with start node
2. While open set not empty:
   a. Pop node with lowest f(n) = g(n) + h(n)
   b. If goal reached, reconstruct and return plan
   c. Enumerate candidates
   d. Generate edges (interactions + wait)
   e. For each neighbor:
      - Check dominance (skip if dominated)
      - Compute heuristic
      - Add to open set
3. Return failure if goal not reachable
```

## Node Representation

```dart
class SolverNode {
  final GlobalState state;       // Current game state
  final int ticks;               // g(n): ticks elapsed so far
  final int interactions;        // Number of 0-tick actions
  final SolverNode? parent;      // For path reconstruction
  final PlanStep? step;          // How we got here
  final int? heuristic;          // h(n): estimated remaining ticks
}
```

## Priority Queue

Nodes are ordered by f(n) = g(n) + h(n):

```dart
f(node) = node.ticks + node.heuristic
```

Tie-breaker: prefer lower g(n) (actual progress over estimates)

```dart
// If f(a) == f(b), prefer node with lower ticks
// This favors proven progress over optimistic estimates
```

## Heuristic Function

```dart
h(state) = ceil(remaining / bestUnlockedRate)
```

### Properties

- **Not admissible**: it can overestimate remaining time, so the first plan
  found is not guaranteed optimal (see below)
- **Goal-aware**: Uses goal's progress metric
- **Rate-aware**: Uses best rate among currently unlocked actions

It overestimates in two ways:

- It uses the best rate unlocked *now*. Once faster actions or tools unlock
  before the goal, the true remaining time is shorter.
- For multi-skill goals it sums per-skill times, double-counting time that
  trains two goal skills at once (cutting logs to burn trains Woodcutting
  too).

### Admissible Lower Bound

`SkillGoalLp` (`analysis/skill_goal_lp.dart`) is a true lower bound for
skill goals: a linear program over time spent on each action, with
optimistic rates (`analysis/optimistic_rates.dart`: every tool the target
level allows, best Thieving odds) for actions unlocked below each target and
the producers of their inputs. XP rows need the remaining XP; item rows make
inputs come from producers or the bank, so shared activities (cutting logs
to burn) count once. It replaced the closed-form `SkillGoalBound`, which it
matches on single-skill goals and beats on multi-skill ones (WC 50 + FM 50:
172,749 vs 143,260 ticks). `bin/solver_e2e.dart` prints it next to each plan, and the
end-to-end test checks no plan or run beats it.

It is not the search heuristic. Searching with it was tried, plain and as
weighted A* (f = g + w*h, w = 1.5 to 3): Smithing 30 took 4,000+ expanded
nodes and 20s+ (vs 25 nodes), and WC 50 + FM 50 and WC 20 + Fish 20 + Cook 20
hit the 20,000-node cap. Plans currently land at roughly 1.2-3x the bound
(WC 10: 3,462 vs 2,770; WC 50 + FM 50: 348,611 vs 143,260), and the bound is
itself loose, so the true gap is unknown. [redesign.md](redesign.md) covers
the replacement.

### For Skill Goals

```dart
remaining = targetXp - currentXp
bestRate = maxXpPerTick among unlocked actions for that skill
h = remaining / bestRate
```

### For Multi-Skill Goals

```dart
h = sum of h(subgoal) for each unfinished subgoal
```

Uses `getBestRateForSkill()` to compute per-skill estimates.

### For Consuming Skills

Account for producer throughput so the rate is sustainable:

```dart
// For each unlocked consumer, find best producer and cap rate
sustainableRate = consumerXp / (producerTime + consumerTime)
h = remaining / sustainableRate
```

## Edge Generation

Each node generates two types of edges:

### 1. Interaction Edges (0-tick)

```dart
for candidate in candidates.switchToActivities:
  yield SwitchActivity(candidate)

for upgrade in candidates.buyUpgrades:
  if affordable(upgrade, state):
    yield BuyShopItem(upgrade)

if candidates.shouldEmitSellCandidate && goal.isSellRelevant:
  yield SellItems(candidates.sellPolicy)
```

Interactions are generated via `availableInteractions()` which checks:
- Action is unlocked
- Not already on that action
- Can afford purchase
- Has inventory to sell

### 2. Wait Edge (N-tick)

```dart
dt = nextDecisionDelta(state, candidates.watch, goal)
newState = advance(state, dt)
yield WaitStep(dt, waitFor)
```

## Decision Delta Calculation

`nextDecisionDelta()` computes the soonest "interesting" time:

```dart
dt = min(
  timeUntilGoal,
  timeUntilUpgradeAffordable,     // From watch.upgradePurchaseIds
  timeUntilActionUnlocks,         // From watch.lockedActivityIds
  timeUntilInventoryFull,         // If watch.inventory
  timeUntilInputsDepleted,        // For consuming actions
  timeUntilInputsAvailable,       // For watch.consumingActivityIds
  timeUntilNextLevel,
  timeUntilNextMasteryBoundary,
  timeUntilDeath,                 // For thieving
)
```

**Key invariant**: dt=0 only if immediate interaction is available

## Dominance Pruning

States are pruned if dominated by another state with:
- Same or fewer ticks AND
- Same or more progress

### Pareto Frontier

For each bucket key, maintain a Pareto frontier of (ticks, progress) points:

```dart
// New point (t, p) is dominated if any existing point (t', p') has:
// t' <= t AND p' >= p

// When adding a point, remove any points it dominates
```

This dramatically reduces the state space.

## State Bucketing

States are grouped by structural features (not exact values):

```dart
class _BucketKey {
  final String activityName;
  final Map<Skill, int> skillLevels;  // Goal-relevant only
  final int axeLevel;
  final int rodLevel;
  final int pickLevel;
  final int hpBucket;         // For thieving (if shouldTrackHp)
  final int masteryLevel;     // For thieving (if shouldTrackMastery)
  final int inventoryBucket;  // For consuming skills (if shouldTrackInventory)
}
```

Bucket sizes:
- Gold: 50 GP intervals (`_goldBucketSize`)
- HP: 10 HP intervals (`_hpBucketSize`)
- Inventory: 10 item intervals (`_inventoryBucketSize`)

### Goal-Scoped Bucketing

Only track skills relevant to the goal:
- GP goal: all skills (coarse GP bucket)
- Skill goal: only target skill
- Multi-skill goal: only target skills

## Debug Assertions

The solver includes debug-only assertions that catch bugs early:

```dart
// Check state validity (non-negative GP, HP, inventory)
_assertValidState(state);

// Check delta ticks are non-negative
_assertNonNegativeDelta(deltaTicks, context);

// Check progress is monotonic (XP never decreases)
_assertMonotonicProgress(before, after, context);
```

## Caching

### Rate Cache

```dart
class _RateCache {
  double getBestUnlockedRate(GlobalState state);
  double getBestRateForSkill(GlobalState state, Skill targetSkill);
  RateZeroReason? getZeroReason(GlobalState state);
}

// Key includes:
// - Skill levels (affect unlocks)
// - Tool tiers (affect durations)
```

### Candidate Cache

Candidates are cached per capability level in `enumerate_candidates.dart`.

## Algorithm Performance

Default limits to prevent runaway searches:
- Max expanded nodes: 200,000 (`defaultMaxExpandedNodes`)
- Max queue size: 500,000 (`defaultMaxQueueSize`)

Typical metrics:
- Expanded nodes: 100-10,000
- Branching factor: 3-8
- Nodes/second: 1,000-10,000

### Performance Factors

**Good**:
- Macro expansion (reduces branching)
- Dominance pruning (eliminates dominated states)
- Tight heuristics (focuses search)

**Bad**:
- Many viable alternatives (high branching)
- Weak heuristics (explores too much)
- Consuming skills (complex producer-consumer modeling)

## solve() Function

```dart
SolverResult solve(
  GlobalState initialState,
  Goal goal, {
  bool collectDiagnostics = false,
  int maxExpandedNodes = defaultMaxExpandedNodes,
  int maxQueueSize = defaultMaxQueueSize,
})
```

### Returns

```dart
sealed class SolverResult {
  final SolverProfile? profile;
}

class SolverSuccess extends SolverResult {
  final Plan plan;
  final GlobalState terminalState;  // State at end of plan (from search)
}

class SolverFailed extends SolverResult {
  final SolverFailure failure;
}
```

### Failure Modes

```dart
class SolverFailure {
  final String reason;
  final int expandedNodes;
  final int enqueuedNodes;
  final int? bestCredits;  // Best progress achieved
}
```

- Infeasible goal, before any search (see below)
- Node limit exceeded
- Queue size limit exceeded
- Empty queue (no path to goal exists)
- Zero rate (can't make progress - stuck state), including any unfinished
  skill of a multi-skill goal

### Feasibility Pre-Pass

`checkFeasibility` (`analysis/feasibility.dart`) walks the producer graph
before the search: an action counts if some recipe's inputs all come from
counted actions or the starting inventory. Two passes:

1. Optimistic about levels (a skill that can be trained can reach any
   level). A goal skill no counted action trains is unreachable, e.g.
   "Crafting 10 is unreachable: Leather Gloves needs Leather, which comes
   from the shop or combat drops, which the solver does not plan".
2. At current levels. The solver does not train one skill to unlock an
   input for another, so a goal skill that needs that fails, naming where
   the input comes from: "Herblore 20 needs another skill trained first ...
   Bird Nests Potion needs Garum Herb, which comes from Merchant (Thieving
   31) ...".

Shop purchases, combat drops and Farming are indexed as sources so reasons
name them, but they do not make an action count until the solver plans them.
