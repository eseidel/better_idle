import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/solver/analysis/estimate_rates.dart';
import 'package:logic/src/solver/analysis/measured_rates.dart';
import 'package:logic/src/solver/analysis/wait_for.dart';
import 'package:logic/src/solver/execution/state_advance.dart';
import 'package:logic/src/solver/interactions/interaction.dart';
import 'package:logic/src/solver/strategy/investment.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  late GlobalState fresh;
  late RateOracle oracle;

  setUpAll(() async {
    await loadTestRegistries();
    fresh = GlobalState.empty(testRegistries);
    oracle = RateOracle.of(testRegistries);
  });

  GlobalState withMastery(GlobalState state, SkillAction action, int level) =>
      state.addActionMasteryXp(
        action.id,
        startXpForLevel(level) - state.actionState(action.id).masteryXp,
      );

  group('RateOracle', () {
    test('measures cooking burns, which the hand model missed (#302)', () {
      // completeCookingAction: 70% success +0.6% per mastery level; a burn
      // gives 1 XP and no food. The band 1-4 is measured at mastery 3.
      final shrimp = testRegistries.cookingAction('Shrimp');
      final rates = oracle.ratesFor(fresh, shrimp);
      final ticks = fresh.meanDurationWithModifiers(shrimp);
      const success = 0.70 + 3 * 0.006;
      final expectedXp = (success * shrimp.xp + (1 - success)) / ticks;
      expect(
        rates.xpPerTickBySkill[Skill.cooking],
        closeTo(expectedXp, expectedXp * 0.1),
      );
      expect(
        rates.xpPerTickBySkill[Skill.cooking],
        lessThan(shrimp.xp / ticks),
      );
      // Burnt or not, every attempt uses a raw shrimp.
      expect(
        rates.itemsConsumedPerTick[const MelvorId('melvorD:Raw_Shrimp')],
        closeTo(1 / ticks, 0.1 / ticks),
      );
    });

    test('measures consuming actions without their inputs in the bank', () {
      final bar = testRegistries.smithingAction('Bronze Bar');
      expect(fresh.inventory.items, isEmpty);
      final rates = oracle.ratesFor(fresh, bar);
      expect(rates.itemFlowsPerTick[bar.recipe.outputs.keys.first], gt0);
      expect(rates.xpPerTickBySkill[Skill.smithing], gt0);
    });

    test('thieving gets faster with mastery (stealth, #388)', () {
      final man = testRegistries.thievingAction('Man');
      final low = oracle.ratesFor(fresh, man);
      final high = oracle.ratesFor(withMastery(fresh, man, 60), man);
      expect(
        high.xpPerTickBySkill[Skill.thieving],
        greaterThan(low.xpPerTickBySkill[Skill.thieving]!),
      );
      expect(low.hpLossPerTick, gt0);
    });

    test('rare drops take the drop table expectation', () {
      // Bird nests drop 0.5% per log; 200 measured completions would see
      // about one, so the measurement uses the table's rate.
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final rates = oracle.ratesFor(fresh, tree);
      final ticks = fresh.meanDurationWithModifiers(tree);
      expect(
        rates.itemFlowsPerTick[const MelvorId('melvorD:Bird_Nest')],
        closeTo(0.005 / ticks, 0.0005 / ticks),
      );
    });

    test('caches by key: same mastery band shares, a new band measures', () {
      final tree = testRegistries.woodcuttingAction('Oak Tree');
      oracle.ratesFor(withMastery(fresh, tree, 10), tree);
      final count = oracle.measurements;
      oracle.ratesFor(withMastery(fresh, tree, 12), tree);
      expect(oracle.measurements, count);
      oracle.ratesFor(withMastery(fresh, tree, 15), tree);
      expect(oracle.measurements, count + 1);
    });

    test('a measurement does not depend on XP within the level', () {
      final tree = testRegistries.woodcuttingAction('Willow Tree');
      final a = oracle.ratesFor(fresh, tree);
      final b = RateOracle.of(
        testRegistries,
      ).ratesFor(fresh.addSkillXp(Skill.woodcutting, 50), tree);
      expect(identical(a, b), isTrue);
    });

    GlobalState atLevel(GlobalState state, Skill skill, int level) =>
        state.addSkillXp(skill, startXpForLevel(level));

    test('one measurement serves every level of a level-free action', () {
      // #586: the solver used to measure each action again at every level.
      final maple = testRegistries.woodcuttingAction('Maple Tree');
      expect(oracle.dependsOnLevel(fresh, maple), isFalse);
      final low = oracle.ratesFor(atLevel(fresh, Skill.woodcutting, 50), maple);
      final count = oracle.measurements;
      final high = oracle.ratesFor(
        atLevel(fresh, Skill.woodcutting, 80),
        maple,
      );
      expect(oracle.measurements, count);
      expect(
        high.xpPerTickBySkill[Skill.woodcutting],
        low.xpPerTickBySkill[Skill.woodcutting],
      );
    });

    test('a target that can kill is measured robbing it on (#1085)', () {
      // The King hits for up to 306 against 100 HP. The player revives at
      // a fifth of their HP and steals again, so after the first death
      // nearly every failed steal kills. Measuring each window from full
      // health, and ending it at a death without the fatal steal's ticks,
      // made the King look 1.9x faster than robbing him is.
      final king = testRegistries.thievingAction('King');
      final state = fresh.addSkillXp(
        Skill.thieving,
        startXpForLevel(king.unlockLevel),
      );
      final measured = oracle
          .ratesFor(state, king)
          .xpPerTickBySkill[Skill.thieving]!;

      // The engine robbing the King for ten hours, restarting after
      // deaths, with its level and mastery held where the measurement is.
      const total = 360000;
      final random = Random(1);
      var now = state.startAction(king, random: random);
      var ticks = 0;
      var xp = 0.0;
      while (ticks < total) {
        final builder = StateUpdateBuilder(now);
        consumeTicksUntil(
          builder,
          random: random,
          stopCondition: (s) => s.currentActionId != king.id,
          maxTicks: min(2000, total - ticks),
        );
        final end = builder.build();
        ticks += builder.ticksElapsed;
        xp +=
            end.skillState(Skill.thieving).xp -
            now.skillState(Skill.thieving).xp;
        now = end.copyWith(
          skillStates: state.skillStates,
          actionStates: state.actionStates,
        );
        if (now.currentActionId != king.id) {
          now = now.startAction(king, random: random);
        }
      }
      expect(measured, closeTo(xp / ticks, xp / ticks * 0.15));
    });

    test('thieving depends on level (stealth)', () {
      final man = testRegistries.thievingAction('Man');
      expect(oracle.dependsOnLevel(fresh, man), isTrue);
    });

    test('key equality covers shop purchases by value', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final bought = fresh.copyWith(
        shop: ShopState(
          purchaseCounts: {const MelvorId('melvorD:Iron_Axe'): 1},
        ),
      );
      final again = fresh.copyWith(
        shop: ShopState(
          purchaseCounts: {const MelvorId('melvorD:Iron_Axe'): 1},
        ),
      );
      expect(RateKey(bought, tree), RateKey(again, tree));
      expect(RateKey(bought, tree), isNot(RateKey(fresh, tree)));
    });

    test('key equality covers astrology and the courses by value', () {
      // Each projection that buys an investment makes its own copy of the
      // state it changes; keyed by identity, every rate after the purchase
      // was measured again in each one.
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final deedree = testRegistries.astrology.actions.firstWhere(
        (a) => a.name == 'Deedree',
      );
      final constellation = AstrologyInvestment(
        deedree,
        AstrologyModifierType.standard,
        0,
        1,
      );
      final studied = constellation.apply(fresh);
      expect(RateKey(studied, tree), RateKey(constellation.apply(fresh), tree));
      expect(RateKey(studied, tree), isNot(RateKey(fresh, tree)));

      final obstacle = testRegistries.agility.obstacles.first;
      final course = CourseInvestment(0, [obstacle]);
      final built = course.apply(fresh);
      expect(RateKey(built, tree), RateKey(course.apply(fresh), tree));
      expect(RateKey(built, tree), isNot(RateKey(fresh, tree)));
    });

    test('an obstacle for another skill keeps the key', () {
      // Monkey Bars only speeds up Firemaking.
      final monkeyBars = testRegistries.agility.obstacles.firstWhere(
        (o) => o.name == 'Monkey Bars',
      );
      final filler = testRegistries.agility.obstacles.firstWhere(
        (o) => o.name == 'Rope Swing',
      );
      final built = CourseInvestment(0, [filler, monkeyBars]).apply(fresh);
      final ropeOnly = CourseInvestment(0, [filler]).apply(fresh);
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final logs = testRegistries.firemakingAction('Burn Normal Logs');
      expect(RateKey(built, tree), RateKey(ropeOnly, tree));
      expect(RateKey(built, logs), isNot(RateKey(ropeOnly, logs)));
    });

    test('investments that keep the key keep the rates', () {
      // The key drops what can't touch the action's skill. If the filter
      // missed something, two states with one key would act differently.
      final obstacles = testRegistries.agility.obstacles;
      final fillers = <AgilityObstacle>[];
      final courses = <(GlobalState, GlobalState)>[];
      while (obstacles.any((o) => o.category == fillers.length)) {
        final before = fillers.isEmpty
            ? fresh
            : CourseInvestment(0, [...fillers]).apply(fresh);
        final slot = obstacles.where((o) => o.category == fillers.length);
        for (final obstacle in slot) {
          final after = CourseInvestment(0, [
            ...fillers,
            obstacle,
          ]).apply(fresh);
          courses.add((before, after));
        }
        fillers.add(slot.first);
      }
      final constellations = [
        for (final constellation in testRegistries.astrology.actions)
          for (final type in AstrologyModifierType.values)
            for (var i = 0; i < constellation.modifiersOf(type).length; i++)
              (
                fresh,
                AstrologyInvestment(constellation, type, i, 1).apply(fresh),
              ),
      ];
      // Agility keys the whole course, and its rates come from it.
      final actions = [
        for (final skill in Skill.values)
          if (skill != Skill.agility)
            ...testRegistries.actionsForSkill(skill).whereType<SkillAction>(),
      ];
      (double, double, double, int) rates(GlobalState s, SkillAction action) {
        final modifiers = s.skillModifiers(action);
        return (
          s.meanDurationWithModifiers(action).toDouble(),
          xpPerAction(s, action, modifiers).xp,
          action.expectedPrimaryMultiplier(modifiers),
          s.masteryXpPerAction(action).round(),
        );
      }

      var kept = 0;
      for (final (before, after) in [...courses, ...constellations]) {
        for (final action in actions) {
          if (RateKey(before, action) != RateKey(after, action)) continue;
          kept++;
          expect(
            rates(after, action),
            rates(before, action),
            reason: action.name,
          );
        }
      }
      expect(kept, greaterThan(1000));
    });

    test('a purchase for another skill keeps the key (#788)', () {
      final shrimp = testRegistries.fishingAction('Raw Shrimp');
      final axe = fresh.copyWith(
        shop: ShopState(
          purchaseCounts: {const MelvorId('melvorD:Iron_Axe'): 1},
        ),
      );
      expect(RateKey(axe, shrimp), RateKey(fresh, shrimp));
    });
  });

  group('advanceUntil', () {
    test('earns the faster rates a long stretch grows into', () {
      final man = testRegistries.thievingAction('Man');
      final start = fresh.startActionDeterministic(man);
      final wait = WaitForSkillXp(Skill.thieving, startXpForLevel(15));
      final frozen = wait.estimateTicks(start, estimateRates(start));
      final integrated = advanceUntil(start, wait)!;
      expect(integrated.ticks, lessThan(frozen));
      expect(wait.isSatisfied(integrated.state), isTrue);
    });

    test('returns null when the wait is unreachable', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final start = fresh.startActionDeterministic(tree);
      expect(
        advanceUntil(start, const WaitForSkillXp(Skill.fishing, 1000)),
        isNull,
      );
    });
  });

  test('credits wait ignores the value of items the policy keeps', () {
    final tree = testRegistries.woodcuttingAction('Normal Tree');
    final start = fresh.startActionDeterministic(tree);
    final rates = estimateRates(start);
    const logs = MelvorId('melvorD:Normal_Logs');
    const sellAll = WaitForEffectiveCredits(100, sellPolicy: SellAllPolicy());
    final keepLogs = WaitForEffectiveCredits(
      100,
      sellPolicy: SellExceptPolicy({logs}),
    );
    expect(
      keepLogs.estimateTicks(start, rates),
      greaterThan(sellAll.estimateTicks(start, rates)),
    );
  });
}

final Matcher gt0 = greaterThan(0);
