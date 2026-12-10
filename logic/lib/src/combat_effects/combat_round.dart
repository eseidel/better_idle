/// Connects the combat loop to the effect engine for one combat event.
library;

import 'dart:math';

import 'package:logic/src/combat_effects/combatants.dart';
import 'package:logic/src/combat_effects/effect_contributions.dart';
import 'package:logic/src/combat_effects/effect_engine.dart';
import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/combat_stats.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_effects/special_attack.dart';
import 'package:logic/src/data/combat_spells.dart';
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/tick.dart';

/// One event of the combat loop (an attack, an effect timer, a spawn) as
/// the effect engine sees it.
///
/// The loop keeps the monster's hitpoints in a local and the player's in
/// [StateUpdateBuilder.state]; every hook here syncs both into the battle,
/// runs the effects, and writes the player's back. Effects read stats from
/// the state at the start of the event; changes they make show from the
/// next event on.
class CombatRound {
  CombatRound(
    this.builder,
    this.action,
    CombatEffectsState effects, {
    required int monsterHp,
    required Random random,
  }) {
    final state = builder.state;
    final areaPassives = state.enemyAreaPassives(action);
    _passives = areaPassives.isEmpty
        ? action.passives
        : [...action.passives, ...areaPassives];
    _quiet =
        effects.isEmpty &&
        _passives.every((passive) => passive.applicators.isEmpty);
    final registry = builder.registries.combatEffects;
    _playerEffects = EffectContributions.of(effects.player, registry);
    player = PlayerCombatant(
      state,
      () => state.buildCombatConditionContext(
        enemyAction: action,
        enemyCurrentHp: monsterHp,
      ),
    );
    monster = MonsterCombatant(
      action,
      MonsterModifiers(
        _passives,
        EffectContributions.of(effects.monster, registry),
      ),
      areaPassives: areaPassives,
      opponentType: state.attackStyle.combatType,
    );
    battle = EffectBattle(
      registry: registry,
      random: random,
      state: effects,
      player: player,
      monster: monster,
      playerHp: _playerHp,
      monsterHp: monsterHp,
      conditionHolds: (holder, condition) => switch (holder) {
        CombatSide.player => player.conditionContext.evaluate(condition),
        CombatSide.monster => player.conditionContext.mirrored.evaluate(
          condition,
        ),
      },
    );
  }

  final StateUpdateBuilder builder;
  final CombatAction action;
  late final PlayerCombatant player;
  late final MonsterCombatant monster;
  late final EffectBattle battle;
  late final EffectContributions _playerEffects;

  /// The monster's own passives and those its area adds.
  late final List<CombatPassive> _passives;

  /// No effects are active and nothing has tried to apply one this round,
  /// so effect hooks can be skipped.
  late bool _quiet;

  int get _playerHp {
    final max = player.maxHitpoints;
    return (max - builder.state.health.lostHp).clamp(0, max);
  }

  /// Ticks of a full attack interval for [side], with its current stats.
  Tick attackTicks(CombatSide side) => secondsToTicks(switch (side) {
    CombatSide.player => player.stats.attackSpeed,
    CombatSide.monster => monster.stats.attackSpeed,
  });

  /// Runs [body] against the battle with [monsterHp] and the player's
  /// current hitpoints, then writes the player's back and returns the
  /// monster's.
  ///
  /// Skipped while nothing can happen ([_quiet]) unless [always].
  int run(
    int monsterHp,
    void Function(EffectBattle battle) body, {
    bool always = false,
  }) {
    // Most fights have no effects and nothing that applies one; skip the
    // hitpoint syncing (max HP walks every modifier source).
    if (_quiet && !always) return monsterHp;
    // Work that may apply effects or that reads hitpoints ends the quiet.
    _quiet = false;
    final playerHp = _playerHp;
    battle
      ..setHp(CombatSide.player, playerHp)
      ..setHp(CombatSide.monster, monsterHp);
    body(battle);
    final change = battle.hp(CombatSide.player) - playerHp;
    if (change != 0) {
      final health = builder.state.health;
      builder.setHealth(
        change < 0 ? health.takeDamage(-change) : health.heal(change),
      );
    }
    return battle.hp(CombatSide.monster);
  }

  /// Tries every applicator [side] holds for [trigger]: the monster's
  /// passives' and both sides' effect stat groups'.
  void applicators(
    CombatSide side,
    ApplicatorTrigger trigger, {
    EffectSource source = otherSource,
  }) {
    if (side == CombatSide.monster) {
      for (final passive in _passives) {
        for (final applicator in passive.applicators) {
          if (applicator.appliesWhen != trigger) continue;
          battle.processApplicator(side, applicator, source: source);
        }
      }
    }
    final effects = switch (side) {
      CombatSide.player => _playerEffects,
      CombatSide.monster => monster.modifiers.effects,
    };
    for (final (:applicator, :multiplier) in effects.applicators) {
      if (applicator.appliesWhen != trigger) continue;
      battle.processApplicator(
        side,
        applicator,
        source: source,
        chanceMultiplier: multiplier,
      );
    }
  }

  /// Effects of [attacker] starting an attack, then [attack]'s pre-hit
  /// applicators.
  int beforeAttack(
    CombatSide attacker,
    int monsterHp, {
    SpecialAttack attack = SpecialAttack.normal,
  }) {
    void body(EffectBattle battle) {
      const source = (
        kind: EffectSourceKind.attack,
        damageDealt: 0,
        damageTaken: 0,
      );
      applicators(attacker, ApplicatorTrigger.preAttack, source: source);
      applicators(attacker.opponent, ApplicatorTrigger.beingAttacked);
      battle.processApplicators(attacker, attack.prehitEffects, source: source);
    }

    return run(monsterHp, always: attack.prehitEffects.isNotEmpty, body);
  }

