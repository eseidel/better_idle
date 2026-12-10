import 'dart:math';

import 'package:logic/src/combat_effects/effect_contributions.dart';
import 'package:logic/src/combat_magic.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_spells.dart';
import 'package:logic/src/data/game_mode.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:logic/src/types/modifier_provider.dart';
import 'package:meta/meta.dart';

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
/// Values are Melvor's `CombatTriangleSet.normalSetData`.
class CombatTriangle {
  CombatTriangle._();

  /// (player damage, player reduction) multipliers per triangle type, keyed
  /// by (player type, monster type). Same-type pairs are neutral and absent.
  static const _tables =
      <CombatTriangleType, Map<(CombatType, CombatType), (double, double)>>{
        CombatTriangleType.standard: {
          (CombatType.melee, CombatType.ranged): (1.1, 1.25),
          (CombatType.melee, CombatType.magic): (0.85, 0.75),
          (CombatType.ranged, CombatType.melee): (0.85, 0.95),
          (CombatType.ranged, CombatType.magic): (1.1, 1.25),
          (CombatType.magic, CombatType.melee): (1.1, 1.25),
          (CombatType.magic, CombatType.ranged): (0.85, 0.85),
        },
        CombatTriangleType.hardcore: {
          (CombatType.melee, CombatType.ranged): (1.1, 1.25),
          (CombatType.melee, CombatType.magic): (0.75, 0.5),
          (CombatType.ranged, CombatType.melee): (0.75, 0.75),
          (CombatType.ranged, CombatType.magic): (1.1, 1.25),
          (CombatType.magic, CombatType.melee): (1.1, 1.25),
          (CombatType.magic, CombatType.ranged): (0.75, 0.75),
        },
        CombatTriangleType.invertedHardcore: {
          (CombatType.melee, CombatType.ranged): (0.75, 0.75),
          (CombatType.melee, CombatType.magic): (1.1, 1.25),
          (CombatType.ranged, CombatType.melee): (1.1, 1.25),
          (CombatType.ranged, CombatType.magic): (0.75, 0.75),
          (CombatType.magic, CombatType.melee): (0.75, 0.5),
          (CombatType.magic, CombatType.ranged): (1.1, 1.25),
        },
      };

  /// Gets combat triangle modifiers for a player vs monster matchup.
  ///
  /// [playerCombatType] is the player's current combat style.
  /// [monsterAttackType] is the monster's attack type.
  /// [type] is the game mode's triangle.
  ///
  /// Returns modifiers that affect player damage dealt and damage taken.
  static CombatTriangleModifiers getModifiers(
    CombatType playerCombatType,
    AttackType monsterAttackType, {
    CombatTriangleType type = CombatTriangleType.standard,
  }) {
    final entry =
        _tables[type]![(playerCombatType, monsterAttackType.combatType)];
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
    CombatTriangleModifiers mods,
  ) {
    // Effective DR = base DR * modifier, capped at 95%
    final effectiveDR = (baseDamageReduction * mods.damageReductionModifier)
        .clamp(0.0, 0.95);
    return (damage * (1 - effectiveDR)).round();
  }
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

/// Multipliers on an enemy's accuracy, max hit and evasion applied before
/// its modifiers: Golbin Raid's difficulty (Golbin.modifyAccuracy,
/// modifyMaxHit, modifyEvasion).
@immutable
class EnemyStatScale {
  const EnemyStatScale({this.accuracy = 1, this.maxHit = 1, this.evasion = 1});

  static const none = EnemyStatScale();

