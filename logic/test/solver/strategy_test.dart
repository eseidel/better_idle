import 'package:logic/logic.dart';
import 'package:logic/src/solver/analysis/stage_lp.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/strategy/investments.dart';
import 'package:logic/src/solver/strategy/projection.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  late GlobalState fresh;

  setUpAll(() async {
    await loadTestRegistries();
    fresh = GlobalState.empty(testRegistries);
  });

  ShopPurchase purchase(String name) =>
      testRegistries.shop.all.firstWhere((p) => p.name == name);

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

    test('is null when the goal needs something not unlocked', () {
      expect(
        projectGoal(fresh, const ReachSkillLevelGoal(Skill.herblore, 5)),
        isNull,
      );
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
}
