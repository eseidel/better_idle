import 'dart:math';

import 'package:logic/src/activity/active_activity.dart';
import 'package:logic/src/activity/combat_context.dart';
import 'package:logic/src/combat_effects/effect_contributions.dart';
import 'package:logic/src/combat_magic.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_rules.dart';
import 'package:logic/src/data/combat_spells.dart';
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/game_mode.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/prayer.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/enemy_modifiers.dart';
import 'package:logic/src/types/equipment.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:logic/src/types/modifier_provider.dart';
import 'package:logic/src/types/modifier_value_cache.dart';
import 'package:meta/meta.dart';

/// The chance, in percent, that a ranged attack keeps its ammo:
/// ammoPreservationChance plus bypassAmmoPreservationChance, capped at 80%
/// (Melvor: `PlayerModifierTable.getAmmoPreservationChance`).
int ammoPreservationChance(ModifierAccessors modifiers) =>
    (modifiers.ammoPreservationChance + modifiers.bypassAmmoPreservationChance)
        .clamp(0, 80);

/// Combat triangle modifiers for a specific matchup.
///
/// In Melvor Idle's Normal mode, the combat triangle provides damage and
/// damage reduction bonuses/penalties based on player vs monster combat types.
@immutable
class CombatTriangleModifiers {
  const CombatTriangleModifiers({
    required this.damageModifier,
    required this.damageReductionModifier,
  });

  /// Multiplier applied to player damage (1.0 = no change).
  /// > 1.0 means player deals more damage (advantage).
  /// < 1.0 means player deals less damage (disadvantage).
  final double damageModifier;

  /// Multiplier applied to incoming damage after player's damage reduction.
  /// > 1.0 means player takes less damage (advantage).
  /// < 1.0 means player takes more damage (disadvantage).
  ///
  /// This is applied as:
  ///   finalDamage = damage * (1 - DR * damageReductionModifier)
  /// So higher values mean the player's DR is more effective.
  final double damageReductionModifier;

  /// Neutral modifiers (no advantage or disadvantage).
  static const neutral = CombatTriangleModifiers(
    damageModifier: 1,
    damageReductionModifier: 1,
  );
}

/// Combat triangle system from Melvor Idle.
///
/// Melee beats ranged, ranged beats magic, magic beats melee. The winning
/// side deals more damage and its damage reduction counts for more; the
/// losing side deals less and its reduction counts for less. How much
/// depends on the game mode's [CombatTriangleType].
///
/// The values come from a [CombatTriangleSet]: [CombatTriangleSet.normal]
/// unless the area says otherwise.
class CombatTriangle {
  CombatTriangle._();

  /// Gets combat triangle modifiers for a player vs monster matchup.
  ///
  /// [playerCombatType] is the player's current combat style.
  /// [monsterAttackType] is the monster's attack type.
  /// [type] is the game mode's triangle.
  /// [set] is the area's triangle set (Into the Abyss reverses it).
  ///
  /// Returns modifiers that affect player damage dealt and damage taken.
  static CombatTriangleModifiers getModifiers(
    CombatType playerCombatType,
    AttackType monsterAttackType, {
    CombatTriangleType type = CombatTriangleType.standard,
    CombatTriangleSet set = CombatTriangleSet.normal,
  }) {
    final entry = set.entry(
      playerCombatType,
      monsterAttackType.combatType,
      type,
    );
    if (entry == null) return CombatTriangleModifiers.neutral;
    return CombatTriangleModifiers(
      damageModifier: entry.$1,
      damageReductionModifier: entry.$2,
    );
  }

  /// Applies damage modifier from combat triangle to player damage.
  static int applyDamageModifier(int damage, CombatTriangleModifiers mods) {
    return (damage * mods.damageModifier).round();
  }

  /// Applies damage reduction with combat triangle modifier.
  ///
  /// The combat triangle affects how effective the player's damage reduction
  /// is. With advantage (modifier > 1.0), DR is more effective.
  /// With disadvantage (modifier < 1.0), DR is less effective.
  static int applyDamageReduction(
    int damage,
    double baseDamageReduction,
    CombatTriangleModifiers mods, {
    double cap = 0.95,
  }) {
    final effectiveDR = effectiveDamageReduction(
      baseDamageReduction,
      mods,
      cap: cap,
    );
    return (damage * (1 - effectiveDR)).round();
  }

  /// The player's [baseDamageReduction] (a fraction) scaled by the
  /// triangle's [mods] and capped at [cap], the damage type's cap (95% for
  /// Normal).
  static double effectiveDamageReduction(
    double baseDamageReduction,
    CombatTriangleModifiers mods, {
    double cap = 0.95,
  }) => (baseDamageReduction * mods.damageReductionModifier).clamp(0.0, cap);
}

/// Meteor Shower, which `flatMinMeteorShowerSpellDamage` strengthens.
const _meteorShower = MelvorId('melvorTotH:MeteorShower');

/// [level] plus the hidden levels [modifiers] add to [skill]: the flat
/// `flatHiddenSkillLevel`, plus one per 2 or 3 levels and a percentage of
/// the level (Melvor: `ModifierTable.getHiddenSkillLevels`, added by
/// `Player.computeLevels`).
int withHiddenSkillLevels(ModifierAccessors modifiers, Skill skill, int level) {
  num scoped(String name) => modifiers.actionModifier(
    name,
    skillId: skill.id,
    actionId: null,
    categoryId: null,
  );
  return level +
      (level * scoped('flatHiddenSkillLevelPer2Levels') / 2).floor() +
      (level * scoped('flatHiddenSkillLevelPer3Levels') / 3).floor() +
      (scoped('flatHiddenSkillLevelBasedOnLevels') / 100 * level).floor() +
      scoped('flatHiddenSkillLevel').toInt();
}

/// Computes accuracy or evasion rating using Melvor formula.
///
/// Formula: floor((effectiveLevel + 9) * (bonus + 64) * (1 + modifier/100))
int _computeAccuracyOrEvasion({
  required int effectiveLevel,
  required num bonus,
  required num modifier,
  double scale = 1,
}) {
  return ((effectiveLevel + 9) * (bonus + 64) * scale * (1 + modifier / 100))
      .floor();
}

/// Multipliers on an enemy's accuracy, max hit, evasion and max hit points
/// applied before its modifiers: Golbin Raid's difficulty
/// (Golbin.modifyAccuracy, modifyMaxHit, modifyEvasion, modifyMaxHP).
@immutable
class EnemyStatScale {
  const EnemyStatScale({
    this.accuracy = 1,
    this.maxHit = 1,
    this.evasion = 1,
    this.maxHitpoints = 1,
  });

  static const none = EnemyStatScale();

  final double accuracy;
  final double maxHit;
  final double evasion;
  final double maxHitpoints;
}

/// Computes base melee/ranged max hit using Melvor's formula.
///
/// Character.calculateStandardMaxHit, with effectiveLevel = level + 9,
/// floor(M * (1.3 + eff/10 + bonus/80 + eff*bonus/640)), which simplifies to
/// floor(M * (2.2 + effectiveLevel/10 + (effectiveLevel+17)*bonus/640)),
/// M being the [numberMultiplier].
int _computeBaseMaxHit({
  required int effectiveLevel,
  required int bonus,
  required int numberMultiplier,
}) {
  return (numberMultiplier *
          (2.2 + effectiveLevel / 10 + (effectiveLevel + 17) * bonus / 640))
      .floor();
}

/// Computes max hit for a magic attack with an attack spell.
///
/// Character.computeMagicMaxHit:
/// floor(M * spellMaxHit * (1 + magicDamageBonus/100) * (1 + (magic+1)/200)),
/// M being the [numberMultiplier].
int _computeMagicSpellMaxHit({
  required double spellMaxHit,
  required int magicLevel,
  required int magicDamageBonus,
  required int numberMultiplier,
}) {
  return (numberMultiplier *
          spellMaxHit *
          (1 + magicDamageBonus / 100) *
          (1 + (magicLevel + 1) / 200))
      .floor();
}

/// The player's magic damage bonus (Player.computeMagicMaxHit): the gear's
/// bonus, scaled by the magicDamageBonus modifier, plus
/// magicDamageBonusWith2HWeapon while a two-handed weapon is equipped.
int playerMagicDamageBonus(Item? weapon, ModifierAccessors modifiers) {
  var modifier = modifiers.magicDamageBonus;
  if (weapon != null && weapon.occupiesSlots.contains(EquipmentSlot.shield)) {
    modifier += modifiers.magicDamageBonusWith2HWeapon;
  }
  return (modifiers.equipmentMagicDamageBonus * (1 + modifier / 100)).floor();
}

const _stormsnap = MelvorId('melvorF:Stormsnap');

/// The Slayer Crossbow, +33% ranged strength on slayer tasks and in slayer
/// areas (Player.computeRangedMaxHit).
const _slayerCrossbow = MelvorId('melvorF:Slayer_Crossbow');

/// The Obsidian Cape, whose defence bonuses Melvor hardcodes
/// (Player.getMeleeDefenceBonus and getRangedDefenceBonus).
const _obsidianCape = MelvorId('melvorD:Obsidian_Cape');

/// The effective level for magic evasion: 30% Defence plus 70% Magic
/// (Character.computeEvasion).
int _magicEvasionLevel({required int defenceLevel, required int magicLevel}) =>
    (defenceLevel * 0.3 + magicLevel * 0.7).floor();

/// Melvor's `applyModifier`: [base] scaled by [percent], floored.
int _applyModifier(num base, num percent) =>
    percent == 0 ? base.floor() : (base * (1 + percent / 100)).floor();

/// Melvor's 50 ms tick, the step attack intervals round down to.
const int _attackIntervalStepMs = 50;

/// The shortest attack interval, in milliseconds.
const int minAttackIntervalMs = 250;

/// An attack interval in milliseconds, for the player and monsters alike
/// (Character.computeAttackInterval): [baseMs] scaled by [percent] and
/// floored, plus [flat], halved under [halve] and multiplied by [scale]
/// (Golbin Raid's halving, RaidPlayer.modifyAttackInterval), then floored to
/// the 50 ms tick (roundToTickInterval) and at least 250 ms.
int computeAttackIntervalMs({
  required num baseMs,
  required num percent,
  required num flat,
  bool halve = false,
  double scale = 1,
}) {
  var interval = (_applyModifier(baseMs, percent) + flat) * scale;
  if (halve) interval /= 2;
  final stepped =
      (interval / _attackIntervalStepMs).floor() * _attackIntervalStepMs;
  return max(stepped, minAttackIntervalMs);
}

