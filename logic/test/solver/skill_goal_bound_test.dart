import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/solver/analysis/skill_goal_bound.dart';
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

  SkillGoalBound boundFor(Map<Skill, int> targets) => SkillGoalBound(
    testRegistries,
    [for (final e in targets.entries) ReachSkillLevelGoal(e.key, e.value)],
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
        boundFor(targets).ticks(fresh),
        lessThanOrEqualTo(run.totalTicks),
        reason: '$targets',
      );
    }
  });

  test('counts rates of actions unlocked before the target', () {
    // Woodcutting 50 can use Teak (35); its rate must beat Normal Trees'.
    final low = boundFor({Skill.woodcutting: 2});
    final high = boundFor({Skill.woodcutting: 50});
    expect(
      high.bestRates[Skill.woodcutting],
      greaterThan(low.bestRates[Skill.woodcutting]!),
    );
  });

  test('is zero once the goal is met and shrinks as XP is earned', () {
    final bound = boundFor({Skill.woodcutting: 10});
    final start = bound.ticks(fresh);
    final halfway = fresh.copyWith(
      skillStates: {
        ...fresh.skillStates,
        Skill.woodcutting: fresh
            .skillState(Skill.woodcutting)
            .copyWith(xp: startXpForLevel(10) ~/ 2),
      },
    );
    expect(bound.ticks(halfway), lessThan(start));
    final done = fresh.copyWith(
      skillStates: {
        ...fresh.skillStates,
        Skill.woodcutting: fresh
            .skillState(Skill.woodcutting)
            .copyWith(xp: startXpForLevel(10)),
      },
    );
    expect(bound.ticks(done), 0);
  });

  test('sums independent skills', () {
    final wc = boundFor({Skill.woodcutting: 20}).ticks(fresh);
    final fish = boundFor({Skill.fishing: 20}).ticks(fresh);
    final both = boundFor({Skill.woodcutting: 20, Skill.fishing: 20});
    expect(both.overlap, closeTo(1, 1e-9));
    expect(both.ticks(fresh), closeTo(wc + fish, 2));
  });

  test('does not double-count time that trains two goal skills', () {
    // Burning logs needs cutting them, which also trains Woodcutting.
    final wc = boundFor({Skill.woodcutting: 30}).ticks(fresh);
    final fm = boundFor({Skill.firemaking: 30}).ticks(fresh);
    final both = boundFor({Skill.woodcutting: 30, Skill.firemaking: 30});
    expect(both.overlap, greaterThan(1));
    expect(both.ticks(fresh), lessThan(wc + fm));
    expect(both.ticks(fresh), greaterThanOrEqualTo(max(wc, fm)));
  });
}
