/// One combat event's hooks into the effect engine, for any fight: the
/// main combat loop's ([CombatRound]) and the Golbin Raid's.
library;

import 'dart:math';

import 'package:logic/src/combat_effects/combat_round.dart' show CombatRound;
import 'package:logic/src/combat_effects/effect_contributions.dart';
import 'package:logic/src/combat_effects/effect_engine.dart';
import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/combat_effects/merged_applicator.dart';
import 'package:logic/src/combat_effects/special_attacks.dart';
import 'package:logic/src/combat_stats.dart' show CombatCalculator;
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_effects/special_attack.dart';

import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/prayer_state.dart' show PrayerPayments;

/// The event hooks of a fight between a player and a monster (Melvor's
/// `Character.attack` order), run against [battle].
///
/// A subclass builds the battle and says where the player's hitpoints live
/// ([playerHp]); the monster's are passed through each hook, since the
/// loops keep them in a local.
abstract class EffectRound {
  EffectRound({
    required this.playerApplicators,
    required this.monsterPassives,
    required this.playerEffects,
    required this.monsterEffects,
    required bool hasEffects,
    this.monsterApplicators = const [],
    this.monsterBarrier = 0,
  }) : _quiet =
           !hasEffects &&
           playerApplicators.isEmpty &&
           monsterApplicators.isEmpty &&
           monsterPassives.every((passive) => passive.applicators.isEmpty);

  /// The applicators the player holds from gear and synergies, merged.
  final List<MergedApplicator> playerApplicators;

  /// The monster's passives, its area's included.
  final List<CombatPassive> monsterPassives;

  /// The applicators the monster brings itself, besides its passives'.
  final List<EffectApplicator> monsterApplicators;

  /// What the player's and the monster's active effects add.
  final EffectContributions playerEffects;
  final EffectContributions monsterEffects;

  /// The battle the hooks run against.
  EffectBattle get battle;

  /// The monster's barrier left. The hooks keep it here rather than pass
  /// it through like the monster's hitpoints, since only Atlas of
  /// Discovery monsters have one.
  int monsterBarrier;

  /// Whether the monster's barrier is up (Character.isBarrierActive).
  bool get monsterBarrierActive => monsterBarrier > 0;

  /// The player's hitpoints as the fight holds them.
  int get playerHp;
  set playerHp(int hp);

  /// No effects are active and nothing has tried to apply one this round,
  /// so effect hooks can be skipped.
  bool _quiet;