/// The player's melee strength bonus (Player.computeMeleeMaxHit): gear and
/// `flatMeleeStrengthBonus`, a skill's level for each skill
/// `flatMeleeStrengthBonusBasedOnSkillLevel` names (the data names
/// Hitpoints and Magic), and the per-attack-interval bonus; scaled by
/// `meleeStrengthBonus`, `meleeStrengthBonusWith2HWeapon` with a
/// two-handed weapon and, in a fight,
/// `meleeStrengthBonusPer10EnemyResistance` per 10 points of the enemy's
/// resistance. [enemyEquipment] is null out of a fight; the
/// enemy's resistance is its gear's, before its passives and effects.
int _meleeStrengthBonus(
  ModifierAccessors bonuses, {
  required MonsterLevels levels,
  required int intervalSteps,
  required bool isTwoHanded,
  required EquipmentStats? enemyEquipment,
}) {
  num bonus =
      bonuses.flatMeleeStrengthBonus +
      bonuses.flatMeleeStrengthBonusPerAttackInterval * intervalSteps;
  for (final (skill, level) in [
    (Skill.hitpoints, levels.hitpoints),
    (Skill.attack, levels.attack),
    (Skill.strength, levels.strength),
    (Skill.defence, levels.defense),
    (Skill.ranged, levels.ranged),
    (Skill.magic, levels.magic),
  ]) {
    if (bonuses.flatMeleeStrengthBonusBasedOnSkillLevel(skillId: skill.id) >
        0) {
      bonus += level;
    }
  }
  num percent =
      bonuses.meleeStrengthBonus +
      (isTwoHanded ? bonuses.meleeStrengthBonusWith2HWeapon : 0);
  if (enemyEquipment != null) {
    for (final type in DamageType.values) {
      percent +=
          bonuses.damageTypeModifier(
            'meleeStrengthBonusPer10EnemyResistance',
            type,
          ) *
          (enemyEquipment.resistance(type) ~/ 10);
    }
  }
  return _applyModifier(bonus, percent);
}

/// The player's max hit percent modifiers beyond `maxHit`, the attack
/// type's and the combat triangle's (Player.getMaxHitModifier and
/// Character.getMaxHitModifier).
///
/// Always: `meleeAccuracyMaxHitPer8Strength` per 8 Strength levels for
/// melee, `maxHitBasedOnPrayerCost` percent of [activePrayerCost], and
/// `magicMaxHitWithActivePrayer` for magic while praying, and
/// `maxHitWith2AbyssalPrayers` with two or more abyssal prayers active
/// ([abyssalPrayers]). In a fight
/// ([inFight]): `maxHitBasedOnTargetResistance` per point of the enemy's
/// gear resistance, `maxHitBasedOnResistance` per point of the player's
/// own, and `maxHitBasedOnTargetCurrentHitpoints` per percent of the
/// enemy's hit points left.
num _playerMaxHitModifier(
  ModifierAccessors bonuses, {
  required CombatType attackType,
  required int strengthLevel,
  required bool hasActivePrayer,
  required int activePrayerCost,
  required int abyssalPrayers,
  required bool inFight,
  required int? enemyHpPercent,
  required EquipmentStats? enemyEquipment,
  required ({DamageType type, num value}) ownResistance,
}) {
  num modifier =
      (activePrayerCost * bonuses.maxHitBasedOnPrayerCost / 100).floor() +
      switch (attackType) {
        CombatType.melee =>
          bonuses.meleeAccuracyMaxHitPer8Strength * (strengthLevel ~/ 8),
        CombatType.magic when hasActivePrayer =>
          bonuses.magicMaxHitWithActivePrayer,
        _ => 0,
      } +
      (abyssalPrayers >= 2 ? bonuses.maxHitWith2AbyssalPrayers : 0);
  if (!inFight) return modifier;
  // Character.getMaxHitModifier: against the target's damage type (an
  // Into the Abyss pet's +5% against Abyssal).
  modifier += bonuses.damageTypeModifier(
    'maxHitAgainstDamageType',
    ownResistance.type,
  );
  if (enemyEquipment != null) {
    for (final type in DamageType.values) {
      modifier +=
          bonuses.damageTypeModifier('maxHitBasedOnTargetResistance', type) *
          enemyEquipment.resistance(type);
    }
  }
  modifier +=
      bonuses.damageTypeModifier(
        'maxHitBasedOnResistance',
        ownResistance.type,
      ) *
      ownResistance.value;
  modifier +=
      bonuses.maxHitBasedOnTargetCurrentHitpoints * (enemyHpPercent ?? 100);
  return modifier;
}

/// Computed player combat stats based on skill levels and equipment.
///
/// Uses Melvor-style formulas to calculate max hit, accuracy, evasion, etc.
@immutable
class PlayerCombatStats extends CombatantStats {
  /// Creates player combat stats with all fields.
  ///
  /// Use [PlayerCombatStats.fromState] for production code.
  /// This constructor is visible for testing direct stat construction.
  @visibleForTesting
  const PlayerCombatStats({
    required super.minHit,
    required super.maxHit,
    required super.damageReduction,
    required super.attackSpeed,
    required super.accuracy,
    required super.meleeEvasion,
    required super.rangedEvasion,
    required super.magicEvasion,
    this.flatResistanceAgainstMelee = 0,
    this.flatResistanceAgainstRanged = 0,
    this.flatResistanceAgainstMagic = 0,
    this.flatResistanceAgainstSlayerTasks = 0,
    this.isFightingSlayerTask = false,
    this.resistanceCap = 95,
    this.resistanceMultiplier = 1,
  });

  /// Computes player stats from current game state.
  ///
  /// [conditionContext] provides combat state for conditional modifiers
  /// (e.g. bonus damage when enemy HP < 50%). Pass [ConditionContext.empty]
  /// when no combat is active.
  ///
  /// A caller that already has the player's combat [modifiers] for
  /// [conditionContext], or their [maxPlayerHp], passes them so they are
  /// not built again.
  factory PlayerCombatStats.fromState(
    GlobalState state, {
    required ConditionContext conditionContext,
    ModifierProvider? modifiers,
    int? maxPlayerHp,
  }) {
    final bonuses =
        modifiers ??
        state.createCombatModifierProvider(conditionContext: conditionContext);
    final inputs = _PlayerStatsInputs.read(
      state,
      conditionContext,
      bonuses,
      maxPlayerHp: maxPlayerHp,
    );
    final cache = _statsCaches[bonuses.sharedValues] ??= RecentResults();
    final cached = cache.lookup(inputs);
    if (cached != null) {
      assert(
        cached ==
            _PlayerStatsInputs.read(
              state,
              conditionContext,
              bonuses,
              maxPlayerHp: maxPlayerHp,
              exactHp: true,
            ).compute(bonuses),
        'Cached player stats differ from a fresh compute: '
        'PlayerCombatStats.fromState misses an input.',
      );
      return cached;
    }
    return cache.store(inputs, inputs.compute(bonuses));
  }