  final double accuracy;
  final double maxHit;
  final double evasion;
}

/// Computes base melee/ranged max hit using Melvor's formula.
///
/// Character.calculateStandardMaxHit, with effectiveLevel = level + 9,
/// floor(10 * (1.3 + eff/10 + bonus/80 + eff*bonus/640)), which simplifies to
/// floor: floor(10 * (2.2 + effectiveLevel/10 + (effectiveLevel+17)*bonus/640))
int _computeBaseMaxHit({required int effectiveLevel, required int bonus}) {
  return (10 *
          (2.2 + effectiveLevel / 10 + (effectiveLevel + 17) * bonus / 640))
      .floor();
}

/// Computes max hit for a magic attack with an attack spell.
///
/// Character.computeMagicMaxHit:
/// floor(10 * spellMaxHit * (1 + magicDamageBonus/100) * (1 + (magic+1)/200))
int _computeMagicSpellMaxHit({
  required double spellMaxHit,
  required int magicLevel,
  required int magicDamageBonus,
}) {
  return (10 *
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

/// The effective level for magic evasion: 30% Defence plus 70% Magic
/// (Character.computeEvasion).
int _magicEvasionLevel({required int defenceLevel, required int magicLevel}) =>
    (defenceLevel * 0.3 + magicLevel * 0.7).floor();

/// Computed player combat stats based on skill levels and equipment.
///
/// Uses Melvor-style formulas to calculate max hit, accuracy, evasion, etc.
@immutable
class PlayerCombatStats extends Stats {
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
    required this.accuracy,
    required this.meleeEvasion,
    required this.rangedEvasion,
    required this.magicEvasion,
    this.flatResistanceAgainstMelee = 0,
    this.flatResistanceAgainstRanged = 0,
    this.flatResistanceAgainstMagic = 0,
    this.flatResistanceAgainstSlayerTasks = 0,
    this.isFightingSlayerTask = false,
  });

  /// Computes player stats from current game state.
  ///
  /// [conditionContext] provides combat state for conditional modifiers
  /// (e.g. bonus damage when enemy HP < 50%). Pass [ConditionContext.empty]
  /// when no combat is active.
  factory PlayerCombatStats.fromState(
    GlobalState state, {
    required ConditionContext conditionContext,
  }) {
    // Create modifier provider for combat-relevant modifiers
    final bonuses = state.createCombatModifierProvider(
      conditionContext: conditionContext,
    );
    int level(Skill skill) => state.skillState(skill).skillLevel;
    final isMagic = state.attackStyle.combatType == CombatType.magic;
    return PlayerCombatStats.compute(
      levels: MonsterLevels(
        hitpoints: level(Skill.hitpoints),
        attack: level(Skill.attack),
        strength: level(Skill.strength),
        defense: level(Skill.defence),
        ranged: level(Skill.ranged),
        magic: level(Skill.magic),
      ),
      attackStyle: state.attackStyle,
      bonuses: bonuses,
      attackSpell: isMagic ? state.attackSpell : null,
      spellAllowsDamageModifiers:
          !isMagic || (state.attackSpellbook?.allowDamageModifiers ?? true),
      magicDamageBonus: isMagic
          ? playerMagicDamageBonus(
              state.equipment.gearInSlot(EquipmentSlot.weapon),
              bonuses,
            )
          : 0,
      isFightingSlayerTask: conditionContext.isFightingSlayerTask,
      weapon: state.equipment.gearInSlot(EquipmentSlot.weapon),
      enemyMagicLevel: conditionContext.enemyMagicLevel,
    );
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
  /// [enemyMagicLevel] (null out of a fight) feed accuracy bonuses that
  /// depend on them.
  factory PlayerCombatStats.compute({
    required MonsterLevels levels,
    required AttackStyle attackStyle,
    required ModifierAccessors bonuses,
    AttackSpell? attackSpell,
    bool spellAllowsDamageModifiers = true,
    int magicDamageBonus = 0,
    bool isFightingSlayerTask = false,
    double attackIntervalScale = 1,
    Item? weapon,
    int? enemyMagicLevel,
  }) {
    final attackLevel = levels.attack;
    final strengthLevel = levels.strength;
    final defenceLevel = levels.defense;
    final rangedLevel = levels.ranged;
    final magicLevel = levels.magic;

    // --- Max Hit Calculation ---
    // Melee and ranged use Character.calculateStandardMaxHit:
    // floor(M * (2.2 + EffectiveLevel/10 + (EffectiveLevel+17)*StrBonus/640))
    // with M = 10. Magic uses the attack spell (Player.computeMagicMaxHit).
    // Attack styles can add +3 to effective level (accurate for ranged).
    final int baseMaxHit;
    final num maxHitPercent;
    final num flatMaxHit;
    var allowDamageModifiers = true;

    switch (attackStyle.combatType) {
      case CombatType.melee:
        baseMaxHit = _computeBaseMaxHit(
          effectiveLevel: strengthLevel,
          bonus: bonuses.flatMeleeStrengthBonus,
        );
        maxHitPercent = bonuses.maxHit + bonuses.meleeMaxHit;
        flatMaxHit = bonuses.flatMaxHit;
      case CombatType.ranged:
        baseMaxHit = _computeBaseMaxHit(
          // Accurate style gives +3 effective level
          effectiveLevel:
              rangedLevel + (attackStyle == AttackStyle.accurate ? 3 : 0),
          bonus: bonuses.flatRangedStrengthBonus,
        );
        maxHitPercent = bonuses.maxHit + bonuses.rangedMaxHit;
        flatMaxHit = bonuses.flatMaxHit;
      case CombatType.magic:
        final spell = attackSpell;
        allowDamageModifiers = spellAllowsDamageModifiers;
        baseMaxHit = spell == null
            ? 0
            : allowDamageModifiers
            ? _computeMagicSpellMaxHit(
                spellMaxHit: spell.maxHit,
                magicLevel: magicLevel,
                magicDamageBonus: magicDamageBonus,
              )
            // A book without damage modifiers always hits for its base.
            : (10 * spell.maxHit).round();
        maxHitPercent = bonuses.maxHit + bonuses.magicMaxHit;
        flatMaxHit = bonuses.flatMaxHit + bonuses.flatMagicMaxHit;
    }

    // Character.modifyMaxHit: percentage modifiers, then flat ones (already
    // scaled by numberMultiplier when parsed).
    var maxHit = baseMaxHit;
    if (allowDamageModifiers) {
      maxHit = (maxHit * (1 + maxHitPercent / 100)).floor();
      maxHit += flatMaxHit.toInt();
    }

    // Clamp to reasonable bounds
    maxHit = maxHit.clamp(1, 99999);

    // --- Min Hit Calculation ---
    // Start at 1, apply flat modifiers.
    var minHit = 1 + bonuses.flatMinHit;

    // Add style-specific flat min hit modifiers
    switch (attackStyle.combatType) {
      case CombatType.magic:
        minHit += bonuses.flatMagicMinHit.toInt();
      case CombatType.melee:
      case CombatType.ranged:
        // No style-specific flat min hit modifiers for melee/ranged
        break;
    }

    // minHitBasedOnMaxHit is a percentage of max hit added to min hit.
    // Also check for style-specific variants (currently only magic has one).
    var minHitPercent = bonuses.minHitBasedOnMaxHit;
    switch (attackStyle.combatType) {
      case CombatType.magic:
        minHitPercent += bonuses.magicMinHitBasedOnMaxHit;
      case CombatType.melee:
      case CombatType.ranged:
        // No style-specific minHitBasedOnMaxHit modifiers for melee/ranged
        break;
    }
    if (minHitPercent > 0) {
      minHit += (maxHit * minHitPercent / 100).floor();
    }
    minHit = minHit.clamp(1, maxHit);

    // --- Attack Speed ---
    // Base attack speed comes from weapon (equipmentAttackSpeed) or 4000ms
    // if unarmed. Equipment can modify this via attackInterval (percentage)
    // and flatAttackInterval (milliseconds).
    final weaponSpeed = bonuses.equipmentAttackSpeed;
    var attackSpeedMs = (weaponSpeed > 0 ? weaponSpeed : 4000).toDouble();

    // Apply percentage modifier first
    final intervalPercent = bonuses.attackInterval;
    attackSpeedMs *= 1 + intervalPercent / 100;

    // Rapid ranged style reduces attack speed by 20% (faster attacks)
    if (attackStyle == AttackStyle.rapid) {
      attackSpeedMs *= 0.8;
    }

    // Apply flat modifier (in milliseconds)
    attackSpeedMs += bonuses.flatAttackInterval.toDouble();

    attackSpeedMs *= attackIntervalScale;

    // Convert to seconds, clamp to reasonable bounds
    final attackSpeed = (attackSpeedMs / 1000).clamp(0.5, 10.0);

    // --- Damage Reduction ---
    // In Melvor, this comes from the "resistance" modifier
    // Each point = 1% damage reduction, capped at 95%
    final resistance = bonuses.resistance + bonuses.flatResistance;
    final damageReduction = (resistance / 100).clamp(0.0, 0.95);

    // --- Accuracy Rating ---
    // Formula: floor((EffectiveLevel + 9) * (BaseAccuracyBonus + 64) * (1 + Mod/100))
    final int accuracyLevel;
    num accuracyBonus;
    final num accuracyModifier;
    // Player.getAccuracyValues: the per-attack-interval bonuses count each
    // 100ms of attack interval, twice over for a two-handed weapon.
    final intervalSteps =
        (attackSpeed * 1000).round() ~/
        100 *
        (weapon?.isTwoHanded ?? false ? 2 : 1);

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
        accuracyModifier = bonuses.meleeAccuracyRating;
      case CombatType.ranged:
        // Accurate style gives +3 effective level for accuracy
        accuracyLevel =
            rangedLevel + (attackStyle == AttackStyle.accurate ? 3 : 0);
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
        accuracyModifier = bonuses.magicAccuracyRating;
    }

    // Character.getAccuracyModifier: the global accuracyRating plus the
    // attack type's.
    final accuracy = _computeAccuracyOrEvasion(
      effectiveLevel: accuracyLevel,
      bonus: accuracyBonus,
      modifier: bonuses.accuracyRating + accuracyModifier,
    );

    // --- Evasion Ratings ---
    // Formula: floor((EffLevel + 9) * (Bonus + 64) * (1 + Mod/100)), with
    // the global evasion modifier added to each (getEvasionModifiers).
    final effectiveDefence = defenceLevel;
    final evasion = bonuses.evasion;

    final meleeEvasion = _computeAccuracyOrEvasion(
      effectiveLevel: effectiveDefence,
      bonus: bonuses.flatMeleeDefenceBonus,
      modifier: evasion + bonuses.meleeEvasion,
    );

    final rangedEvasion = _computeAccuracyOrEvasion(
      effectiveLevel: effectiveDefence,
      bonus: bonuses.flatRangedDefenceBonus,
      modifier: evasion + bonuses.rangedEvasion,
    );

    // Magic evasion uses 30% Defence + 70% Magic level per Melvor formula
    final effectiveMagicDefence = _magicEvasionLevel(
      defenceLevel: defenceLevel,
      magicLevel: magicLevel,
    );
    final magicEvasion = _computeAccuracyOrEvasion(
      effectiveLevel: effectiveMagicDefence,
      bonus: bonuses.flatMagicDefenceBonus,
      modifier: evasion + bonuses.magicEvasion,
    );

    return PlayerCombatStats(
      minHit: minHit,
      maxHit: maxHit,
      damageReduction: damageReduction,
      attackSpeed: attackSpeed,
      accuracy: accuracy,
      meleeEvasion: meleeEvasion,
      rangedEvasion: rangedEvasion,
      magicEvasion: magicEvasion,
      flatResistanceAgainstMelee: bonuses.flatResistanceAgainstMelee,
      flatResistanceAgainstRanged: bonuses.flatResistanceAgainstRanged,
      flatResistanceAgainstMagic: bonuses.flatResistanceAgainstMagic,
      flatResistanceAgainstSlayerTasks:
          bonuses.flatResistanceAgainstSlayerTasks,
      isFightingSlayerTask: isFightingSlayerTask,
    );
  }

  /// Player's accuracy rating for hit chance calculation.
  final int accuracy;

  /// The mean of the three evasion ratings (Character.computeEvasion).
  double get averageEvasion =>
      (meleeEvasion + rangedEvasion + magicEvasion) / 3;

  /// Player's melee evasion rating.
  final int meleeEvasion;

  /// Player's ranged evasion rating.
  final int rangedEvasion;

  /// Player's magic evasion rating.
  final int magicEvasion;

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
  /// bonuses on top of the base damage reduction. Each resistance point
  /// is 1% DR. The result is clamped to [0.0, 0.95].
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
    return (damageReduction + extraResistance / 100).clamp(0.0, 0.95);
  }
}

