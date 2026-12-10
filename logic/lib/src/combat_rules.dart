/// Attack rules both fight engines share: the main combat loop
/// (`consume_ticks.dart`) and Golbin Raid (`golbin_raid/raid_engine.dart`).
///
/// Melvor's raid player and golbins are a `Player` and an `Enemy` like any
/// other, so every rule of `Character.attack` applies to both fights. Each
/// rule here is a pure function of the fighters' views and stats, so
/// neither engine keeps its own copy of a formula.
library;

import 'dart:math';

import 'package:logic/src/combat_effects/effect_engine.dart';
import 'package:logic/src/combat_stats.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/state.dart' show CombatType;
import 'package:logic/src/types/modifier_names.dart';

/// The chance (0 to 1) that an enemy attack of [attackType] hits the player.
///
/// Follows Melvor's `Character.computeHitchance` and `rollToHit`: full
/// protection always blocks; then the player's `dodgeChance` avoids the
/// attack; otherwise `cantEvade` or an attack that [cantMiss] always hits;
/// otherwise a protection modifier (`meleeProtection` and the like, from
/// the protection prayers) replaces the accuracy-against-evasion chance
/// from [evasionHitChance] with a flat `100 - protection` percent.
double monsterHitChanceAgainstPlayer(
  ModifierAccessors modifiers,
  AttackType attackType, {
  required double Function() evasionHitChance,
  bool cantMiss = false,
}) {
  final protection = switch (attackType) {
    AttackType.melee => modifiers.meleeProtection,
    AttackType.ranged => modifiers.rangedProtection,
    AttackType.magic => modifiers.magicProtection,
    // Melvor picks a concrete type per attack; random isn't modelled.
    AttackType.random => 0,
  };
  if (protection >= 100) return 0;
  // A dodge is rolled before anything else can force a hit.
  final notDodged = 1 - modifiers.dodgeChance.clamp(0, 100) / 100;
  if (modifiers.cantEvade > 0 || cantMiss) return notDodged;
  if (protection > 0) return notDodged * (100 - protection) / 100;
  return notDodged * evasionHitChance();
}

/// The chance (0 to 1) the player's [combatType] attack lands on [monster]
/// with [monsterStats] (Character.computeHitchance): always under the
/// monster's `cantEvade`; otherwise accuracy against the evasion for the
/// style, which a monster with `globalEvasionHPScaling` scales by its share
/// of [monsterHp] left.
double playerHitChance(
  PlayerCombatStats player,
  CombatantView monster,
  MonsterCombatStats monsterStats,
  CombatType combatType, {
  required int monsterHp,
}) {
  if (monster.modifier('cantEvade') > 0) return 1;
  final defenceType = switch (combatType) {
    CombatType.melee => AttackType.melee,
    CombatType.ranged => AttackType.ranged,
    CombatType.magic => AttackType.magic,
  };
  return CombatCalculator.playerHitChance(
    player,
    monsterStats,
    defenceType,
    evasionScale: CombatCalculator.evasionHpScale(
      monster.modifier('globalEvasionHPScaling'),
      100 * monsterHp / monster.maxHitpoints,
    ),
  );
}

/// A critical hit (Character.attack): with the attacker's `critChance` plus
/// its style's (`meleeCritChance`, ...) percent, [damage] times
/// (150 + `critMultiplier`) / 100. [modifier] reads the attacker's
/// modifiers. Rolls [random] only when a crit is possible.
int rollCrit(
  int damage, {
  required num Function(String name) modifier,
  required CombatType combatType,
  required Random random,
}) {
  final chance =
      modifier('critChance') + modifier('${combatType.name}CritChance');
  if (chance <= 0 || random.nextDouble() * 100 >= chance) return damage;
  return (damage * (150 + modifier('critMultiplier')) / 100).floor();
}

/// Damage [monster] reflects onto the player for the first hit of an
/// attack that lands (Character.attack): `reflectDamage` percent of
/// [damage], [numberMultiplier] times `flatReflectDamage`, a roll up to
/// [numberMultiplier] times `rolledReflectDamage`, and `rawReflectDamage`
/// percent of [rawDamage]; then the monster's damage dealt and the player's
/// [playerResistance].
/// Never kills: it leaves the player at least 1 hitpoint.
int monsterReflect(
  CombatantView monster, {
  required int damage,
  required int rawDamage,
  required double playerResistance,
  required int playerHp,
  required Random random,
  required int numberMultiplier,
}) {
  final rolled = (numberMultiplier * monster.modifier('rolledReflectDamage'))
      .floor();
  num reflect =
      damage * monster.modifier('reflectDamage') / 100 +
      numberMultiplier * monster.modifier('flatReflectDamage') +
      (rolled > 0 ? random.nextInt(rolled + 1) : 0) +
      rawDamage * monster.modifier('rawReflectDamage') / 100;
  if (reflect <= 0) return 0;
  reflect = monster.applyDamageModifiers(reflect) * (1 - playerResistance);
  return max(0, min(reflect.floor(), playerHp - 1));
}

/// Whether a ranged attack keeps its ammo (Player.consumeAmmo rolls
/// [ammoPreservationChance]). Rolls [random] only when the chance is
/// positive.
bool rollAmmoPreservation(ModifierAccessors modifiers, Random random) {
  final chance = ammoPreservationChance(modifiers);
  return chance > 0 && random.nextDouble() < chance / 100;
}

/// Whether auto-eat eats at [hp] of [maxHp] (Player.autoEat): at or below
/// `autoEatThreshold` percent of max hit points, capped at 100%
/// (Player.autoEatThreshold). Without the modifier there is no auto-eat.
bool autoEatTriggers(
  ModifierAccessors modifiers, {
  required int hp,
  required int maxHp,
}) {
  final threshold = min(100, modifiers.autoEatThreshold);
  return threshold > 0 && hp <= maxHp * threshold / 100;
}

/// The hit points auto-eat eats up to: `autoEatHPLimit` percent of
/// [maxHp], capped at 100% (Player.autoEatHPLimit), rounded up to whole
/// hit points.
int autoEatTargetHp(ModifierAccessors modifiers, int maxHp) =>
    (maxHp * min(100, modifiers.autoEatHPLimit) / 100).ceil();

/// How many bites one auto-eat takes (Player.autoEat): enough at [heal]
/// each to bring [hp] up to [targetHp], at most the [available] food.
int autoEatBites({
  required int hp,
  required int targetHp,
  required int heal,
  required int available,
}) => min(((targetHp - hp) / heal).ceil(), available);

/// Whether eating keeps the food (Player.eatFood rolls
/// `foodPreservationChance`, capped at 80%). Rolls [random] only when the
/// chance is positive.
bool rollFoodPreservation(ModifierAccessors modifiers, Random random) {
  final chance = modifiers.foodPreservationChance;
  if (chance <= 0) return false;
  return random.nextDouble() < chance.clamp(0, 80) / 100;
}
