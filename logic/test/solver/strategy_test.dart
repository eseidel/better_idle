import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/solver/analysis/stage_lp.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/strategy/controller.dart';
import 'package:logic/src/solver/strategy/investment.dart';
import 'package:logic/src/solver/strategy/investments.dart';
import 'package:logic/src/solver/strategy/projection.dart';
import 'package:logic/src/solver/strategy/unlocks.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  late GlobalState fresh;

  setUpAll(() async {
    await loadTestRegistries();
    fresh = GlobalState.empty(testRegistries);
  });

  ShopInvestment purchase(String name) =>
      ShopInvestment(testRegistries.shop.all.firstWhere((p) => p.name == name));

  group('projectGoal', () {
    test('with no unlock on the way, it is the stage LP', () {
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 10);
      final projection = projectGoal(fresh, goal)!;
      final lp = solveStageLp(fresh, xpNeeded: xpNeededFor(fresh, goal))!;
      expect(projection.ticks, closeTo(lp.ticks, 1));
      expect(projection.stages.single.end, isA<GoalReached>());
    });

    test('re-solves at each unlock and gets faster than one stage', () {
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 30);
      final projection = projectGoal(fresh, goal)!;
      final oneStage = solveStageLp(fresh, xpNeeded: xpNeededFor(fresh, goal))!;
      expect(projection.ticks, lessThan(oneStage.ticks));
      final ends = projection.stages.map((s) => s.end.toString()).toList();
      expect(ends, containsAll(['Woodcutting 10', 'Woodcutting 25']));
      // The Oak stage spends its time on Oak.
      final oak = projection.stages.firstWhere(
        (s) => s.end.toString() == 'Woodcutting 25',
      );
      expect(oak.shares.keys.single.name, 'Oak Tree');
    });

    test('buys a purchase once selling the output pays for it', () {
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 30);
      final without = projectGoal(fresh, goal)!;
      final axe = purchase('Iron Axe');
      final with_ = projectGoal(fresh, goal, purchases: [axe])!;
      expect(with_.ticks, lessThan(without.ticks));
      final boughtAt = with_.purchaseTicks[axe]!;
      // Iron Axe costs 50 GP and logs sell for 1: not at once, but early.
      expect(boughtAt, greaterThan(0));
      expect(boughtAt, lessThan(with_.ticks / 10));
    });

    test('trains the skill that unlocks a missing input first (#305)', () {
      // Herblore's first potion takes Garum Herb and Potato Seeds, which
      // Thieving's Merchant (31) and Bob the Farmer (39) drop.
      const goal = ReachSkillLevelGoal(Skill.herblore, 5);
      final projection = projectGoal(fresh, goal)!;
      final first = projection.stages.first.shares.keys;
      expect(first.map((a) => a.skill).toSet(), {Skill.thieving});
      expect(
        projection.stages.last.shares.keys.map((a) => a.skill),
        contains(Skill.herblore),
      );
    });

    test('accrues mastery (#388)', () {
      final man = testRegistries.thievingAction('Man');
      final end = projectGoal(
        fresh,
        const ReachSkillLevelGoal(Skill.thieving, 20),
      )!.end;
      expect(end.actionState(man.id).masteryXp, greaterThan(0));
    });

    test('is null when the goal needs something nothing plans', () {
      // Summoning tablets need the familiar's mark, which the stage LP does
      // not model yet.
      expect(
        projectGoal(fresh, const ReachSkillLevelGoal(Skill.summoning, 5)),
        isNull,
      );
    });
  });

  group('unlocksFor', () {
    test('Herblore needs Thieving 39 from a fresh state', () {
      expect(unlocksFor(fresh, Skill.herblore), {Skill.thieving: 39});
    });

    test('a skill whose inputs are at hand needs no unlock', () {
      expect(unlocksFor(fresh, Skill.firemaking), isNull);
    });
  });

  group('planInvestments', () {
    test('buys the axes that pay back, cheapest tier first', () {
      final plan = planInvestments(
        fresh,
        const ReachSkillLevelGoal(Skill.woodcutting, 30),
      )!;
      final names = plan.purchases.map((p) => p.purchase.name).toList();
      expect(names.first, 'Iron Axe');
      expect(plan.purchases.every((p) => p.paybackTicks > 0), isTrue);
      expect(plan.projection.ticks, lessThan(plan.baselineTicks));
      // Upgrades for skills the goal doesn't train aren't candidates.
      expect(
        [...plan.purchases, ...plan.rejected].map((p) => p.purchase.name),
        isNot(contains('Iron Fishing Rod')),
      );
    });

    test('a consuming goal invests in its producer skill', () {
      final plan = planInvestments(
        fresh,
        const ReachSkillLevelGoal(Skill.firemaking, 30),
      )!;
      expect(plan.purchases.map((p) => p.purchase.name), contains('Iron Axe'));
    });
  });

  group('shopInputsToSkip', () {
    test('makes what training the input skill wins back (#787)', () {
      // Bread from bought flour beats Shrimp at Cooking 1, stage by stage,
      // but never trains Fishing; cooking fish wins the whole goal.
      const goal = ReachSkillLevelGoal(Skill.cooking, 30);
      final buying = projectGoal(fresh, goal)!;
      final flour = testItems.byName('Bag of Flour').id;
      expect(buying.boughtInputs, contains(flour));
      final inputs = shopInputsToSkip(fresh, goal)!;
      expect(inputs.noBuy, contains(flour));
      expect(inputs.projection.ticks, lessThan(buying.ticks));
    });

    test('keeps buying what nothing makes (#787)', () {
      const goal = ReachSkillLevelGoal(Skill.crafting, 10);
      final inputs = shopInputsToSkip(fresh, goal)!;
      expect(inputs.noBuy, isEmpty);
      expect(
        inputs.projection.boughtInputs,
        contains(testItems.byName('Leather').id),
      );
    });
  });

  group('runStrategy', () {
    test('runs the plan on the engine and buys what it planned', () {
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 30);
      final run = runStrategy(fresh, goal, random: Random(1));
      expect(run.goalReached, isTrue);
      expect(goal.isSatisfied(run.state), isTrue);
      expect(
        run.purchased.map((p) => p.name),
        run.plan!.purchases.map((p) => p.purchase.name),
      );
      for (final p in run.purchased) {
        expect(
          run.state.shop.purchaseCount((p as ShopInvestment).purchase.id),
          1,
        );
      }
      // The engine lands near the projection.
      expect(
        run.ticks,
        closeTo(run.plan!.projection.ticks, run.plan!.projection.ticks * 0.1),
      );
    });

    test('feeds a consuming skill from its producer', () {
      const goal = ReachSkillLevelGoal(Skill.firemaking, 15);
      final run = runStrategy(fresh, goal, random: Random(1));
      expect(run.goalReached, isTrue);
      expect(
        run.state.skillState(Skill.woodcutting).skillLevel,
        greaterThan(1),
      );
    });

    test('buys inputs the shop sells and earns the GP for them (#787)', () {
      const goal = ReachSkillLevelGoal(Skill.crafting, 10);
      final run = runStrategy(fresh, goal, random: Random(1));
      expect(run.goalReached, isTrue, reason: run.failure);
      final leather = purchase('Leather');
      expect(run.state.shop.purchaseCount(leather.purchase.id), greaterThan(0));
      // Short runs drift: the first Leather waits on GP, and much of the
      // LP's GP is the expected value of rare thieving drops.
      expect(run.ticks, lessThan(run.plan!.projection.ticks * 2));
    });

    test('keeps stealing through deaths, at the projected pace', () {
      // A failed steal can kill; the player revives at a fifth of their HP
      // and, with nothing equipped, loses nothing. Resting to full HP
      // instead made this run 25% slower than its projection.
      const goal = ReachSkillLevelGoal(Skill.thieving, 30);
      final run = runStrategy(fresh, goal, random: Random(1));
      expect(run.goalReached, isTrue);
      expect(
        run.ticks,
        closeTo(run.plan!.projection.ticks, run.plan!.projection.ticks * 0.15),
      );
    });

    test('stops at maxTicks', () {
      final run = runStrategy(
        fresh,
        const ReachSkillLevelGoal(Skill.woodcutting, 50),
        random: Random(1),
        maxTicks: 1000,
      );
      expect(run.goalReached, isFalse);
      expect(run.failure, contains('ran out of ticks'));
    });

    test('reaches Herblore by thieving its herbs first (#305)', () {
      const goal = ReachSkillLevelGoal(Skill.herblore, 5);
      final run = runStrategy(fresh, goal, random: Random(1));
      expect(run.goalReached, isTrue, reason: run.failure);
      expect(
        run.state.skillState(Skill.thieving).skillLevel,
        greaterThanOrEqualTo(39),
      );
    });

    test('reports a goal the stage LP cannot reach', () {
      final run = runStrategy(
        fresh,
        const ReachSkillLevelGoal(Skill.summoning, 5),
        random: Random(1),
      );
      expect(run.goalReached, isFalse);
      expect(run.plan, isNull);
    });
  });
}