/// Monster combat stats with accuracy and evasion.
@immutable
class MonsterCombatStats extends Stats {
  const MonsterCombatStats._({
    required this.maxHitpoints,
    required super.minHit,
    required super.maxHit,
    required super.damageReduction,
    required super.attackSpeed,
    required this.accuracy,
    required this.meleeEvasion,
    required this.rangedEvasion,
    required this.magicEvasion,
  });

  /// Computes monster stats from its levels, equipment stats and passives.
  ///
  /// Mirrors Melvor's `Enemy` stat computation (character.js
  /// `computeAccuracy`, `computeEvasion`, `computeMaxHit`, `computeMinHit`,
  /// `computeAttackInterval` and `computeResistance`) with the passives'
  /// modifiers; [MonsterCombatStats.withEffects] adds active effects.
  ///
  /// Monsters with a `random` attack type are treated as melee until the
  /// per-spawn roll is modeled.
  ///
  /// The result depends only on immutable monster data, so it is computed
  /// once per monster and cached; the combat loop calls this every attack.
  ///
  /// [areaPassives] are the passives the fight's area adds
  /// ([GlobalState.enemyAreaPassives]); stats are cached per monster and
  /// set of area passives.
  factory MonsterCombatStats.fromAction(
    CombatAction action, {
    List<CombatPassive> areaPassives = const [],
  }) {
    if (areaPassives.isEmpty) {
      return _cache[action] ??= MonsterCombatStats._compute(
        action,
        MonsterModifiers(action.passives).call,
      );
    }
    return _areaCache[_MonsterKey(
      action,
      areaPassives,
    )] ??= MonsterCombatStats._compute(
      action,
      MonsterModifiers([...action.passives, ...areaPassives]).call,
    );
  }