  /// Computes a player's stats from their combat [levels], [attackStyle]
  /// and the modifiers in [bonuses] (gear stats included), without reading
  /// [GlobalState]. Golbin Raid's player uses this with its own levels and
  /// gear.
  ///
  /// [attackSpell] is the spell magic attacks cast and [magicDamageBonus]
  /// its gear bonus ([playerMagicDamageBonus]); both only matter for magic.
  /// [attackIntervalScale] multiplies the finished attack interval (the
  /// raid halves it, RaidPlayer.modifyAttackInterval). [weapon] and
  /// [enemyMagicLevel] (null out of a fight) feed the accuracy and ranged
  /// strength bonuses that depend on them, the Slayer Crossbow's with
  /// [isFightingSlayerTask] or [inSlayerArea]; [enemyAttackType] (null out
  /// of a fight) the max hit and evasion bonuses against a combat style
  /// (and evasion against
  /// [enemyDamageType]), and with it
  /// [enemyHpPercent] and the enemy's gear stats ([enemyEquipment]) the
  /// other in-fight max hit modifiers. [hitpointsPercent] (0 to 100) scales
  /// evasion under `globalEvasionHPScaling`. [isFightingBoss] and
  /// [hasActivePrayer] gate flat resistance bonuses; [activePrayerCost] is
  /// the active prayers' points per enemy, player and regen together.
  ///
  /// [damageReduction] is resistance to [enemyDamageType], the damage the
  /// enemy deals (Normal out of a fight), or all of it when the player's
  /// damage type is [immuneToEnemy]'s.
  ///
  /// [abyssalLevels], when the player deals Abyssal or Eternal damage, add
  /// to [levels] after hidden levels (`Player.computeAbyssalLevels`); spell
  /// max hits count abyssal Magic only with [spellAddsAbyssalMagic].
  /// [defenceAbyssalLevel] is the abyssal Defence level whatever the damage
  /// type, which the per-abyssal-level defence bonuses read.
  ///
  /// [wearsObsidianCape] adds the Defence level to the melee defence bonus
  /// and the Ranged level to the ranged one.
  factory PlayerCombatStats.compute({
    required MonsterLevels levels,
    required AttackStyle attackStyle,
    required ModifierAccessors bonuses,
    required int numberMultiplier,
    MonsterLevels? abyssalLevels,
    int defenceAbyssalLevel = 0,
    bool spellAddsAbyssalMagic = true,
    AttackSpell? attackSpell,
    bool spellAllowsDamageModifiers = true,
    int magicDamageBonus = 0,
    bool isFightingSlayerTask = false,
    bool inSlayerArea = false,
    double attackIntervalScale = 1,
    Item? weapon,
    bool wearsObsidianCape = false,
    int? enemyMagicLevel,
    CombatType? enemyAttackType,
    int? enemyHpPercent,
    EquipmentStats? enemyEquipment,
    int activePrayerCost = 0,
    int abyssalPrayers = 0,
    double hitpointsPercent = 100,
    bool isFightingBoss = false,
    bool hasActivePrayer = false,
    DamageTypeDefinition? enemyDamageType,
    bool immuneToEnemy = false,
  }) {
    // Player.computeLevels: each level plus its hidden levels, which
    // include the attack style's (Stab's +6 Attack, Long Range's +3 Ranged
    // and +3 Defence, ...).
    int effective(Skill skill, int level) =>
        withHiddenSkillLevels(bonuses, skill, level);
    final abyssal = abyssalLevels;
    final attackLevel =
        effective(Skill.attack, levels.attack) + (abyssal?.attack ?? 0);
    final strengthLevel =
        effective(Skill.strength, levels.strength) + (abyssal?.strength ?? 0);
    final plainDefenceLevel = effective(Skill.defence, levels.defense);
    final defenceLevel = plainDefenceLevel + (abyssal?.defense ?? 0);
    final plainRangedLevel = effective(Skill.ranged, levels.ranged);
    final rangedLevel = plainRangedLevel + (abyssal?.ranged ?? 0);
    final plainMagicLevel = effective(Skill.magic, levels.magic);
    final magicLevel = plainMagicLevel + (abyssal?.magic ?? 0);

    // Magic's max hit, min hit and accuracy modifiers are asked for the
    // attack spell: entries scoped to it, its spellbook or one of its
    // categories apply (AttackSpell.modQuery, Character.spellModifierQuery).
    num spellModifier(String name) => bonuses.actionModifier(
      name,
      skillId: null,
      actionId: attackSpell?.id,
      categoryId: attackSpell?.spellbookId,
      subcategoryIds: attackSpell?.categories,
    );

    // --- Damage Reduction ---
    // Character.computeResistance for the enemy's damage type: flat
    // resistance (gear included, plus Player.modifyResistance's gated
    // bonuses) scaled by the percent modifier, halved by halveResistance,
    // capped at the type's cap. A player immune to the enemy's damage type
    // resists all of it. The per-attack-type and slayer task flat bonuses
    // join in damageReductionAgainst.
    final against = enemyDamageType ?? DamageTypeDefinition.normal;
    num resistanceModifier(String name) =>
        bonuses.damageTypeModifier(name, against.type);
    final isTwoHanded = weapon?.isTwoHanded ?? false;
    final flatResistance =
        resistanceModifier('flatResistance') +
        resistanceModifier('flatResistancePer30Defence') *
            (defenceLevel ~/ 30) +
        (isFightingBoss
            ? resistanceModifier('flatResistanceAgainstBosses')
            : 0) +
        (attackStyle.combatType == CombatType.magic && isTwoHanded
            ? resistanceModifier('flatResistanceWithMagic2HWeapon')
            : 0) +
        (hasActivePrayer
            ? resistanceModifier('flatResistanceWithActivePrayer')
            : 0);
    // Melvor halves on any nonzero value (the Palladium Zephyte Ring's is
    // -1).
    final resistanceMultiplier =
        (1 + resistanceModifier('resistance') / 100) *
        (resistanceModifier('halveResistance') != 0 ? 0.5 : 1);
    final resistance = flatResistance * resistanceMultiplier;
    final damageReduction = immuneToEnemy
        ? 1.0
        : against.reductionFor(resistance);

    // --- Attack Speed ---
    // The weapon's attack speed, or 4000 ms unarmed, through the shared
    // interval rules. flatAttackInterval includes Rapid's -400.
    final weaponSpeed = bonuses.equipmentAttackSpeed;
    // The typed accessors don't cover magicAttackInterval or
    // halveAttackInterval, so ask for each by name, unscoped.
    num unscoped(String name) => bonuses.actionModifier(
      name,
      skillId: null,
      actionId: null,
      categoryId: null,
    );
    final combatStyle = attackStyle.combatType.name;
    final attackSpeed =
        computeAttackIntervalMs(
          baseMs: weaponSpeed > 0 ? weaponSpeed : unarmedAttackSpeed,
          percent:
              bonuses.attackInterval + unscoped('${combatStyle}AttackInterval'),
          flat: bonuses.flatAttackInterval,
          halve: unscoped('halveAttackInterval') > 0,
          scale: attackIntervalScale,
        ) /
        1000;

    // Player.getAccuracyValues and Player.computeMeleeMaxHit: the
    // per-attack-interval bonuses count each 100ms of attack interval, twice
    // over for a two-handed weapon.
    final intervalSteps =
        (attackSpeed * 1000).round() ~/ 100 * (isTwoHanded ? 2 : 1);

    // Character.getMaxHitModifier: in a fight, a style's max hit against
    // another counts three times against that style.
    num againstStyle(num value, CombatType target) {
      final enemy = enemyAttackType;
      if (enemy == null) return 0;
      return value * (enemy == target ? 3 : 1);
    }

    // --- Max Hit Calculation ---
    // Melee and ranged use Character.calculateStandardMaxHit:
    // floor(M * (2.2 + EffectiveLevel/10 + (EffectiveLevel+17)*StrBonus/640))
    // with M the numberMultiplier. Magic uses the attack spell
    // (Player.computeMagicMaxHit).
    final int baseMaxHit;
    final num maxHitPercent;
    final num flatMaxHit;
    var allowDamageModifiers = true;

    switch (attackStyle.combatType) {
      case CombatType.melee:
        baseMaxHit = _computeBaseMaxHit(
          effectiveLevel: strengthLevel,
          bonus: _meleeStrengthBonus(
            bonuses,
            levels: levels,
            intervalSteps: intervalSteps,
            isTwoHanded: isTwoHanded,
            enemyEquipment: enemyAttackType == null ? null : enemyEquipment,
          ),
          numberMultiplier: numberMultiplier,
        );
        maxHitPercent =
            bonuses.maxHit +
            bonuses.meleeMaxHit +
            againstStyle(bonuses.meleeMaxHitAgainstRanged, CombatType.ranged);
        flatMaxHit = bonuses.flatMaxHit;
      case CombatType.ranged:
        // Player.computeRangedMaxHit: rangedStrengthBonus, and
        // rangedStrengthBonusPer8Ranged per 8 Ranged levels without the
        // abyssal ones. In a fight, the Slayer
        // Crossbow adds 33% on a slayer task or in a slayer area, and
        // Stormsnap's strength grows with the target's Magic level.
        final inFight = enemyMagicLevel != null;
        final strengthPercent =
            bonuses.rangedStrengthBonus +
            bonuses.rangedStrengthBonusPer8Ranged *
                (effective(Skill.ranged, levels.ranged) ~/ 8) +
            (isTwoHanded ? bonuses.rangedStrengthBonusWith2HWeapon : 0) +
            (inFight &&
                    weapon?.id == _slayerCrossbow &&
                    (isFightingSlayerTask || inSlayerArea)
                ? 33
                : 0);
        final stormsnapStrength = inFight && weapon?.id == _stormsnap
            ? (129 + (1 + enemyMagicLevel * 6 / 33)).floor()
            : 0;
        baseMaxHit = _computeBaseMaxHit(
          effectiveLevel: rangedLevel,
          bonus: _applyModifier(
            bonuses.flatRangedStrengthBonus +
                bonuses.flatRangedStrengthBonusPerAttackInterval *
                    intervalSteps +
                stormsnapStrength,
            strengthPercent,
          ),
          numberMultiplier: numberMultiplier,
        );
        maxHitPercent =
            bonuses.maxHit +
            bonuses.rangedMaxHit +
            againstStyle(bonuses.rangedMaxHitAgainstMagic, CombatType.magic);
        flatMaxHit = bonuses.flatMaxHit;
      case CombatType.magic:
        final spell = attackSpell;
        allowDamageModifiers = spellAllowsDamageModifiers;
        baseMaxHit = spell == null
            ? 0
            : allowDamageModifiers
            ? _computeMagicSpellMaxHit(
                spellMaxHit: spell.maxHit,
                magicLevel: spellAddsAbyssalMagic
                    ? magicLevel
                    : plainMagicLevel,
                magicDamageBonus: magicDamageBonus,
                numberMultiplier: numberMultiplier,
              )
            // A book without damage modifiers always hits for its base.
            : (numberMultiplier * spell.maxHit).round();
        maxHitPercent =
            bonuses.maxHit +
            spellModifier('magicMaxHit') +
            againstStyle(bonuses.magicMaxHitAgainstMelee, CombatType.melee);
        // Character.getFlatMaxHitModifier: Meteor Shower's own bonus.
        final meteorShower = spell?.id == _meteorShower
            ? bonuses.flatMinMeteorShowerSpellDamage
            : 0;
        flatMaxHit =
            bonuses.flatMaxHit +
            spellModifier('flatMagicMaxHit') +
            meteorShower;
    }

    // Character.modifyMaxHit: percentage modifiers, then flat ones in
    // displayed hit points, so times the numberMultiplier.
    var maxHit = baseMaxHit;
    if (allowDamageModifiers) {
      final percent =
          maxHitPercent +
          _playerMaxHitModifier(
            bonuses,
            attackType: attackStyle.combatType,
            strengthLevel: strengthLevel,
            hasActivePrayer: hasActivePrayer,
            activePrayerCost: activePrayerCost,
            abyssalPrayers: abyssalPrayers,
            inFight: enemyAttackType != null,
            enemyHpPercent: enemyHpPercent,
            enemyEquipment: enemyEquipment,
            ownResistance: (
              type: against.type,
              value: resistance.clamp(0, against.resistanceCap),
            ),
          );
      maxHit = (maxHit * (1 + percent / 100)).floor();
      maxHit += (numberMultiplier * flatMaxHit).toInt();
    }

    // Clamp to reasonable bounds
    maxHit = maxHit.clamp(1, 99999);

    // --- Min Hit Calculation ---
    // Character.modifyMinHit: 1, plus the flat modifiers in displayed hit
    // points, so times the numberMultiplier; magic adds its own.
    final flatMinHit =
        bonuses.flatMinHit +
        switch (attackStyle.combatType) {
          CombatType.magic => spellModifier('flatMagicMinHit'),
          CombatType.melee || CombatType.ranged => 0,
        };
    var minHit = 1 + (numberMultiplier * flatMinHit).toInt();

    // A percentage of max hit added to min hit: minHitBasedOnMaxHit plus
    // the attack type's, and its slayer-task variant on a slayer task
    // (Character/Player.getMinHitFromMaxHitPercent).
    final minHitPercent =
        bonuses.minHitBasedOnMaxHit +
        switch (attackStyle.combatType) {
          CombatType.melee =>
            bonuses.meleeMinHitBasedOnMaxHit +
                (isFightingSlayerTask
                    ? bonuses.meleeMinHitBasedOnMaxHitSlayerTask
                    : 0),
          CombatType.ranged =>
            bonuses.rangedMinHitBasedOnMaxHit +
                (isFightingSlayerTask
                    ? bonuses.rangedMinHitBasedOnMaxHitSlayerTask
                    : 0),
          CombatType.magic =>
            spellModifier('magicMinHitBasedOnMaxHit') +
                (isFightingSlayerTask
                    ? bonuses.magicMinHitBasedOnMaxHitSlayerTask
                    : 0),
        };
    if (minHitPercent > 0) {
      minHit += (maxHit * minHitPercent / 100).floor();
    }
    minHit = minHit.clamp(1, maxHit);

    // --- Accuracy Rating ---
    // Formula: floor((EffectiveLevel + 9) * (BaseAccuracyBonus + 64) * (1 + Mod/100))
    final int accuracyLevel;
    num accuracyBonus;
    final num accuracyModifier;

    switch (attackStyle.combatType) {
      case CombatType.melee:
        accuracyLevel = attackLevel;
        // Only the bonus for the melee style in use counts.
        accuracyBonus = switch (attackStyle) {
          AttackStyle.slash => bonuses.flatSlashAttackBonus,
          AttackStyle.block => bonuses.flatBlockAttackBonus,
          AttackStyle.stab => bonuses.flatStabAttackBonus,
          _ => throw StateError('$attackStyle is not a melee style'),
        };
        accuracyBonus +=
            bonuses.flatMeleeAccuracyBonusPerAttackInterval * intervalSteps;
        // slashAttackBonus is a percentage of the whole bonus, for Slash only.
        if (attackStyle == AttackStyle.slash) {
          accuracyBonus = (accuracyBonus * (1 + bonuses.slashAttackBonus / 100))
              .floor();
        }
        // Player.getAccuracyModifier and Character.getAccuracyModifier.
        accuracyModifier =
            bonuses.meleeAccuracyRating +
            bonuses.meleeAccuracyMaxHitPer8Strength * (strengthLevel ~/ 8) +
            (isTwoHanded ? bonuses.meleeAccuracyRatingWith2H : 0);
      case CombatType.ranged:
        accuracyLevel = rangedLevel;
        accuracyBonus =
            bonuses.flatRangedAttackBonus +
            bonuses.flatRangedAccuracyBonusPerAttackInterval * intervalSteps;
        // Stormsnap's accuracy grows with the target's Magic level.
        if (enemyMagicLevel != null && weapon?.id == _stormsnap) {
          accuracyBonus += (124 * (1 + enemyMagicLevel * 6 / 5500)).floor();
        }
        accuracyModifier = bonuses.rangedAccuracyRating;
      case CombatType.magic:
        // Magic uses magic level for accuracy calculation
        accuracyLevel = magicLevel;
        accuracyBonus = bonuses.flatMagicAttackBonus;
        accuracyModifier = spellModifier('magicAccuracyRating').toInt();
    }

    // Character.getAccuracyModifier: the global accuracyRating plus the
    // attack type's, and in a fight `accuracyRatingAgainstDamageType` for
    // the enemy's damage type.
    var accuracy = _computeAccuracyOrEvasion(
      effectiveLevel: accuracyLevel,
      bonus: accuracyBonus,
      modifier:
          bonuses.accuracyRating +
          accuracyModifier +
          (enemyAttackType == null
              ? 0
              : bonuses.damageTypeModifier(
                  'accuracyRatingAgainstDamageType',
                  against.type,
                )),
    );
    // Character.modifyAccuracy: accuracyRatingHPScaling times the current
    // HP percent scales accuracy (the Adaptive Accuracy potions).
    final accuracyHpScaling = bonuses.accuracyRatingHPScaling;
    if (accuracyHpScaling > 0) {
      accuracy = (accuracy * accuracyHpScaling * hitpointsPercent / 100)
          .floor();
    }

    // --- Evasion Ratings ---
    // Formula: floor((EffLevel + 9) * (Bonus + 64) * (1 + Mod/100)), with
    // the global evasion modifier added to each (getEvasionModifiers).
    final effectiveDefence = defenceLevel;
    // Character and Player.getEvasionModifiers: with a two-handed weapon,
    // and in a fight against the enemy's attack type and its damage type
    // (`evasionAgainstDamageType`, the Vanir pet's against Abyssal). No
    // player data grants evasionAgainstMelee or evasionBasedOnResistance.
    final evasion =
        bonuses.evasion +
        (isTwoHanded ? bonuses.evasionWith2HWeapon : 0) +
        switch (enemyAttackType) {
          CombatType.melee => 0,
          CombatType.ranged => bonuses.evasionAgainstRanged,
          CombatType.magic => bonuses.evasionAgainstMagic,
          null => 0,
        } +
        (enemyAttackType == null
            ? 0
            : bonuses
                  .damageTypeModifier('evasionAgainstDamageType', against.type)
                  .toInt());

    // Player.getMelee/RangedDefenceBonus: defence bonus per point of
    // resistance, and the Obsidian Cape's Defence and Ranged levels (hidden
    // levels included, abyssal not).
    final resistancePoints = resistance.clamp(0, 95);
    final meleeEvasion = _computeAccuracyOrEvasion(
      effectiveLevel: effectiveDefence,
      bonus:
          bonuses.flatMeleeDefenceBonus +
          bonuses.flatMeleeDefenceBonusBasedOnResistance * resistancePoints +
          bonuses.flatMeleeDefenceBonusPerAbyssalLevel * defenceAbyssalLevel +
          (wearsObsidianCape ? plainDefenceLevel : 0),
      modifier: evasion + bonuses.meleeEvasion,
    );

    final rangedEvasion = _computeAccuracyOrEvasion(
      effectiveLevel: effectiveDefence,
      bonus:
          bonuses.flatRangedDefenceBonus +
          bonuses.flatRangedDefenceBonusBasedOnResistance * resistancePoints +
          bonuses.flatRangedDefenceBonusPerAbyssalLevel * defenceAbyssalLevel +
          (wearsObsidianCape ? plainRangedLevel : 0),
      modifier: evasion + bonuses.rangedEvasion,
    );

    // Magic evasion uses 30% Defence + 70% Magic level per Melvor formula
    final effectiveMagicDefence = _magicEvasionLevel(
      defenceLevel: defenceLevel,
      magicLevel: magicLevel,
    );
    final magicEvasion = _computeAccuracyOrEvasion(
      effectiveLevel: effectiveMagicDefence,
      bonus:
          bonuses.flatMagicDefenceBonus +
          bonuses.flatMagicDefenceBonusPerAbyssalLevel * defenceAbyssalLevel,
      modifier: evasion + bonuses.magicEvasion,
    );

    // Character.modifyEvasion: globalEvasionHPScaling times the current
    // HP percent scales every evasion (the Adaptive Defence potion: up to
    // 1.75x at full HP, less as HP drops).
    final hpScaling = bonuses.globalEvasionHPScaling;
    int scaled(int evasion) => hpScaling > 0
        ? (evasion * hpScaling * hitpointsPercent / 100).floor()
        : evasion;

    return PlayerCombatStats(
      minHit: minHit,
      maxHit: maxHit,
      damageReduction: damageReduction,
      attackSpeed: attackSpeed,
      accuracy: accuracy,
      meleeEvasion: scaled(meleeEvasion),
      rangedEvasion: scaled(rangedEvasion),
      magicEvasion: scaled(magicEvasion),
      flatResistanceAgainstMelee: resistanceModifier(
        'flatResistanceAgainstMelee',
      ).toInt(),
      flatResistanceAgainstRanged: resistanceModifier(
        'flatResistanceAgainstRanged',
      ).toInt(),
      flatResistanceAgainstMagic: resistanceModifier(
        'flatResistanceAgainstMagic',
      ).toInt(),
      flatResistanceAgainstSlayerTasks: resistanceModifier(
        'flatResistanceAgainstSlayerTasks',
      ).toInt(),
      isFightingSlayerTask: isFightingSlayerTask,
      resistanceCap: immuneToEnemy ? 100 : against.resistanceCap,
      resistanceMultiplier: resistanceMultiplier,
    );
  }

