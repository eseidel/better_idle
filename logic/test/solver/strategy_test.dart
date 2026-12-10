import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/solver/analysis/estimate_rates.dart' show Rates;
import 'package:logic/src/solver/analysis/planned_action.dart';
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

    test('fills the mastery pool and re-solves at its checkpoints (#1085)', () {
      // The engine adds a quarter of each mastery XP to the pool, whose
      // checkpoints change rates. Leaving the pool empty made Fishing 99 +
      // Cooking 99 project 19% slow.
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 30);
      final start = fresh.addSkillMasteryXp(
        Skill.woodcutting,
        maxMasteryPoolXpForSkill(testRegistries, Skill.woodcutting) * 0.0999,
      );
      final projection = projectGoal(start, goal)!;
      final pool = projection.end.skillState(Skill.woodcutting);
      expect(
        pool.masteryPoolXp,
        greaterThan(start.skillState(Skill.woodcutting).masteryPoolXp),
      );
      expect(
        projection.stages.map((s) => s.end),
        contains(
          isA<PoolCheckpointReached>()
              .having((e) => e.skill, 'skill', Skill.woodcutting)
              .having((e) => e.percent, 'percent', 10),
        ),
      );
    });

    test("re-solves at every level of a level-dependent skill's", () {
      // Stealth grows with the Thieving level, so every level is a stage.
      const goal = ReachSkillLevelGoal(Skill.thieving, 20);
      final projection = projectGoal(fresh, goal)!;
      final levels = [
        for (final stage in projection.stages)
          if (stage.end case LevelReached(skill: Skill.thieving, :final level))
            level,
      ];
      expect(levels, [for (var l = 2; l < 20; l++) l]);
    });

    test('ticksByAction splits the total by action', () {
      const goal = ReachSkillLevelGoal(Skill.firemaking, 15);
      final projection = projectGoal(fresh, goal)!;
      final byAction = projection.ticksByAction;
      expect(byAction.keys.map((a) => a.skill).toSet(), {
        Skill.woodcutting,
        Skill.firemaking,
      });
      expect(
        byAction.values.fold<double>(0, (a, b) => a + b),
        closeTo(projection.ticks, 1),
      );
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
      // Every tick of a woodcutting run is spent on some tree.
      expect(run.ticksByAction.values.fold<int>(0, (a, b) => a + b), run.ticks);
      expect(run.ticksByAction.keys.map((a) => a.skill).toSet(), {
        Skill.woodcutting,
      });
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

    test("a producer's level does not starve its consumer (#874)", () {
      // Fishing runs first each round and reached each Fishing level with
      // its share; ending the round there never got to cooking, so the
      // controller fished twice the plan's Raw Sardine and ran 18% long.
      const goal = ReachSkillLevelGoal(Skill.cooking, 30);
      final run = runStrategy(fresh, goal, random: Random(42));
      expect(run.goalReached, isTrue, reason: run.failure);
      final planned = run.plan!.projection.ticks;
      expect(run.ticks, closeTo(planned, planned * 0.08));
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

  group('course investments (#889)', () {
    AgilityObstacle obstacle(String name) =>
        testRegistries.agility.obstacles.firstWhere((o) => o.name == name);

    test('an obstacle comes with fillers for the slots before it', () {
      final options = courseInvestments(fresh, {Skill.firemaking});
      // Monkey Bars (slot 1) speeds Firemaking; slot 0 gets a filler.
      final bars = options.firstWhere(
        (o) => o.target == obstacle('Monkey Bars'),
      );
      expect(bars.firstSlot, 0);
      expect(bars.obstacles, hasLength(2));
      expect(bars.obstacles.first.category, 0);
      expect(bars.itemCost(fresh), {testItems.byName('Oak Logs').id: 250});
      expect(bars.gpCost(fresh), 10000 + 50000);
      // Obstacles that cost slayer coins aren't planned; nor are those
      // that touch no skill the goal trains (Pipe Climb's melee bonuses).
      expect(options.map((o) => o.target.name), isNot(contains('Pipe Climb')));
    });

    test('is eligible only from the next empty slot', () {
      final net = CourseInvestment(0, [obstacle('Cargo Net')]);
      final beam = CourseInvestment(1, [obstacle('Balance Beam')]);
      expect(net.isEligible(fresh), isTrue);
      expect(beam.isEligible(fresh), isFalse);
      final built = net.apply(fresh);
      expect(built.agility.course(Realm.melvor).activeObstacleCount, 1);
      expect(beam.isEligible(built), isFalse, reason: 'needs Agility 10');
      expect(
        beam.isEligible(built.addSkillXp(Skill.agility, startXpForLevel(10))),
        isTrue,
      );
    });

    test("the projection makes an obstacle's items before building it", () {
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 40);
      final start = fresh
          .addSkillXp(Skill.agility, startXpForLevel(10))
          .addSkillXp(Skill.firemaking, startXpForLevel(15))
          .addCurrency(Currency.gp, 100000);
      final bars = CourseInvestment(0, [
        obstacle('Cargo Net'),
        obstacle('Monkey Bars'),
      ]);
      final projection = projectGoal(start, goal, purchases: [bars])!;
      final ends = projection.stages.map((s) => s.end).toList();
      final made = ends.indexWhere((e) => e is ItemsMade);
      final bought = ends.indexWhere((e) => e is PurchaseMade);
      expect(made, greaterThanOrEqualTo(0));
      expect(bought, made + 1);
      // Making 250 Oak Logs is a stage of oak chopping.
      final making = projection.stages[made];
      expect(making.shares.keys.single.name, 'Oak Tree');
      expect(making.ticks, greaterThan(0));
      final course = projection.end.agility.course(Realm.melvor);
      expect(course.activeObstacleCount, 2);
    });

    test('the controller makes the items and builds on the engine', () {
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 40);
      final start = fresh
          .addSkillXp(Skill.agility, startXpForLevel(10))
          .addSkillXp(Skill.firemaking, startXpForLevel(15))
          .addCurrency(Currency.gp, 100000);
      final bars = CourseInvestment(0, [
        obstacle('Cargo Net'),
        obstacle('Monkey Bars'),
      ]);
      final projection = projectGoal(start, goal, purchases: [bars])!;
      final run = runStrategy(
        start,
        goal,
        random: Random(1),
        given: StrategicPlan(
          goal: goal,
          purchases: [ScoredInvestment(bars, 0)],
          rejected: const [],
          projection: projection,
          baselineTicks: projection.ticks,
        ),
      );
      expect(run.goalReached, isTrue, reason: run.failure);
      expect(run.purchased, [bars]);
      final course = run.state.agility.course(Realm.melvor);
      expect(course.builtObstacles, [
        obstacle('Cargo Net').id,
        obstacle('Monkey Bars').id,
      ]);
      // It paid for them: 60k GP and 250 Oak Logs it chopped.
      expect(run.state.agility.buildCount(obstacle('Monkey Bars').id), 1);
    });
  });

  // #1002: Agility trains by running the built course, not obstacles.
  group('the course is the Agility action (#1002)', () {
    AgilityObstacle obstacle(String name) =>
        testRegistries.agility.obstacles.firstWhere((o) => o.name == name);
    GlobalState build(GlobalState state, List<String> names) {
      var s = state;
      for (final (i, name) in names.indexed) {
        s = s.copyWith(
          agility: s.agility.withObstacle(Realm.melvor, i, obstacle(name).id),
        );
      }
      return s;
    }

    const agilityXp = {Skill.agility: 1000.0};

    test('with nothing built, the stage LP has no Agility column', () {
      expect(solveStageLp(fresh, xpNeeded: agilityXp), isNull);
      expect(canStart(fresh, Skill.agility), isFalse);
    });

    test('once built, the course is the only Agility column', () {
      final built = build(
        fresh.addSkillXp(Skill.agility, startXpForLevel(10)),
        ['Cargo Net', 'Balance Beam'],
      );
      final solution = solveStageLp(built, xpNeeded: agilityXp)!;
      expect(solution.ticksByAction.keys, [const PlannedCourse()]);
      expect(canStart(built, Skill.agility), isTrue);
    });

    test('the course is measured as a whole, spending nothing', () {
      const course = PlannedCourse();
      final level10 = fresh.addSkillXp(Skill.agility, startXpForLevel(10));
      final net = obstacle('Cargo Net');
      final beam = obstacle('Balance Beam');
      expect(course.rates(level10), Rates.empty);
      final one = course.rates(build(level10, ['Cargo Net']));
      final both = course.rates(build(level10, ['Cargo Net', 'Balance Beam']));
      expect(one.itemsConsumedPerTick, isEmpty);
      expect(both.itemsConsumedPerTick, isEmpty);
      double xpPerTick(List<AgilityObstacle> course) =>
          course.fold<int>(0, (t, o) => t + o.xp) /
          course.fold<int>(
            0,
            (t, o) => t + o.minDuration.inMilliseconds ~/ 100,
          );
      expect(
        one.xpPerTickBySkill[Skill.agility],
        closeTo(xpPerTick([net]), xpPerTick([net]) * 0.05),
      );
      expect(
        both.xpPerTickBySkill[Skill.agility],
        closeTo(xpPerTick([net, beam]), xpPerTick([net, beam]) * 0.05),
      );
    });

    test('an Agility goal first builds the cheapest first-slot obstacle', () {
      const goal = ReachSkillLevelGoal(Skill.agility, 10);
      final required = enablingInvestments(fresh, goal);
      expect(required, hasLength(1));
      final first = required.single as CourseInvestment;
      expect(first.firstSlot, 0);
      expect(first.target.category, 0);
      // Nothing for a goal without Agility, or once a course runs.
      const wc = ReachSkillLevelGoal(Skill.woodcutting, 10);
      expect(enablingInvestments(fresh, wc), isEmpty);
      expect(enablingInvestments(build(fresh, ['Cargo Net']), goal), isEmpty);
    });

    test('Agility 30 from a fresh state: plan vs actual', () {
      const goal = ReachSkillLevelGoal(Skill.agility, 30);
      final plan = planInvestments(fresh, goal)!;
      expect(plan.purchases.first.isRequired, isTrue);
      final run = runStrategy(fresh, goal, random: Random(42), given: plan);
      expect(run.goalReached, isTrue, reason: run.failure);
      expect(run.purchased.first, plan.purchases.first.purchase);
      final drift = run.ticks / plan.projection.ticks - 1;
      expect(drift.abs(), lessThan(0.15), reason: 'drift $drift');
    });
  });

  test('a goal it cannot plan fails at once, saying why', () {
    const goal = ReachSkillLevelGoal(Skill.ranged, 10);
    expect(
      whyCannotPlan(fresh, goal),
      'Ranged 10: the strategic layer has no actions that train Ranged',
    );
    final run = runStrategy(fresh, goal, random: Random(0));
    expect(run.goalReached, isFalse);
    expect(run.failure, contains('no actions that train Ranged'));
    // A skill that starts once another trains is not blocked.
    expect(
      whyCannotPlan(fresh, const ReachSkillLevelGoal(Skill.herblore, 5)),
      isNull,
    );
  });

  test('an investment must beat its placebo', () {
    // Nothing Thieving 30 buys spends GP, so Cargo Net's +3% GP saves
    // nothing; its purchase only splits a stage, which the placebo matches.
    final plan = planInvestments(
      fresh,
      const ReachSkillLevelGoal(Skill.thieving, 30),
    )!;
    expect(plan.purchases, isEmpty);
    expect(plan.rejected.map((r) => r.purchase.name), contains('Cargo Net'));
  });
}