  /// Stats of [action] with the modifiers of its active [effects] too.
  ///
  /// Cached per [effects] instance, which changes only when the monster's
  /// effects do, so stats are not recomputed every attack.
  factory MonsterCombatStats.withEffects(
    CombatAction action,
    EffectContributions effects, {
    List<CombatPassive> areaPassives = const [],
  }) {
    if (effects.modifiers.isEmpty) {
      return MonsterCombatStats.fromAction(action, areaPassives: areaPassives);
    }
    final byMonster = _effectCache[effects] ??= {};
    return byMonster[_MonsterKey(
      action,
      areaPassives,
    )] ??= MonsterCombatStats._compute(
      action,
      MonsterModifiers([...action.passives, ...areaPassives], effects).call,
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
    EnemyStatScale scale = EnemyStatScale.none,
    bool standardMagicMaxHit = false,
  }) => MonsterCombatStats._compute(
    action,
    modifier,
    scale: scale,
    standardMagicMaxHit: standardMagicMaxHit,
  );

  factory MonsterCombatStats._compute(
    CombatAction action,
    num Function(String name) modifier, {
    EnemyStatScale scale = EnemyStatScale.none,
    bool standardMagicMaxHit = false,
  }) {
    final levels = action.levels;
    final equipment = action.equipmentStats;
    int stat(EquipmentStatModifier modifier) => equipment.valueOf(modifier);

    final attackType = action.attackType == AttackType.random
        ? AttackType.melee
        : action.attackType;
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
      ),
      AttackType.magic when standardMagicMaxHit => _computeBaseMaxHit(
        effectiveLevel: levels.magic,
        bonus: stat(EquipmentStatModifier.equipmentMagicDamageBonus),
      ),
      AttackType.magic => _computeMagicSpellMaxHit(
        spellMaxHit: action.attackSpellMaxHit ?? 0,
        magicLevel: levels.magic,
        magicDamageBonus: stat(EquipmentStatModifier.equipmentMagicDamageBonus),
      ),
      AttackType.melee || AttackType.random => _computeBaseMaxHit(
        effectiveLevel: levels.strength,
        bonus: stat(EquipmentStatModifier.flatMeleeStrengthBonus),
      ),
    };
    // Character.modifyMaxHit.
    final maxHitPercent = modifier('maxHit') + modifier('${style}MaxHit');
    final flatMaxHit =
        modifier('flatMaxHit') + modifier('flat${styleCap}MaxHit');
    final maxHit =
        (baseMaxHit * scale.maxHit * (1 + maxHitPercent / 100)).floor() +
        (10 * flatMaxHit).floor();

    // Character.modifyAttackInterval, then computeAttackInterval's rounding
    // to Melvor's 50 ms tick and 250 ms floor.
    final intervalPercent =
        modifier('attackInterval') + modifier('${style}AttackInterval');
    var interval =
        (action.attackSpeed * 1000 * (1 + intervalPercent / 100)).floor() +
        modifier('flatAttackInterval');
    if (modifier('halveAttackInterval') > 0) interval /= 2;
    final attackInterval = max((interval / 50).floor() * 50, 250);

    final evasion = modifier('evasion');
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

    // Melvor data's `damageReduction` key is normal-damage resistance in
    // percent, capped at 95 (game.js normalDamage resistanceCap).
    // Character.modifyResistance adds flat and percent modifiers.
    var resistance =
        (stat(EquipmentStatModifier.flatResistance) +
            modifier('flatResistance')) *
        (1 + modifier('resistance') / 100);
    if (modifier('halveResistance') > 0) resistance *= 0.5;
    final damageReduction = (resistance / 100).clamp(0.0, 0.95);

    // Character.modifyMinHit: a share of max hit plus flat min hit, between
    // 1 and max hit.
    final cappedMaxHit = max(maxHit, 1);
    final minHitPercent =
        modifier('minHitBasedOnMaxHit') +
        modifier('${style}MinHitBasedOnMaxHit');
    final minHit =
        (1 +
                (cappedMaxHit * minHitPercent / 100).floor() +
                10 * modifier('flatMinHit'))
            .floor()
            .clamp(1, cappedMaxHit);

    // Character.modifyMaxHP: flat, then percent, at least 10.
    final maxHitpoints = max(
      ((10 * levels.hitpoints + 10 * modifier('flatMaxHitpoints')) *
              (1 + modifier('maxHitpoints') / 100))
          .floor(),
      10,
    );

    return MonsterCombatStats._(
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

  static final _cache = Expando<MonsterCombatStats>('MonsterCombatStats');
  static final _areaCache = <_MonsterKey, MonsterCombatStats>{};
  static final _effectCache = Expando<Map<_MonsterKey, MonsterCombatStats>>(
    'MonsterCombatStats.withEffects',
  );

  /// Reduces [damage] by this monster's damage reduction.
  ///
  /// Character.modifyAttackDamage: `floor(damage * (1 - resistance / 100))`.
  int applyDamageReduction(int damage) =>
      (damage * (1 - damageReduction)).floor();

  /// Monster's max hitpoints, with its passives' and effects' `maxHitpoints`
  /// and `flatMaxHitpoints`.
  final int maxHitpoints;

  /// Monster's accuracy rating.
  final int accuracy;

  /// Monster's melee evasion rating.
  final int meleeEvasion;

  /// Monster's ranged evasion rating.
  final int rangedEvasion;

  /// Monster's magic evasion rating.
  final int magicEvasion;

  /// The mean of the three evasion ratings (Character.computeEvasion).
  double get averageEvasion =>
      (meleeEvasion + rangedEvasion + magicEvasion) / 3;
}

