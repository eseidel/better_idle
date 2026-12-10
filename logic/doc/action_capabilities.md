<!-- cspell:words Runecrafting Herblore Fletching Defence masterable performable -->

# Action and Action-State Design

What is wrong with how actions and their state are modelled, what they should
look like, and the order of the refactors that get there. Every stage is a
small, behavior-preserving PR.

| stage | what | status |
|---|---|---|
| 1 | `masteryActionTime` supplied by each action | landed ([#277](https://github.com/eseidel/better_idle/pull/277)) |
| 2 | activities stop copying the recipe choice | landed ([#323](https://github.com/eseidel/better_idle/pull/323)) |
| 3 | `Masterable` interface; mastery queries return it | landed ([#336](https://github.com/eseidel/better_idle/pull/336)) |
| 4 | `FarmingCrop` leaves `SkillAction`; `canBeActiveAction` dies | landed ([#339](https://github.com/eseidel/better_idle/pull/339)) |
| 5 | combat state lives only on `CombatActivity` | landed ([#349](https://github.com/eseidel/better_idle/pull/349)) |
| 5b | tick loop works on `CombatProgressState` directly | landed ([#811](https://github.com/eseidel/better_idle/pull/811)) |
| 6 | `Recipe` extracted from `SkillAction` | landed ([#351](https://github.com/eseidel/better_idle/issues/351)) |

## Problems

### On the action side

**`SkillAction` bundles four capabilities that vary independently.** `Action`
has three members - `id`, `name`, `skill`. Everything else lives on
`SkillAction`, which 15 classes extend:

| capability | members |
|---|---|
| **trainable** | `xp`, `unlockLevel` |
| **performable** | `minDuration`, `maxDuration`, `meanDuration`, `rollDuration` |
| **recipe** | `inputs`, `outputs`, `alternativeRecipes`, `categoryId` |
| **masterable** | `masteryActionTime`, and membership in the skill's mastery list |

| | trainable | performable | recipe | masterable |
|---|:---:|:---:|:---:|:---:|
| 13 ordinary skill actions | yes | yes | yes | yes |
| Astrology | yes | yes | **empty maps** | yes |
| Alt. Magic | yes | yes | **empty maps** | **no** |
| `FarmingCrop` | yes | **no** | yes (seed to product) | yes |
| `CombatAction` (outside) | no | yes | no | no |

**A crop pretends to be performable.** To earn mastery, `FarmingCrop` had to
become a `SkillAction` ([#275](https://github.com/eseidel/better_idle/pull/275)),
so its growth interval is stored as `minDuration`/`maxDuration` and a
`canBeActiveAction` boolean keeps it out of `actionsForSkill`. Nothing stops a
crop from reaching `rollDuration`, `startAction` or the solver's rate
estimates; the boolean asks politely where a type should refuse. A crop's
interval is a background growth timer, not the period of a bar the player
drives.

**Mastery is typed on the wrong thing.** The mastery formula, pool cap and
unlocked-action count take `SkillAction` and the registry's mastery list is a
`List<SkillAction>`, though all they read is `id`, `skill`, `unlockLevel` and
`masteryActionTime`. That is why the crop had to pretend.

**Two recipe maps are permanently empty.** Astrology and Alt. Magic never pass
`inputs` or `outputs` and inherit `const {}`. Harmless today, but every
caller that iterates recipes has to tolerate actions that have none.

`Trainable` is not worth separating. Everything masterable is trainable, and
the one action that is neither (`CombatAction`) levels skills through combat
XP rules that will never share a mixin. It folds into `Masterable`.

### On the state side

`ActionState` mirrors `SkillAction`: one record per `ActionId` holding four
things with four different lifetimes.

| field | lifetime | belongs |
|---|---|---|
| `masteryXp` | permanent progress | here |
| `selectedRecipeIndex` | a remembered player choice | here |
| `cumulativeTicks` | a statistic | here for now |
| `combat` | in-flight combat timers and monster HP | **the activity** |

**Combat state has two homes.** `CombatActivity` carries `context` (which
monster, dungeon index) and `progress` (monster HP, attack timers, spawn
timer). `ActionState.combat` (`CombatActionState`) carries the same numbers
again plus its own `dungeonId` and `dungeonMonsterIndex`.
`StateUpdateBuilder.updateCombatState` writes both on every combat step and
the tick loop and combat screen read the `ActionState` copy, so the activity is mostly a mirror
that exists to be serialized. Because the copy is keyed by monster, every
monster ever fought keeps its last fight's HP and timers in the save, and a
dungeon run's index lives in two places that can disagree.

**The recipe choice has two homes.** `ActionState.selectedRecipeIndex` is
the remembered choice and is what every reader uses (`recipeSelection`).
`SkillActivity` and `CookingActivity` each copy it in at `startAction`,
serialize it, and never read it. The doc comment on `ActionId` describes the
copy as the real one. A player who changes recipe mid-action updates one and
not the other.

**Identity is spelled three ways.** `SkillActivity` stores `(Skill, MelvorId)`,
`CookingActivity` and `AgilityActivity` store `ActionId`, `CombatActivity`
stores a bare monster `MelvorId` inside its context, and
`GlobalState.currentActionId` reassembles an `ActionId` from whichever it gets.
Changing this is a save-format change for little gain, so it stays, but new
activities should store an `ActionId`.

**Per-skill state has no single rule.** `skillStates` holds XP and the
mastery pool; each skill with more state gets a top-level field on
`GlobalState` (`miningState`, `cooking`, `agility`, `summoning`, `astrology`,
`bonfire`, `township`), except farming, which is split across `plotStates`
and `unlockedPlots`. One typed field per skill is fine in Dart and moving them
under one roof would touch every lane for no behavior; the rule going
forward is one field per skill, named for the skill.

## Target design

### Actions

```dart
abstract class Action { ActionId id; String name; Skill skill; }

/// An action whose completions earn skill XP and mastery.
abstract interface class Masterable implements Action {
  int get xp;
  int get unlockLevel;
  double get masteryActionTime;
  MelvorId? get categoryId;
}

class SkillAction extends Action implements Masterable { /* durations, recipe */ }
class FarmingCrop extends Action implements Masterable { /* growth interval */ }
class CombatAction extends Action { /* attack speed, loot */ }
```

Registry queries return the narrow type:

```dart
List<SkillAction> actionsForSkill(Skill skill);        // performable
List<Masterable>  masteryActionsForSkill(Skill skill); // includes crops
```

The mastery formula, pool cap, unlocked count and the spend-mastery dialog
take `Masterable`. `canBeActiveAction` is gone: a crop is absent from
`actionsForSkill` because it is not a `SkillAction`.

`SkillAction` remains "performable skill action". It is still the type the
solver names everywhere, and Dart has no intersection types
(`T extends Performable & Recipe` cannot be spelled), so dissolving it into
mixins would leave 39 solver files with nothing to name. Alt. Magic stays a
`SkillAction` and is kept out of mastery by `Skill.hasMastery`, as today.

**Durations.** A bar period is the one meaning of "duration" on an action.
Fishing is the only ranged one, which is a variation inside `SkillAction`, not
a separate concept. Mining respawn and thieving stun are the actor pausing and
already live in state objects. A crop's growth interval is its own field on
`FarmingCrop`, counted down by `PlotState`; it never claims to be a duration.

**Recipe** (stage 6, landed). `inputs`, `outputs` and the alternative costs
live in a `Recipe` value (`action.recipe`), which owns the selection logic
(`inputsFor`, `outputsFor`). Herblore's mastery-tiered potions are a
`PotionRecipe` subclass instead of an override on the action. Actions with
nothing to consume or produce use `Recipe.none` (Astrology; Alt. Magic does
consume runes). The recipe is non-nullable so the solver's inner loops read
`action.recipe.inputs` without a null test.

### State

- **`ActionState` is the permanent per-action record**: mastery XP (with its
  cached level), the remembered recipe choice, cumulative ticks. Nothing
  transient.
- **`ActiveActivity` holds everything in flight and nothing remembered.**
  Combat's HP and timers live only on `CombatActivity`; the dungeon index only
  on its `SequenceCombatContext`. The tick loop, HP regen, next-event scan
  and combat screen read and write `CombatActivity.progress` (through
  `GlobalState.combatProgress` and `StateUpdateBuilder.updateCombatProgress`)
  and its `context`; no other copy of either exists.
- **Activities do not copy remembered choices.** The recipe is read from
  `ActionState` when needed, so changing it mid-action has one effect.

## Staged migration

Each stage lands on its own with every test green. Order is chosen to stay
out of the way of concurrent work: small, local stages first; the combat
stage waits for open combat PRs to land.

1. ~~**`masteryActionTime` as a field each action supplies.**~~ Landed in #277:
   deleted a 26-case switch over `Skill` and moved farming's
   `masteryXPDivider` into the crop.
2. **Activities stop copying the recipe choice.** Delete `selectedRecipeIndex`
   from `SkillActivity` and `CookingActivity`; fix the `ActionId` doc. The
   key was written and never read, so old saves load unchanged and no
   migration is needed.
3. **Extract `Masterable`.** Introduce the interface, have `SkillAction`
   implement it, and retype `masteryActionsForSkill`, the mastery XP formula,
   `maxMasteryPoolXpForSkill`, `unlockedActionsCount` and their callers.
   Pure retyping.
4. **Move `FarmingCrop` off `SkillAction`.** It extends `Action` and
   implements `Masterable` with its own `growthInterval`; `canBeActiveAction`
   and the borrowed duration are deleted; `actionsForSkill` no longer needs a
   filter. Behavior-preserving because nothing performable ever saw a crop.
5. ~~**Combat state on the activity only.**~~ Landed in #349. Delete
   `ActionState.combat` and `CombatActionState`; the tick loop, HP regen,
   next-event scan and combat screen read `CombatActivity.progress`/`context`.
   The activity is already serialized with all of it, so in-flight combat
   survives a save round trip; the stale per-monster copies simply stop
   being written. No migration.
   Landed by keeping `CombatActionState` as an unpersisted view built from
   the activity (`GlobalState.combatState`), so the combat tick code did
   not move while the combat lane is editing it.
5b. ~~**Fold `CombatActionState` away.**~~ Landed in #811 (for #350). The tick
   loop reads and writes `CombatProgressState` and the context directly; the
   view, its `dungeonId`/`dungeonMonsterIndex` duplicates of the context and
   `updateCombatState`'s monster-id check are gone.
6. ~~**Extract `Recipe`**~~ (see above).

No stage needs a save migration. Stages 2 and 5 drop keys that are either
unread or duplicated in the activity; the others change no JSON.

## Alternatives considered

**Fix it at the registry only.** Keep crops as `SkillAction` and rely on
`actionsForSkill`/`masteryActionsForSkill` filtering. That is the state #275
left; rejected as an end state because the crop's borrowed duration and the
boolean stay, and the next background-only action re-opens the question.

**Full composition** (`Action` holding nullable `performable`, `mastery`,
`recipe` objects). Avoids the intersection-type problem, but turns
`action.inputs` into `action.recipe!.inputs` across the solver and adds a
pointer hop and null test to its inner loop.

**Pure mixins with no combined type.** Dart cannot name the combinations the
solver needs.

**Move the recipe choice into the activity** instead of out of it. Rejected:
the choice outlives the activity (Melvor forgets it; this clone remembers it
across switches), so it belongs on the permanent record.
