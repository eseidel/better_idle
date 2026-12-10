/// One combat event's hooks into the effect engine, for any fight: the
/// main combat loop's ([CombatRound]) and the Golbin Raid's.
library;

import 'package:logic/src/combat_effects/combat_round.dart' show CombatRound;
import 'package:logic/src/combat_effects/effect_contributions.dart';
import 'package:logic/src/combat_effects/effect_engine.dart';
import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/combat_effects/merged_applicator.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';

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
  }) : _quiet =
           !hasEffects &&
           playerApplicators.isEmpty &&
           monsterPassives.every((passive) => passive.applicators.isEmpty);

  /// The applicators the player holds from gear and synergies, merged.
  final List<MergedApplicator> playerApplicators;

  /// The monster's passives, its area's included.
  final List<CombatPassive> monsterPassives;

  /// What the player's and the monster's active effects add.
  final EffectContributions playerEffects;
  final EffectContributions monsterEffects;

  /// The battle the hooks run against.
  EffectBattle get battle;

  /// The player's hitpoints as the fight holds them.
  int get playerHp;
  set playerHp(int hp);

  /// No effects are active and nothing can apply one this round.
  final bool _quiet;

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
    final before = playerHp;
    battle
      ..setHp(CombatSide.player, before)
      ..setHp(CombatSide.monster, monsterHp);
    body(battle);
    final after = battle.hp(CombatSide.player);
    if (after != before) playerHp = after;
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
  /// applicators.
  int startFight(int monsterHp) => run(monsterHp, (_) {
    applicators(CombatSide.player, ApplicatorTrigger.startOfFight);
    applicators(CombatSide.monster, ApplicatorTrigger.startOfFight);
  });

  /// Effects of the monster dying: the fight ends for both sides and the
  /// monster's effects go; the player's carry to the next monster.
  void endFight(int monsterHp) => run(monsterHp, (battle) {
    battle
      ..endFight()
      ..removeAll(CombatSide.monster);
  });

  /// Effects of [attacker] starting an attack.
  int beforeAttack(CombatSide attacker, int monsterHp) => run(monsterHp, (_) {
    applicators(
      attacker,
      ApplicatorTrigger.preAttack,
      source: (kind: EffectSourceKind.attack, damageDealt: 0, damageTaken: 0),
    );
    applicators(attacker.opponent, ApplicatorTrigger.beingAttacked);
  });

  /// Effects of [attacker] landing a hit of [damage].
  int onHit(
    CombatSide attacker,
    int monsterHp, {
    required int damage,
    required bool first,
  }) => run(monsterHp, (battle) {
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
  });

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

  /// Effects of [side]'s turn ending (its attack timer fired).
  int endTurn(CombatSide side, int monsterHp) =>
      run(monsterHp, (battle) => battle.raise(side, EffectEvent.endOfTurn));
}
