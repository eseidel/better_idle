/// Tests for closed-loop plan execution: stopping at the first boundary that
/// invalidates the plan, capping stuck waits, and reporting planned ticks
/// from the plan.
library;

import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/solver/analysis/replan_boundary.dart';
import 'package:logic/src/solver/analysis/wait_for.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/core/solver.dart';
import 'package:logic/src/solver/execution/execute_plan.dart';
import 'package:logic/src/solver/execution/plan.dart';
import 'package:logic/src/solver/interactions/interaction.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  setUpAll(() async {
    await loadTestRegistries();
  });

  group('stuckWindowFor', () {
    test('is three times the planned ticks', () {
      expect(stuckWindowFor(10000), 30000);
    });

    test('never drops below the minimum', () {
      expect(stuckWindowFor(0), minStuckWindowTicks);
      expect(stuckWindowFor(800), minStuckWindowTicks);
    });

    test('never exceeds the default', () {
      expect(stuckWindowFor(1000000), defaultStuckWindowTicks);
    });
  });

  group('WaitStep', () {
    test('stops at once when its expected action is missing inputs', () {
      final burnOak = testRegistries.firemakingAction('Burn Oak Logs');
      final state = GlobalState.empty(testRegistries);
      final step = WaitStep(
        800,
        WaitForInputsDepleted(burnOak.id),
        expectedAction: burnOak.id,
      );

      final result = step.apply(state, random: Random(1));

      expect(result.ticksElapsed, 0);
      expect(result.boundary, isA<InputsDepleted>());
      final boundary = result.boundary! as InputsDepleted;
      expect(boundary.actionId, burnOak.id);
      expect(boundary.missingItemId, burnOak.inputs.keys.first);
    });

    test('gives up on a wait that makes no progress within its window', () {
      final chop = testRegistries.woodcuttingAction('Normal Tree');
      final state = GlobalState.empty(
        testRegistries,
      ).startAction(chop, random: Random(1));
      // Fishing XP never moves while woodcutting.
      final step = WaitStep(
        100,
        WaitForSkillXp(Skill.fishing, startXpForLevel(2)),
      );

      final result = step.apply(state, random: Random(1));

      expect(result.boundary, isA<NoProgressPossible>());
      expect(result.ticksElapsed, lessThanOrEqualTo(minStuckWindowTicks));
    });
  });

  group('executePlan', () {
    Plan planWithFailingFirstStep() {
      final burnOak = testRegistries.firemakingAction('Burn Oak Logs');
      final chop = testRegistries.woodcuttingAction('Normal Tree');
      return Plan(
        steps: [
          WaitStep(
            800,
            WaitForInputsDepleted(burnOak.id),
            expectedAction: burnOak.id,
          ),
          InteractionStep(SwitchActivity(chop.id)),
          WaitStep(500, WaitForSkillXp(Skill.woodcutting, startXpForLevel(2))),
        ],
        totalTicks: 1300,
        interactionCount: 1,
      );
    }

    test('stops at the first replan boundary when asked', () {
      final state = GlobalState.empty(testRegistries);

      final result = executePlan(
        state,
        planWithFailingFirstStep(),
        random: Random(1),
        stopAtReplanBoundary: true,
      );

      expect(result.boundariesHit.single, isA<InputsDepleted>());
      expect(result.actualTicks, 0);
      // Planned ticks cover only the step that ran.
      expect(result.plannedTicks, 800);
      expect(result.finalState.currentActionId, isNull);
    });

    test('runs every step by default', () {
      final state = GlobalState.empty(testRegistries);

      final result = executePlan(
        state,
        planWithFailingFirstStep(),
        random: Random(1),
      );

      expect(result.plannedTicks, 1300);
      expect(result.actualTicks, greaterThan(0));
      expect(
        result.finalState.skillState(Skill.woodcutting).skillLevel,
        greaterThanOrEqualTo(2),
      );
    });
  });

  group('solveWithReplanning', () {
    test('reports planned ticks from the first plan, not execution', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 10);
      final planned = (solve(state, goal) as SolverSuccess).plan.totalTicks;

      final result = solveWithReplanning(state, goal, random: Random(42));

      expect(result.goalReached, isTrue);
      expect(result.initialPlanTicks, planned);
    });

    test('initialPlanTicks is null when no plan was found', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.herblore, 20);

      final result = solveWithReplanning(state, goal, random: Random(42));

      expect(result.goalReached, isFalse);
      expect(result.initialPlanTicks, isNull);
    });
  });
}
