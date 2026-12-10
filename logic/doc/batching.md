# Batching completions in fast-forward

Status: Woodcutting, Firemaking, Fishing, Mining, Cooking, Thieving (sure pickpockets), Smithing, Fletching, Crafting,
Herblore, Runecrafting, Summoning and Astrology are batched
(`lib/src/batching/`); the rest step. Builds on the cached modifier table (#383) and the tick loop
updating its maps in place (#396).

## Problem

Offline progress and the solver replay play one completion at a time.
`_consumeTicksCore` already jumps from event to event rather than tick to
tick, but every completion of a 3-second Normal Tree still runs the whole
pipeline: modifier lookups, preservation, drop rolls, doubling, XP, mastery,
summoning charges, potion charges, mark and pet rolls, and a dozen state
copies. A week away from woodcutting is about 200,000 completions. On the web
(dart2js) a late-game woodcutting completion still costs about 0.2ms after
#383 and #396, so a one-day resume takes about 40 seconds there and a week
about five minutes.

The player was away; nobody watched those completions one by one. Between two
events that change the rates, every completion is drawn from the same
distribution, so N of them can be drawn at once.

## Idea

Split the time away into stretches inside which nothing that affects the
per-completion outcome changes, and resolve each stretch in one step:

1. From the current state, compute the per-completion **rates**: interval,
   input cost, preservation chance, each drop's probability and quantity,
   doubling chance, XP and mastery XP per completion, charges used per
   completion.
2. Compute how many completions `n` fit before the next **rate-changing
   event** (below) or the end of the time away, whichever is first.
3. Draw the outcome of `n` completions from the right distributions and
   apply it once.
4. Apply the event (if that is why the stretch ended) by stepping a single
   completion the normal way, then repeat.

## Rate-changing events

Each must be predictable as a count of completions from the current state, or
bounded conservatively:

| Event | Completions until it |
|---|---|
| Skill level up | XP to next level / XP per completion (deterministic) |
| Mastery level up (the action's) | mastery XP to next level / mastery XP per completion |
| Mastery pool crosses 10/25/50/95% | pool XP to threshold / pool XP per completion |
| Inputs run out | inputs held / inputs per completion, divided by `1 - preservation` as an upper bound; stop one short and step |
| Bank full (a new item stack) | only when a drop is not already banked; step the first time each new item appears |
| Potion runs out | charges left (charge preservation makes it later, never earlier) |
| Summoning tablet runs out | charges left / charges per completion |
| Pet found | probability per completion; draw the completion index of the first success from a geometric distribution and end the stretch there |
| Summoning mark found | same, geometric |
| Township or farming update, bonfire end, HP regen | already background events with known tick times; end the stretch at the next one |

Rates also depend on the clock (`updatedAt` advances, but nothing reads it
during play) and on random durations; see below.

Events whose first occurrence is random (pets, marks) are drawn up front with
a geometric distribution, so the batch both preserves their probability and
stops exactly where they happen, letting the modifiers they unlock apply from
then on.

## Drawing n completions

- **Counts of independent successes** (a drop with chance p, doubling,
  preservation, gem/nest rolls): `Binomial(n, p)`. For large n use a normal
  approximation or an exact rejection sampler; for small n·p use inversion,
  which keeps rare drops exact: a 1/10,000 drop over 3,000 completions comes
  out 0 most of the time and occasionally 1 or 2, exactly as stepping would.
- **Weighted drop tables** (one of k outcomes per completion): `Multinomial`,
  drawn as a chain of binomials.
- **Quantities** with a min..max range per drop: the sum of `Binomial` count
  uniform draws; for large counts a normal approximation with the exact mean
  and variance.
- **Variable intervals** (min/max duration): the number of completions that
  fit in T ticks is a renewal count; draw the sum of n uniform durations
  (Irwin-Hall, normal for large n) and adjust n by one if it overshoots. Most
  skilling actions have a fixed interval, so this is the rare case.
- **XP, mastery XP, pool XP, charges**: deterministic per completion, so
  `n * perCompletion`; doubled items do not change XP.

## Activities that keep stepping

Batching only covers activities whose completions are independent and
identically distributed between events. These stay one completion (or one
hit) at a time:

- **Combat**, dungeons and strongholds: HP, enemy HP, auto-eat, death,
  respawn, slayer tasks and conditional modifiers change hit to hit.
- **Thieving** against an NPC the player can fail against: a failure stuns
  and damages, and each attempt depends on HP (#1046). A sure pickpocket
  batches.
- **Mining** (batched since, see below): rocks deplete after a number of
  swings and respawn; rock HP couples completions.
- **Agility**: obstacles of a course differ and run in sequence.
- **Alt Magic** and any action with item-charge or rune preservation that
  changes what is consumed per completion: batch only once preservation is
  modelled as a per-completion probability like the rest.

A per-action-type allow-list keeps the decision explicit, so a new skill
steps by default until someone shows it is safe to batch. The capabilities in
`action_capabilities.md`'s target design are a natural home for it.

## Effects on RNG and tests

- The random sequence changes for batched activities: the same seed gives a
  different but equally likely result. Tests that pin exact outcomes after
  long fixed-seed runs (counts of logs, exact XP with doubling) will need new
  expectations or a tolerance. Tests of short runs (below the first stretch
  long enough to batch, e.g. fewer than ~10 completions) are unaffected if
  batching only starts above a minimum `n`.
- Keep stepping available as the reference: `consumeTicks(..., batch: false)`.
  Add statistical tests comparing many seeded batched runs with stepped runs
  (mean and variance of items, XP, pets found per hour) within confidence
  bounds, plus exact tests for the deterministic parts (XP, charges, levels
  reached).
- The solver's rate estimates (`estimate_rates.dart`) already model expected
  rates; batching makes the simulator agree with them by construction, which
  is a useful cross-check.
- Save format is unchanged.

## Expected gain

Per stretch the cost is a handful of binomial draws instead of n full
completions. A late-game woodcutter has stretches of hundreds to thousands of
completions between mastery levels and potion refills, so 50-200x on skilling
resumes on top of #383 and #396, and a multi-day web resume in well under a
second. Combat and failing pickpockets gain nothing from this and rely on the
modifier table, combat stats caching and in-place state instead.

## Order of work

1. Factor each batchable skill's completion into "compute rates" and "apply
   one completion" so both stepping and batching use the same rates.
2. A `Sampler` with binomial, multinomial and geometric draws, tested
   against their distributions. Done: `lib/src/batching/sampler.dart`.
3. Batch woodcutting and fishing first (fixed interval, simple drop tables),
   with the statistical tests; then the production skills limited by inputs.
   Done for the skills below.
4. Extend the event list as other systems land (Township tasks, item charges).

## As built

`batchCompletions` (`lib/src/batching/skill_batch.dart`) runs from
`_processSkillForeground` when the builder allows batching
(`consumeManyTicks(batch: true)`, the default for resumes; every other caller
steps). It covers the skills `completeAction` completes with nothing of their
own between completions: Woodcutting (one tree), Firemaking, Fishing,
Mining (rocks, not veins), Smithing, Fletching, Crafting, Herblore, Runecrafting,
Summoning and Astrology, and Cooking and Thieving (below). Agility, Alt.
Magic and Archaeology step. A Firemaking batch ends when a burning bonfire
burns out or an oil coating runs out, so their modifiers hold for the whole
batch and the relight or re-oiling (which spend logs or oil) is stepped; the share of the log's price
(`firemakingLogCurrencyGain`) is the same every completion.

Mining walks its swings one by one as integer steps, drawing each swing's
damage (`noMiningNodeDamageChance`), and stops before a swing that could
deplete the rock; that swing and the respawn are stepped. A stepping
iteration is one swing: the damage lands first, then the rock heals for the
swing's ticks if it had already lost HP when the swing began. The walk
follows that order exactly and tells the tick loop it already healed the
rock (`StateUpdateBuilder.rockRegenApplied`). The active rock's regen timer
does not end the stretch.

The odds come from the same functions stepping rolls with
(`itemDoublingChance`, `randomProductRate`, `fishingCatchChances`,
`preservationChance`, `intervalWithModifiers`, `bonusRuneRolls`,
`namedItemChances`, `flatNamedItems`, `meteoriteChance`, `miningGemRate`,
`miningBarOdds`, `bonusCoal`, `gemVeinChance` and `gemVeinSizes`; #703).
Two guards catch a modifier the batch does not know:

- Any modifier the batch does not model must be zero (`zeroOnlyModifiers`),
  or the completion steps.
- A test records every modifier a stepped completion of each batched skill
  reads, on a fresh and a late-game save, and fails if one is in neither
  `batchedModifiers` nor `zeroOnlyModifiers`.

A stretch is batched only when at least 16 completions fit before the next
deterministic event: levels, mastery, pool checkpoint, potion or tablet
running out, Summoning level, the inputs for one more completion, and the
next background timer. Marks and pets are then drawn as geometric
first-success indices and end the batch on the completion that finds them,
so a draw is never thrown away (throwing away a draw that showed an early
find would bias finds later).

What one stretch of n completions draws:

- Primary products: the +1 chance and base percentage split n into two base
  amounts, each doubled by a binomial and multiplied by the item multiplier
  (`SkillAction.itemMultiplier`), then the flat and chance additions; fish
  split again into raw and cooked first.
- Random products, rare drops (signet halves swapped in) and Herblore's
  mastery tier: a binomial each, then a binomial for doubling if the item is
  doubled at all (`SkillAction.doublingOf`: nests and rare drops are not).
- Fishing catches: a multinomial splits n into fish, junk and special
  catches (one exclusive roll each, `FishingCatchChances`). The fish are the
  primary product; junk and specials draw a multinomial over their table,
  sums of uniform quantities, doubled and mastery-doubled stacks summed
  again, and a binomial for the extra special item. Junk catches get the
  junk XP (`junkCatchXp`) and no Strength XP.
- Inputs and currency costs: a binomial for the completions preservation
  does not save.
- Mastery tokens, arrow shafts, bonus runes and Herblore's random-tier
  potion (`PickRoll`), the items modifiers name
  (`additionalRandomSkillItemChance`) and Astrology's meteorites (summed
  vein HP): binomials, never doubled. `flatAdditionalSkillItem` gives n
  times its count.
- Gems (a table) and gem veins (the `gemVeinRolls` stepping makes): a
  binomial, then a multinomial over size and vein together, and the
  summed HP for each pair.
- Fishing's random intervals: a multinomial over the base rolls, then a
  fresh roll for the next completion, as a restart rolls.
- A primary product's share of its sale price: `currencyGainBasedOnProduct`
  pays for every stack; Crafting's and Fishing's chances are binomials of
  a fixed payment. A fletched stack sold on the spot is a binomial, and
  its price a multinomial over the sizes the stack can come to (doubling,
  mastery doubling and the primary quantity modifiers), so a sold stack
  is not kept. An urn that may come out enchanted steps.

Astrology's starfalls (no loaded constellation locates them yet), ores
that give abyssal gem veins (untested until the bench saves reach the
abyssal realm, #892), gear that spends charges, a second tree, nest
jewelry, random gems, and items based on the primary quantity step for
now (#608).

The batching tests load every expansion, so the modifier guard and the
batched-vs-stepped comparisons reach code only an expansion enables
(meteorites, expansion gear's named items). They compare runs with the
skill's pets already found: a pet changes the rest of a run, a rare event
30 runs cannot compare, and has a test of its own.

## Cooking

A cook succeeds or burns (`completeCookingAction`); it rolls no drops. A
batch of n cooks draws the successes as a binomial: they get XP, the
product, and the perfect item for a binomial share of them, with
`additionalPerfectItemChance` on top. The burnt ones give only
`flatCoalGainedOnCookingFailure` coal. Marks and pets are rolled only on a
success, so their per-cook chance is multiplied by the success chance, and
the cook that finds one is a success.

Passive areas run alongside the active cook (`PassiveCookingBatch`): a
passive cook is deterministic, so the batch counts the ones that complete
in its ticks, spends their inputs and gives their products as stepping
would, and the passive timers no longer end the batch. It steps instead
while a passive area could run out of ingredients in the batch, or shares
an item with the active recipe.

With auto-equip food on, cooked food goes to the food slot already holding
it. Food that would take an empty slot is stepped until it has one, so the
order in which the product and the perfect item claim slots stays the
same.

Stepping cooks miss some of Melvor's rewards (rare drops, mastery tokens;
#1024). The batch mirrors stepping until that is fixed.

## Thieving

Only a pickpocket the player cannot fail (`thievingSuccessChance` of 1)
batches: a failure stuns and damages, and HP, auto-eat and death couple
everything after it (#1046). It also steps while a Leprechaun synergy
reshapes the rewards, the Jester's Hat pays for rare finds, the easter egg
can drop, or a modifier changes the NPC's common drops
(`thievingLootIsPlain`).

A sure pickpocket is then like any other completion. Its common loot is a
table (a binomial, a multinomial over the entries, summed quantities), and
its area and NPC drops are binomials, each doubled with sleight of hand
added to the doubling chance. Each currency's roll is uniform between its
floor (`minThievingCurrencyGain`) and the NPC's maximum. The modifiers round
each roll, so the batch draws a multinomial over the rolls and sums each
roll's reward.