  /// Stats already worked out for providers sharing the same modifier
  /// values ([ModifierProvider.sharedValues]), by everything else
  /// [PlayerCombatStats.fromState] reads. The values are replaced when one
  /// of their fixed sources changes, and what is cached here with them.
  static final _statsCaches =
      Expando<RecentResults<_PlayerStatsInputs, PlayerCombatStats>>(
        'PlayerCombatStats.fromState',
      );

  @override
  bool operator ==(Object other) =>
      other is PlayerCombatStats &&
      other.minHit == minHit &&
      other.maxHit == maxHit &&
      other.damageReduction == damageReduction &&
      other.attackSpeed == attackSpeed &&
      other.accuracy == accuracy &&
      other.meleeEvasion == meleeEvasion &&
      other.rangedEvasion == rangedEvasion &&
      other.magicEvasion == magicEvasion &&
      other.flatResistanceAgainstMelee == flatResistanceAgainstMelee &&
      other.flatResistanceAgainstRanged == flatResistanceAgainstRanged &&
      other.flatResistanceAgainstMagic == flatResistanceAgainstMagic &&
      other.flatResistanceAgainstSlayerTasks ==
          flatResistanceAgainstSlayerTasks &&
      other.isFightingSlayerTask == isFightingSlayerTask &&
      other.resistanceCap == resistanceCap &&
      other.resistanceMultiplier == resistanceMultiplier;

  @override
  int get hashCode => Object.hash(
    minHit,
    maxHit,
    damageReduction,
    attackSpeed,
    accuracy,
    meleeEvasion,
    rangedEvasion,
    magicEvasion,
    flatResistanceAgainstMelee,
    flatResistanceAgainstRanged,
    flatResistanceAgainstMagic,
    flatResistanceAgainstSlayerTasks,
    isFightingSlayerTask,
    resistanceCap,
    resistanceMultiplier,
  );

  /// Flat resistance bonus against melee attacks (in resistance points).
  final int flatResistanceAgainstMelee;

  /// Flat resistance bonus against ranged attacks (in resistance points).
  final int flatResistanceAgainstRanged;

  /// Flat resistance bonus against magic attacks (in resistance points).
  final int flatResistanceAgainstMagic;

  /// Flat resistance bonus when fighting a slayer task (in resistance points).
  final int flatResistanceAgainstSlayerTasks;

  /// Whether the player is currently fighting their slayer task monster.
  final bool isFightingSlayerTask;

  /// The most of the enemy's damage the player can resist, in percent: its
  /// damage type's cap (95 for Normal), or 100 when immune to it.
  final int resistanceCap;

  /// What flat resistance points are multiplied by: the percent
  /// `resistance` modifier, halved under `halveResistance`.
  final double resistanceMultiplier;

  /// Gets the evasion rating for a specific attack type.
  int evasionForAttackType(AttackType attackType) {
    return switch (attackType) {
      AttackType.melee => meleeEvasion,
      AttackType.ranged => rangedEvasion,
      AttackType.magic => magicEvasion,
      AttackType.random => meleeEvasion, // Default to melee for random
    };
  }

  /// Computes effective damage reduction against a specific attack type.
  ///
  /// Adds attack-type-specific and slayer-task-specific flat resistance
  /// bonuses, scaled by [resistanceMultiplier] like the rest of the flat
  /// resistance (Character.modifyResistance adds them before multiplying),
  /// on top of the base damage reduction. Each resistance point is 1% DR.
  /// The result is clamped to 0 and [resistanceCap].
  double damageReductionAgainst(AttackType attackType) {
    var extraResistance = switch (attackType) {
      AttackType.melee => flatResistanceAgainstMelee,
      AttackType.ranged => flatResistanceAgainstRanged,
      AttackType.magic => flatResistanceAgainstMagic,
      AttackType.random => 0,
    };
    if (isFightingSlayerTask) {
      extraResistance += flatResistanceAgainstSlayerTasks;
    }
    if (extraResistance == 0) return damageReduction;
    return (damageReduction + extraResistance * resistanceMultiplier / 100)
        .clamp(0.0, resistanceCap / 100);
  }
}

/// Everything [PlayerCombatStats.fromState] reads besides the modifier
/// values its provider shares with others ([ModifierProvider.sharedValues]):
/// the arguments of [PlayerCombatStats.compute] other than the provider,
/// and what the provider's lookups read live
/// ([ModifierProvider.liveInputs]). Equal inputs with the same shared
/// values give equal stats.
///
/// The player's and the enemy's HP% are read only while a modifier scales
/// stats by them, and are 100 and null otherwise, so that a fight does not
/// make new inputs with every hit.
@immutable
class _PlayerStatsInputs {
  const _PlayerStatsInputs({
    required this.live,
    required this.levels,
    required this.abyssalLevels,
    required this.defenceAbyssalLevel,
    required this.damageType,
    required this.attackStyle,
    required this.attackSpell,
    required this.spellAllowsDamageModifiers,
    required this.isFightingSlayerTask,
    required this.inSlayerArea,
    required this.weapon,
    required this.wearsObsidianCape,
    required this.enemyMagicLevel,
    required this.enemyAttackType,
    required this.enemyHpPercent,
    required this.enemyEquipment,
    required this.hitpointsPercent,
    required this.isFightingBoss,
    required this.activePrayers,
    required this.enemyDamageType,
    required this.immuneToEnemy,
    required this.numberMultiplier,
  });

