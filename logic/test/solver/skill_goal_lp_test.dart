import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/solver/analysis/skill_goal_lp.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/core/solver.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  late GlobalState fresh;

  setUpAll(() async {
    await loadTestRegistries();
    fresh = GlobalState.empty(testRegistries);
  });

  SkillGoalLp lpFor(Map<Skill, int> targets) => SkillGoalLp(testRegistries, [
    for (final e in targets.entries) ReachSkillLevelGoal(e.key, e.value),
  ]);

  int ticksFor(Map<Skill, int> targets, [GlobalState? state]) =>
      lpFor(targets).solve(state ?? fresh)!.ticks;

  GlobalState withXp(Skill skill, int xp) => fresh.copyWith(
    skillStates: {
      ...fresh.skillStates,
      skill: fresh.skillState(skill).copyWith(xp: xp),
    },
  );

  test('never exceeds what execution actually takes', () {
    for (final targets in [
      {Skill.woodcutting: 30},
      {Skill.firemaking: 30},
      {Skill.woodcutting: 20, Skill.firemaking: 20},
    ]) {
      final goal = MultiSkillGoal.fromMap(targets);
      final run = solveWithReplanning(fresh, goal, random: Random(1));
      expect(run.goalReached, isTrue, reason: '$targets');
      expect(
        ticksFor(targets),
        lessThanOrEqualTo(run.totalTicks),
        reason: '$targets',
      );
    }
  });

  test('uses actions unlocked before the target', () {
    // Woodcutting 50 can use Teak (35), which beats Normal Trees.
    final solution = lpFor({Skill.woodcutting: 50}).solve(fresh)!;
    expect(
      solution.ticksByAction.keys.map((a) => a.name),
      contains('Teak Tree'),
    );
    expect(
      lpFor({Skill.woodcutting: 2}).actions.map((a) => a.name),
      isNot(contains('Teak Tree')),
    );
  });

  test('is zero once the goal is met and shrinks as XP is earned', () {
    final start = ticksFor({Skill.woodcutting: 10});
    final halfway = withXp(Skill.woodcutting, startXpForLevel(10) ~/ 2);
    expect(ticksFor({Skill.woodcutting: 10}, halfway), lessThan(start));
    final done = withXp(Skill.woodcutting, startXpForLevel(10));
    final solution = lpFor({Skill.woodcutting: 10}).solve(done)!;
    expect(solution.ticks, 0);
    expect(solution.ticksByAction, isEmpty);
  });

  test('sums independent skills', () {
    final wc = ticksFor({Skill.woodcutting: 20});
    final fish = ticksFor({Skill.fishing: 20});
    final both = ticksFor({Skill.woodcutting: 20, Skill.fishing: 20});
    expect(both, closeTo(wc + fish, 2));
  });

  test('does not double-count time that trains two goal skills', () {
    // Burning logs needs cutting them, which also trains Woodcutting.
    final wc = ticksFor({Skill.woodcutting: 30});
    final fm = ticksFor({Skill.firemaking: 30});
    final both = ticksFor({Skill.woodcutting: 30, Skill.firemaking: 30});
    expect(both, lessThan(wc + fm));
    expect(both, greaterThanOrEqualTo(max(wc, fm)));
  });

  test('makes consumers pay for their inputs', () {
    // Firemaking alone must also spend time cutting the logs it burns.
    final solution = lpFor({Skill.firemaking: 30}).solve(fresh)!;
    final skills = solution.ticksByAction.keys.map((a) => a.skill).toSet();
    expect(skills, containsAll([Skill.firemaking, Skill.woodcutting]));
  });

  test('banked inputs lower the bound', () {
    final logs = testItems.byName('Oak Logs');
    final banked = fresh.copyWith(
      inventory: fresh.inventory.adding(ItemStack(logs, count: 500)),
    );
    expect(
      ticksFor({Skill.firemaking: 30}, banked),
      lessThan(ticksFor({Skill.firemaking: 30})),
    );
  });

  test('prices XP: ticks per XP is positive for an unfinished skill', () {
    final solution = lpFor({Skill.woodcutting: 20}).solve(fresh)!;
    expect(solution.ticksPerXp[Skill.woodcutting], greaterThan(0));
  });

  test('is null when an input has no producer', () {
    // Herblore's first potion needs a herb that only drops (Thieving,
    // combat, Farming), which the LP's producers don't cover.
    expect(lpFor({Skill.herblore: 20}).solve(fresh), isNull);
  });

  test('forGoal covers skill goals, not GP goals', () {
    expect(
      SkillGoalLp.forGoal(
        testRegistries,
        const ReachSkillLevelGoal(Skill.woodcutting, 10),
      ),
      isNotNull,
    );
    expect(
      SkillGoalLp.forGoal(testRegistries, const ReachGpGoal(1000)),
      isNull,
    );
  });
}