  /// Runs [body] against the battle with [monsterHp] and [playerHp], then
  /// writes the player's back and returns the monster's.
  ///
  /// Skipped while nothing can happen unless [always].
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
    final before = playerHp;
    battle
      ..setHp(CombatSide.player, before)
      ..setHp(CombatSide.monster, monsterHp)
      ..setBarrier(CombatSide.monster, monsterBarrier);
    body(battle);
    final after = battle.hp(CombatSide.player);
    if (after != before) playerHp = after;
    monsterBarrier = battle.barrier(CombatSide.monster);
    return battle.hp(CombatSide.monster);
  }

  /// Tries every applicator [side] holds for [trigger]: the player's
  /// gear and synergies', the monster's passives', and both sides' effect
  /// stat groups'.
  void applicators(
    CombatSide side,
    ApplicatorTrigger trigger, {
    EffectSource source = otherSource,
  }) {
    switch (side) {
      case CombatSide.player:
        for (final merged in playerApplicators) {
          if (merged.applicator.appliesWhen != trigger) continue;
          battle.processMerged(side, merged, source: source);
        }
      case CombatSide.monster:
        for (final passive in monsterPassives) {
          for (final applicator in passive.applicators) {
            if (applicator.appliesWhen != trigger) continue;
            battle.processApplicator(side, applicator, source: source);
          }
        }
        for (final applicator in monsterApplicators) {
          if (applicator.appliesWhen != trigger) continue;
          battle.processApplicator(side, applicator, source: source);
        }
    }
    final effects = switch (side) {
      CombatSide.player => playerEffects,
      CombatSide.monster => monsterEffects,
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

  /// Effects of the fight starting: both sides' start-of-fight
  /// applicators, then Random Evasion on each side with
  /// `endOfTurnEvasion2`.
  ///
  /// Melvor's data defines Random Evasion with behaviours that read
  /// `endOfTurnEvasion2`; besides the monsters whose own combatEffects
  /// apply it (TotH's Phantom, Banshee, Spectre), the game gives it to
  /// whoever holds the modifier.
  int startFight(int monsterHp) {
    final evasive = [
      for (final side in CombatSide.values)
        if (battle.view(side).modifier('endOfTurnEvasion2') > 0) side,
    ];
    return run(monsterHp, always: evasive.isNotEmpty, (battle) {
      applicators(CombatSide.player, ApplicatorTrigger.startOfFight);
      applicators(CombatSide.monster, ApplicatorTrigger.startOfFight);
      for (final side in evasive) {
        battle.applyEffect(
          battle.registry.effect(CombatEffectIds.randomEvasion),
          to: side,
          by: side,
        );
      }
    });
  }

  /// Effects of the monster dying: the fight ends for both sides and the
  /// monster's effects go; the player's carry to the next monster.
  void endFight(int monsterHp) => run(monsterHp, (battle) {
    battle
      ..endFight()
      ..removeAll(CombatSide.monster);
  });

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

  /// Records hit [hitIndex] of [attack] by [side] in [attacks]: whether
  /// more hits follow (the attack's hits plus any consumed effect's,
  /// unless [side] was interrupted) and, for a special attack, its
  /// progress.
  (CombatAttacksState, bool) afterHit(
    CombatAttacksState attacks,
    CombatSide side,
    SpecialAttack attack, {
    required int hitIndex,
    required bool landed,
  }) {
    if (attack.isNormal) return (attacks.withSide(side, null), false);
    final hitsDone = hitIndex + 1;
    final continues =
        hitsDone < totalHits(side, attack) && !battle.wasInterrupted(side);
    final landedBefore = hitIndex == 0 ? 0 : attacks[side]?.hitsLanded ?? 0;
    final progress = SpecialAttackProgress(
      attackId: attack.id,
      hitsDone: hitsDone,
      hitsLanded: landedBefore + (landed ? 1 : 0),
      continues: continues,
    );
    return (attacks.withSide(side, progress), continues);
  }

  /// Hit points [side], at [hitpoints], loses to hit [hitIndex] of its
  /// attack, given the attack's [progress] before this hit
  /// ([CombatCalculator.attackSelfDamage]). Melvor's `firstHit` and
  /// `firstMiss` are the first hit landed and the first missed in the attack.
  int attackSelfDamage(
    CombatSide side,
    SpecialAttackProgress? progress, {
    required int hitpoints,
    required int hitIndex,
    required bool landed,
  }) {
    final attacker = battle.view(side);
    final landedBefore = hitIndex == 0 ? 0 : progress?.hitsLanded ?? 0;
    return CombatCalculator.attackSelfDamage(
      attacker.modifier,
      numberMultiplier: battle.numberMultiplier,
      hitpoints: hitpoints,
      maxHitpoints: attacker.maxHitpoints,
      resistance: attacker.resistance / 100,
      landed: landed,
      firstLanded: landedBefore == 0,
      firstMissed: hitIndex == landedBefore,
      startsAttack: hitIndex == 0,
    );
  }

  /// The damage modifiers [attacker]'s hit takes from its own active effects
  /// (`damageDealtPerEffect`) and its target's hit points lost
  /// (`damageTakenBasedOnHP`), with the monster at [monsterHp]
  /// ([CombatCalculator.situationalDamageModifier]).
  num situationalDamageModifier(CombatSide attacker, {required int monsterHp}) {
    final perEffect = battle.view(attacker).modifier('damageDealtPerEffect');
    final target = battle.view(attacker.opponent);
    final takenByHp = target.modifier('damageTakenBasedOnHP');
    if (perEffect == 0 && takenByHp <= 0) return 0;
    final targetHp = attacker == CombatSide.player ? monsterHp : playerHp;
    return CombatCalculator.situationalDamageModifier(
      damageDealtPerEffect: perEffect,
      attackerEffects: battle.state[attacker].effects.length,
      damageTakenBasedOnHP: takenByHp,
      targetHpPercent: 100 * max(0, targetHp) / target.maxHitpoints,
    );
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

  /// The player's gear changed mid-fight; [isEquipped] says whether an
  /// item is worn now. `EquipmentChanged` behaviors run on both sides (Big
  /// Ron's buff ends when it comes off), and the player's applicators that
  /// apply when merged (Big Ron, Absorbing Shield) apply at once
  /// (Character.checkEffectApplicators) rather than at the next spawn.
  int gearChanged(int monsterHp, bool Function(MelvorId item) isEquipped) =>
      run(monsterHp, (battle) {
        battle.equipmentChanged(isEquipped);
        for (final merged in playerApplicators) {
          if (!merged.applicator.applyEffectWhenMerged) continue;
          battle.processMerged(CombatSide.player, merged);
        }
      });

  /// The player paid prayer points: `PrayerPointUse` behaviors run once
  /// per paying prayer, as `Player.consumePrayerPoints` fires an event for
  /// each.
  int prayerPointsUsed(int monsterHp, PrayerPayments paid) {
    if (paid.standard == 0 && paid.unholy == 0) return monsterHp;
    return run(monsterHp, (battle) {
      for (var i = 0; i < paid.standard; i++) {
        battle.prayerPointsUsed(isUnholy: false);
      }
      for (var i = 0; i < paid.unholy; i++) {
        battle.prayerPointsUsed(isUnholy: true);
      }
    });
  }

  /// Effects of [side]'s turn ending (its attack timer fired).
  int endTurn(CombatSide side, int monsterHp) =>
      run(monsterHp, (battle) => battle.raise(side, EffectEvent.endOfTurn));
}