  /// The player casts [curse] on the monster as an attack starts
  /// (Player.castCurseSpell): unless the monster already has its effect or
  /// can't take it, [payRunes] pays for the cast and, when it could, the
  /// effect lands.
  int castCurse(
    int monsterHp,
    CurseSpell curse, {
    required bool Function() payRunes,
  }) => run(monsterHp, always: true, (battle) {
    const monster = CombatSide.monster;
    final effect = battle.registry.effect(curse.effectId);
    if (battle.hasEffect(monster, effect.id) ||
        battle.ignoreChance(monster, effect) >= 100) {
      return;
    }
    if (!payRunes()) return;
    battle.applyEffect(
      effect,
      to: monster,
      by: CombatSide.player,
      source: (kind: EffectSourceKind.attack, damageDealt: 0, damageTaken: 0),
    );
  });

  /// Effects of [attacker] landing a hit of [damage]: [attack]'s on-hit
  /// applicators, then everything triggered by a hit.
  int onHit(
    CombatSide attacker,
    int monsterHp, {
    required int damage,
    required bool first,
    SpecialAttack attack = SpecialAttack.normal,
  }) {
    final onhit = attack.onhitEffects;
    return run(monsterHp, always: onhit.isNotEmpty, (battle) {
      _onHit(battle, attacker, damage: damage, first: first, onhit: onhit);
    });
  }

  void _onHit(
    EffectBattle battle,
    CombatSide attacker, {
    required int damage,
    required bool first,
    required List<EffectApplicator> onhit,
  }) {
    final target = attacker.opponent;
    final dealt = (
      kind: EffectSourceKind.attack,
      damageDealt: damage,
      damageTaken: 0,
    );
    final taken = (
      kind: EffectSourceKind.other,
      damageDealt: 0,
      damageTaken: damage,
    );
    battle.processApplicators(attacker, onhit, source: dealt);
    applicators(attacker, ApplicatorTrigger.hitWithAttack, source: dealt);
    if (first) {
      applicators(
        attacker,
        ApplicatorTrigger.hitWithFirstAttack,
        source: dealt,
      );
    }
    battle.raise(attacker, EffectEvent.hitWithAttack);
    applicators(target, ApplicatorTrigger.hitByAttack, source: taken);
    if (first) {
      applicators(target, ApplicatorTrigger.hitByFirstAttack, source: taken);
    }
    battle.raise(target, EffectEvent.hitByAttack);
  }

  /// Effects of [attacker] missing.
  int onMiss(CombatSide attacker, int monsterHp) => run(monsterHp, (battle) {
    battle.raise(attacker, EffectEvent.missedWithAttack);
    applicators(attacker.opponent, ApplicatorTrigger.evadedAttack);
    battle.raise(attacker.opponent, EffectEvent.evadedAttack);
  });

  /// Effects after [attacker]'s attack, which dealt [damage] in total.
  int afterAttack(CombatSide attacker, int monsterHp, {required int damage}) =>
      run(monsterHp, (battle) {
        final dealt = (
          kind: EffectSourceKind.attack,
          damageDealt: damage,
          damageTaken: 0,
        );
        applicators(attacker, ApplicatorTrigger.postAttack, source: dealt);
        applicators(attacker, ApplicatorTrigger.postFirstAttack, source: dealt);
        battle.raise(attacker, EffectEvent.postAttack);
        applicators(
          attacker.opponent,
          ApplicatorTrigger.wasAttacked,
          source: (
            kind: EffectSourceKind.other,
            damageDealt: 0,
            damageTaken: damage,
          ),
        );
        battle.raise(attacker.opponent, EffectEvent.wasAttacked);
      });

  /// Rolls hit [hit] of [attack] by [attacker] (Character.reduceDamage),
  /// with both sides at their current hitpoints.
  int rollAttackDamage(
    CombatSide attacker,
    SpecialAttack attack,
    int hit,
    int monsterHp,
  ) {
    num damage = 0;
    run(monsterHp, always: true, (battle) {
      damage = battle.rollDamage(attack.damageForHit(hit), attacker: attacker);
    });
    return damage.floor();
  }

  /// The hits [attack] by [attacker] makes in all: its own, plus the
  /// consumed effect's parameter on the target.
  int totalHits(CombatSide attacker, SpecialAttack attack) {
    final consumed = attack.consumesEffect;
    if (consumed == null) return attack.attackCount;
    final extra = battle.parameterOf(
      attacker.opponent,
      consumed.effectId,
      consumed.parameter,
    );
    return attack.attackCount + (extra ?? 0).toInt();
  }

  /// Removes the effect [attack] consumes from [attacker]'s target, once
  /// the attack is over.
  int consumeEffect(CombatSide attacker, SpecialAttack attack, int monsterHp) {
    final consumed = attack.consumesEffect;
    if (consumed == null) return monsterHp;
    return run(
      monsterHp,
      (battle) => battle.removeEffect(attacker.opponent, consumed.effectId),
    );
  }

  /// Effects of [side]'s turn ending (its attack timer fired).
  int endTurn(CombatSide side, int monsterHp) =>
      run(monsterHp, (battle) => battle.raise(side, EffectEvent.endOfTurn));
}
