import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/solver/analysis/fight_rates.dart';
import 'package:logic/src/solver/analysis/planned_action.dart';
import 'package:logic/src/solver/analysis/stage_lp.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/strategy/controller.dart';
import 'package:logic/src/solver/strategy/investments.dart';
import 'package:logic/src/solver/strategy/projection.dart';
import 'package:logic/src/solver/strategy/unlocks.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

// #1047: melee fights as planned actions in the strategic layer.
void main() {
  late GlobalState fresh;
  late FightRateOracle oracle;

  setUpAll(() async {
    await loadTestRegistries();
    fresh = GlobalState.empty(testRegistries);
    oracle = FightRateOracle.of(testRegistries);
  });

  CombatAction monster(String name) =>
      testRegistries.combat.monsters.firstWhere((m) => m.name == name);

  group('FightRateOracle', () {
    test('the style picks the skill; Hitpoints trains in every style', () {
      final chicken = monster('Chicken');
      final stab = oracle.ratesFor(fresh, chicken, AttackStyle.stab);
      expect(stab.xpPerTickBySkill.keys, {Skill.attack, Skill.hitpoints});
      final block = oracle.ratesFor(fresh, chicken, AttackStyle.block);
      expect(block.xpPerTickBySkill.keys, {Skill.defence, Skill.hitpoints});
      // Combat XP is 4 per damage and Hitpoints 1.33 (Melvor:
      // `Player.rewardXPAndPetsForDamage`).
      final ratio =
          stab.xpPerTickBySkill[Skill.attack]! /
          stab.xpPerTickBySkill[Skill.hitpoints]!;
      expect(ratio, closeTo(3, 0.1));
    });

    test('counts loot from the loot container', () {
      final rates = oracle.ratesFor(
        fresh,
        monster('Chicken'),
        AttackStyle.stab,
      );
      expect(rates.itemFlowsPerTick, isNotEmpty);
    });

    test('a fight that kills the player fights on and counts the HP', () {
      // A fresh player loses to a Skeleton (combat level 7) most windows.
      final rates = oracle.ratesFor(
        fresh,
        monster('Skeleton'),
        AttackStyle.stab,
      );
      expect(rates.hpLossPerTick, greaterThan(0));
      expect(rates.xpPerTickBySkill[Skill.hitpoints], greaterThan(0));
    });

    test('measures once per key; a combat level makes a new key', () {
      final cow = monster('Cow');
      oracle.ratesFor(fresh, cow, AttackStyle.slash);
      final before = oracle.measurements;
      oracle.ratesFor(fresh, cow, AttackStyle.slash);
      expect(oracle.measurements, before);
      oracle.ratesFor(
        fresh.addSkillXp(Skill.strength, startXpForLevel(2)),
        cow,
        AttackStyle.slash,
      );
      expect(oracle.measurements, before + 1);
    });
  });

  group('PlannedFight', () {
    test('melee skills fight in their style; Hitpoints in one', () {
      final attack = plannedActionsFor(fresh, Skill.attack).toList();
      expect(attack, isNotEmpty);
      expect(
        attack.every((a) => a is PlannedFight && a.style == AttackStyle.stab),
        isTrue,
      );
      final hitpoints = plannedActionsFor(fresh, Skill.hitpoints);
      expect(hitpoints.map((a) => (a as PlannedFight).style).toSet(), {
        AttackStyle.slash,
      });
      final stronger = fresh.addSkillXp(Skill.strength, startXpForLevel(5));
      expect(
        plannedActionsFor(
          stronger,
          Skill.hitpoints,
        ).map((a) => (a as PlannedFight).style),
        everyElement(AttackStyle.stab),
      );
    });

    test('a fresh player fights the weakest monsters, a few at most', () {
      final monsters = monstersToFight(fresh);
      expect(monsters.first.combatLevel, 1);
      expect(monsters.map((m) => m.name), contains('Chicken'));
      expect(monsters.length, lessThanOrEqualTo(6));
      final strong = Skill.values
          .where(fightSkills.contains)
          .fold(fresh, (s, skill) => s.addSkillXp(skill, startXpForLevel(30)));
      expect(
        monstersToFight(strong).map((m) => m.combatLevel).reduce(max),
        greaterThan(monsters.map((m) => m.combatLevel).reduce(max)),
      );
    });

    test('starts the fight in its style and knows it is running', () {
      final fight = PlannedFight(monster('Chicken'), AttackStyle.block);
      expect(fight.isUnlocked(fresh), isTrue);
      final fighting = fight.start(fresh, random: Random(0));
      expect(fighting.attackStyle, AttackStyle.block);
      expect(fight.isRunning(fighting), isTrue);
      expect(
        PlannedFight(monster('Chicken'), AttackStyle.stab).isRunning(fighting),
        isFalse,
      );
      expect(fight.name, 'Chicken (block)');
      expect(fight.skill, Skill.defence);
      expect(fight.inputs(fresh), isEmpty);
    });

    test('a combat skill can start, and the stage LP fights for it', () {
      expect(canStart(fresh, Skill.attack), isTrue);
      final solution = solveStageLp(fresh, xpNeeded: {Skill.attack: 500})!;
      expect(solution.ticksByAction.keys, everyElement(isA<PlannedFight>()));
    });

    test('every level of a fight skill is a rate boundary', () {
      const goal = ReachSkillLevelGoal(Skill.attack, 20);
      expect(nextRateBoundary(fresh, Skill.attack, goal, const []), 2);
    });
  });

  test('Attack 20 from a fresh state: plan vs actual', () {
    const goal = ReachSkillLevelGoal(Skill.attack, 20);
    final plan = planInvestments(fresh, goal)!;
    final run = runStrategy(fresh, goal, random: Random(42), given: plan);
    expect(run.goalReached, isTrue, reason: run.failure);
    final drift = run.ticks / plan.projection.ticks - 1;
    expect(drift.abs(), lessThan(0.15), reason: 'drift $drift');
    // The fights' loot was banked, not left in the container.
    expect(run.state.loot.isEmpty, isTrue);
  });
}
