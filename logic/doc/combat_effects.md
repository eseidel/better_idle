<!-- cspell:words Frostburn Proccing applicator applicators DoTs Intervaled prehit onhit procs triggersOn -->

# Combat Effects and Monster Passives

How burn, poison, bleed, stun, sleep, slow, curses, stacking buffs and
monster passives work, and how they fit the tick loop. Roadmap step A2
([#289](https://github.com/eseidel/better_idle/issues/289)).

| PR | what | status |
|---|---|---|
| 1 | this doc | landed (#340) |
| 2 | expressions; effect, table and passive definitions loaded | landed (#359) |
| 3 | active-effect state and the effect engine, tested in isolation | landed (#371) |
| 4 | engine in the combat loop: DoTs, crowd control, modifier effects, passives | landed (#429) |
| 5 | active effects on the combat screen | proposed |

## What the data says

The base game (`melvorDemo` + `melvorFull`) has 98 combat effects, 53
templates, 26 effect groups, 4 effect tables and 80 passives. Expansions add
about 290 effects and 4 templates.

An effect is not a kind (burn, stun) with fixed rules. It is a bag of
**behaviors**, each fired by **triggers**, reading and writing named
**parameters** and **stat groups**, with numbers given as small
**expressions**:

```json
{"type": "ModifyParameter", "paramName": "turns",
 "newValue": "param.turns - 1",
 "triggersOn": [{"type": "EndOfTurn", "target": "Self"}]}
```

Templates compose these: `Stun` = `StunLike` + `SelfTurnCounting`; `BurnDOT` =
`DOT` + `Proccing` + `Intervaled`. 50 of the ~390 effects add their own
behaviors on top of a template (`Frostburn` deals damage at end of turn,
`Absorbing_Shield` goes away when unequipped). Hand-coding one Dart class per
kind would mean re-deriving each template's rules and special-casing every
effect that departs from them, and every expansion adds more. So the engine
interprets the behaviors, and the Dart model is a typed version of that
vocabulary, not of Melvor's classes.

The vocabulary is small and closed:

- **Behaviors (13):** `ModifyParameter`, `ModifyStats`, `RemoveEffect`,
  `InterruptTurn`, `ProcessApplicator`, `DamageCharacter`, `DamageBarrier`,
  `HealCharacter`, `HealBarrier`, `StartTimer`, `StopTimer`, plus
  `UpdatePrayerModifiers` and `ApplyCorruption` (expansions only).
- **Triggers (16):** `EffectApplied`, `EffectReapplied`, `EffectRemoved`,
  `EndOfTurn` (self or target), `HitWithAttack`, `MissedWithAttack`,
  `HitByAttack`, `EvadedAttack`, `PostAttack`, `WasAttacked`, `EndOfFight`,
  `TimerFired`, `ParameterChange`, `StatsChange`, `EquipmentChanged`,
  `PrayerPointUse`. Any trigger can carry a comparison condition.
- **Expressions:** numbers, `+ - * / %`, comparisons, `? :`, `&& ||`,
  `min max floor ceil rand`, and references: `p.x`/`param.x` (parameter),
  `statGroup.x`, `applicatorParam.x` (parameters of the applicator that
  (re)applied the effect), `d.x` (a damage group), and `s.`/`t.`/`sc.` (the
  effect's holder, the holder's target, the character that applied it)
  followed by `modifier.x`, `stats.maxHitpoints`, `hitpoints`, `levels.X` or
  `isBoss`.

Effects reach a character through **applicators**: an effect (or a weighted
table of effects), a chance, an optional condition, initial parameters and an
`appliesWhen` trigger (`PreAttack`, `HitWithAttack`, `PostAttack`,
`PostFirstAttack`, `StartOfFight`, ...). Passives, items, prayers, spells and
special attacks all carry applicators; an effect's stat group can too (Dragon
Enhancement adds a 2% burn-on-attack chance per stack).

Rules from `character.js` and `combatEffects.js` that the engine keeps:

- Applying an effect already present fires `EffectReapplied` instead.
- An effect is not applied if the holder has any of its `exclusiveGroups`
  active (a stun cannot land during stun immunity).
- `effectImmunity` (any value > 0) or an `effectIgnoreChance` roll, both
  scoped by effect group, blocks the effect (#244). Effects aimed at the other
  character are also blocked by attack-type immunity and by barrier unless
  `bypassBarrier`.
- A stat group's value multiplies its modifiers and its applicators' chances.
  Stun is just `cantAttack`, `cantEvade` and `damageTaken +30` at value 1.
- A **turn** ends each time a character's attack timer fires, attacking or
  not, so stunned characters count down. `InterruptTurn` restarts the
  holder's attack timer.
- DoT damage goes through damage modifiers, `*DOTDamageTaken` and resistance,
  caps at 1000 x 10 HP, and heals the source by its `*Lifesteal` for that DoT
  type (#242).
- Monster death removes all its effects (`EffectRemoved` fires). Leaving a
  fight fires `EndOfFight`; player death removes all player effects.
- Changing gear mid-fight (equip, unequip, set switch) runs
  `EquipmentChanged` on both sides and applies the player's
  `applyEffectWhenMerged` applicators at once
  (`Character.checkEffectApplicators`), as Big Ron and Absorbing Shield
  need; during a spawn they wait for `StartOfFight`.

## Design

### Definitions (data, `lib/src/data/combat_effects/`)

- `EffectExpression`: parsed once at load into a small sealed AST
  (`Literal`, `Ref`, `Unary`, `Binary`, `Ternary`, `Call`) and evaluated
  against an `EffectScope` interface. Unknown references or functions fail at
  load, so data drift is caught by the loading test, not mid-fight.
- `CombatEffect`: id, name, media, `target` (self or target), initial
  parameters, stat groups (`ModifierSet` + applicators), damage groups
  (`DamageRoll` lists + flags), timer names, behaviors sorted by priority,
  effect groups, exclusive groups, `turnText` expression. Templates are merged
  at load and do not exist at runtime.
- `EffectBehavior` and `EffectTrigger`: sealed classes, one subclass per
  type above. Unsupported expansion behaviors parse to a no-op subclass.
- `EffectApplicator`: single effect or table, chance, condition,
  `appliesWhen`, target override, `bypassBarrier`, initial parameters.
  Its `ApplicatorCondition` is a combat modifier condition, the triggering
  hit's damage against an expression (`DamageTaken > self.stats.maxHitpoints
  * 0.3`, the Fighter Amulet's stun), a `CharacterValue` comparison, or
  `Every`/`Some` of these; expressions read `self` as the applying
  character.
- `DamageRoll`: `{character, minRoll, maxRoll, percents, roll}`, shared with
  special attacks (A3).
- `CombatPassive`: name, description, `ModifierSet` for the monster, and
  applicators. `CombatAction` gets its passive ids and resolves them through
  the registry.
- `CombatEffectRegistry` on `Registries`: effects, groups, tables, passives.

### State (immutable, JSON)

```dart
class ActiveEffect {
  final MelvorId effectId;
  final CombatSide source;          // player or monster
  final EffectSourceKind sourceKind; // attack, effect, other
  final int damageDealt, damageTaken; // snapshot for DamageDealt rolls
  final Map<String, int> parameters;
  final Map<String, int> statGroups;
  final Map<String, EffectTimer> timers; // ticksLeft, running
}

class CombatantEffects {          // one per side, in application order
  final List<ActiveEffect> effects;
  Set<MelvorId> get activeGroups; // derived, memoized
}

class CombatEffectsState { final CombatantEffects player, monster; }
```

`CombatEffectsState` is one field of `CombatActivity`'s
`CombatProgressState`, so it
saves with a fight and resumes mid-DoT. Player effects carry over between monsters (after `EndOfFight`) and
are dropped when combat stops; Melvor keeps a few permanent buffs past that
point, which is not worth a second home in `GlobalState` yet.

Timers count our 100 ms ticks: `max(1, round(ms / 100))`. Melvor ticks every
50 ms, so a 250 ms burn proc lands at 300 ms; the number of procs and the total
damage are unchanged.

### Engine

The engine runs one combat event (an attack, a turn end, a timer
firing, a spawn) on a short-lived mutable `EffectBattle`: the two
combatants' HP, max HP, effects being edited, modifier lookups and target.
Behaviors run synchronously and can raise nested events (`ParameterChange`,
`StatsChange`, `EffectApplied` on another effect), as in Melvor. The battle
then freezes back into `CombatEffectsState` and reports what the loop must
act on: HP deltas, interrupted turns, and whether either side's effect
modifiers changed.

`EffectRound` (`lib/src/combat_effects/effect_round.dart`) holds the event
hooks any fight shares; `CombatRound` (`combat_round.dart`) is the main loop's
subclass and `RaidRound` (`golbin_raid/raid_round.dart`) the Golbin Raid's, one
per event, with lazy combatant views (`combatants.dart`) so a DoT
proc reads only what its behaviors ask for. A round with no effects and
nothing that could apply one (no passive applicators) skips every hook, so
fights without effects cost what they did.

### Modifiers and caching

- Each `CombatantEffects` memoizes its `EffectContributions`: every stat
  group's modifiers times its value. It is rebuilt only when that side's
  effect list or a stat group value changes, which is exactly when a new
  `CombatantEffects` is created, so identity is the cache key.
- Player: `createCombatModifierProvider` adds the player's effect
  modifiers as one more source, read from the fight in progress, so player
  stats, max HP, `cantAttack` and `damageTaken` see them with no plumbing.
- Effect-group scopes (`effectGroupID`) mean two things in Melvor, and both
  are kept: `effectImmunity`/`effectIgnoreChance` are read for the effect
  being applied (`effectGroupModifier`), and any other scoped modifier
  applies while its holder has an effect in that group (Ice Prison's damage
  taken while stunned). `ModifierQuery.effectGroups` carries the groups.
- Monster: passives are resolved onto `CombatAction` at load, and
  `MonsterCombatStats.fromAction` folds their modifiers in (cached per
  monster). `MonsterCombatStats.withEffects` adds active effects through a
  second cache keyed by the `EffectContributions` instance, so a stable
  effect set computes stats once, not per attack. This is also where #334's
  enemy modifiers will plug in.
- Applicators come from the monster's passives and area, both sides'
  effect stat groups, and the player's gear, item synergies, found pets,
  summoning synergy, attack spell (when casting), aura and prayers. The
  player's are merged once per change of those sources
  (`CombatRound.playerApplicators`); equal applicators roll once with
  their chances added.

### Event-jumping

The loop already jumps from attack to attack. Effect timers join the event
set: the next event is the minimum of both attack timers, the spawn timer and
every running effect timer on either side. A fight with a 10-proc burn has 10
extra events; a fight with none has the same events as today.

### Order within one event

Matching `Character.attack` and `act`: pre-attack applicators, hit roll,
damage, on-hit applicators, `HitWithAttack`/`HitByAttack` (or
`MissedWithAttack`/`EvadedAttack`), `PostAttack`/`WasAttacked`, then
`EndOfTurn`. Effect timers firing in the same tick as an attack run first
(Melvor's passive tick precedes the active tick), then the player's turn, then
the monster's. A side interrupted during the event (stunned) restarts its
attack timer, and a monster stunned by the player's hit loses an attack due
in the same tick. A turn skipped by `cantAttack` still ends, counting down
the stun.

Effects read stats as they were at the start of the event; a change shows
from the next event. A monster's death runs `EndOfFight` on both sides and
removes the monster's effects; the player's carry to the next spawn. Effect
timers pause while the next monster spawns.

## API for special attacks (A3)

A3 needs: `DamageRoll` evaluation against an `EffectBattle`, processing a list
of applicators with a source (`prehitEffects`, `onhitEffects`), and reading a
parameter of an active effect on the target (`consumesEffect`). All three are
public engine methods, so a special attack is an `Attack` definition plus
calls into the engine.

Both fights pick attacks with `nextAttack` and record each hit with
`EffectRound.afterHit` (`special_attacks.dart`). The raid builds its
selection with `gearAttackSelection`, where an alt offer's random specials
replace its item's own (`RaidPlayer.altAttacks`, RaidPlayer.getSlotAttacks).

## Also in scope

- **#307:** a monster with `attackType: random` rolls melee, ranged or magic
  at spawn; the roll is stored on `CombatProgressState` and keys its stats.
- **#244, #245, #242** come for free: their modifiers are read by the data's
  own expressions (`sc.modifier.stunDurationIncreaseChance`,
  `sc.modifier.onHitSlowMagnitude`) or by the engine rules above.

## Barrier

Atlas of Discovery monsters with a `barrierPercent` spawn with that percent
of their max hitpoints as barrier (`CombatProgressState.monsterBarrier`).
While it is up the monster takes no hitpoint damage: player hits, reflect,
self damage and damage-over-time all deal 0, and the player's effects land
only with `bypassBarrier`. Only the familiar (with the
`barrierSummonDamage` family), `flatBarrierDamage` on an attack's first hit
and the `DamageBarrier` DoTs (Barrier Bleed and Barrier Burn, applied on
`SummonAttack`) strip it. `HealBarrier` (the Barrier Regeneration passive)
restores it, even after it broke. Familiar damage to barrier pays
`currencyGainBasedOnBarrierDamage` and Summoning XP. A kill drops Barrier
Dust. `cantRegenBarrier` has no reader in Melvor.

## Out of scope

Corruption, prayer-point triggers and unholy prayers parse but do nothing
until their systems exist. Effect tooltips show
name, icon and the `turnText` count (`EffectDisplay`), not Melvor's full
templated text. Monster passives show by name with their description.
