# Solver Redesign

Status: proposed. Implementation waits for the engine's fast playback
(event skipping / expected-value batching), which the rate model below
depends on.

## Decision

Replace A* over expected-value states with four parts:

1. **Rates from the engine.** One source of truth for what an activity
   yields per tick, measured from the engine's own playback, not a second
   hand-written simulator.
2. **A production graph** (exists today as the feasibility pre-pass) that
   says what can be made from what, and fails fast with a reason.
3. **A linear program over rates** that picks how to split time between
   activities, and gives the lower bound for free.
4. **A policy run by a replanning controller.** The policy turns the LP's
   answer into the next action from any state; the controller runs it on
   the engine and re-solves when reality drifts from the plan.

A plan stops being a list of steps that must be replayed exactly. It becomes
a schedule of time shares plus the trajectory it expects. Execution follows
the policy and checks progress against that trajectory.

## Why

The C4 work under #289 made the current solver honest: an end-to-end
plan-vs-actual suite (`bin/solver_e2e.dart`), closed-loop replanning,
feasibility checks and an admissible bound. It also showed where the design
runs out:

| Goal | Lower bound | Planned | Actual | Gap to bound |
|---|---|---|---|---|
| WC 10 | 2,770 | 3,462 | 3,480 | 1.25x |
| WC 50 | 131,733 | 225,072 | 225,090 | 1.71x |
| FM 30 | 11,993 | 24,262 | 21,800 | 2.0x |
| Cook 30 | 19,510 | 49,094 | 59,422 | 2.5x |
| Smith 30 | 14,748 | 32,065 | 35,070 | 2.2x |
| WC 50 + FM 50 | 143,260 | 348,611 | 286,357 | 2.4x |
| Thieving 30 | 27,731 | 75,983 | 50,010 | 2.7x |
| WC 20 + Fish 20 + Cook 20 | 16,950 | 49,944 | 51,109 | 2.9x |