  /// The inputs for [state] in [context] with [bonuses]. With [exactHp],
  /// the HP%s are read whatever the modifiers, to check a cached result.

  factory _PlayerStatsInputs.read(
    GlobalState state,
    ConditionContext context,
    ModifierProvider bonuses, {
    int? maxPlayerHp,
    bool exactHp = false,
  }) {
    int level(Skill skill) => state.skillState(skill).skillLevel;
    final damageTypes = state.registries.damageTypes;
    final enemyDamageType = context.enemyDamageType;
    final scalesByHp =
        exactHp ||
        bonuses.accuracyRatingHPScaling > 0 ||
        bonuses.globalEvasionHPScaling > 0;
    final scalesByEnemyHp =
        exactHp || bonuses.maxHitBasedOnTargetCurrentHitpoints != 0;
    return _PlayerStatsInputs(
      live: bonuses.liveInputs,
      numberMultiplier: state.numberMultiplier,
      levels: MonsterLevels(
        hitpoints: level(Skill.hitpoints),
        attack: level(Skill.attack),
        strength: level(Skill.strength),
        defense: level(Skill.defence),
        ranged: level(Skill.ranged),
        magic: level(Skill.magic),
      ),
      abyssalLevels: state.playerAbyssalCombatLevels,
      defenceAbyssalLevel: state.skillState(Skill.defence).abyssalLevel,
      damageType: state.playerDamageType,
      attackStyle: state.attackStyle,
      attackSpell: state.attackStyle.combatType == CombatType.magic
          ? state.attackSpell
          : null,
      spellAllowsDamageModifiers: !state.attacksSkipDamageModifiers,
      isFightingSlayerTask: context.isFightingSlayerTask,
      inSlayerArea: switch (state.activeActivity) {
        CombatActivity(:final context) => context is SlayerAreaCombatContext,
        _ => false,
      },
      weapon: state.equipment.gearInSlot(EquipmentSlot.weapon),
      wearsObsidianCape:
          state.equipment.gearInSlot(EquipmentSlot.cape)?.id == _obsidianCape,
      enemyMagicLevel: context.enemyMagicLevel,
      enemyAttackType: context.enemyAttackType,
      enemyHpPercent: scalesByEnemyHp ? context.enemyHpPercent : null,
      enemyEquipment: context.enemyEquipment,
      hitpointsPercent: scalesByHp
          ? state.playerHpPercentGiven(maxPlayerHp ?? state.maxPlayerHp)
          : 100,
      isFightingBoss: context.isFightingBoss,
      activePrayers: state.activePrayers,
      enemyDamageType: enemyDamageType == null
          ? null
          : damageTypes[enemyDamageType],
      immuneToEnemy:
          enemyDamageType != null &&
          damageTypes.isImmune(
            defender: state.playerDamageType,
            attacker: enemyDamageType,
          ),
    );
  }

  final LiveModifierInputs live;
  final MonsterLevels levels;
  final MonsterLevels? abyssalLevels;
  final int defenceAbyssalLevel;
  final DamageType damageType;
  final AttackStyle attackStyle;
  final AttackSpell? attackSpell;
  final bool spellAllowsDamageModifiers;
  final bool isFightingSlayerTask;
  final bool inSlayerArea;
  final Item? weapon;
  final bool wearsObsidianCape;
  final int? enemyMagicLevel;
  final CombatType? enemyAttackType;
  final int? enemyHpPercent;
  final EquipmentStats? enemyEquipment;
  final double hitpointsPercent;
  final bool isFightingBoss;
  final List<Prayer> activePrayers;
  final DamageTypeDefinition? enemyDamageType;
  final bool immuneToEnemy;
  final int numberMultiplier;

