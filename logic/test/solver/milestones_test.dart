import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/solver/analysis/planned_action.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/strategy/controller.dart';
import 'package:logic/src/solver/strategy/investments.dart';
import 'package:logic/src/solver/strategy/milestones.dart';
import 'package:logic/src/solver/strategy/projection.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  late GlobalState fresh;

  setUpAll(() async {
    await loadTestRegistries();
    fresh = GlobalState.empty(testRegistries);
  });

  const goal = MultiSkillGoal([
    ReachSkillLevelGoal(Skill.woodcutting, 15),
    ReachSkillLevelGoal(Skill.fishing, 15),
  ]);
  const fishFirst = ReachSkillLevelGoal(Skill.fishing, 15);

  group('projectGoal with milestones', () {
    test('trains only toward the milestone until it is reached', () {
      final projection = projectGoal(fresh, goal, milestones: [fishFirst])!;
      final reached = projection.stages.indexWhere(
        (s) => s.end is MilestoneReached,
      );
      expect(reached, greaterThanOrEqualTo(0));
      for (final stage in projection.stages.take(reached + 1)) {
        expect(stage.shares.keys.map((a) => a.skill).toSet(), {Skill.fishing});
      }
      expect(projection.stages.last.end, isA<GoalReached>());
      expect(
        projection.stages.skip(reached + 1).expand((s) => s.shares.keys),
        everyElement(
          isA<PlannedAction>().having(
            (a) => a.skill,
            'skill',
            isNot(Skill.fishing),
          ),
        ),
      );
    });

    test('a milestone already reached changes nothing', () {
      final joint = projectGoal(fresh, goal)!;
      final ordered = projectGoal(
        fresh,
        goal,
        milestones: const [ReachSkillLevelGoal(Skill.fishing, 1)],
      )!;
      expect(ordered.ticks, joint.ticks);
    });
  });

  test('activeGoal is the first milestone not yet reached', () {
    const done = ReachSkillLevelGoal(Skill.woodcutting, 1);
    expect(activeGoal(fresh, goal, const [done, fishFirst]), fishFirst);
    expect(activeGoal(fresh, goal, const [done]), goal);
  });

  test('the controller reaches the milestone before the rest', () {
    final plan = planInvestments(fresh, goal, milestones: [fishFirst])!;
    expect(plan.milestones, [fishFirst]);
    final fishTicks = plan.projection.stages
        .takeWhile((s) => s.end is! MilestoneReached)
        .fold<double>(0, (t, s) => t + s.ticks);
    // Halfway to the milestone, nothing but Fishing has trained.
    final partway = runStrategy(
      fresh,
      goal,
      random: Random(1),
      given: plan,
      maxTicks: fishTicks ~/ 2,
    );
    expect(partway.state.skillState(Skill.fishing).xp, greaterThan(0));
    expect(partway.state.skillState(Skill.woodcutting).xp, 0);
    final run = runStrategy(fresh, goal, random: Random(1), given: plan);
    expect(run.goalReached, isTrue);
  });

  group('milestoneOptions', () {
    test('each skill to half and all of its target, and each left last', () {
      final options = milestoneOptions(goal).map((g) => g.describe());
      expect(options, [
        'Reach Woodcutting level 7',
        'Reach Fishing level 7',
        'Reach Woodcutting level 15',
        'Reach Fishing level 15',
        'Reach Fishing 15',
        'Reach Woodcutting 15',
      ]);
    });

    test('a one-skill goal has no order to choose', () {
      expect(
        milestoneOptions(const ReachSkillLevelGoal(Skill.woodcutting, 50)),
        isEmpty,
      );
    });
  });

  group('searchMilestones', () {
    test('keeps no milestone when none beats the joint plan', () {
      final search = searchMilestones(fresh, goal, options: [fishFirst]);
      // Two independent gathering skills: the order changes nothing but
      // when each tool is bought, and never by the 1% it must win by.
      expect(search.best.milestones, isEmpty);
      expect(search.best.ticks, search.baselineTicks);
      expect(search.scored.single.milestones, [fishFirst]);
      expect(search.scored.single.ticks, isNotNull);
    });

    test('takes a milestone that wins by more than minGain', () {
      final search = searchMilestones(
        fresh,
        goal,
        options: [fishFirst],
        minGain: -1, // Any order wins.
        maxMilestones: 2,
      );
      expect(search.best.milestones, [fishFirst]);
      // The second step had nothing left to try.
      expect(search.scored, hasLength(1));
    });
  });

  test('isImplied: an earlier milestone at or above every target', () {
    const fish10 = ReachSkillLevelGoal(Skill.fishing, 10);
    expect(isImplied(fish10, [fishFirst]), isTrue);
    expect(isImplied(fishFirst, [fish10]), isFalse);
    expect(isImplied(goal, [fishFirst]), isFalse);
    expect(
      isImplied(goal, [
        fishFirst,
        const ReachSkillLevelGoal(Skill.woodcutting, 20),
      ]),
      isTrue,
    );
  });

  test('planWithMilestones never projects later than the joint plan', () {
    final result = planWithMilestones(fresh, goal)!;
    expect(
      result.plan.projection.ticks,
      lessThanOrEqualTo(result.joint.projection.ticks),
    );
    // No order wins here, so the plan is the joint one.
    expect(result.plan.milestones, isEmpty);
    expect(result.search.scored, isNotEmpty);
  });
}