/// A monster and the passives its area adds, as a stats cache key. Area
/// passives come from the registry or are memoized, so they compare by
/// identity.
@immutable
class _MonsterKey {
  const _MonsterKey(this.action, this.areaPassives);

  final CombatAction action;
  final List<CombatPassive> areaPassives;

  @override
  bool operator ==(Object other) {
    if (other is! _MonsterKey || !identical(action, other.action)) {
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
    Object.hashAll(areaPassives.map(identityHashCode)),
  );
}

/// A monster's modifiers: its passives' plus its active effects'.
@immutable
class MonsterModifiers {
  const MonsterModifiers(
    this.passives, [
    this.effects = EffectContributions.none,
  ]);

  final List<CombatPassive> passives;
  final EffectContributions effects;

  /// Total of modifier [name], counting entries scoped to [effectGroups]:
  /// by default, the groups of the monster's own active effects.
  num call(String name, {Set<MelvorId>? effectGroups}) {
    final groups = effectGroups ?? effects.groups;
    var total = effects.modifier(name, effectGroups: groups);
    for (final passive in passives) {
      total += sumModifier(
        passive.modifiers.modifiers,
        name,
        effectGroups: groups,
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
  static double playerHitChance(
    PlayerCombatStats player,
    MonsterCombatStats monster,
    AttackType monsterDefenceType,
  ) {
    final evasion = switch (monsterDefenceType) {
      AttackType.melee => monster.meleeEvasion,
      AttackType.ranged => monster.rangedEvasion,
      AttackType.magic => monster.magicEvasion,
      AttackType.random => monster.meleeEvasion, // Default to melee
    };
    return calculateHitChance(player.accuracy, evasion);
  }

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
  /// attacker (Character.lifesteal and getAttackLifestealModifier): the
  /// special attack's own [attackLifesteal], `lifesteal` plus the attack
  /// type's, plus `lifestealBasedOnHPRegenEffectiveness` percent of
  /// `hitpointRegeneration`, doubled by `doubleLifesteal`, plus
  /// `lifestealDamageBasedOnCurrentHitpoints` percent of the target's hit
  /// points before the hit ([targetHp]). `disableLifesteal` turns it off.
  static int attackLifesteal(
    ModifierAccessors modifiers,
    CombatType attackType,
    int damage, {
    required int targetHp,
    num attackLifesteal = 0,
  }) {
    if (modifiers.disableLifesteal > 0) return 0;
    var percent =
        attackLifesteal +
        modifiers.lifesteal +
        switch (attackType) {
          CombatType.melee => modifiers.meleeLifesteal,
          CombatType.ranged => modifiers.rangedLifesteal,
          CombatType.magic => modifiers.magicLifesteal,
        } +
        modifiers.lifestealBasedOnHPRegenEffectiveness /
            100 *
            modifiers.hitpointRegeneration;
    if (modifiers.doubleLifesteal > 0) percent *= 2;
    final flat =
        targetHp * modifiers.lifestealDamageBasedOnCurrentHitpoints / 100;
    return max(0, (damage * percent / 100 + flat).floor());
  }

  /// Damage a player's hit of [baseDamage] deals to [target]: the combat
  /// [triangle]'s damage modifier, then the target's resistance, then
  /// [damageDealtPercent] (the attacker's damageDealt modifiers plus the
  /// target's damageTaken; Character.getDamageModifiers).
  static int playerHitDamage(
    int baseDamage, {
    required CombatTriangleModifiers triangle,
    required MonsterCombatStats target,
    required num damageDealtPercent,
  }) {
    final damage = target.applyDamageReduction(
      CombatTriangle.applyDamageModifier(baseDamage, triangle),
    );
    if (damageDealtPercent == 0) return damage;
    return (damage * (1 + damageDealtPercent / 100).clamp(0, 10)).floor();
  }

  /// Damage an enemy's hit of [rolledDamage] deals to the player: the
  /// enemy's [damageDealtPercent], then for dragonbreath the player's
  /// [dragonBreathDamage] percent, then the player's [resistance] scaled
  /// by the combat [triangle], then the player's damageTaken modifier
  /// (Character.modifyAttackDamage).
  static int enemyHitDamage(
    int rolledDamage, {
    required num damageDealtPercent,
    required double resistance,
    required CombatTriangleModifiers triangle,
    required ModifierAccessors defender,
    num dragonBreathDamage = 0,
  }) {
    var damage = (rolledDamage * (1 + damageDealtPercent / 100)).floor();
    if (dragonBreathDamage != 0) {
      damage = max(0, (damage * (1 + dragonBreathDamage / 100)).floor());
    }
    return defender.applyDamageTakenModifier(
      CombatTriangle.applyDamageReduction(damage, resistance, triangle),
    );
  }

  /// Damage the player reflects on being hit for [damageTaken]:
  /// reflectDamage (a percentage of the hit), rolledReflectDamage (1 to
  /// that percentage of [playerMaxHit]) and flatReflectDamage.
  static int reflectDamage(
    ModifierAccessors defender, {
    required int damageTaken,
    required int playerMaxHit,
    required Random random,
  }) {
    var total = defender.flatReflectDamage;
    final reflectPercent = defender.reflectDamage;
    if (reflectPercent > 0) {
      total += (damageTaken * reflectPercent / 100).floor();
    }
    final rolledPercent = defender.rolledReflectDamage;
    if (rolledPercent > 0) {
      final maxReflect = (playerMaxHit * rolledPercent / 100).floor();
      if (maxReflect > 0) total += random.nextInt(maxReflect) + 1;
    }
    return total;
  }
}

/// Computes the effective player stats for combat.
///
/// This is the main entry point for getting player combat stats.
/// It replaces the old hardcoded `playerStats()` function.
PlayerCombatStats computePlayerStats(
  GlobalState state, {
  required ConditionContext conditionContext,
}) {
  return PlayerCombatStats.fromState(state, conditionContext: conditionContext);
}

/// XP grants from combat damage.
///
/// Melvor's source divides wiki XP rates by numberMultiplier (10):
///   HP: 1.33 / 10 = 0.133,  Combat: 4 / 10 = 0.4,  Hybrid: 2 / 10 = 0.2
///
/// Verified against live Melvor: 10 damage → 4 attack XP, 1 HP XP.
///
/// Hitpoints XP is always granted: 0.133 XP per damage.
/// Combat style XP depends on the selected [AttackStyle]:
///
/// Melee styles:
/// - Stab: 0.4 XP per damage to Attack
/// - Slash: 0.4 XP per damage to Strength
/// - Block: 0.4 XP per damage to Defence
///
/// Ranged styles:
/// - Accurate: 0.4 XP per damage to Ranged
/// - Rapid: 0.4 XP per damage to Ranged
/// - Longrange: 0.2 XP per damage to Ranged and Defence each
@immutable
class CombatXpGrant {
  const CombatXpGrant(this.xpGrants);

  /// Creates XP grants based on damage dealt and attack style.
  ///
  /// Uses Melvor Idle formulas (wiki rates / numberMultiplier):
  /// - Hitpoints: 0.133 XP per damage
  /// - Single skill style: 0.4 XP per damage
  /// - Hybrid style: 0.2 XP per damage per skill
  ///
  /// Minimum 1 XP is granted per skill when any damage is dealt.
  factory CombatXpGrant.fromDamage(int damage, AttackStyle style) {
    if (damage <= 0) {
      return const CombatXpGrant({});
    }
    // Minimum 1 XP per skill when damage is dealt
    final hitpointsXp = (damage * 0.133).floor().clamp(1, damage);
    // Single skill: 0.4 XP per damage
    final singleSkillXp = (damage * 0.4).floor().clamp(1, damage);
    // Hybrid: 0.2 XP per damage per skill
    final hybridXp = (damage * 0.2).floor().clamp(1, damage);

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
      // Longrange splits XP between Ranged and Defence // cspell:ignore longrange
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

  /// Map of skill to XP amount to grant.
  final Map<Skill, int> xpGrants;

  /// Returns true if no XP would be granted.
  bool get isEmpty => xpGrants.isEmpty;

  /// Total XP across all skills.
  int get totalXp => xpGrants.values.fold(0, (a, b) => a + b);
}

/// Extension on [ModifierAccessors] for combat damage modifier helpers.
///
/// These reduce repetitive switch statements when applying damage dealt,
/// damage taken, and other combat-specific modifier calculations.
extension CombatModifierHelpers on ModifierAccessors {
  /// Returns the total percentage modifier to damage dealt against a monster.
  ///
  /// Combines:
  /// - [damageDealt] - percentage bonus to all damage dealt
  /// - [damageDealtToAllMonsters] - bonus vs all monsters
  /// - [damageDealtToBosses] - bonus vs bosses (when [isBoss] is true)
  /// - [damageDealtToSlayerTasks] - bonus vs slayer task monsters
  ///   (when [isFightingSlayerTask] is true)
  int totalDamageDealtModifier({
    required bool isBoss,
    required bool isFightingSlayerTask,
  }) {
    var modifier = damageDealt + damageDealtToAllMonsters;
    if (isBoss) {
      modifier += damageDealtToBosses;
    }
    if (isFightingSlayerTask) {
      modifier += damageDealtToSlayerTasks;
    }
    return modifier;
  }

  /// Applies the [damageTaken] modifier to incoming damage.
  ///
  /// The `damageTaken` modifier is a percentage change to damage received.
  /// Negative values reduce damage (e.g., -10 means 10% less damage taken).
  int applyDamageTakenModifier(int damage) {
    final modifier = damageTaken;
    if (modifier == 0) return damage;
    return (damage * (1 + modifier / 100)).floor().clamp(0, damage * 10);
  }
}
