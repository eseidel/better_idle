# Solver Redesign

Status: proposed. Implementation waits for the engine's fast playback
(event skipping / expected-value batching), which the rate model below
depends on.

## Decision

Replace A* over expected-value states with two layers. A **strategic
layer** decides which permanent investments to make and in what order, and
splits a long goal into phases. A **tactical layer** executes one phase,
built from four parts:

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

The far goal is "what is the fastest path to 100% completion". The questions
that decide it are strategic, and today's solver cannot even ask them: is it
worth building every Agility obstacle and pillar before training anything
else, when to train Firemaking, which shop, Astrology, pet, mastery-pool and
Township upgrades pay back and in what order. Section 5 is that layer.

**Milestones.** "99 Woodcutting" and "99 in every gathering skill" are the
concrete targets on the way; `bin/solver_e2e.dart --long` runs both, and
each step below is judged by them as well as by the short goals. Baseline
(A* solver, seed 42):

| Goal | LP bound | Planned | Actual | Wall |
|---|---|---|---|---|
| WC 99 | 4,887,912 | 19,710,925 | 19,446,450 | 15s |
| Gathering 99 (WC, Fishing, Mining, Thieving) | 24,004,161 | - | - | 174s, fails at the 20,000-node cap |

WC 99 runs at 4x its bound. The bound assumes every axe is owned for free,
so part of that gap is the bound, and part is the investment question
section 5 is for.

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
is a valid lower bound on the whole goal. It replaced `SkillGoalBound`
(as `SkillGoalLp`) and is tighter, because it respects item balance (Cook's fish must be caught).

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

## 5. Strategic layer: investments and phases

The tactical layer answers "how fast can I reach these levels with what I
have". Long goals turn on a different question: "what should I acquire
first so that everything after it is faster". That is a choice over a
small set of **investments**, scored with the same rates and LP.

### Investments

An investment is a permanent change to the state that changes future
rates, with a cost to acquire it:

| kind | examples | cost | effect |
|---|---|---|---|
| shop purchase | axe, pickaxe, rod tiers; skill upgrades; bank slots | GP | interval or output modifiers |
| Agility course | an obstacle in a slot; a pillar | GP, items, Agility levels | global and skill modifiers |
| Astrology | constellation modifiers | Astrology training, stardust | skill modifiers |
| mastery pool | 10/25/50/95% checkpoints | mastery pool XP (spent or earned) | skill-wide modifiers |
| Township | buildings, worship | resources, GP, Township levels | modifiers and passive income |
| pets, summoning | a pet; a familiar tablet | luck, or Summoning training and shards | modifiers |
| unlocks | a level that unlocks a better action | training time | a new, faster activity |

```dart
abstract interface class Investment {
  /// Prerequisites not yet met (levels, other investments), for the graph.
  List<Requirement> requirements(GlobalState state);

  /// What acquiring it costs from [state]: GP, items, training goals.
  Cost cost(GlobalState state);

  /// [state] with the investment applied, for re-measuring rates.
  GlobalState apply(GlobalState state);
}
```

Every investment is described as data the engine already understands
(modifiers, purchases, levels), so its effect is measured, not modelled:
apply it to a copy of the state, ask the rate oracle again. Nothing in this
layer knows what an axe does.

### Scoring

For a goal `G` and state `s`, let `T(s, G)` be the LP's time to reach `G`
(section 3). An investment `I` is worth taking now when

```
payback(I) = T(s, G) - (acquire(I, s) + T(apply(I, s), G)) > 0
```

where `acquire` is the time to pay its cost: training time for level
requirements, and for GP or items the LP time with the extra rows. The
greedy step takes the investment with the best payback per tick of
acquisition, applies it, and repeats until nothing pays back. Because `T`
covers *the rest of the goal*, an Agility obstacle that speeds every skill
by 5% scores against all remaining training, which is exactly the "is it
worth doing all the pillars first" question.

Greedy is not optimal when investments interact (two pillars that only pay
back together, or a purchase that is good only after an unlock). Use a
short beam search (width 3 to 5, depth 2 to 3) over the candidate set
where greedy and beam disagree; the candidate set is small, tens of items,
because most investments are unreachable or dominated at any one time.

Cost of scoring: each candidate needs one LP solve and one oracle lookup
per affected activity. With cached rates that is microseconds per LP, so
scoring every candidate at every phase boundary is affordable.

### Phases

A **phase** is a span with a fixed set of investments and a target: "train
Woodcutting to 35 (Willow to Teak unlock), then buy the steel axe". The
strategic layer emits phases; the tactical layer executes each one with its
own LP, policy and controller, and returns the state it reached. Phase
boundaries are where rates change discontinuously: an unlock level, an
investment acquired, a goal component met.

For a goal like "99 in every gathering skill", the strategic plan is a list
of phases interleaving training and investments:

```
1. WC to 15, Fish to 20                 (unlock better actions)
2. buy Iron axe, Iron rod               (payback: 9h on the rest)
3. Agility to 10, build obstacle 1      (payback: 2.1h)
...
```

This replaced the meta planner (`solver/meta`, deleted): its milestones and
phases are this layer, with the LP standing in for the A* oracle it called.

### Reporting

The output answers the questions directly: the investment order with each
one's payback, the phase list with expected durations, and for any
investment *not* taken, why (never pays back, or pays back less than the
alternatives). That makes "when should I train Firemaking" an inspectable
answer rather than an emergent property of a search.

## What stays, what goes

| Stays | Goes |
|---|---|
| `Goal` types, interactions (buy, sell, switch) | A* search, node buckets, dominance pruning |
| Feasibility pre-pass, grown into the production graph | Candidate enumeration, macros, `WatchSet`, `next_decision_delta` |
| `plan_vs_actual` e2e suite and `bin/solver_e2e.dart` | `estimateRates`, `advanceExpected`, `RateCache` |
| `consumeUntil`-style stuck detection, inside the controller | Replan-boundary plumbing for routine events (deaths, inventory full) |
| | ~~`SkillGoalBound`~~ (replaced by `SkillGoalLp`) |

The meta planner (`solver/meta`) was replaced by the strategic layer
(section 5), which keeps its phase idea and asks the LP for time-to-goal
instead of calling A*; it has been deleted.

## Migration

Each step lands on its own and must keep the e2e suite green (known-bad
cases may only improve):

1. ~~`RateOracle` over the engine~~: `analysis/measured_rates.dart`
   measures each action in short windows on today's engine (fast playback
   wasn't needed: a measurement is a few milliseconds) and caches by level,
   mastery band and modifier sources. `estimateRates` and the consuming
   macro's cycle read it; `advanceUntil` re-measures per level and band.
   Fixed #302 and #388 (and #321): every e2e goal drifts under 10%.
   Candidate ranking reads it too (#585), and actions whose rates don't
   change with the skill level (all but Thieving) are measured once for
   every level (#586).
2. ~~A dense simplex and the LP for one stage~~: `lp/covering_lp.dart` and
   `analysis/skill_goal_lp.dart`, fed by optimistic rates until the oracle
   lands. Its bound matched `SkillGoalBound` on every single-skill e2e goal
   and beat it on the multi-skill ones, so it replaced it.
3. Policy and controller behind a flag, solving single-skill goals; e2e run
   with both solvers side by side.
4. Multi-skill goals and purchases. Switch the default once the new solver
   matches or beats the old on every e2e goal.
5. Strategic layer over shop purchases and unlock levels; "99 Woodcutting"
   in the e2e table, solved in seconds. Started: `analysis/stage_lp.dart`
   is the stage LP over measured rates, with sell columns and a GP row,
   and its producers come from the production graph (`producersOf`, drops
   included). `strategy/projection.dart` follows it stage by stage (`T`),
   buying planned purchases as selling the output pays for them, and
   `strategy/investments.dart` picks purchases greedily by payback.
   `strategy/controller.dart` runs the plan on the engine: each round
   re-solves the stage LP and plays its actions for their time shares,
   producers first, until the next unlock level or affordable purchase.
   It sells the surplus when the bank fills and rests when thieving runs
   out of HP. The e2e tool prints this beside the A* results. It solves
   Gathering 99 (#617), which the A* can't.
   Finding: the LP bound for WC 99 (4.9M) owns every axe from tick 0,
   ignoring their level requirements. With unlimited GP the projection is
   still 9.07M, so the gap to the bound comes from the bound, not from
   purchase timing.
6. More investment kinds (Agility, mastery pool checkpoints, Astrology,
   Township, pets); "99 in every gathering skill" in the e2e table.
   Farming (#443) started: `analysis/farming_rates.dart` measures each
   crop's flows per plot-tick on the engine, the stage LP grows crops in
   columns bounded by the unlocked plots (a crop grows while the player
   does something else), with a wait column for when only crops need
   time, and `strategy/plot_tending.dart` harvests and replants for the
   controller. Crops join when Farming XP, a crop's product or GP is
   needed, and farming plots are investments (`PlotInvestment`). Farming
   99 from fresh: 187.5M ticks with the starting plot, 7.5M planned with
   plots, 6.8M run. Gathering 99 with Farming comes next.
7. Delete the A* solver and its supporting code. The meta planner and its
   A* oracle are gone (#398).

Steps that need only the data, not fast playback, can start now: the
production graph, the simplex and LP (fed by today's `estimateRates` until
the oracle lands, which already gives a lower bound and a time-share
guide), and the investment catalogue.

## Open questions

- ~~**Horizon for engine rates.**~~ 200 completions in chunks from a
  canonical state, with rare drops from the drop tables (`rates.md`).
- **Combat.** The rate oracle covers combat for free (the engine simulates
  it), but the policy needs food, equipment and retreat rules. This is the
  biggest new surface and probably its own design.
- **Investments with uncertain effects.** Pets are random and some
  modifiers are conditional (on a category, an area, a potion being
  active). The oracle measures the conditional ones correctly; random
  acquisitions need an expected-time cost, not a payback.
- **Horizon for payback.** Scoring against the full remaining goal can
  favour investments that only pay back near 100% completion. Score against
  the current milestone, and against the full goal only as a tie-break.
- **Goals that need another skill first** (Herblore needs Thieving 31 or
  Farming, #305). The production graph knows the chain; the LP can include
  the prerequisite skill's training as a stage. Worth confirming on the
  Herblore e2e case before committing to the shape.
