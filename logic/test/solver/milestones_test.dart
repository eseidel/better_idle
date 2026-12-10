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
        localSearch: false,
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

  group('neighborOrders', () {
    const wc = ReachSkillLevelGoal(Skill.woodcutting, 15);
    const fish7 = ReachSkillLevelGoal(Skill.fishing, 7);

    test('swaps each neighboring pair and drops each milestone', () {
      String describe(List<Goal> order) =>
          order.map((m) => m.describe()).join(', ');
      expect(neighborOrders(const [wc, fishFirst]).map(describe), [
        describe(const [fishFirst, wc]),
        describe(const [fishFirst]),
        describe(const [wc]),
      ]);
    });

    test('leaves out an order with a milestone already reached', () {
      // Fishing 15 before Fishing 7 makes the 7 a no-op.
      final orders = neighborOrders(const [fish7, fishFirst]);
      expect(orders, isNot(contains(equals(const [fishFirst, fish7]))));
      expect(orders, hasLength(2));
    });
  });

  test('searchMilestones scores the neighbors of the order it built', () {
    final search = searchMilestones(
      fresh,
      goal,
      options: [fishFirst],
      minGain: -1, // Any order wins, so the greedy step takes Fishing 15.
    );
    // Dropping it is its one neighbor, and the local search scores it.
    expect(
      search.scored.map((o) => o.milestones),
      containsAll([
        [fishFirst],
        <Goal>[],
      ]),
    );
  });

  test('topOrders: distinct orders with milestones, soonest first', () {
    const wc = ReachSkillLevelGoal(Skill.woodcutting, 15);
    const search = MilestoneSearch(
      baselineTicks: 100,
      best: ScoredOrder([fishFirst], 80),
      scored: [
        ScoredOrder([wc], 90),
        ScoredOrder([fishFirst], 80),
        ScoredOrder([], 100),
        ScoredOrder([wc, fishFirst], null),
        ScoredOrder([fishFirst], 80),
      ],
    );
    expect(topOrders(search, 5).map((o) => o.ticks), [80, 90]);
    expect(topOrders(search, 1).single.milestones, [fishFirst]);
  });

  test('planWithMilestones with rescore keeps the fastest run', () {
    final result = planWithMilestones(
      fresh,
      goal,
      rescore: 2,
      maxMilestones: 1,
    )!;
    expect(result.trialRuns.first.label, 'joint');
    expect(result.trialRuns, hasLength(greaterThan(1)));
    final fastest = result.trialRuns
        .where((r) => r.run.goalReached)
        .map((r) => r.run.ticks)
        .reduce(min);
    final chosen = result.trialRuns.firstWhere(
      (r) => identical(r.plan, result.plan),
    );
    expect(chosen.run.ticks, fastest);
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