- **Drift comes from the rate model, not the search.** Cook +21%, Smith
  +9%, FM -10% and Thieving -34% (#302, #388). `estimateRates` and
  `advanceExpected` re-implement the engine by hand and freeze rates at the
  start of each macro, so they miss mastery, consuming-skill bonuses and
  anything added to the engine later. Township income was missing until
  #395. Every engine feature has to be added twice, and the second copy
  drifts.
- **Search can't close the gap.** Searching with the admissible bound
  (plain or weighted A*, w = 1.5 to 3) took 4,000+ nodes and 20s+ on
  Smith 30 and hit the 20,000-node cap on two multi-skill goals, while plan
  quality barely moved (Smith 30: 30,785 vs 32,065). The state space holds
  many near-equivalent states that differ only in inventory counts and
  timing, and a loose bound can't prune them.
- **Most of the code serves the search.** The solver is about 19,000
  lines: candidate enumeration, macros, watch sets, dominance buckets and
  boundary plumbing, all there to make A* over raw states tractable.
- **Multi-skill goals are an allocation problem.** WC 50 + FM 50 asks how
  much time to spend chopping versus burning, and which logs. That is a
  linear program, and solving it with a search over discrete steps double
  counts shared work (the old heuristic) or explodes (the admissible one).

## 1. Rates from the engine

```dart
abstract interface class RateOracle {
  /// Expected per-tick flows for doing [activity] from [state], over a
  /// horizon long enough to average out randomness.
  ActivityRates ratesFor(GlobalState state, Activity activity);
}
```

`ActivityRates` holds XP per skill, mastery XP, items produced and
consumed, GP, HP loss and deaths per tick, which is the current `Rates`
without the hand-written derivation. The implementation runs the engine's
expected-value playback for the activity over a fixed horizon (for example
an hour of game time) from a copy of `state` and divides. Background
income (Township, farming plots, passive cooking) comes along because the
engine already applies it.

Rates change at discrete points: level unlocks, tool purchases, mastery
levels that change a rate (Thieving stealth, #388). The oracle caches by
the inputs that matter, (activity, skill level band, tool tier, relevant
mastery band), so the LP can ask for many rates cheaply. A cache miss costs
one engine playback, which is why this waits for fast playback.

`estimateRates`, `advanceExpected`, `deathCycleAdjustedRates` and
`RateCache` go away.

## 2. Production graph

`analysis/feasibility.dart` already builds a fixed point over producers,
inputs, shop items, combat drops and farming. Extend it into an explicit
graph: activity nodes, item nodes, edges weighted by the oracle's rates. It
keeps its current job (fail fast with a reason) and becomes the LP's
constraint matrix.

## 3. Linear program over rates

Within one *stage* (a span where no unlock or purchase changes any rate),
choose time `t_a >= 0` for each activity `a` to minimise total time `T`:

```
minimise   T = sum_a t_a
subject to sum_a t_a * xp_ai           >= R_i   for each goal skill i
           sum_a t_a * (out_aj - in_aj) >= -inv_j for each item j
           sum_a t_a * gp_a            >= cost of purchases in this stage
```

`xp_ai` is the XP per tick activity `a` gives skill `i`, which handles
shared work (burning logs you cut) without double counting. Item rows keep
consumers fed by producers or stock. The GP row pays for planned tool
upgrades by selling or thieving.

The problem is tiny (tens of activities, a few skill and item rows), so a
small dense simplex in Dart solves it in microseconds; no dependency needed.

**Stages.** Rates change at unlock levels and purchases, so a whole goal is
a sequence of stages. Solve it greedily: run the LP with the rates of the
current stage, follow it until the next rate-changing level, re-solve. That
is the controller's normal replanning, not a separate mechanism.

**Purchases** are the one real search. Whether and when to buy each tool
tier is a small decision tree (a handful of tiers per skill). Score each
option by LP time including the GP needed; take the best. This replaces
the upgrade ranking that divided GP by XP rate (`enumerate_candidates`).

**Lower bound.** The LP with every rate set to its best by the goal level
is a valid lower bound on the whole goal. It replaces `SkillGoalBound` and
is tighter, because it respects item balance (Cook's fish must be caught).

## 4. Policy and controller

The **policy** is a pure function from state to the next decision:

```dart
abstract interface class Policy {
  Decision next(GlobalState state);
}
```

Built from an LP solution, it runs the activity furthest behind its time
share, switches to a producer when the consumer's inputs run out, sells
when the inventory is full or GP is needed for a planned purchase, buys the
purchase once affordable, and eats or retreats when HP is low. Deaths,
inventory pressure and stuck inputs become rules here, not replan
boundaries.

The **controller** runs the policy on the engine:

```
solve LP for current stage -> policy
loop:
  run the policy on the engine until the next decision or checkpoint
  if goal reached: done
  if a rate-changing level/purchase happened, or progress drifts from the
     LP's expected trajectory by more than a tolerance: re-solve
  if no progress for a stuck window: fail with the policy's reason
```

Reported planned ticks are the LP's expected total at the first solve;
actual ticks are the engine's. The e2e suite compares them exactly as it
does today.

## What stays, what goes

| Stays | Goes |
|---|---|
| `Goal` types, interactions (buy, sell, switch) | A* search, node buckets, dominance pruning |
| Feasibility pre-pass, grown into the production graph | Candidate enumeration, macros, `WatchSet`, `next_decision_delta` |
| `plan_vs_actual` e2e suite and `bin/solver_e2e.dart` | `estimateRates`, `advanceExpected`, `RateCache` |
| `consumeUntil`-style stuck detection, inside the controller | Replan-boundary plumbing for routine events (deaths, inventory full) |
| | `SkillGoalBound`, once the LP bound replaces it |

The meta planner (`solver/meta`) decomposes long goals into phases and calls
the solver as an oracle. With an LP it can ask for time-to-goal directly,
so it gets simpler, but it is out of scope here.

## Migration

Each step lands on its own and must keep the e2e suite green (known-bad
cases may only improve):

1. `RateOracle` over the engine's fast playback, tested against today's
   `estimateRates` on single-skill activities; differences are the known
   biases (#302, #388).
2. A dense simplex and the LP for one stage; a test that its bound is at or
   below every e2e plan and at or above `SkillGoalBound`.
3. Policy and controller behind a flag, solving single-skill goals; e2e run
   with both solvers side by side.
4. Multi-skill goals and purchases. Switch the default once the new solver
   matches or beats the old on every e2e goal.
5. Delete the A* solver and its supporting code.

## Open questions

- **Horizon for engine rates.** Too short and rare drops are noisy; too
  long and caching misses get expensive. Start at an hour of game time and
  measure variance on the e2e goals.
- **Combat.** The rate oracle covers combat for free (the engine simulates
  it), but the policy needs food, equipment and retreat rules. This is the
  biggest new surface and probably its own design.
- **Goals that need another skill first** (Herblore needs Thieving 31 or
  Farming, #305). The production graph knows the chain; the LP can include
  the prerequisite skill's training as a stage. Worth confirming on the
  Herblore e2e case before committing to the shape.