  /// The stats these inputs give with [bonuses].
  PlayerCombatStats compute(ModifierProvider bonuses) {
    final isMagic = attackStyle.combatType == CombatType.magic;
    return PlayerCombatStats.compute(
      levels: levels,
      abyssalLevels: abyssalLevels,
      defenceAbyssalLevel: defenceAbyssalLevel,
      // Player.computeMagicMaxHit adds abyssal Magic for Abyssal damage
      // only, though Eternal adds it to accuracy and evasion.
      spellAddsAbyssalMagic: damageType != DamageType.eternal,
      attackStyle: attackStyle,
      bonuses: bonuses,
      numberMultiplier: numberMultiplier,
      attackSpell: attackSpell,
      spellAllowsDamageModifiers: spellAllowsDamageModifiers,
      magicDamageBonus: isMagic ? playerMagicDamageBonus(weapon, bonuses) : 0,
      isFightingSlayerTask: isFightingSlayerTask,
      inSlayerArea: inSlayerArea,
      weapon: weapon,
      wearsObsidianCape: wearsObsidianCape,
      enemyMagicLevel: enemyMagicLevel,
      enemyAttackType: enemyAttackType,
      enemyHpPercent: enemyHpPercent,
      enemyEquipment: enemyEquipment,
      hitpointsPercent: hitpointsPercent,
      isFightingBoss: isFightingBoss,
      hasActivePrayer: activePrayers.isNotEmpty,
      activePrayerCost: activePrayers.fold(
        0,
        (sum, prayer) =>
            sum +
            prayer.pointsPerEnemy +
            prayer.pointsPerPlayer +
            prayer.pointsPerRegen,
      ),
      abyssalPrayers: activePrayers
          .where((prayer) => prayer.book == PrayerBook.abyssal)
          .length,
      enemyDamageType: enemyDamageType,
      immuneToEnemy: immuneToEnemy,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _PlayerStatsInputs &&
      other.live == live &&
      other.numberMultiplier == numberMultiplier &&
      _sameLevels(other.levels, levels) &&
      _sameLevels(other.abyssalLevels, abyssalLevels) &&
      other.defenceAbyssalLevel == defenceAbyssalLevel &&
      other.damageType == damageType &&
      other.attackStyle == attackStyle &&
      identical(other.attackSpell, attackSpell) &&
      other.spellAllowsDamageModifiers == spellAllowsDamageModifiers &&
      other.isFightingSlayerTask == isFightingSlayerTask &&
      other.inSlayerArea == inSlayerArea &&
      identical(other.weapon, weapon) &&
      other.wearsObsidianCape == wearsObsidianCape &&
      other.enemyMagicLevel == enemyMagicLevel &&
      other.enemyAttackType == enemyAttackType &&
      other.enemyHpPercent == enemyHpPercent &&
      identical(other.enemyEquipment, enemyEquipment) &&
      other.hitpointsPercent == hitpointsPercent &&
      other.isFightingBoss == isFightingBoss &&
      _samePrayers(other.activePrayers, activePrayers) &&
      identical(other.enemyDamageType, enemyDamageType) &&
      other.immuneToEnemy == immuneToEnemy;

  @override
  int get hashCode => Object.hash(
    live,
    levels.hitpoints,
    levels.attack + levels.strength + levels.defense,
    levels.ranged + levels.magic,
    abyssalLevels?.attack,
    defenceAbyssalLevel,
    attackStyle,
    identityHashCode(attackSpell),
    identityHashCode(weapon),
    enemyMagicLevel,
    enemyAttackType,
    enemyHpPercent,
    identityHashCode(enemyEquipment),
    hitpointsPercent,
    activePrayers.length,
  );

  static bool _sameLevels(MonsterLevels? a, MonsterLevels? b) =>
      identical(a, b) ||
      (a != null &&
          b != null &&
          a.hitpoints == b.hitpoints &&
          a.attack == b.attack &&
          a.strength == b.strength &&
          a.defense == b.defense &&
          a.ranged == b.ranged &&
          a.magic == b.magic);

  static bool _samePrayers(List<Prayer> a, List<Prayer> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }
}

/// Monster combat stats with accuracy and evasion.
@immutable
class MonsterCombatStats extends CombatantStats {
  const MonsterCombatStats._({
    required this.numberMultiplier,
    required this.maxHitpoints,
    required super.minHit,
    required super.maxHit,
    required super.damageReduction,
    required super.attackSpeed,
    required super.accuracy,
    required super.meleeEvasion,
    required super.rangedEvasion,
    required super.magicEvasion,
  });

  /// Computes monster stats from its levels, equipment stats and passives.
  ///
  /// Mirrors Melvor's `Enemy` stat computation (character.js
  /// `computeAccuracy`, `computeEvasion`, `computeMaxHit`, `computeMinHit`,
  /// `computeAttackInterval` and `computeResistance`) with the passives'
  /// modifiers; [MonsterCombatStats.withEffects] adds active effects.
  ///
  /// A monster with a `random` attack type fights with the type it
  /// [rolled] at spawn ([CombatAction.rollAttackType]).
  ///
  /// The result depends only on immutable monster data, so it is computed
  /// once per monster and cached; the combat loop calls this every attack.
  ///
  /// [areaPassives] are the passives the fight's area adds
  /// ([GlobalState.enemyAreaPassives]); stats are cached per monster, set
  /// of area passives, attack type and damage type.
  ///
  /// [against] is the damage the player deals: the monster's
  /// [damageReduction] is its resistance to that damage type, from its
  /// gear and the modifiers scoped to it, capped at the type's cap.
  ///
  /// [opponent] is the player's combat type while a fight is in progress,
  /// for `evasionAgainst<Melee|Ranged|Magic>` and
  /// `evasionAgainstDamageType`; null outside a fight.
  factory MonsterCombatStats.fromAction(
    CombatAction action, {
    required int numberMultiplier,
    List<CombatPassive> areaPassives = const [],
    DamageTypeDefinition? against,
    AttackType? rolled,
    CombatType? opponent,
  }) {
    final attackType = action.attackTypeFor(rolled);
    final damageType = against ?? DamageTypeDefinition.normal;
    if (areaPassives.isEmpty &&
        damageType.type == DamageType.normal &&
        attackType == action.attackTypeFor(null)) {
      final cache = _cache[opponent?.index ?? CombatType.values.length];
      final cached = cache[action];
      if (cached != null &&
          identical(cached.$1, damageType) &&
          cached.$2.numberMultiplier == numberMultiplier) {
        return cached.$2;
      }
      final stats = MonsterCombatStats._compute(
        action,
        MonsterModifiers(action.passives, damageType: action.damageType).call,
        numberMultiplier: numberMultiplier,
        against: damageType,
        attackType: attackType,
        opponent: opponent,
      );
      cache[action] = (damageType, stats);
      return stats;
    }
    return _areaCache[_MonsterKey(
      action,
      areaPassives,
      attackType,
      damageType,
      opponent,
      numberMultiplier,
    )] ??= MonsterCombatStats._compute(
      action,
      MonsterModifiers([
        ...action.passives,
        ...areaPassives,
      ], damageType: action.damageType).call,
      numberMultiplier: numberMultiplier,
      against: damageType,
      attackType: attackType,
      opponent: opponent,
    );
  }

  /// Stats of [action] with the modifiers of its active [effects] too.
  ///
  /// Cached per [effects] instance, which changes only when the monster's
  /// effects do, so stats are not recomputed every attack.
  ///
  /// [fromPlayer] adds the modifiers the player's side gives the monster
  /// (`GlobalState.enemyModifiers`); stats are cached per distinct set.
  factory MonsterCombatStats.withEffects(
    CombatAction action,
    EffectContributions effects, {
    required int numberMultiplier,
    List<CombatPassive> areaPassives = const [],
    DamageTypeDefinition? against,
    EnemyModifiers? fromPlayer,
    AttackType? rolled,
    CombatType? opponent,
  }) {
    final attackType = action.attackTypeFor(rolled);
    final passives = areaPassives.isEmpty
        ? action.passives
        : [...action.passives, ...areaPassives];
    final damageType = against ?? DamageTypeDefinition.normal;
    final Map<_MonsterKey, MonsterCombatStats> byMonster;
    if (fromPlayer == null || fromPlayer.isEmpty) {
      if (effects.modifiers.isEmpty) {
        return MonsterCombatStats.fromAction(
          action,
          numberMultiplier: numberMultiplier,
          areaPassives: areaPassives,
          against: against,
          rolled: rolled,
          opponent: opponent,
        );
      }
      byMonster = _effectCache[effects] ??= {};
    } else {
      // A handful of distinct sets exist at a time (one per loadout); drop
      // them all if gear churn ever piles up more.
      if (_playerCache.length > 32) _playerCache.clear();
      final byEffects = _playerCache[fromPlayer] ??= Expando();
      byMonster = byEffects[effects] ??= {};
    }
    return byMonster[_MonsterKey(
      action,
      areaPassives,
      attackType,
      damageType,
      opponent,
      numberMultiplier,
    )] ??= MonsterCombatStats._compute(
      action,
      MonsterModifiers(
        passives,
        effects: effects,
        fromPlayer: fromPlayer,
        damageType: action.damageType,
      ).call,
      numberMultiplier: numberMultiplier,
      against: damageType,
      attackType: attackType,
      opponent: opponent,
    );
  }

  /// Stats of [action] with [modifier] resolving every modifier it holds,
  /// for monsters made outside the data (Golbin Raid's golbins), whose
  /// modifiers come from the raid rather than passives. Not cached.
  ///
  /// [scale] multiplies accuracy, max hit and evasion before modifiers.
  /// With [standardMagicMaxHit], magic attacks use the standard max hit
  /// formula with the magic level and damage bonus instead of a spell
  /// (Golbin.computeMagicMaxHit).
  factory MonsterCombatStats.withModifiers(
    CombatAction action,
    num Function(String name) modifier, {
    required int numberMultiplier,
    EnemyStatScale scale = EnemyStatScale.none,
    bool standardMagicMaxHit = false,
  }) => MonsterCombatStats._compute(
    action,
    (name, {damageType}) => modifier(name),
    numberMultiplier: numberMultiplier,
    scale: scale,
    standardMagicMaxHit: standardMagicMaxHit,
  );

  /// [modifier] totals a modifier for the monster's own damage type, or
  /// for `damageType` when given.
  factory MonsterCombatStats._compute(
    CombatAction action,
    num Function(String name, {DamageType? damageType}) modifier, {
    required int numberMultiplier,
    DamageTypeDefinition? against,
    EnemyStatScale scale = EnemyStatScale.none,
    bool standardMagicMaxHit = false,
    AttackType? attackType,
    CombatType? opponent,
  }) {
    final levels = action.levels;
    final equipment = action.equipmentStats;
    int stat(EquipmentStatModifier modifier) => equipment.valueOf(modifier);

    attackType ??= action.attackTypeFor(null);
    // The modifier for this monster's attack type: meleeAccuracyRating,
    // rangedMaxHit, flatMagicMaxHit, ...
    final style = attackType.name;
    final styleCap = '${style[0].toUpperCase()}${style.substring(1)}';

    // Enemy.getAccuracyValues: melee always uses the stab bonus.
    final (accuracyLevel, accuracyBonus) = switch (attackType) {
      AttackType.ranged => (
        levels.ranged,
        stat(EquipmentStatModifier.flatRangedAttackBonus),
      ),
      AttackType.magic => (
        levels.magic,
        stat(EquipmentStatModifier.flatMagicAttackBonus),
      ),
      AttackType.melee || AttackType.random => (
        levels.attack,
        stat(EquipmentStatModifier.flatStabAttackBonus),
      ),
    };
    final accuracy = _computeAccuracyOrEvasion(
      effectiveLevel: accuracyLevel,
      bonus: accuracyBonus,
      modifier: modifier('accuracyRating') + modifier('${style}AccuracyRating'),
      scale: scale.accuracy,
    );

    final baseMaxHit = switch (attackType) {
      AttackType.ranged => _computeBaseMaxHit(
        effectiveLevel: levels.ranged,
        bonus: stat(EquipmentStatModifier.flatRangedStrengthBonus),
        numberMultiplier: numberMultiplier,
      ),
      AttackType.magic when standardMagicMaxHit => _computeBaseMaxHit(
        effectiveLevel: levels.magic,
        bonus: stat(EquipmentStatModifier.equipmentMagicDamageBonus),
        numberMultiplier: numberMultiplier,
      ),
      AttackType.magic => _computeMagicSpellMaxHit(
        spellMaxHit: action.attackSpellMaxHit ?? 0,
        magicLevel: levels.magic,
        magicDamageBonus: stat(EquipmentStatModifier.equipmentMagicDamageBonus),
        numberMultiplier: numberMultiplier,
      ),
      AttackType.melee || AttackType.random => _computeBaseMaxHit(
        effectiveLevel: levels.strength,
        bonus: stat(EquipmentStatModifier.flatMeleeStrengthBonus),
        numberMultiplier: numberMultiplier,
      ),
    };
    // Character.modifyMaxHit.
    final maxHitPercent = modifier('maxHit') + modifier('${style}MaxHit');
    final flatMaxHit =
        modifier('flatMaxHit') + modifier('flat${styleCap}MaxHit');
    final maxHit =
        (baseMaxHit * scale.maxHit * (1 + maxHitPercent / 100)).floor() +
        (numberMultiplier * flatMaxHit).floor();

    final attackInterval = computeAttackIntervalMs(
      baseMs: action.attackSpeed * 1000,
      percent: modifier('attackInterval') + modifier('${style}AttackInterval'),
      flat: modifier('flatAttackInterval'),
      halve: modifier('halveAttackInterval') > 0,
    );

    // Character.getEvasionModifiers: `evasion`, plus half the gear
    // resistance to each damage type times `evasionBasedOnResistance`
    // scoped to it, plus in a fight `evasionAgainst` the opponent's attack
    // type and `evasionAgainstDamageType` for its damage type.
    var evasion = modifier('evasion');
    for (final MapEntry(key: type, value: resistance)
        in equipment.resistances.entries) {
      evasion +=
          (resistance /
                  2 *
                  modifier('evasionBasedOnResistance', damageType: type))
              .floor();
    }
    if (opponent != null) {
      evasion += modifier(switch (opponent) {
        CombatType.melee => 'evasionAgainstMelee',
        CombatType.ranged => 'evasionAgainstRanged',
        CombatType.magic => 'evasionAgainstMagic',
      });
      evasion += modifier(
        'evasionAgainstDamageType',
        damageType: (against ?? DamageTypeDefinition.normal).type,
      );
    }
    final meleeEvasion = _computeAccuracyOrEvasion(
      effectiveLevel: levels.defense,
      bonus: stat(EquipmentStatModifier.flatMeleeDefenceBonus),
      modifier: evasion + modifier('meleeEvasion'),
      scale: scale.evasion,
    );
    final rangedEvasion = _computeAccuracyOrEvasion(
      effectiveLevel: levels.defense,
      bonus: stat(EquipmentStatModifier.flatRangedDefenceBonus),
      modifier: evasion + modifier('rangedEvasion'),
      scale: scale.evasion,
    );
    final magicEvasion = _computeAccuracyOrEvasion(
      effectiveLevel: _magicEvasionLevel(
        defenceLevel: levels.defense,
        magicLevel: levels.magic,
      ),
      bonus: stat(EquipmentStatModifier.flatMagicDefenceBonus),
      modifier: evasion + modifier('magicEvasion'),
      scale: scale.evasion,
    );

    // Character.computeResistance: the monster's gear resistance to the
    // player's damage type plus the flat and percent modifiers scoped to
    // it (modifyResistance), capped at the type's cap.
    final damageType = against ?? DamageTypeDefinition.normal;
    num resistanceModifier(String name) =>
        modifier(name, damageType: damageType.type);
    var resistance =
        (equipment.resistance(damageType.type) +
            resistanceModifier('flatResistance')) *
        (1 + resistanceModifier('resistance') / 100);
    if (resistanceModifier('halveResistance') != 0) resistance *= 0.5;
    final damageReduction = damageType.reductionFor(resistance);

    // Character.modifyMinHit: a share of max hit plus flat min hit, between
    // 1 and max hit.
    final cappedMaxHit = max(maxHit, 1);
    final minHitPercent =
        modifier('minHitBasedOnMaxHit') +
        modifier('${style}MinHitBasedOnMaxHit');
    final minHit =
        (1 +
                (cappedMaxHit * minHitPercent / 100).floor() +
                numberMultiplier * modifier('flatMinHit'))
            .floor()
            .clamp(1, cappedMaxHit);

    // Character.modifyMaxHP: the scaled base, plus flat, then percent, at
    // least one displayed hit point.
    final maxHitpoints = max(
      ((action.maxHp(numberMultiplier) * scale.maxHitpoints +
                  numberMultiplier * modifier('flatMaxHitpoints')) *
              (1 + modifier('maxHitpoints') / 100))
          .floor(),
      numberMultiplier,
    );

    return MonsterCombatStats._(
      numberMultiplier: numberMultiplier,
      minHit: minHit,
      maxHit: cappedMaxHit,
      maxHitpoints: maxHitpoints,
      damageReduction: damageReduction,
      attackSpeed: attackInterval / 1000,
      accuracy: accuracy,
      meleeEvasion: meleeEvasion,
      rangedEvasion: rangedEvasion,
      magicEvasion: magicEvasion,
    );
  }

  /// Stats against Normal damage with no area passives, the common case,
  /// with the Normal definition they were computed for: one cache per
  /// opponent combat type, by its index, and the last for no opponent.
  static final List<Expando<(DamageTypeDefinition, MonsterCombatStats)>>
  _cache = [
    for (var i = 0; i <= CombatType.values.length; i++)
      Expando<(DamageTypeDefinition, MonsterCombatStats)>('MonsterCombatStats'),
  ];
  static final _areaCache = <_MonsterKey, MonsterCombatStats>{};
  static final _effectCache = Expando<Map<_MonsterKey, MonsterCombatStats>>(
    'MonsterCombatStats.withEffects',
  );
  static final _playerCache =
      <EnemyModifiers, Expando<Map<_MonsterKey, MonsterCombatStats>>>{};

  /// Reduces [damage] by this monster's damage reduction.
  ///
  /// Character.modifyAttackDamage: `floor(damage * (1 - resistance / 100))`.
  int applyDamageReduction(int damage) =>
      (damage * (1 - damageReduction)).floor();

  /// Monster's max hitpoints, with its passives' and effects' `maxHitpoints`
  /// and `flatMaxHitpoints`.
  final int maxHitpoints;

  /// The game mode's number multiplier these stats were computed with
  /// (`GameMode.numberMultiplier`).
  final int numberMultiplier;
}

/// A monster, the passives its area adds, the attack type it fights with
/// and the damage type it resists, as a stats cache key. Area passives come
/// from the registry or are memoized and damage types from the registry,
/// so they compare by identity.
@immutable
class _MonsterKey {
  const _MonsterKey(
    this.action,
    this.areaPassives,
    this.attackType,
    this.against,
    this.opponent,
    this.numberMultiplier,
  );

  final CombatAction action;
  final List<CombatPassive> areaPassives;
  final AttackType attackType;
  final DamageTypeDefinition against;
  final CombatType? opponent;
  final int numberMultiplier;

  @override
  bool operator ==(Object other) {
    if (other is! _MonsterKey ||
        !identical(action, other.action) ||
        numberMultiplier != other.numberMultiplier ||
        attackType != other.attackType ||
        opponent != other.opponent ||
        !identical(against, other.against)) {
      return false;
    }
    final theirs = other.areaPassives;
    if (areaPassives.length != theirs.length) return false;
    for (var i = 0; i < areaPassives.length; i++) {
      if (!identical(areaPassives[i], theirs[i])) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    identityHashCode(action),
    identityHashCode(against),
    Object.hashAll(areaPassives.map(identityHashCode)),
    attackType,
    opponent,
    numberMultiplier,
  );
}

/// A monster's modifiers: its passives', its active effects' and those the
/// player's side gives it.
@immutable
class MonsterModifiers {
  MonsterModifiers(
    this.passives, {
    this.effects = EffectContributions.none,
    EnemyModifiers? fromPlayer,
    this.damageType = DamageType.normal,
  }) : fromPlayer = fromPlayer ?? EnemyModifiers.none;

  final List<CombatPassive> passives;
  final EffectContributions effects;
  final EnemyModifiers fromPlayer;

  /// The damage the monster deals. Entries scoped to a damage type count
  /// only for it, unless a lookup asks for another (resistance is asked for
  /// the attacker's).
  final DamageType damageType;

  /// Total of modifier [name], counting entries scoped to [effectGroups]:
  /// by default, the groups of the monster's own active effects; and those
  /// scoped to [damageType], by default the monster's own.
  num call(String name, {Set<MelvorId>? effectGroups, DamageType? damageType}) {
    final groups = effectGroups ?? effects.groups;
    final type = damageType ?? this.damageType;
    var total =
        effects.modifier(name, effectGroups: groups, damageType: type) +
        fromPlayer(name);
    for (final passive in passives) {
      total += sumModifier(
        passive.modifiers.modifiers,
        name,
        effectGroups: groups,
        damageType: type,
      );
    }
    return total;
  }
}

/// Utility class for combat calculations.
class CombatCalculator {
  CombatCalculator._();

  /// Calculates hit chance based on accuracy vs evasion.
  ///
  /// Returns a value from 0.0 to 1.0 representing the probability of hitting.
  ///
  /// Melvor formula:
  /// - If accuracy > evasion: 0.5 + (accuracy - evasion) / (2 * accuracy)
  /// - If accuracy <= evasion: 0.5 * accuracy / evasion
  static double calculateHitChance(int accuracy, int evasion) {
    if (accuracy <= 0) return 0;
    if (evasion <= 0) return 1;

    if (accuracy > evasion) {
      return 0.5 + (accuracy - evasion) / (2 * accuracy);
    }
    return 0.5 * accuracy / evasion;
  }

  /// The chance that an attack with [attackRolls] extra rolls hits, when
  /// each roll hits with [hitChance].
  ///
  /// Character.rollToHit rolls up to `min(1 + attackRolls, 2)` times and
  /// the attack hits if any roll does; it still deals damage once.
  static double withAttackRolls(double hitChance, int attackRolls) {
    final rolls = (1 + attackRolls).clamp(1, 2);
    return 1 - pow(1 - hitChance, rolls).toDouble();
  }

  /// Rolls whether an attack hits based on hit chance.
  static bool rollHit(Random random, double hitChance) {
    return random.nextDouble() < hitChance;
  }

  /// Calculates player hit chance against a monster.
  ///
  /// [evasionScale] multiplies the monster's evasion first, flooring
  /// (`globalEvasionHPScaling`, Character.modifyEvasion).
  static double playerHitChance(
    PlayerCombatStats player,
    MonsterCombatStats monster,
    AttackType monsterDefenceType, {
    double evasionScale = 1,
  }) {
    final evasion = switch (monsterDefenceType) {
      AttackType.melee => monster.meleeEvasion,
      AttackType.ranged => monster.rangedEvasion,
      AttackType.magic => monster.magicEvasion,
      AttackType.random => monster.meleeEvasion, // Default to melee
    };
    return calculateHitChance(
      player.accuracy,
      evasionScale == 1 ? evasion : (evasion * evasionScale).floor(),
    );
  }

  /// The evasion multiplier `globalEvasionHPScaling` gives at
  /// [hitpointsPercent] (Character.modifyEvasion): the modifier times the
  /// share of hitpoints left, so the holder dodges less as it is hurt; 1
  /// without the modifier.
  static double evasionHpScale(num scaling, double hitpointsPercent) =>
      scaling > 0 ? scaling * hitpointsPercent / 100 : 1;

  /// Calculates monster hit chance against the player.
  static double monsterHitChance(
    MonsterCombatStats monster,
    PlayerCombatStats player,
    AttackType monsterAttackType,
  ) {
    final evasion = player.evasionForAttackType(monsterAttackType);
    return calculateHitChance(monster.accuracy, evasion);
  }

  /// Hit points an attack of [attackType] that dealt [damage] heals its
  /// attacker, whose modifiers [modifier] reads (Character.lifesteal and
  /// getAttackLifestealModifier): the special attack's own
  /// [attackLifesteal], `lifesteal` plus the attack type's,
  /// `lifestealBasedOnHPRegenEffectiveness` percent of
  /// `hitpointRegeneration`, and `curseLifesteal` when the target is
  /// [targetCursed]; doubled by `doubleLifesteal`; plus
  /// `lifestealDamageBasedOnCurrentHitpoints` percent of the target's hit
  /// points before the hit ([targetHp], Character.getFlatLifestealBonus).
  /// `disableLifesteal` turns it off.
  static int attackLifesteal(
    num Function(String name) modifier,
    CombatType attackType,
    int damage, {
    required int targetHp,
    required bool targetCursed,
    num attackLifesteal = 0,
  }) {
    if (modifier('disableLifesteal') > 0) return 0;
    var percent =
        attackLifesteal +
        modifier('lifesteal') +
        modifier('${attackType.name}Lifesteal') +
        modifier('lifestealBasedOnHPRegenEffectiveness') /
            100 *
            modifier('hitpointRegeneration') +
        (targetCursed ? modifier('curseLifesteal') : 0);
    if (modifier('doubleLifesteal') > 0) percent *= 2;
    final flatPercent = modifier('lifestealDamageBasedOnCurrentHitpoints');
    final flat = flatPercent > 0 ? targetHp * flatPercent / 100 : 0;
    return max(0, (damage * percent / 100 + flat).floor());
  }

  /// Flat damage an attacker whose modifiers [modifier] reads adds to each
  /// hit before the crit roll (Character.getNormalFlatAttackDamageBonus):
  /// `damageBasedOnCurrentHitpoints` percent of the target's [targetHp]
  /// and `damageBasedOnMaxHitpoints` percent of its [targetMaxHp], each
  /// capped at 1000 displayed hit points, plus
  /// `damageBasedOnMaxHitpointsSelf` percent of the attacker's own
  /// [selfMaxHp], plus `lifestealDamageBasedOnCurrentHitpoints` percent of
  /// [targetHp], uncapped (which [attackLifesteal] also heals).
  static num flatAttackDamageBonus(
    num Function(String name) modifier, {
    required int targetHp,
    required int targetMaxHp,
    required int selfMaxHp,
    required int numberMultiplier,
  }) {
    final cap = 1000 * numberMultiplier;
    num bonus = 0;
    final lifesteal = modifier('lifestealDamageBasedOnCurrentHitpoints');
    if (lifesteal > 0) bonus += targetHp * lifesteal / 100;
    final current = modifier('damageBasedOnCurrentHitpoints');
    if (current > 0) bonus += min(targetHp * current / 100, cap);
    final maximum = modifier('damageBasedOnMaxHitpoints');
    if (maximum > 0) bonus += min(targetMaxHp * maximum / 100, cap);
    final self = modifier('damageBasedOnMaxHitpointsSelf');
    if (self > 0) bonus += selfMaxHp * self / 100;
    return bonus;
  }

  /// The damage modifiers an attack takes from both sides beyond
  /// `damageDealt` and `damageTaken` (Character.getDamageModifiers): the
  /// attacker's `damageDealtPerEffect` per effect active on it
  /// ([attackerEffects]), and the target's `damageTakenBasedOnHP` per
  /// percent of hit points it has lost ([targetHpPercent], 0 to 100).
  static num situationalDamageModifier({
    required num damageDealtPerEffect,
    required int attackerEffects,
    required num damageTakenBasedOnHP,
    required num targetHpPercent,
  }) =>
      damageDealtPerEffect * attackerEffects +
      (damageTakenBasedOnHP > 0
          ? (100 - targetHpPercent) * damageTakenBasedOnHP
          : 0);

  /// Prayer points for one instance of [damage] the player takes
  /// (Player.addPrayerPointsBasedOnDamage): `damageTakenAddedAsPrayerPoints`
  /// ([modifier], a percent of displayed damage) of the damage, rounded down.
  static int prayerPointsForDamageTaken(
    int damage,
    num modifier, {
    required int numberMultiplier,
  }) {
    if (modifier <= 0 || damage <= 0) return 0;
    return (damage * modifier / numberMultiplier / 100).floor();
  }

  /// [damage] scaled by an attacker's damage modifiers, one factor after
  /// the other as Melvor multiplies them (Character.applyDamageModifiers):
  /// the attacker's `damageDealt` ([damageDealtPercent], modifyDamageDealt),
  /// then [damageModifierPercent] (the target's `damageTaken` plus, for the
  /// player, [CombatModifierHelpers.targetDamageModifier];
  /// getDamageModifiers).
  static double applyDamageModifiers(
    num damage, {
    num damageDealtPercent = 0,
    num damageModifierPercent = 0,
  }) =>
      damage *
      (1 + damageDealtPercent / 100) *
      (1 + damageModifierPercent / 100);

  /// Damage a player's hit of [baseDamage] deals to [target], rounded down
  /// once at the end (Character.modifyAttackDamage): the combat
  /// [triangle]'s damage modifier, the [applyDamageModifiers] of
  /// [damageDealtPercent] and [damageModifierPercent], the target's
  /// [dragonBreathDamage] percent for dragonbreath, then the target's
  /// resistance.
  static int playerHitDamage(
    int baseDamage, {
    required CombatTriangleModifiers triangle,
    required MonsterCombatStats target,
    num damageDealtPercent = 0,
    num damageModifierPercent = 0,
    num dragonBreathDamage = 0,
  }) {
    final damage =
        applyDamageModifiers(
          baseDamage * triangle.damageModifier,
          damageDealtPercent: damageDealtPercent,
          damageModifierPercent: damageModifierPercent,
        ) *
        (1 + dragonBreathDamage / 100) *
        (1 - target.damageReduction);
    return max(0, damage.floor());
  }

  /// Damage an enemy's hit of [rolledDamage] deals to the player, rounded
  /// down once at the end (Character.modifyAttackDamage): the
  /// [applyDamageModifiers] of the enemy's [damageDealtPercent] and the
  /// [defender]'s `damageTaken` plus [damageModifierPercent] (the
  /// situational modifiers), the player's [dragonBreathDamage] percent
  /// for dragonbreath, then the player's [resistance] scaled by the combat
  /// [triangle] and capped at [resistanceCap] (the enemy damage type's).
  static int enemyHitDamage(
    int rolledDamage, {
    required num damageDealtPercent,
    required double resistance,
    required CombatTriangleModifiers triangle,
    required ModifierAccessors defender,
    num damageModifierPercent = 0,
    num dragonBreathDamage = 0,
    double resistanceCap = 0.95,
  }) {
    final damage =
        applyDamageModifiers(
          rolledDamage,
          damageDealtPercent: damageDealtPercent,
          damageModifierPercent: defender.damageTaken + damageModifierPercent,
        ) *
        (1 + dragonBreathDamage / 100) *
        (1 -
            CombatTriangle.effectiveDamageReduction(
              resistance,
              triangle,
              cap: resistanceCap,
            ));
    return max(0, damage.floor());
  }

  /// Damage the player reflects when an enemy's first hit of an attack lands
  /// for [damageTaken] (Melvor: the reflect step of `Character.attack`):
  ///
  /// - `reflectDamage` percent of [damageTaken],
  /// - plus 10 x `flatReflectDamage`,
  /// - plus a roll of 0 to 10 x `rolledReflectDamage`,
  /// - scaled by the combat [triangle]'s damage modifier and by the
  ///   [applyDamageModifiers] of [damageDealtPercent] and
  ///   [damageModifierPercent] (the player's damage modifiers),
  /// - reduced by [resistance], the player's resistance against the enemy,
  /// - floored, and capped at [enemyHp] - 1, so reflect never kills.
  ///
  /// The roll uses [random] only when `rolledReflectDamage` is positive.
  static int reflectDamage(
    ModifierAccessors defender, {
    required int damageTaken,
    required CombatTriangleModifiers triangle,
    required num damageDealtPercent,
    required num damageModifierPercent,
    required double resistance,
    required int enemyHp,
    required Random random,
    required int numberMultiplier,
  }) {
    var reflect = damageTaken * max(0, defender.reflectDamage) / 100.0;
    reflect += numberMultiplier * max(0, defender.flatReflectDamage);
    final rolled = defender.rolledReflectDamage;
    if (rolled > 0) reflect += random.nextInt(numberMultiplier * rolled + 1);
    if (reflect <= 0) return 0;
    reflect *= triangle.damageModifier;
    reflect = applyDamageModifiers(
      reflect,
      damageDealtPercent: damageDealtPercent,
      damageModifierPercent: damageModifierPercent,
    );
    reflect *= 1 - resistance;
    return min(reflect.floor(), enemyHp - 1).clamp(0, enemyHp);
  }

  /// Hit points an attacker at [hitpoints] (of [maxHitpoints]) loses to its
  /// own attack, read through [modifier] (Character.attack, character.js).
  /// In order, each from the hit points left by the one before:
  ///
  /// - on the [firstLanded] hit of an attack, `currentHPDamageTakenOnAttack`
  ///   percent of current and `maxHPDamageTakenOnAttack` percent of max hit
  ///   points, each capped at 1000 displayed hit points, then reduced by
  ///   the attacker's own
  ///   [resistance] (a fraction);
  /// - on every [landed] hit, `selfDamageOnHitBasedOnCurrentHitpoints`
  ///   percent of current hit points, reduced by [resistance];
  /// - then, not resisted, a percent of current hit points:
  ///   `damageTakenPerMissedAttack` on the [firstMissed] miss of an attack
  ///   and `damageTakenPerAttack` on the hit that [startsAttack].
  ///
  /// Never more than [hitpoints].
  static int attackSelfDamage(
    num Function(String name) modifier, {
    required int hitpoints,
    required int maxHitpoints,
    required double resistance,
    required bool landed,
    required bool firstLanded,
    required bool firstMissed,
    required bool startsAttack,
    required int numberMultiplier,
  }) {
    var hp = hitpoints;
    void take(num damage) => hp -= min(max(0, damage.floor()), hp);
    num percentOf(int of, String name) => (of * modifier(name) / 100).floor();
    if (landed) {
      if (firstLanded) {
        final cap = 1000 * numberMultiplier;
        final percentDamage =
            min(cap, percentOf(hp, 'currentHPDamageTakenOnAttack')) +
            min(cap, percentOf(maxHitpoints, 'maxHPDamageTakenOnAttack'));
        take(percentDamage * (1 - resistance));
      }
      take(
        percentOf(hp, 'selfDamageOnHitBasedOnCurrentHitpoints') *
            (1 - resistance),
      );
    }
    final selfPercent =
        (!landed && firstMissed ? modifier('damageTakenPerMissedAttack') : 0) +
        (startsAttack ? modifier('damageTakenPerAttack') : 0);
    if (selfPercent > 0) take(hp * selfPercent / 100);
    return hitpoints - hp;
  }
}

/// Computes the effective player stats for combat.
///
/// This is the main entry point for getting player combat stats.
/// It replaces the old hardcoded `playerStats()` function.
PlayerCombatStats computePlayerStats(
  GlobalState state, {
  required ConditionContext conditionContext,
  ModifierProvider? modifiers,
  int? maxPlayerHp,
}) {
  return PlayerCombatStats.fromState(
    state,
    conditionContext: conditionContext,
    modifiers: modifiers,
    maxPlayerHp: maxPlayerHp,
  );
}

/// The base combat XP an attack earns, before XP modifiers
/// (Melvor: `Player.rewardXPAndPetsForDamage`).
@immutable
class CombatXpGrant {
  const CombatXpGrant(this.xpGrants);

  /// XP for [damage] (internal HP, [numberMultiplier] per displayed point)
  /// dealt with [style]: 1.33 Hitpoints XP per displayed damage, plus 4 XP
  /// per displayed damage for the style's skill, or 2 each for a hybrid
  /// style's two.
  ///
  /// Amounts are fractional, as in Melvor; the XP modifiers apply before
  /// they are rounded.
  factory CombatXpGrant.fromDamage(
    int damage,
    AttackStyle style, {
    required int numberMultiplier,
  }) {
    if (damage <= 0) {
      return const CombatXpGrant({});
    }
    final displayed = damage / numberMultiplier;
    final hitpointsXp = displayed * 1.33;
    final singleSkillXp = displayed * 4;
    final hybridXp = displayed * 2;

    return switch (style) {
      // Melee styles
      AttackStyle.stab => CombatXpGrant({
        Skill.hitpoints: hitpointsXp,
        Skill.attack: singleSkillXp,
      }),
      AttackStyle.slash => CombatXpGrant({
        Skill.hitpoints: hitpointsXp,
        Skill.strength: singleSkillXp,
      }),
      AttackStyle.block => CombatXpGrant({
        Skill.hitpoints: hitpointsXp,
        Skill.defence: singleSkillXp,
      }),
      // Ranged styles
      AttackStyle.accurate || AttackStyle.rapid => CombatXpGrant({
        Skill.hitpoints: hitpointsXp,
        Skill.ranged: singleSkillXp,
      }),
      // Long range splits XP between Ranged and Defence.
      AttackStyle.longRange => CombatXpGrant({
        Skill.hitpoints: hitpointsXp,
        Skill.ranged: hybridXp,
        Skill.defence: hybridXp,
      }),
      // Magic styles
      AttackStyle.standard => CombatXpGrant({
        Skill.hitpoints: hitpointsXp,
        Skill.magic: singleSkillXp,
      }),
      // Defensive splits XP between Magic and Defence
      AttackStyle.defensive => CombatXpGrant({
        Skill.hitpoints: hitpointsXp,
        Skill.magic: hybridXp,
        Skill.defence: hybridXp,
      }),
    };
  }

  /// Base XP for each skill, before XP modifiers.
  final Map<Skill, double> xpGrants;

  /// Returns true if no XP would be granted.
  bool get isEmpty => xpGrants.isEmpty;
}

/// Extension on [ModifierAccessors] for combat damage modifier helpers.
///
/// These reduce repetitive switch statements when applying damage dealt,
/// damage taken, and other combat-specific modifier calculations.
extension CombatModifierHelpers on ModifierAccessors {
  /// The player's percentage damage modifier against the monster being
  /// fought, on top of [damageDealt] (which is its own factor; see
  /// [CombatCalculator.applyDamageModifiers]).
  ///
  /// Combines:
  /// - [damageDealtToAllMonsters] - bonus vs all monsters
  /// - [damageDealtToBosses] - bonus vs bosses (when [isBoss] is true)
  /// - [damageDealtToSlayerTasks] - bonus vs slayer task monsters
  ///   (when [isFightingSlayerTask] is true), and
  ///   `damageDealtToDamageTypeSlayerTasks` for the [targetDamageType]
  /// - [damageDealtToMonstersInArea] scoped to [areaCategoryId], the
  ///   category of the area being fought in (null outside one)
  ///
  /// Player.getDamageModifiers in player.js.
  num targetDamageModifier({
    required bool isBoss,
    required bool isFightingSlayerTask,
    required MelvorId? areaCategoryId,
    DamageType targetDamageType = DamageType.normal,
  }) {
    num modifier = damageDealtToAllMonsters;
    if (areaCategoryId != null) {
      modifier += damageDealtToMonstersInArea(categoryId: areaCategoryId);
    }
    if (isBoss) {
      modifier += damageDealtToBosses;
    }
    if (isFightingSlayerTask) {
      modifier +=
          damageDealtToSlayerTasks +
          damageTypeModifier(
            'damageDealtToDamageTypeSlayerTasks',
            targetDamageType,
          ).toInt();
    }
    return modifier;
  }
}
