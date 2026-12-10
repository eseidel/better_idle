/// The player and the monster as the effect engine reads them.
library;

import 'package:logic/src/combat_effects/effect_engine.dart';
import 'package:logic/src/combat_stats.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/modifier_provider.dart';

/// The [CombatantView] reads every combatant makes the same way from its
/// computed [stats]: the player and monsters here, and Golbin Raid's
/// player and golbins.
mixin CombatantStatsView implements CombatantView {
  /// The combatant's computed stats.
  CombatantStats get stats;

  /// A stat by the names effect expressions use.
  @override
  num stat(String name) => switch (name) {
    'accuracy' => stats.accuracy,
    'maxHitpoints' => maxHitpoints,
    'evasion.melee' => stats.meleeEvasion,
    'evasion.ranged' => stats.rangedEvasion,
    'evasion.magic' => stats.magicEvasion,
    'maxHit' => stats.maxHit,
    'minHit' => stats.minHit,
    'attackInterval' => stats.attackSpeed * 1000,
    'damageReduction' => stats.damageReduction * 100,
    _ => 0,
  };

  @override
  num get resistance => stats.damageReduction * 100;

  /// Character.modifyDamageDealt: `damageDealt` percent.
  @override
  num applyDamageModifiers(num damage) =>
      damage * (1 + modifier('damageDealt') / 100);
}

/// The player, read lazily from [state]: most effect events (a DoT proc)
/// read nothing or one modifier, so stats are computed only when asked.
class PlayerCombatant with CombatantStatsView {
  PlayerCombatant(this.state, this._conditionContext);

  /// The player in [state] fighting [enemy], which has [enemyHp] left.
  ///
  /// Max HP, the condition context, the modifier provider and the stats
  /// are each built once, on first use, and share each other, so a combat
  /// event that needs several of them builds none twice. The rolled attack
  /// type and barrier default to the fight in progress's.
  factory PlayerCombatant.facing(
    GlobalState state,
    CombatAction enemy, {
    required int enemyHp,
    AttackType? rolledAttackType,
    int? enemyBarrier,
  }) {
    late final PlayerCombatant player;
    return player = PlayerCombatant(
      state,
      () => state.buildCombatConditionContext(
        enemyAction: enemy,
        enemyCurrentHp: enemyHp,
        enemyRolledAttackType: rolledAttackType,
        enemyBarrier: enemyBarrier,
        maxPlayerHp: player.maxHitpoints,
      ),
    );
  }

  final GlobalState state;
  final ConditionContext Function() _conditionContext;

  /// The combat condition context, built on first use.
  late final ConditionContext conditionContext = _conditionContext();

  /// The player's combat modifiers outside any condition, which max HP
  /// reads; [modifiers] are these in [conditionContext].
  late final ModifierProvider _unconditionedModifiers = state
      .createCombatModifierProvider(conditionContext: ConditionContext.empty);

  late final ModifierProvider modifiers = state.withCombatConditions(
    _unconditionedModifiers,
    conditionContext,
  );
  @override
  late final PlayerCombatStats stats = computePlayerStats(
    state,
    conditionContext: conditionContext,
    modifiers: modifiers,
    maxPlayerHp: maxHitpoints,
  );

  @override
  late final int maxHitpoints = state.maxPlayerHpFrom(_unconditionedModifiers);

  @override
  bool get isBoss => false;

  /// A player whose damage type is immune to the monster's (an Abyssal
  /// weapon against a Normal monster) takes nothing from it.
  @override
  late final bool isImmuneToOpponent =
      switch (conditionContext.enemyDamageType) {
        final enemy? => state.registries.damageTypes.isImmune(
          defender: state.playerDamageType,
          attacker: enemy,
        ),
        null => false,
      };

  @override
  num modifier(String name, {Set<MelvorId> effectGroups = const {}}) =>
      modifiers.effectGroupModifier(
        name,
        effectGroups.isEmpty ? modifiers.combatEffects.groups : effectGroups,
      );

  @override
  num level(String skill) {
    for (final candidate in Skill.values) {
      // Corruption has only abyssal levels.
      if (candidate.name == skill && candidate.hasLevel) {
        return state.skillState(candidate).skillLevel;
      }
    }
    return 0;
  }

  /// The abyssal levels of the player's skills (`Player.computeAbyssalLevels`).
  @override
  num abyssalLevel(String skill) {
    for (final candidate in Skill.values) {
      if (candidate.name == skill) {
        return state.skillState(candidate).abyssalLevel;
      }
    }
    return 0;
  }
}

/// A monster with its passives and active effects.
class MonsterCombatant with CombatantStatsView {
  MonsterCombatant(
    this.action,
    this.modifiers, {
    required this.opponentType,
    required this.numberMultiplier,
    this.areaPassives = const [],
    AttackType? rolledAttackType,
    this.against,
    this.immuneToOpponentDamage = false,
  }) : attackType = action.attackTypeFor(rolledAttackType);

  final CombatAction action;

  /// The attack type the monster fights with this spawn.
  final AttackType attackType;

  /// The damage the player deals, which the monster's resistance is to.
  /// Null for Normal.
  final DamageTypeDefinition? against;

  /// Whether the monster's damage type is immune to the player's.
  final bool immuneToOpponentDamage;

  /// Modifiers from the monster's passives, [areaPassives] included, and
  /// its active effects.
  final MonsterModifiers modifiers;

  /// Passives the fight's area adds to the monster's own.
  final List<CombatPassive> areaPassives;

  /// The player's attack style, which the monster may be immune to.
  final CombatType opponentType;

  /// The game mode's number multiplier (`GlobalState.numberMultiplier`).
  final int numberMultiplier;

  @override
  late final MonsterCombatStats stats = MonsterCombatStats.withEffects(
    action,
    modifiers.effects,
    numberMultiplier: numberMultiplier,
    areaPassives: areaPassives,
    fromPlayer: modifiers.fromPlayer,
    rolled: attackType,
    against: against,
    opponent: opponentType,
  );

  @override
  int get maxHitpoints => stats.maxHitpoints;

  /// The monster's max barrier with its current max hitpoints
  /// (Character.computeMaxBarrier); 0 without a barrier.
  int get maxBarrier => action.hasBarrier
      ? (maxHitpoints * action.barrierPercent / 100).floor()
      : 0;

  @override
  bool get isBoss => action.isBoss;

  /// Character.isImmuneTo: immune to the player's damage type
  /// ([immuneToOpponentDamage]), to the player's style (`meleeImmunity`,
  /// ...), or to every style but its own (`otherStyleImmunity`). Blocks the
  /// player's attacks and effects.
  @override
  late final bool isImmuneToOpponent =
      immuneToOpponentDamage ||
      modifiers('${opponentType.name}Immunity') > 0 ||
      (modifiers('otherStyleImmunity') > 0 &&
          opponentType != attackType.combatType);

  @override
  num modifier(String name, {Set<MelvorId> effectGroups = const {}}) =>
      modifiers(name, effectGroups: effectGroups.isEmpty ? null : effectGroups);

  @override
  num stat(String name) => name == 'maxBarrier' ? maxBarrier : super.stat(name);

  @override
  num level(String skill) => action.levels.byMelvorName(skill);

  /// A monster's only abyssal level is its Corruption level
  /// (`Enemy.computeAbyssalLevels`).
  @override
  num abyssalLevel(String skill) =>
      skill == 'Corruption' ? action.levels.corruption : 0;
}
