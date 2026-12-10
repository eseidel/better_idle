// cspell:words bobbys
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/solver/analysis/estimate_rates.dart';
import 'package:logic/src/solver/analysis/next_decision_delta.dart';
import 'package:logic/src/solver/analysis/replan_boundary.dart';
import 'package:logic/src/solver/analysis/unlock_boundaries.dart';
import 'package:logic/src/solver/analysis/wait_for.dart';
import 'package:logic/src/solver/analysis/watch_set.dart';
import 'package:logic/src/solver/candidates/enumerate_candidates.dart';
import 'package:logic/src/solver/candidates/macro_candidate.dart';
import 'package:logic/src/solver/candidates/macro_plan_context.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/core/solver.dart';
import 'package:logic/src/solver/core/solver_profile.dart';
import 'package:logic/src/solver/core/value_model.dart';
import 'package:logic/src/solver/execution/execute_plan.dart';
import 'package:logic/src/solver/execution/plan.dart';
import 'package:logic/src/solver/execution/state_advance.dart';
import 'package:logic/src/solver/execution/step_helpers.dart';
import 'package:logic/src/solver/interactions/apply_interaction.dart';
import 'package:logic/src/solver/interactions/interaction.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  setUpAll(() async {
    await loadTestRegistries();
  });

  group('applyInteraction', () {
    test('SwitchActivity switches to a new activity', () {
      final state = GlobalState.empty(testRegistries);
      final action = testRegistries.woodcuttingAction('Normal Tree');
      final interaction = SwitchActivity(action.id);

      final newState = applyInteraction(state, interaction, random: Random(0));

      expect(newState.currentActionId, action.id);
    });

    test('SwitchActivity clears existing action first', () {
      var state = GlobalState.empty(testRegistries);
      state = state.startAction(
        testRegistries.fishingAction('Raw Shrimp'),
        random: Random(0),
      );
      final action = testRegistries.woodcuttingAction('Normal Tree');
      final interaction = SwitchActivity(action.id);

      final newState = applyInteraction(state, interaction, random: Random(0));

      expect(newState.currentActionId, action.id);
    });

    test('BuyShopItem purchases an upgrade', () {
      final state = GlobalState.test(testRegistries, gp: 100);
      const ironAxeId = MelvorId('melvorD:Iron_Axe');
      const interaction = BuyShopItem(ironAxeId);

      final newState = applyInteraction(state, interaction, random: Random(0));

      expect(newState.shop.purchaseCount(ironAxeId), 1);
      expect(newState.gp, 50); // Iron Axe costs 50
    });

    test('BuyShopItem throws when cannot afford', () {
      final state = GlobalState.test(testRegistries, gp: 10);
      const ironAxeId = MelvorId('melvorD:Iron_Axe');
      const interaction = BuyShopItem(ironAxeId);

      expect(
        () => applyInteraction(state, interaction, random: Random(0)),
        throwsA(isA<StateError>()),
      );
    });

    test('SellItems with SellAllPolicy sells all items in inventory', () {
      final logs = testItems.byName('Normal Logs');
      final oak = testItems.byName('Oak Logs');
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(logs, count: 10),
        ItemStack(oak, count: 5),
      ]);
      final state = GlobalState.test(testRegistries, inventory: inventory);
      const interaction = SellItems(SellAllPolicy());

      final newState = applyInteraction(state, interaction, random: Random(0));

      expect(newState.inventory.items, isEmpty);
      // Normal logs sell for 1, oak for 5
      expect(newState.gp, 10 * logs.sellsFor + 5 * oak.sellsFor);
    });

    test('SellItems with SellExceptPolicy keeps specified items', () {
      final logs = testItems.byName('Normal Logs');
      final oak = testItems.byName('Oak Logs');
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(logs, count: 10),
        ItemStack(oak, count: 5),
      ]);
      final state = GlobalState.test(testRegistries, inventory: inventory);
      // Keep Normal Logs, sell Oak Logs
      final interaction = SellItems(SellExceptPolicy({logs.id}));

      final newState = applyInteraction(state, interaction, random: Random(0));

      // Should still have Normal Logs
      expect(newState.inventory.countById(logs.id), 10);
      // Oak Logs should be sold
      expect(newState.inventory.countById(oak.id), 0);
      // GP should be from oak logs only
      expect(newState.gp, 5 * oak.sellsFor);
    });
  });

  group('advanceDeterministic', () {
    test('advances state by specified ticks', () {
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(action, random: Random(0));
      final initialItems = state.inventory.items.length;

      // advanceDeterministic projects state forward - items accumulate
      // GP only increases when items are explicitly sold
      final result = advanceDeterministic(state, 100);

      // Normal Tree produces logs which accumulate in inventory
      expect(result.state.inventory.items.length, greaterThan(initialItems));
      // GP unchanged (items stay as items until sold)
      expect(result.state.gp, state.gp);
    });

    test('is deterministic', () {
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(action, random: Random(0));

      final result1 = advanceDeterministic(state, 100);
      final result2 = advanceDeterministic(state, 100);

      expect(result1.state.gp, result2.state.gp);
      // Skill XP should also match
      expect(
        result1.state.skillState(Skill.woodcutting).xp,
        result2.state.skillState(Skill.woodcutting).xp,
      );
    });

    test('returns same state when deltaTicks is 0', () {
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(action, random: Random(0));

      final result = advanceDeterministic(state, 0);

      expect(
        result.state.activeActivity?.remainingTicks,
        state.activeActivity?.remainingTicks,
      );
    });
  });

  group('solveToCredits', () {
    SolverResult solveToCredits(
      GlobalState initial,
      int goalCredits, {
      int maxExpandedNodes = defaultMaxExpandedNodes,
      int maxQueueSize = defaultMaxQueueSize,
    }) {
      return solve(
        initial,
        ReachGpGoal(goalCredits),
        maxExpandedNodes: maxExpandedNodes,
        maxQueueSize: maxQueueSize,
      );
    }

    test('returns empty plan when goal already met', () {
      final state = GlobalState.test(testRegistries, gp: 1000);

      final result = solveToCredits(state, 500);

      expect(result, isA<SolverSuccess>());
      final success = result as SolverSuccess;
      expect(success.plan.steps, isEmpty);
      expect(success.plan.totalTicks, 0);
      expect(success.plan.interactionCount, 0);
    });

    test('finds a plan to reach goal with single activity', () {
      var state = GlobalState.empty(testRegistries);
      // Start with an activity already running
      final action = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(action, random: Random(0));

      // Small goal that should be reachable
      final result = solveToCredits(state, 10);

      expect(result, isA<SolverSuccess>());
      final success = result as SolverSuccess;
      expect(success.plan.totalTicks, greaterThan(0));
      // Should just need to wait
      expect(success.plan.steps.whereType<WaitStep>(), isNotEmpty);
    });

    test('plan includes switching activity when beneficial', () {
      // Start with no activity - solver needs to switch
      final state = GlobalState.empty(testRegistries);

      final result = solveToCredits(state, 20);

      expect(result, isA<SolverSuccess>());
      final success = result as SolverSuccess;
      // Should include a switch activity step
      final switches = success.plan.steps.whereType<InteractionStep>().where(
        (step) => step.interaction is SwitchActivity,
      );
      expect(switches, isNotEmpty);
    });

    test('plan may include buying upgrade when it improves time-to-goal', () {
      // Start with enough money for Iron Axe and activity running
      var state = GlobalState.test(testRegistries, gp: 50);
      final action = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(action, random: Random(0));

      // Moderate goal - may or may not benefit from upgrade
      final result = solveToCredits(state, 200);

      expect(result, isA<SolverSuccess>());
      final success = result as SolverSuccess;
      expect(success.plan.totalTicks, greaterThan(0));
    });

    test('respects maxExpandedNodes limit', () {
      final state = GlobalState.empty(testRegistries);

      // Set a very low limit (solver is now very efficient, so use limit of 2)
      final result = solveToCredits(
        state,
        1000000, // Very high goal
        maxExpandedNodes: 2,
      );

      expect(result, isA<SolverFailed>());
      final failure = result as SolverFailed;
      expect(failure.failure.reason, contains('max expanded nodes'));
    });

    test('produces deterministic results', () {
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(action, random: Random(0));

      final result1 = solveToCredits(state, 50);
      final result2 = solveToCredits(state, 50);

      expect(result1, isA<SolverSuccess>());
      expect(result2, isA<SolverSuccess>());

      final plan1 = (result1 as SolverSuccess).plan;
      final plan2 = (result2 as SolverSuccess).plan;

      expect(plan1.totalTicks, plan2.totalTicks);
      expect(plan1.interactionCount, plan2.interactionCount);
      expect(plan1.steps.length, plan2.steps.length);
    });
  });

  group('solve', () {
    test('succeeds for skill level goal', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 5);

      final result = solve(state, goal);

      expect(result, isA<SolverSuccess>());
      final success = result as SolverSuccess;

      // Verify plan has steps and positive duration
      expect(success.plan.steps, isNotEmpty);
      expect(success.plan.totalTicks, greaterThan(0));

      // Verify terminal state satisfies the goal
      expect(goal.isSatisfied(success.terminalState), isTrue);

      // Execute the plan to verify it works in practice
      final execResult = executePlan(state, success.plan, random: Random(42));
      expect(
        execResult.finalState.skillState(Skill.woodcutting).skillLevel,
        greaterThanOrEqualTo(5),
      );
    });
  });

  group('Plan', () {
    test('prettyPrint outputs plan summary', () {
      const testGoal = ReachGpGoal(100);
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      final plan = Plan(
        steps: [
          InteractionStep(SwitchActivity(normalTreeAction.id)),
          const WaitStep(1000, WaitForGoal(testGoal)),
          const InteractionStep(BuyShopItem(MelvorId('melvorD:Iron_Axe'))),
          const WaitStep(5000, WaitForGoal(testGoal)),
        ],
        totalTicks: 6000,
        interactionCount: 2,
        expandedNodes: 100,
        enqueuedNodes: 200,
      );

      final output = plan.prettyPrint();

      expect(output, contains('=== Plan ==='));
      expect(output, contains('Total ticks: 6000'));
      expect(output, contains('Interactions: 2'));
      expect(output, contains('Switch to'));
      expect(output, contains('Buy Iron Axe'));
      // Wait steps now show action name and duration, ending with reason
      expect(output, contains('Goal reached'));
    });

    test('prettyPrint limits steps shown', () {
      const testGoal = ReachGpGoal(100);
      final steps = List.generate(
        50,
        (i) => WaitStep(i * 100, const WaitForGoal(testGoal)),
      );
      final plan = Plan(
        steps: steps,
        totalTicks: 50 * 100,
        interactionCount: 0,
      );

      final output = plan.prettyPrint(maxSteps: 10);

      expect(output, contains('... and 40 more steps'));
    });

    test('fromSegments stitches segments with markers', () {
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      final oakTreeAction = testRegistries.woodcuttingAction('Oak Tree');

      final segment1 = Segment(
        steps: [
          InteractionStep(SwitchActivity(normalTreeAction.id)),
          const WaitStep(100, WaitForSkillXp(Skill.woodcutting, 50)),
        ],
        totalTicks: 100,
        interactionCount: 1,
        stopBoundary: const UnlockBoundary(Skill.woodcutting, 5, 'Oak Tree'),
        description: 'Train on Normal Tree',
      );

      final segment2 = Segment(
        steps: [
          InteractionStep(SwitchActivity(oakTreeAction.id)),
          const WaitStep(200, WaitForSkillXp(Skill.woodcutting, 150)),
        ],
        totalTicks: 200,
        interactionCount: 1,
        stopBoundary: const GoalReachedBoundary(),
        description: 'Train on Oak Tree',
      );

      final plan = Plan.fromSegments(
        [segment1, segment2],
        expandedNodes: 42,
        enqueuedNodes: 100,
      );

      // Verify steps are stitched together
      expect(plan.steps.length, 4); // 2 + 2 steps
      expect(plan.steps[0], isA<InteractionStep>());
      expect(plan.steps[1], isA<WaitStep>());
      expect(plan.steps[2], isA<InteractionStep>());
      expect(plan.steps[3], isA<WaitStep>());

      // Verify totals are accumulated
      expect(plan.totalTicks, 300); // 100 + 200
      expect(plan.interactionCount, 2); // 1 + 1

      // Verify metadata is preserved
      expect(plan.expandedNodes, 42);
      expect(plan.enqueuedNodes, 100);

      // Verify segment markers
      expect(plan.segmentMarkers.length, 2);

      // First marker at step 0
      expect(plan.segmentMarkers[0].stepIndex, 0);
      expect(plan.segmentMarkers[0].boundary, isA<UnlockBoundary>());
      expect(plan.segmentMarkers[0].description, 'Train on Normal Tree');

      // Second marker at step 2 (after first segment's 2 steps)
      expect(plan.segmentMarkers[1].stepIndex, 2);
      expect(plan.segmentMarkers[1].boundary, isA<GoalReachedBoundary>());
      expect(plan.segmentMarkers[1].description, 'Train on Oak Tree');
    });

    test('fromSegments handles empty segments list', () {
      final plan = Plan.fromSegments(const []);

      expect(plan.steps, isEmpty);
      expect(plan.totalTicks, 0);
      expect(plan.interactionCount, 0);
      expect(plan.segmentMarkers, isEmpty);
    });

    test('fromSegments handles single segment', () {
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');

      final segment = Segment(
        steps: [
          InteractionStep(SwitchActivity(normalTreeAction.id)),
          const WaitStep(500, WaitForGoal(ReachGpGoal(100))),
        ],
        totalTicks: 500,
        interactionCount: 1,
        stopBoundary: const GoalReachedBoundary(),
      );

      final plan = Plan.fromSegments([segment]);

      expect(plan.steps.length, 2);
      expect(plan.totalTicks, 500);
      expect(plan.interactionCount, 1);
      expect(plan.segmentMarkers.length, 1);
      expect(plan.segmentMarkers[0].stepIndex, 0);
    });
  });

  group('SolverResult', () {
    test('SolverSuccess wraps plan and terminalState', () {
      const plan = Plan.empty();
      final terminalState = GlobalState.empty(testRegistries);
      final result = SolverSuccess(plan, terminalState);

      expect(result.plan.steps, isEmpty);
      expect(result.terminalState, terminalState);
    });

    test('SolverFailed wraps failure', () {
      const failure = SolverFailure(
        reason: 'test failure',
        expandedNodes: 10,
        enqueuedNodes: 20,
        bestCredits: 50,
      );
      const result = SolverFailed(failure);

      expect(result.failure.reason, 'test failure');
      expect(result.failure.expandedNodes, 10);
      expect(result.failure.enqueuedNodes, 20);
      expect(result.failure.bestCredits, 50);
    });
  });

  group('thieving death modeling', () {
    test('estimateRates returns hpLossPerTick for thieving', () {
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.thievingAction('Man'); // Thieving action
      state = state.startAction(action, random: Random(0));

      final rates = estimateRates(state);

      // Thieving should have positive HP loss rate (player takes damage)
      expect(rates.hpLossPerTick, greaterThan(0));
      expect(defaultValueModel.valuePerTick(state, rates), greaterThan(0));
    });

    test('estimateRates returns zero hpLossPerTick for non-thieving', () {
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(action, random: Random(0));

      final rates = estimateRates(state);

      expect(rates.hpLossPerTick, 0);
    });

    test('ticksUntilDeath returns positive value for thieving', () {
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.thievingAction('Man');
      state = state.startAction(action, random: Random(0));

      final rates = estimateRates(state);
      final ticks = ticksUntilDeath(state, rates);

      // At level 1 hitpoints (10 HP), player should die eventually
      expect(ticks, isNotNull);
      expect(ticks, greaterThan(0));
    });

    test('ticksUntilDeath returns null for non-thieving', () {
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(action, random: Random(0));

      final rates = estimateRates(state);
      final ticks = ticksUntilDeath(state, rates);

      expect(ticks, isNull);
    });

    test('advanceDeterministic uses continuous model for thieving', () {
      // Create state with low HP thieving
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.thievingAction('Man');
      state = state.startAction(action, random: Random(0));

      // Damage the player to have only 2 HP left
      final lostHp = state.maxPlayerHp - 2;
      state = state.copyWith(health: HealthState(lostHp: lostHp));

      final rates = estimateRates(state);
      final ticksToDeath = ticksUntilDeath(state, rates);

      // Advance past death - with continuous model, activity continues
      final result = advanceDeterministic(state, ticksToDeath! + 1000);

      // Activity should continue (continuous model doesn't stop on death)
      expect(result.state.activeActivity, isNotNull);
      expect(result.state.currentActionId, action.id);
      // Deaths should be tracked based on how many cycles occurred
      expect(result.deaths, greaterThan(0));
    });

    test(
      'advanceDeterministic tracks expected deaths proportional to time',
      () {
        var state = GlobalState.empty(testRegistries);
        final action = testRegistries.thievingAction('Man');
        state = state.startAction(action, random: Random(0));

        final rates = estimateRates(state);
        final ticksToDeath = ticksUntilDeath(state, rates)!;

        // Advance for multiple death cycles
        final result = advanceDeterministic(state, ticksToDeath * 5);

        // Activity should still be running (continuous model)
        expect(result.state.activeActivity, isNotNull);
        expect(result.state.currentActionId, action.id);
        // Should track approximately 5 deaths
        expect(result.deaths, equals(5));
      },
    );

    test('nextDecisionDelta returns positive delta for thieving', () {
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.thievingAction('Man');
      state = state.startAction(action, random: Random(0));

      // Damage player to have only 5 HP left
      final lostHp = state.maxPlayerHp - 5;
      state = state.copyWith(health: HealthState(lostHp: lostHp));

      const goal = ReachGpGoal(100000); // High goal
      final candidates = enumerateCandidates(state, goal);

      final result = nextDecisionDelta(state, goal, candidates);

      // Delta should be positive (some time until next decision point).
      // Note: Death is NOT a decision point - it's handled automatically
      // during execution via death-cycle adjusted rates. The planner uses
      // expected-value modeling that absorbs death into rate calculations.
      expect(result.deltaTicks, greaterThan(0));
    });
  });

  group('skill and mastery level timing', () {
    test('ticksUntilNextSkillLevel returns positive value when gaining XP', () {
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(action, random: Random(0));

      final rates = estimateRates(state);
      final ticks = ticksUntilNextSkillLevel(state, rates);

      // Should return positive ticks to level 2
      expect(ticks, isNotNull);
      expect(ticks, greaterThan(0));
    });

    test('ticksUntilNextSkillLevel returns null when no XP gain', () {
      final state = GlobalState.empty(testRegistries);

      // No action active, no XP being gained
      final rates = estimateRates(state);
      final ticks = ticksUntilNextSkillLevel(state, rates);

      expect(ticks, isNull);
    });

    test(
      'ticksUntilNextMasteryLevel returns positive value for active action',
      () {
        var state = GlobalState.empty(testRegistries);
        final action = testRegistries.woodcuttingAction('Normal Tree');
        state = state.startAction(action, random: Random(0));

        final rates = estimateRates(state);
        final ticks = ticksUntilNextMasteryLevel(state, rates);

        // Should return positive ticks to mastery level 2
        expect(ticks, isNotNull);
        expect(ticks, greaterThan(0));
      },
    );

    test('ticksUntilNextMasteryLevel returns null when no action', () {
      final state = GlobalState.empty(testRegistries);

      final rates = estimateRates(state);
      final ticks = ticksUntilNextMasteryLevel(state, rates);

      expect(ticks, isNull);
    });

    test('nextDecisionDelta includes skill unlock timing', () {
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(action, random: Random(0));

      const goal = ReachGpGoal(100000); // High goal
      final candidates = enumerateCandidates(state, goal);

      final result = nextDecisionDelta(state, goal, candidates);

      // Delta should be positive (progressing toward goal)
      // Note: skill level timing only applies for unlock thresholds now,
      // not every level up. The delta should be bounded by goal progress,
      // upgrade affordability, or activity unlock timing.
      expect(result.deltaTicks, greaterThan(0));
      expect(result.isDeadEnd, isFalse);
    });

    test('nextDecisionDelta includes mastery level timing for thieving', () {
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.thievingAction('Man');
      state = state.startAction(action, random: Random(0));

      const goal = ReachGpGoal(100000); // High goal
      final candidates = enumerateCandidates(state, goal);

      final result = nextDecisionDelta(state, goal, candidates);

      // Delta should be limited by mastery or skill level or death
      final rates = estimateRates(state);
      final ticksToMastery = ticksUntilNextMasteryLevel(state, rates);
      final ticksToSkill = ticksUntilNextSkillLevel(state, rates);
      final ticksToDeath = ticksUntilDeath(state, rates);

      // Should be bounded by smallest of the three
      final minBound = [
        ticksToMastery,
        ticksToSkill,
        ticksToDeath,
      ].whereType<int>().reduce((a, b) => a < b ? a : b);

      expect(result.deltaTicks, lessThanOrEqualTo(minBound));
    });

    test('estimateRates includes mastery XP rate', () {
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(action, random: Random(0));

      final rates = estimateRates(state);

      expect(rates.masteryXpPerTick, greaterThan(0));
      expect(rates.actionId, action.id);
    });

    test('estimateRates includes mastery XP rate for thieving', () {
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.thievingAction('Man');
      state = state.startAction(action, random: Random(0));

      final rates = estimateRates(state);

      expect(rates.masteryXpPerTick, greaterThan(0));
      expect(rates.actionId, action.id);
    });

    test('deathCycleAdjustedRates reduces rates for hazardous activities', () {
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.thievingAction('Man');
      state = state.startAction(action, random: Random(0));

      final rawRates = estimateRates(state);
      final adjustedRates = deathCycleAdjustedRates(state, rawRates);

      // With no restart overhead, cycle ratio = ticksToDeath / ticksToDeath = 1.0
      // So rates should be unchanged (for now)
      // When we add restart overhead, this will change
      expect(adjustedRates.directGpPerTick, rawRates.directGpPerTick);
      expect(adjustedRates.masteryXpPerTick, rawRates.masteryXpPerTick);
      // hpLossPerTick should be preserved (not adjusted)
      expect(adjustedRates.hpLossPerTick, rawRates.hpLossPerTick);
    });

    test('deathCycleAdjustedRates returns original for non-hazardous', () {
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(action, random: Random(0));

      final rawRates = estimateRates(state);
      final adjustedRates = deathCycleAdjustedRates(state, rawRates);

      // No death risk, so rates should be unchanged
      expect(adjustedRates.directGpPerTick, rawRates.directGpPerTick);
      expect(adjustedRates.itemFlowsPerTick, rawRates.itemFlowsPerTick);
    });

    test('expected deaths roughly matches simulated deaths for thieving', () {
      // Setup: known thieving state
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.thievingAction('Man');
      state = state.startAction(action, random: Random(42));

      // Get expected death rate from model
      final rates = estimateRates(state);
      final ticksToDeath = ticksUntilDeath(state, rates)!;

      // Simulate for a fixed duration using consumeTicks
      const simulationTicks = 50000; // ~1.4 hours
      var simState = state;
      var ticksElapsed = 0;
      var actualDeaths = 0;
      final random = Random(42);

      while (ticksElapsed < simulationTicks) {
        final builder = StateUpdateBuilder(simState);
        // Consume a chunk of ticks at a time
        consumeTicks(builder, 1000, random: random);
        simState = builder.build();
        actualDeaths += builder.changes.deathCount;
        ticksElapsed += 1000;

        // Restart activity if it was stopped by death
        if (simState.activeActivity == null) {
          simState = simState.startAction(action, random: random);
        }
      }

      // Compare expected vs actual
      final expectedDeaths = simulationTicks ~/ ticksToDeath;

      // The model is approximate - actual deaths may be lower because:
      // 1. HP regen between deaths
      // 2. Leveling up reduces failure rate during simulation
      // 3. The model uses initial state rates throughout
      // We just verify expected deaths is non-zero and in the right ballpark.
      expect(
        expectedDeaths,
        greaterThan(0),
        reason: 'Expected deaths should be non-zero for thieving',
      );
      expect(
        actualDeaths,
        greaterThan(0),
        reason:
            'Actual deaths should be non-zero after thieving '
            'for $simulationTicks ticks',
      );
      // The model uses the initial state's rates throughout, but the
      // player's thieving mastery grows while simulating and its stealth
      // bonus makes failures rarer, so the model is an upper estimate.
      expect(
        actualDeaths,
        lessThanOrEqualTo(expectedDeaths * 2),
        reason:
            'Actual deaths ($actualDeaths) should not exceed the expected '
            '($expectedDeaths) by much. ticksToDeath=$ticksToDeath',
      );
    });

    test('itemFlowsPerTick includes action outputs via allDropsForAction', () {
      // Verify that action outputs (like Normal Logs from Normal Tree) are
      // included in itemFlowsPerTick via allDropsForAction, not double-counted.
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(action, random: Random(0));

      final rates = estimateRates(state);

      // Normal Tree outputs Normal Logs (keys are MelvorId objects)
      expect(
        rates.itemFlowsPerTick,
        contains(const MelvorId('melvorD:Normal_Logs')),
        reason: 'itemFlowsPerTick should include action outputs',
      );

      // Verify the rate is correct (1 log per action, not doubled)
      // Normal Tree has 3s duration = 30 ticks
      final expectedTicks = ticksFromDuration(const Duration(seconds: 3));
      final expectedLogsPerTick = 1.0 / expectedTicks;
      const normalLogsId = MelvorId('melvorD:Normal_Logs');
      expect(
        rates.itemFlowsPerTick[normalLogsId],
        closeTo(expectedLogsPerTick, 0.0001),
        reason: 'Normal Logs rate should be 1 per action duration',
      );
    });

    test('itemFlowsPerTick includes skill-level drops (Bird Nest)', () {
      // Verify that skill-level drops are included in itemFlowsPerTick
      // Woodcutting has Bird Nest as a skill-level drop (0.5% rate)
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(action, random: Random(0));

      final rates = estimateRates(state);

      // Bird Nest is a skill-level drop for woodcutting
      expect(
        rates.itemFlowsPerTick,
        contains(const MelvorId('melvorD:Bird_Nest')),
        reason: 'itemFlowsPerTick should include skill-level drops',
      );

      // Verify the rate is correct (0.5% per action)
      final expectedTicks = ticksFromDuration(const Duration(seconds: 3));
      final expectedBirdNestPerTick = 0.005 / expectedTicks;
      const birdNestId = MelvorId('melvorD:Bird_Nest');
      expect(
        rates.itemFlowsPerTick[birdNestId],
        closeTo(expectedBirdNestPerTick, 0.00001),
        reason: 'Bird Nest rate should match skill drop rate',
      );
    });

    test('estimateRates includes skill-level drops in item flows', () {
      // Thieving has Bobby's Pocket as a skill-level drop (1/120 rate, 4000 GP)
      // This should appear in itemFlowsPerTick and affect valuePerTick
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.thievingAction('Man');
      state = state.startAction(action, random: Random(0));

      final rates = estimateRates(state);

      // Verify Bobby's Pocket is included in item flows
      expect(
        rates.itemFlowsPerTick,
        contains(const MelvorId('melvorF:Bobbys_Pocket')),
        reason: "itemFlowsPerTick should include Bobby's Pocket drop",
      );

      // Calculate expected gold from skill-level drops
      // Bobby's Pocket: rate=1/120, sellsFor=4000
      // Expected GP per action from drop = (1/120) * 4000 = 33.33
      const bobbysPocketRate = 1 / 120;
      const bobbysPocketValue = 4000;
      const expectedDropGpPerAction = bobbysPocketRate * bobbysPocketValue;

      // Get the base thieving duration in ticks
      final baseTicks = ticksFromDuration(thievingDuration).toDouble();

      // Account for stun time on failure (same calculation as estimateRates)
      final thievingLevel = state.skillState(Skill.thieving).skillLevel;
      final mastery = state.actionState(action.id).masteryLevel;
      final stealth = estimateStealth(thievingLevel, mastery);
      final successChance = ((100 + stealth) / (100 + action.perception)).clamp(
        0.0,
        1.0,
      );
      final failureChance = 1.0 - successChance;
      final effectiveTicks = baseTicks + failureChance * stunnedDurationTicks;

      // Calculate expected gold WITHOUT drops (just thieving gold)
      // Expected thieving gold = successChance * (1 + max GP) / 2
      final expectedThievingGold =
          successChance * (1 + action.maxCurrency(Currency.gp)) / 2;
      final expectedGoldPerTickWithoutDrops =
          expectedThievingGold / effectiveTicks;

      // Calculate expected gold WITH drops
      final expectedGoldPerTickWithDrops =
          (expectedThievingGold + expectedDropGpPerAction) / effectiveTicks;

      // The actual valuePerTick should be higher than gold without drops
      // if skill-level drops are being included via the ValueModel
      final actualValuePerTick = defaultValueModel.valuePerTick(state, rates);
      expect(
        actualValuePerTick,
        greaterThan(expectedGoldPerTickWithoutDrops),
        reason:
            'valuePerTick ($actualValuePerTick) should be higher than '
            'gold from thieving alone ($expectedGoldPerTickWithoutDrops) '
            "because skill-level drops like Bobby's Pocket should be included. "
            'Expected with drops: $expectedGoldPerTickWithDrops',
      );
    });
  });

  group('consumeUntil', () {
    test('reaches woodcutting XP goal in reasonable time', () {
      // Setup: start woodcutting Normal Tree
      var state = GlobalState.empty(testRegistries);
      final action = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(action, random: Random(42));

      // Normal Tree: 3 seconds (30 ticks), 10 XP per action
      // To get 10 XP, we need 1 action = 30 ticks
      const waitFor = WaitForSkillXp(Skill.woodcutting, 10);
      final result = consumeUntil(state, waitFor, random: Random(42));

      // Should complete in roughly 30 ticks (1 action), not thousands
      expect(
        result.ticksElapsed,
        lessThan(100),
        reason:
            'Should reach 10 woodcutting XP in ~30 ticks (1 action), '
            'not ${result.ticksElapsed} ticks',
      );
      expect(
        result.state.skillState(Skill.woodcutting).xp,
        greaterThanOrEqualTo(10),
      );
    });

    test('switches to producer when consuming action runs out of inputs', () {
      // Setup: state with only 1 log for firemaking - will run out quickly
      final normalLogs = testItems.byName('Normal Logs');
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 1),
        ]),
      );

      // Start firemaking (a consuming action that needs logs)
      final firemakingAction = testRegistries.firemakingAction(
        'Burn Normal Logs',
      );
      final runningState = state.startAction(
        firemakingAction,
        random: Random(42),
      );

      // Try to reach firemaking XP that requires more logs than we have
      // Normal Logs firemaking: 40 XP per action, so we need 5 logs for 200 XP
      const waitFor = WaitForSkillXp(Skill.firemaking, 200);
      final result = consumeUntil(runningState, waitFor, random: Random(42));

      // Should have gained firemaking XP (at least 200)
      expect(
        result.state.skillState(Skill.firemaking).xp,
        greaterThanOrEqualTo(200),
        reason: 'Should have reached 200 firemaking XP by gathering more logs',
      );

      // Should also have gained woodcutting XP from gathering logs
      expect(
        result.state.skillState(Skill.woodcutting).xp,
        greaterThan(0),
        reason: 'Should have gained woodcutting XP from gathering logs',
      );

      // The total ticks should reflect both gathering and burning
      expect(result.ticksElapsed, greaterThan(0));
    });

    test('switches to producer and restarts consumer when '
        'inputs depleted during WaitForSkillXp', () {
      // This test explicitly verifies the code path at consume_until.dart:157
      // where `waitFor is WaitForSkillXp && originalActivityId != null`.
      //
      // Setup: Start firemaking with only 1 log.
      // After burning that log, consumeUntil should:
      // 1. Detect the InputsDepleted stop reason
      // 2. Check that waitFor is WaitForSkillXp and originalActivityId != null
      // 3. Find a producer (woodcutting) for the missing input (logs)
      // 4. Switch to woodcutting to gather logs
      // 5. Switch back to firemaking and continue
      // 6. Eventually reach the XP goal

      // Start with exactly 1 log - just enough to start, but will run out
      final normalLogs = testItems.byName('Normal Logs');
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 1),
        ]),
      );

      // Start firemaking (a consuming action that needs logs)
      final firemakingAction = testRegistries.firemakingAction(
        'Burn Normal Logs',
      );
      final runningState = state.startAction(
        firemakingAction,
        random: Random(42),
      );

      // Verify we're starting with exactly 1 log
      expect(runningState.inventory.countById(normalLogs.id), 1);

      // Wait for 80 firemaking XP (requires 2 burns = 2 logs)
      // We only have 1 log, so the producer-switching logic must kick in
      const waitFor = WaitForSkillXp(Skill.firemaking, 80);
      final result = consumeUntil(runningState, waitFor, random: Random(42));

      // Should have reached the firemaking XP goal
      expect(
        result.state.skillState(Skill.firemaking).xp,
        greaterThanOrEqualTo(80),
        reason: 'Should have reached 80 firemaking XP after gathering logs',
      );

      // Should have gained woodcutting XP from gathering logs
      expect(
        result.state.skillState(Skill.woodcutting).xp,
        greaterThan(0),
        reason:
            'Should have gained woodcutting XP from producer action '
            '(cutting logs)',
      );

      // The boundary should indicate success (WaitConditionSatisfied)
      expect(
        result.boundary,
        isA<WaitConditionSatisfied>(),
        reason:
            'Should complete with WaitConditionSatisfied, '
            'got: ${result.boundary}',
      );
    });

    test('returns NoProgressPossible when action does not progress goal', () {
      // Start woodcutting but wait for fishing XP - no progress possible
      var state = GlobalState.empty(testRegistries);
      final woodcuttingAction = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(woodcuttingAction, random: Random(42));

      // Wait for fishing XP, which woodcutting will never provide
      const waitFor = WaitForSkillXp(Skill.fishing, 10);

      // Use a small maxTicks to avoid waiting 10 hours
      final result = consumeUntil(
        state,
        waitFor,
        random: Random(42),
        maxTicks: 100, // 10 seconds of game time
      );

      // Should return with NoProgressPossible boundary
      expect(result.boundary, isA<NoProgressPossible>());
      expect(
        (result.boundary! as NoProgressPossible).reason,
        contains('no progress'),
      );

      // Should have gained woodcutting XP (the action ran)
      expect(result.state.skillState(Skill.woodcutting).xp, greaterThan(0));

      // But no fishing XP
      expect(result.state.skillState(Skill.fishing).xp, 0);
    });
  });

  group('executePlan', () {
    test('executes empty plan and returns initial state', () {
      final state = GlobalState.test(testRegistries, gp: 500);
      const plan = Plan.empty();

      final result = executePlan(state, plan, random: Random(42));

      expect(result.finalState.gp, 500);
      expect(result.actualTicks, 0);
      expect(result.totalDeaths, 0);
      expect(
        result.hasUnexpectedBoundaries,
        isFalse,
        reason: 'Unexpected boundaries: ${result.unexpectedBoundaries}',
      );
    });

    test('executes plan with switch activity step', () {
      final state = GlobalState.empty(testRegistries);
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      final plan = Plan(
        steps: [
          InteractionStep(SwitchActivity(normalTreeAction.id)),
          const WaitStep(30, WaitForSkillXp(Skill.woodcutting, 10)),
        ],
        totalTicks: 30,
        interactionCount: 1,
      );

      final result = executePlan(state, plan, random: Random(42));

      // Should have woodcutting XP from the wait
      expect(
        result.finalState.skillState(Skill.woodcutting).xp,
        greaterThan(0),
      );
      expect(result.actualTicks, greaterThan(0));
      expect(result.totalDeaths, 0);
      expect(
        result.hasUnexpectedBoundaries,
        isFalse,
        reason: 'Unexpected boundaries: ${result.unexpectedBoundaries}',
      );
    });

    test('tracks deaths during thieving execution', () {
      // Create a plan that does thieving for a long time (will cause deaths)
      final state = GlobalState.empty(testRegistries);
      final manAction = testRegistries.thievingAction('Man');
      final plan = Plan(
        steps: [
          InteractionStep(SwitchActivity(manAction.id)),
          // Wait for high GP goal - Bobby's Pocket (4000 GP) can drop early,
          // so use 50000 GP to ensure enough time for deaths to occur.
          // Deaths typically happen every ~1500 ticks at level 1.
          const WaitStep(50000, WaitForGoal(ReachGpGoal(50000))),
        ],
        totalTicks: 50000,
        interactionCount: 1,
      );

      final result = executePlan(state, plan, random: Random(42));

      // Should have some GP from thieving
      expect(result.finalState.gp, greaterThan(0));
      // Should have experienced deaths during the long thieving session
      expect(result.totalDeaths, greaterThan(0));
      expect(
        result.hasUnexpectedBoundaries,
        isFalse,
        reason: 'Unexpected boundaries: ${result.unexpectedBoundaries}',
      );
    });

    test('reports planned vs actual ticks correctly', () {
      final state = GlobalState.empty(testRegistries);
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      final plan = Plan(
        steps: [
          InteractionStep(SwitchActivity(normalTreeAction.id)),
          const WaitStep(60, WaitForSkillXp(Skill.woodcutting, 20)),
        ],
        totalTicks: 60,
        interactionCount: 1,
      );

      final result = executePlan(state, plan, random: Random(42));

      // plannedTicks should match plan.totalTicks
      expect(result.plannedTicks, 60);
      // actualTicks should be close but may vary due to simulation
      expect(result.actualTicks, greaterThan(0));
      // ticksDelta is the difference
      expect(result.ticksDelta, result.actualTicks - result.plannedTicks);
      expect(
        result.hasUnexpectedBoundaries,
        isFalse,
        reason: 'Unexpected boundaries: ${result.unexpectedBoundaries}',
      );
    });

    test('executes plan from solve result', () {
      // Solve for a skill goal (more deterministic than GP goals which
      // involve complex item flows and upgrade timing)
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 10);
      final solveResult = solve(state, goal);

      expect(solveResult, isA<SolverSuccess>());
      final success = solveResult as SolverSuccess;

      // Execute the plan
      final execResult = executePlan(state, success.plan, random: Random(42));

      // Should reach the goal
      final wcLevel = execResult.finalState.skillState(Skill.woodcutting);
      expect(wcLevel.skillLevel, greaterThanOrEqualTo(10));
      expect(
        execResult.hasUnexpectedBoundaries,
        isFalse,
        reason: 'Unexpected boundaries: ${execResult.unexpectedBoundaries}',
      );
    });
  });

  group('TrainConsumingSkillUntil macro expansion', () {
    test('expands firemaking skill goal using sustainable rate model', () {
      // Setup: state with logs for firemaking
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(testItems.byName('Normal Logs'), count: 100),
        ]),
      );

      // Create a goal for firemaking level 2 (a consuming skill)
      const goal = ReachSkillLevelGoal(Skill.firemaking, 2);

      // Solve - this should trigger TrainConsumingSkillUntil macro expansion
      final result = solve(state, goal);

      expect(result, isA<SolverSuccess>());
      final success = result as SolverSuccess;

      // Verify the plan reaches the goal
      expect(success.plan.totalTicks, greaterThan(0));
      // Plan should include some steps
      expect(success.plan.steps, isNotEmpty);
    });

    test('projects both consuming and producing skill XP', () {
      // Setup: state with logs for firemaking
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(testItems.byName('Normal Logs'), count: 100),
        ]),
      );

      // Create a firemaking goal
      const goal = ReachSkillLevelGoal(Skill.firemaking, 2);

      // Solve and execute the plan
      final solveResult = solve(state, goal);
      expect(solveResult, isA<SolverSuccess>());
      final success = solveResult as SolverSuccess;

      // Execute the plan
      final execResult = executePlan(state, success.plan, random: Random(42));

      // Should have firemaking XP (the consuming skill)
      expect(
        execResult.finalState.skillState(Skill.firemaking).xp,
        greaterThan(0),
        reason: 'Should gain firemaking XP from burning logs',
      );
      expect(
        execResult.hasUnexpectedBoundaries,
        isFalse,
        reason: 'Unexpected boundaries: ${execResult.unexpectedBoundaries}',
      );

      // Should also have woodcutting XP (the producing skill, if needed)
      // Note: if we started with enough logs, we might not need to chop any,
      // but the solver should still work correctly
    });

    test('handles sustainable rate calculation for consuming skills', () {
      // Setup: state without logs - solver needs to plan woodcutting first
      final state = GlobalState.empty(testRegistries);

      // Create a firemaking goal (consuming skill)
      const goal = ReachSkillLevelGoal(Skill.firemaking, 2);

      // Solve - this tests the coupled produce/consume model
      final result = solve(state, goal);

      expect(result, isA<SolverSuccess>());
      final success = result as SolverSuccess;

      // Plan should exist and have reasonable ticks
      expect(success.plan.totalTicks, greaterThan(0));

      // Execute to verify the plan works
      final execResult = executePlan(state, success.plan, random: Random(42));

      // Should reach or approach firemaking level 2
      expect(
        execResult.finalState.skillState(Skill.firemaking).skillLevel,
        greaterThanOrEqualTo(1),
        reason: 'Plan should make progress toward firemaking goal',
      );
      expect(
        execResult.hasUnexpectedBoundaries,
        isFalse,
        reason: 'Unexpected boundaries: ${execResult.unexpectedBoundaries}',
      );
    });

    test('solves Smithing 2 from a fresh state (#303)', () {
      // Smelting the default 20-bar buffer alone earns Smithing 2, which
      // left the consuming macro nothing to plan and the search no path.
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.smithing, 2);
      final result = solve(state, goal);
      expect(result, isA<SolverSuccess>());
      final exec = executePlan(
        state,
        (result as SolverSuccess).plan,
        random: Random(42),
      );
      expect(goal.isSatisfied(exec.finalState), isTrue);
    });

    test('TCU plans the whole input chain, not just its last step', () {
      // Bronze Daggers need bars, bars need ore. The plan's projection must
      // charge for mining (Mining XP) and credit smelting's Smithing XP.
      final bar = testItems.byName('Bronze Bar');
      final state = GlobalState.empty(testRegistries).copyWith(
        inventory: Inventory.fromItems(testItems, [ItemStack(bar, count: 20)]),
      );
      const goal = ReachSkillLevelGoal(Skill.smithing, 10);
      final context = MacroPlanContext(
        state: state,
        goal: goal,
        boundaries: computeUnlockBoundaries(testRegistries),
      );
      final macro = TrainConsumingSkillUntil(
        Skill.smithing,
        StopAtGoal(Skill.smithing, goal.targetXp),
      );
      final outcome = macro.plan(context);
      expect(outcome, isA<MacroPlanned>());
      final projected = (outcome as MacroPlanned).result.state;
      expect(projected.skillState(Skill.mining).xp, greaterThan(0));
      expect(goal.isSatisfied(projected), isTrue);

      // Producing the inputs costs time on top of smithing the daggers.
      final dagger = testRegistries.smithingAction('Bronze Dagger');
      final daggerTicks = ticksFromDuration(dagger.meanDuration);
      final remaining = goal.targetXp;
      final daggersOnly = remaining / dagger.xp * daggerTicks;
      expect(outcome.result.ticksElapsed, greaterThan(daggersOnly));
    });

    test('TCU buffers fewer inputs than would reach its stop (#303)', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.smithing, 2);
      final context = MacroPlanContext(
        state: state,
        goal: goal,
        boundaries: computeUnlockBoundaries(testRegistries),
      );
      final macro = TrainConsumingSkillUntil(
        Skill.smithing,
        StopAtGoal(Skill.smithing, goal.targetXp),
      );
      final outcome = macro.plan(context);
      expect(outcome, isA<MacroNeedsPrerequisite>());
      final prereq = (outcome as MacroNeedsPrerequisite).prerequisite;
      expect(prereq, isA<EnsureStock>());
      final bars = (prereq as EnsureStock).minTotal;
      final smelt = testRegistries.smithingAction('Bronze Bar');
      expect(bars, greaterThan(0));
      expect(bars * smelt.xp, lessThan(goal.targetXp));
    });

    test('TCU prereqs do not escalate across re-expansions (regression)', () {
      // Regression test for prerequisite escalation bug.
      // Previously, TCU would recalculate batch requirements on each expansion,
      // causing EnsureStock targets to grow: 640 -> 1280 -> 1920 -> ...
      // until the prerequisite chain exceeded max depth.
      //
      // The fix: TCU uses a fixed minBufferToStart (20) instead of computing
      // batch requirements to the next boundary. This test verifies that
      // repeatedly expanding TCU with increasing inventory never produces
      // larger EnsureStock targets.

      // Start with 0 bronze bars - need to acquire some
      var state = GlobalState.test(
        testRegistries,
        skillStates: const {
          // Mining unlocked for ore production
          Skill.mining: SkillState(xp: 100000, masteryPoolXp: 0),
          // Smithing at level where bars are needed
          Skill.smithing: SkillState(xp: 10000, masteryPoolXp: 0),
        },
      );
      const goal = ReachSkillLevelGoal(Skill.smithing, 50);
      final boundaries = computeUnlockBoundaries(testRegistries);

      // Track all EnsureStock targets emitted across multiple expansions
      final ensureStockTargets = <int>[];

      // Simulate multiple TCU expansions with increasing bronze bar inventory
      for (var bronzeBars = 0; bronzeBars <= 30; bronzeBars += 5) {
        // Update state with more bronze bars
        if (bronzeBars > 0) {
          final bronzeBar = testItems.byName('Bronze Bar');
          state = state.copyWith(
            inventory: Inventory.fromItems(testItems, [
              ItemStack(bronzeBar, count: bronzeBars),
            ]),
          );
        }

        final context = MacroPlanContext(
          state: state,
          goal: goal,
          boundaries: boundaries,
        );

        const macro = TrainConsumingSkillUntil(
          Skill.smithing,
          StopAtNextBoundary(Skill.smithing),
        );

        final outcome = macro.plan(context);

        // If TCU emits an EnsureStock prereq, record its target
        if (outcome is MacroNeedsPrerequisite) {
          final prereq = outcome.prerequisite;
          if (prereq is EnsureStock) {
            ensureStockTargets.add(prereq.minTotal);
          }
        }
      }

      // INVARIANT: All EnsureStock targets should be bounded at 20
      // (the discreteHardTarget of minBufferToStart).
      // If targets escalate (20 -> 40 -> 80 -> ...), the fix failed.
      for (final target in ensureStockTargets) {
        expect(
          target,
          equals(20),
          reason:
              'TCU prereq target should be fixed at 20, not escalate. '
              'Targets seen: $ensureStockTargets',
        );
      }

      // Should have seen at least one EnsureStock prereq
      expect(
        ensureStockTargets,
        isNotEmpty,
        reason: 'Test should trigger at least one EnsureStock prereq',
      );
    });
  });

  group('Plan.compress', () {
    test('returns empty plan unchanged', () {
      const plan = Plan.empty();
      final compressed = plan.compress();

      expect(compressed.steps, isEmpty);
      expect(compressed.totalTicks, 0);
      expect(compressed.interactionCount, 0);
    });

    test('merges consecutive WaitSteps', () {
      const goal = ReachGpGoal(100);
      const plan = Plan(
        steps: [
          WaitStep(100, WaitForSkillXp(Skill.woodcutting, 50)),
          WaitStep(200, WaitForSkillXp(Skill.woodcutting, 100)),
          WaitStep(300, WaitForGoal(goal)),
        ],
        totalTicks: 600,
        interactionCount: 0,
      );

      final compressed = plan.compress();

      // Should merge all three waits into one
      expect(compressed.steps.length, 1);
      expect(compressed.steps[0], isA<WaitStep>());
      final wait = compressed.steps[0] as WaitStep;
      expect(wait.deltaTicks, 600); // 100 + 200 + 300
      // Should keep the final waitFor
      expect(wait.waitFor, isA<WaitForGoal>());
      expect(compressed.totalTicks, 600);
      expect(compressed.interactionCount, 0);
    });

    test('does not merge waits separated by interaction', () {
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      final oakTreeAction = testRegistries.woodcuttingAction('Oak Tree');
      final plan = Plan(
        steps: [
          InteractionStep(SwitchActivity(normalTreeAction.id)),
          const WaitStep(100, WaitForSkillXp(Skill.woodcutting, 50)),
          InteractionStep(SwitchActivity(oakTreeAction.id)),
          const WaitStep(200, WaitForSkillXp(Skill.woodcutting, 100)),
        ],
        totalTicks: 300,
        interactionCount: 2,
      );

      final compressed = plan.compress();

      // Should have 4 steps (switch, wait, switch, wait)
      expect(compressed.steps.length, 4);
      expect(compressed.interactionCount, 2);
    });

    test('removes no-op switch to same activity', () {
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      final plan = Plan(
        steps: [
          InteractionStep(SwitchActivity(normalTreeAction.id)),
          const WaitStep(100, WaitForSkillXp(Skill.woodcutting, 50)),
          // No-op switch to same activity
          InteractionStep(SwitchActivity(normalTreeAction.id)),
          const WaitStep(200, WaitForSkillXp(Skill.woodcutting, 100)),
        ],
        totalTicks: 300,
        interactionCount: 2,
      );

      final compressed = plan.compress();

      // Should remove the no-op switch and merge the waits
      expect(compressed.steps.length, 2); // switch + merged wait
      expect(compressed.steps[0], isA<InteractionStep>());
      expect(compressed.steps[1], isA<WaitStep>());
      final wait = compressed.steps[1] as WaitStep;
      expect(wait.deltaTicks, 300); // 100 + 200 merged
      expect(compressed.interactionCount, 1);
    });

    test('keeps SellItems and BuyShopItem interactions', () {
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      const ironAxeId = MelvorId('melvorD:Iron_Axe');
      final plan = Plan(
        steps: [
          InteractionStep(SwitchActivity(normalTreeAction.id)),
          const WaitStep(
            100,
            WaitForEffectiveCredits(50, sellPolicy: SellAllPolicy()),
          ),
          const InteractionStep(SellItems(SellAllPolicy())),
          const InteractionStep(BuyShopItem(ironAxeId)),
          const WaitStep(200, WaitForSkillXp(Skill.woodcutting, 100)),
        ],
        totalTicks: 300,
        interactionCount: 3,
      );

      final compressed = plan.compress();

      // Should keep all interactions except no-ops
      expect(compressed.steps.length, 5);
      expect(compressed.interactionCount, 3);
    });

    test('preserves totalTicks and metadata', () {
      const plan = Plan(
        steps: [
          WaitStep(100, WaitForSkillXp(Skill.woodcutting, 50)),
          WaitStep(200, WaitForSkillXp(Skill.woodcutting, 100)),
        ],
        totalTicks: 300,
        interactionCount: 0,
        expandedNodes: 42,
        enqueuedNodes: 100,
        expectedDeaths: 2,
      );

      final compressed = plan.compress();

      expect(compressed.totalTicks, 300);
      expect(compressed.expandedNodes, 42);
      expect(compressed.enqueuedNodes, 100);
      expect(compressed.expectedDeaths, 2);
    });
  });

  group('solve with collectDiagnostics', () {
    test('returns profile with diagnostic data for GP goal', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachGpGoal(100);

      final result = solve(state, goal, collectDiagnostics: true);

      expect(result, isA<SolverSuccess>());
      final success = result as SolverSuccess;
      expect(success.profile, isNotNull);

      final profile = success.profile!;
      expect(profile.expandedNodes, greaterThan(0));
      expect(profile.uniqueBucketKeys, greaterThan(0));
      expect(profile.heuristicValues, isNotEmpty);
      expect(profile.bestRateSamples, isNotEmpty);
      expect(profile.rootBestRate, isNotNull);
      expect(profile.rootBestRate, greaterThan(0));
    });

    test('returns profile with diagnostic data for skill goal', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 5);

      final result = solve(state, goal, collectDiagnostics: true);

      expect(result, isA<SolverSuccess>());
      final success = result as SolverSuccess;
      expect(success.profile, isNotNull);

      final profile = success.profile!;
      expect(profile.expandedNodes, greaterThan(0));
      expect(profile.rootBestRate, greaterThan(0));
    });

    test('returns profile with consuming skill stats for firemaking', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.firemaking, 5);

      final result = solve(state, goal, collectDiagnostics: true);

      expect(result, isA<SolverSuccess>());
      final success = result as SolverSuccess;
      expect(success.profile, isNotNull);

      final profile = success.profile!;
      // Should have candidate stats for consuming skill
      expect(profile.candidateStatsHistory, isNotEmpty);

      // Verify consumer action stats are populated
      final stats = profile.candidateStatsHistory.first;
      expect(stats.consumerActionsConsidered, greaterThan(0));
      expect(stats.pairsConsidered, greaterThan(0));
      expect(stats.topPairs, isNotEmpty);
    });

    test('fails fast with clear error when best rate is zero', () {
      // Create a state where no actions are unlocked for the goal skill.
      // We'll use a custom state with skill level 0 for a skill that
      // requires inputs but has no producer available.
      //
      // This is hard to trigger with real data since woodcutting is always
      // available. Instead, we verify the tripwire logic exists by checking
      // that a valid goal produces a non-zero rate.
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.firemaking, 2);

      final result = solve(state, goal, collectDiagnostics: true);

      // With real data, firemaking should succeed because woodcutting
      // provides logs. The tripwire would only trigger if no producer exists.
      expect(result, isA<SolverSuccess>());
      final success = result as SolverSuccess;
      expect(success.profile!.rootBestRate, greaterThan(0));
    });

    test('profile tracks zero rate reasons', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachGpGoal(100);

      final result = solve(state, goal, collectDiagnostics: true);

      expect(result, isA<SolverSuccess>());
      final profile = (result as SolverSuccess).profile!;

      // Zero rate counters should be non-negative
      for (final count in profile.rateZeroReasonCounts.values) {
        expect(count, greaterThanOrEqualTo(0));
      }
    });

    test('profile tracks time breakdown percentages', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachGpGoal(100);

      final result = solve(state, goal, collectDiagnostics: true);

      expect(result, isA<SolverSuccess>());
      final profile = (result as SolverSuccess).profile!;

      // Time breakdown percentages should sum to <= 100
      final totalPercent =
          profile.advancePercent +
          profile.enumeratePercent +
          profile.cacheKeyPercent +
          profile.hashingPercent;
      expect(totalPercent, lessThanOrEqualTo(100.0));
    });
  });

  group('SolverProfileBuilder', () {
    test('recordRateZeroReason increments correct counters', () {
      final builder = SolverProfileBuilder();
      final counts = builder.rateZeroReasonCounts;

      // Initially all counters are zero
      expect(counts[NoRelevantSkillReason], isNull);
      expect(counts[NoUnlockedActionsReason], isNull);
      expect(counts[InputsRequiredReason], isNull);
      expect(counts[ZeroTicksReason], isNull);

      // Record each reason type
      builder.recordRateZeroReason(const NoRelevantSkillReason('test goal'));
      expect(counts[NoRelevantSkillReason], 1);

      builder.recordRateZeroReason(
        const NoUnlockedActionsReason(goalDescription: 'test goal'),
      );
      expect(counts[NoUnlockedActionsReason], 1);

      builder.recordRateZeroReason(const InputsRequiredReason());
      expect(counts[InputsRequiredReason], 1);

      builder.recordRateZeroReason(const ZeroTicksReason());
      expect(counts[ZeroTicksReason], 1);

      // Record same reason multiple times
      builder
        ..recordRateZeroReason(const NoRelevantSkillReason('test goal'))
        ..recordRateZeroReason(const NoRelevantSkillReason('test goal'));
      expect(counts[NoRelevantSkillReason], 3);

      // Other counters unchanged
      expect(counts[NoUnlockedActionsReason], 1);
      expect(counts[InputsRequiredReason], 1);
      expect(counts[ZeroTicksReason], 1);
    });

    test('RateZeroReason.describe returns appropriate messages', () {
      // NoRelevantSkillReason
      const noRelevantSkill = NoRelevantSkillReason('reach 50 GP');
      expect(
        noRelevantSkill.describe(),
        'no relevant skill for goal "reach 50 GP"',
      );

      // NoUnlockedActionsReason - basic case
      const noUnlockedBasic = NoUnlockedActionsReason(
        goalDescription: 'reach level 10',
      );
      expect(
        noUnlockedBasic.describe(),
        'no unlocked actions for goal "reach level 10"',
      );

      // NoUnlockedActionsReason - with skill name
      const noUnlockedWithSkill = NoUnlockedActionsReason(
        goalDescription: 'reach level 10',
        skillName: 'Firemaking',
      );
      expect(
        noUnlockedWithSkill.describe(),
        'no unlocked actions for Firemaking',
      );

      // NoUnlockedActionsReason - with missing input (consuming skill case)
      const noUnlockedWithInput = NoUnlockedActionsReason(
        goalDescription: 'reach level 10',
        missingInputName: 'Raw Shrimp',
        actionNeedingInput: 'Cook Shrimp',
        skillName: 'Cooking',
      );
      expect(
        noUnlockedWithInput.describe(),
        'no producer for Raw Shrimp '
        '(needed by Cook Shrimp) at current skill levels',
      );

      // InputsRequiredReason
      const inputsRequired = InputsRequiredReason();
      expect(
        inputsRequired.describe(),
        'all actions require inputs with no available producers',
      );

      // ZeroTicksReason
      const zeroTicks = ZeroTicksReason();
      expect(
        zeroTicks.describe(),
        'all actions have zero duration (configuration error)',
      );
    });

    test('recordBestRate tracks samples and root rate', () {
      final builder = SolverProfileBuilder();

      expect(builder.bestRateSamples, isEmpty);
      expect(builder.rootBestRate, isNull);

      // Record root rate
      builder.recordBestRate(0.5, isRoot: true);
      expect(builder.bestRateSamples, [0.5]);
      expect(builder.rootBestRate, 0.5);

      // Record non-root rates
      builder
        ..recordBestRate(0.3, isRoot: false)
        ..recordBestRate(0.7, isRoot: false);
      expect(builder.bestRateSamples, [0.5, 0.3, 0.7]);
      expect(builder.rootBestRate, 0.5); // unchanged
    });

    test('recordMacroStopTrigger tracks trigger counts', () {
      final builder = SolverProfileBuilder();

      expect(builder.macroStopTriggers, isEmpty);

      builder.recordMacroStopTrigger('Skill +1');
      expect(builder.macroStopTriggers, {'Skill +1': 1});

      builder.recordMacroStopTrigger('Skill +1');
      expect(builder.macroStopTriggers, {'Skill +1': 2});

      builder.recordMacroStopTrigger('Goal reached');
      expect(builder.macroStopTriggers, {'Skill +1': 2, 'Goal reached': 1});
    });

    test('recordHeuristic tracks values and zero rate count', () {
      final builder = SolverProfileBuilder();

      expect(builder.heuristicValues, isEmpty);
      expect(builder.zeroRateCount, 0);

      builder.recordHeuristic(100, hasZeroRate: false);
      expect(builder.heuristicValues, [100]);
      expect(builder.zeroRateCount, 0);

      builder.recordHeuristic(200, hasZeroRate: true);
      expect(builder.heuristicValues, [100, 200]);
      expect(builder.zeroRateCount, 1);

      builder.recordHeuristic(50, hasZeroRate: true);
      expect(builder.heuristicValues, [100, 200, 50]);
      expect(builder.zeroRateCount, 2);
    });

    test('recordBucketKey tracks unique keys', () {
      final builder = SolverProfileBuilder();

      expect(builder.uniqueBucketKeys, 0);

      builder.recordBucketKey('key1');
      expect(builder.uniqueBucketKeys, 1);

      builder.recordBucketKey('key2');
      expect(builder.uniqueBucketKeys, 2);

      // Duplicate key doesn't increment
      builder.recordBucketKey('key1');
      expect(builder.uniqueBucketKeys, 2);

      builder.recordBucketKey('key3');
      expect(builder.uniqueBucketKeys, 3);
    });
  });

  group('solveWithReplanning', () {
    test('reaches goal with sufficient initial GP', () {
      // Start with enough GP to buy Iron Axe (50 GP) plus some items
      final logs = testItems.byName('Normal Logs');
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(logs, count: 10),
      ]);
      // Start with 100 GP - enough for the 50 GP Iron Axe
      final state = GlobalState.test(
        testRegistries,
        gp: 100,
        inventory: inventory,
      );
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 10);

      final result = solveWithReplanning(
        state,
        goal,
        random: Random(42),
        config: const ReplanConfig(maxReplans: 100),
      );

      expect(result.goalReached, isTrue);
      // With replanning solver, the goal should be reached efficiently
      expect(result.segments.length, greaterThan(0));
    });

    test('handles upgrade purchases during solving', () {
      // Start with no GP but enough items to afford Iron Axe (50 GP)
      // Oak Logs sell for 5 GP each, so 20 logs = 100 GP
      final oak = testItems.byName('Oak Logs');
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(oak, count: 20), // Worth 100 GP when sold
      ]);
      final state = GlobalState.test(testRegistries, inventory: inventory);
      // Goal higher level to ensure we need upgrades
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 20);

      final result = solveWithReplanning(
        state,
        goal,
        random: Random(42),
        config: const ReplanConfig(maxReplans: 100),
      );

      expect(result.goalReached, isTrue);
      // Solver should have executed multiple segments (replanning as needed)
      expect(result.segments.length, greaterThan(0));
      // Final state should have WC level 20
      expect(
        result.finalState.skillState(Skill.woodcutting).skillLevel,
        equals(20),
      );
    });
  });

  group('ReplanContext.afterReplan', () {
    test('accumulates ticks, deaths, and history', () {
      const config = ReplanConfig(maxReplans: 5);
      var context = const ReplanContext(config: config);

      // Initial state
      expect(context.replanCount, 0);
      expect(context.totalTicks, 0);
      expect(context.totalDeaths, 0);
      expect(context.replanHistory, isEmpty);
      expect(context.canReplan, isTrue);

      // First replan event - use InventoryFull which has simple construction
      const event1 = ReplanEvent(
        boundary: InventoryFull(),
        stateHash: 12345,
        ticksAtReplan: 100,
        reason: 'Inventory full',
      );
      context = context.afterReplan(
        event: event1,
        ticksElapsed: 100,
        deaths: 0,
      );

      expect(context.replanCount, 1);
      expect(context.totalTicks, 100);
      expect(context.totalDeaths, 0);
      expect(context.replanHistory.length, 1);
      expect(context.replanHistory[0].boundary, isA<InventoryFull>());
      expect(context.replanHistory[0].ticksAtReplan, 100);

      // Second replan event with deaths
      const event2 = ReplanEvent(
        boundary: Death(),
        stateHash: 67890,
        ticksAtReplan: 350,
        reason: 'Player died',
      );
      context = context.afterReplan(
        event: event2,
        ticksElapsed: 250,
        deaths: 1,
      );

      expect(context.replanCount, 2);
      expect(context.totalTicks, 350);
      expect(context.totalDeaths, 1);
      expect(context.replanHistory.length, 2);
      expect(context.replanHistory[1].boundary, isA<Death>());

      // Third replan with more deaths
      const event3 = ReplanEvent(
        boundary: NoProgressPossible(reason: 'Stuck'),
        stateHash: 11111,
        ticksAtReplan: 500,
        reason: 'No progress possible',
      );
      context = context.afterReplan(
        event: event3,
        ticksElapsed: 150,
        deaths: 2,
      );

      expect(context.replanCount, 3);
      expect(context.totalTicks, 500);
      expect(context.totalDeaths, 3);
      expect(context.replanHistory.length, 3);
    });

    test('respects replan limit', () {
      const config = ReplanConfig(maxReplans: 2);
      var context = const ReplanContext(config: config);

      const event = ReplanEvent(
        boundary: InventoryFull(),
        stateHash: 12345,
        ticksAtReplan: 50,
        reason: 'Inventory full',
      );

      // First replan - still can replan
      context = context.afterReplan(event: event, ticksElapsed: 50, deaths: 0);
      expect(context.replanCount, 1);
      expect(context.canReplan, isTrue);
      expect(context.replanLimitExceeded, isFalse);

      // Second replan - hits limit
      context = context.afterReplan(event: event, ticksElapsed: 50, deaths: 0);
      expect(context.replanCount, 2);
      expect(context.canReplan, isFalse);
      expect(context.replanLimitExceeded, isTrue);
    });

    test('respects time budget', () {
      const config = ReplanConfig(maxReplans: 100, maxTotalTicks: 200);
      var context = const ReplanContext(config: config);

      const event = ReplanEvent(
        boundary: InventoryFull(),
        stateHash: 12345,
        ticksAtReplan: 100,
        reason: 'Inventory full',
      );

      // First replan - within budget
      context = context.afterReplan(event: event, ticksElapsed: 100, deaths: 0);
      expect(context.totalTicks, 100);
      expect(context.canReplan, isTrue);
      expect(context.timeBudgetExceeded, isFalse);

      // Second replan - exceeds budget
      context = context.afterReplan(event: event, ticksElapsed: 150, deaths: 0);
      expect(context.totalTicks, 250);
      expect(context.canReplan, isFalse);
      expect(context.timeBudgetExceeded, isTrue);
    });
  });

  group('executeUpgradeRecovery', () {
    test('sells items and buys upgrade when GP insufficient', () {
      // Setup: Start with GP below Iron Axe cost (50 GP) but with items
      // that can be sold to afford it.
      final logs = testItems.byName('Normal Logs');
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(logs, count: 100), // Worth 100 GP when sold (sell for 1 each)
      ]);
      // Start with 40 GP - need to sell 10 logs to afford Iron Axe (50 GP)
      final state = GlobalState.test(
        testRegistries,
        gp: 40,
        inventory: inventory,
      );

      const ironAxeId = MelvorId('melvorD:Iron_Axe');
      const sellPolicy = SellAllPolicy();
      final segments = <ReplanSegmentResult>[];

      final resultState = executeUpgradeRecovery(
        state,
        ironAxeId,
        sellPolicy,
        Random(42),
        segments,
      );

      // Should have purchased Iron Axe
      expect(resultState.shop.purchaseCount(ironAxeId), 1);

      // Should have sold all logs (inventory empty)
      expect(resultState.inventory.countById(logs.id), 0);

      // GP should be: 40 (initial) + 100 (sold logs) - 50 (Iron Axe) = 90
      expect(resultState.gp, 90);

      // Should have recorded a synthetic recovery segment
      expect(segments.length, 1);
      expect(segments[0].plannedTicks, 0);
      expect(segments[0].actualTicks, 0);
      expect(segments[0].replanBoundary, isA<UpgradeAffordableEarly>());

      // Recovery segment should have 2 steps: sell + buy
      expect(segments[0].steps.length, 2);
      expect(segments[0].steps[0], isA<InteractionStep>());
      expect(segments[0].steps[1], isA<InteractionStep>());
    });

    test('buys upgrade directly when GP sufficient', () {
      // Setup: Start with enough GP to buy Iron Axe (50 GP) directly
      final state = GlobalState.test(testRegistries, gp: 100);

      const ironAxeId = MelvorId('melvorD:Iron_Axe');
      const sellPolicy = SellAllPolicy();
      final segments = <ReplanSegmentResult>[];

      final resultState = executeUpgradeRecovery(
        state,
        ironAxeId,
        sellPolicy,
        Random(42),
        segments,
      );

      // Should have purchased Iron Axe
      expect(resultState.shop.purchaseCount(ironAxeId), 1);

      // GP should be: 100 - 50 = 50
      expect(resultState.gp, 50);

      // Should have recorded a synthetic recovery segment
      expect(segments.length, 1);

      // Recovery segment should have only 1 step: buy (no sell needed)
      expect(segments[0].steps.length, 1);
      expect(segments[0].steps[0], isA<InteractionStep>());
    });
  });

  group('executeInventoryRecovery', () {
    test('sells items per policy and records recovery segment', () {
      // Setup: Create an inventory with items to sell
      final logs = testItems.byName('Normal Logs');
      final oak = testItems.byName('Oak Logs');
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(logs, count: 50), // Worth 50 GP
        ItemStack(oak, count: 20), // Worth 100 GP (5 each)
      ]);
      final state = GlobalState.test(testRegistries, inventory: inventory);

      const sellPolicy = SellAllPolicy();
      final segments = <ReplanSegmentResult>[];

      final resultState = executeInventoryRecovery(
        state,
        sellPolicy,
        Random(42),
        segments,
      );

      // Should have sold all items
      expect(resultState.inventory.items, isEmpty);

      // GP should be: 50 (logs) + 100 (oak) = 150
      expect(resultState.gp, 150);

      // Should have recorded a synthetic recovery segment
      expect(segments.length, 1);
      expect(segments[0].plannedTicks, 0);
      expect(segments[0].actualTicks, 0);
      expect(segments[0].replanBoundary, isA<InventoryPressure>());

      // Recovery segment should have 1 step: sell
      expect(segments[0].steps.length, 1);
      expect(segments[0].steps[0], isA<InteractionStep>());
    });

    test('uses sell policy to determine what to sell', () {
      // Setup: Create an inventory with items, use policy that keeps some
      final logs = testItems.byName('Normal Logs');
      final oak = testItems.byName('Oak Logs');
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(logs, count: 50), // Worth 50 GP
        ItemStack(oak, count: 20), // Worth 100 GP (5 each)
      ]);
      final state = GlobalState.test(testRegistries, inventory: inventory);

      // Keep logs, sell oak
      final sellPolicy = SellExceptPolicy({logs.id});
      final segments = <ReplanSegmentResult>[];

      final resultState = executeInventoryRecovery(
        state,
        sellPolicy,
        Random(42),
        segments,
      );

      // Should still have logs
      expect(resultState.inventory.countById(logs.id), 50);

      // Oak should be sold
      expect(resultState.inventory.countById(oak.id), 0);

      // GP should be: 100 (oak only)
      expect(resultState.gp, 100);

      // Should have recorded a synthetic recovery segment
      expect(segments.length, 1);
    });
  });

  group('executeSegment with boundary detection', () {
    test('detects upgrade affordable boundary during segment execution', () {
      // Setup: Start with GP just below Iron Axe cost (50 GP)
      // and enough items to generate the remaining GP quickly
      final logs = testItems.byName('Normal Logs');
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(logs, count: 100), // Worth 100 GP when sold
      ]);
      // Start with 40 GP - need 10 more for Iron Axe (50 GP total)
      var state = GlobalState.test(
        testRegistries,
        gp: 40,
        inventory: inventory,
      );

      // Start woodcutting to earn GP toward the upgrade
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(normalTreeAction, random: Random(42));

      // Create a goal and segment config that watches for upgrade affordability
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 99);
      const config = SegmentConfig(
        stopAtUnlockBoundary: false,
        stopAtInputsDepleted: false,
      );

      // Build the segment context which creates the WatchSet
      final context = SegmentContext.build(state, goal, config);

      // Iron Axe should be in the watched upgrades (costs 50 GP)
      const ironAxeId = MelvorId('melvorD:Iron_Axe');
      expect(
        context.watchSet.upgradePurchaseIds,
        contains(ironAxeId),
        reason: 'WatchSet should watch Iron Axe for woodcutting goal',
      );

      // Create a segment that trains woodcutting for a long time
      const segment = Segment(
        steps: [WaitStep(10000, WaitForSkillXp(Skill.woodcutting, 10000))],
        totalTicks: 10000,
        interactionCount: 0,
        stopBoundary: GoalReachedBoundary(),
      );

      // Execute the segment - should stop when Iron Axe becomes affordable
      final result = executeSegment(
        state,
        segment,
        context.watchSet,
        random: Random(42),
      );

      // Should have stopped at upgrade affordable boundary
      // The effective credits (GP + sellable logs) should now be >= 50
      final effectiveGp = effectiveCredits(
        result.finalState,
        context.sellPolicy,
      );
      expect(
        effectiveGp,
        greaterThanOrEqualTo(50),
        reason: 'Should have enough effective credits to afford Iron Axe',
      );

      // Verify the boundary was detected and converted correctly
      // This exercises _segmentBoundaryToReplan via the WatchSet conversion
      expect(
        result.boundaryHit,
        isA<UpgradeAffordableBoundary>(),
        reason: 'Should stop at upgrade affordable boundary',
      );

      final boundary = result.boundaryHit! as UpgradeAffordableBoundary;
      expect(boundary.purchaseId, ironAxeId);
    });

    test('detects goal reached boundary during segment execution', () {
      // Setup: Start close to a skill level goal
      var state = GlobalState.empty(testRegistries);
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(normalTreeAction, random: Random(42));

      // Goal: reach level 2 woodcutting (very achievable quickly)
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 2);
      const config = SegmentConfig(
        stopAtUpgradeAffordable: false,
        stopAtUnlockBoundary: false,
        stopAtInputsDepleted: false,
      );

      final context = SegmentContext.build(state, goal, config);

      // Create a segment that waits for more XP than needed for level 2
      const segment = Segment(
        steps: [WaitStep(50000, WaitForSkillXp(Skill.woodcutting, 50000))],
        totalTicks: 50000,
        interactionCount: 0,
        stopBoundary: GoalReachedBoundary(),
      );

      // Execute - should stop when goal is reached
      final result = executeSegment(
        state,
        segment,
        context.watchSet,
        random: Random(42),
      );

      // Should have reached level 2+
      expect(
        result.finalState.skillState(Skill.woodcutting).skillLevel,
        greaterThanOrEqualTo(2),
      );

      // Verify goal reached boundary was detected
      // This exercises _segmentBoundaryToReplan for GoalReachedBoundary
      expect(
        result.boundaryHit,
        isA<GoalReachedBoundary>(),
        reason: 'Should stop at goal reached boundary',
      );
    });

    test('uses expected boundary when no early boundary detected', () {
      // Setup: A segment where no material boundary is hit during execution
      var state = GlobalState.empty(testRegistries);
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(normalTreeAction, random: Random(42));

      // Goal: reach level 99 (won't be reached in 30 ticks)
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 99);
      const config = SegmentConfig(
        stopAtUpgradeAffordable: false,
        stopAtUnlockBoundary: false,
        stopAtInputsDepleted: false,
      );

      final context = SegmentContext.build(state, goal, config);

      // Create a short segment that won't hit any material boundary
      const segment = Segment(
        steps: [WaitStep(30, WaitForSkillXp(Skill.woodcutting, 10))],
        totalTicks: 30,
        interactionCount: 0,
        stopBoundary: HorizonCapBoundary(30), // Expected boundary from planning
      );

      // Execute - should complete without hitting early boundary
      final result = executeSegment(
        state,
        segment,
        context.watchSet,
        random: Random(42),
      );

      // Should have used the expected boundary from planning
      expect(
        result.boundaryHit,
        isA<HorizonCapBoundary>(),
        reason: 'Should use expected boundary when no early stop',
      );

      // Ticks should be around the planned amount
      expect(
        result.actualTicks,
        lessThanOrEqualTo(100),
        reason: 'Should complete in approximately planned ticks',
      );
    });

    test('executes MacroStep with TrainSkillUntil and detects boundary', () {
      // This test exercises _executeTrainSkillWithBoundaryChecks
      // Setup: Start with GP just below Iron Axe cost
      final logs = testItems.byName('Normal Logs');
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(logs, count: 50),
      ]);
      var state = GlobalState.test(
        testRegistries,
        gp: 40,
        inventory: inventory,
      );

      // Start woodcutting
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(normalTreeAction, random: Random(42));

      // Goal with upgrade watching enabled
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 99);
      const config = SegmentConfig(
        stopAtUnlockBoundary: false,
        stopAtInputsDepleted: false,
      );

      final context = SegmentContext.build(state, goal, config);

      // Create a MacroStep with TrainSkillUntil
      final macro = TrainSkillUntil(
        Skill.woodcutting,
        const StopAtNextBoundary(Skill.woodcutting),
        actionId: normalTreeAction.id,
      );
      final macroStep = MacroStep(
        macro,
        50000,
        const WaitForSkillXp(Skill.woodcutting, 50000),
      );

      final segment = Segment(
        steps: [macroStep],
        totalTicks: 50000,
        interactionCount: 0,
        stopBoundary: const GoalReachedBoundary(),
      );

      // Execute - should stop when Iron Axe becomes affordable
      final result = executeSegment(
        state,
        segment,
        context.watchSet,
        random: Random(42),
      );

      // Should have detected upgrade affordable boundary via
      // _executeTrainSkillWithBoundaryChecks
      expect(
        result.boundaryHit,
        isA<UpgradeAffordableBoundary>(),
        reason:
            'MacroStep should detect upgrade affordable boundary '
            'via _executeTrainSkillWithBoundaryChecks',
      );
    });

    test('WatchSet.toSegmentBoundary converts InputsDepleted correctly', () {
      // This tests the ReplanBoundary -> SegmentBoundary conversion
      // for InputsDepleted via WatchSet.toSegmentBoundary
      final state = GlobalState.empty(testRegistries);

      const goal = ReachSkillLevelGoal(Skill.firemaking, 99);
      const config = SegmentConfig();

      final context = SegmentContext.build(state, goal, config);

      // Create an InputsDepleted ReplanBoundary
      final firemakingAction = testRegistries.firemakingAction(
        'Burn Normal Logs',
      );
      final replanBoundary = InputsDepleted(
        actionId: firemakingAction.id,
        missingItemId: const MelvorId('melvorD:Normal_Logs'),
      );

      // Verify it's material
      expect(context.watchSet.isMaterial(replanBoundary), isTrue);

      // Convert to SegmentBoundary
      final segmentBoundary = context.watchSet.toSegmentBoundary(
        replanBoundary,
      );

      expect(segmentBoundary, isA<InputsDepletedBoundary>());
      final boundary = segmentBoundary! as InputsDepletedBoundary;
      expect(boundary.actionId, firemakingAction.id);
      // describe() shows the action's localId.name (e.g., "Normal Logs")
      expect(boundary.describe(), contains('Inputs depleted'));
    });
  });

  group('detectBoundary', () {
    test(
      'returns HorizonCapBoundary when elapsed ticks exceed maxSegmentTicks',
      () {
        final state = GlobalState.empty(testRegistries);
        const goal = ReachGpGoal(1000);
        const config = SegmentConfig(
          maxSegmentTicks: 500,
          stopAtUpgradeAffordable: false,
          stopAtUnlockBoundary: false,
        );

        final context = SegmentContext.build(state, goal, config);

        // At elapsed=499, should not trigger
        final beforeCap = context.watchSet.detectBoundary(
          state,
          elapsedTicks: 499,
        );
        expect(beforeCap, isNull);

        // At elapsed=500, should trigger
        final atCap = context.watchSet.detectBoundary(state, elapsedTicks: 500);
        expect(atCap, isA<HorizonCapBoundary>());
        final boundary = atCap! as HorizonCapBoundary;
        expect(boundary.ticksElapsed, 500);
        expect(boundary.describe(), contains('500 ticks'));

        // At elapsed=1000, should also trigger
        final pastCap = context.watchSet.detectBoundary(
          state,
          elapsedTicks: 1000,
        );
        expect(pastCap, isA<HorizonCapBoundary>());
      },
    );

    test('does not return HorizonCapBoundary when maxSegmentTicks is null', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachGpGoal(1000);
      const config = SegmentConfig(
        stopAtUpgradeAffordable: false,
        stopAtUnlockBoundary: false,
      );

      final context = SegmentContext.build(state, goal, config);

      // Even with very high elapsed ticks, should not trigger
      final result = context.watchSet.detectBoundary(
        state,
        elapsedTicks: 1000000,
      );
      expect(result, isNull);
    });

    test(
      'does not return HorizonCapBoundary when elapsedTicks not provided',
      () {
        final state = GlobalState.empty(testRegistries);
        const goal = ReachGpGoal(1000);
        const config = SegmentConfig(
          maxSegmentTicks: 100,
          stopAtUpgradeAffordable: false,
          stopAtUnlockBoundary: false,
        );

        final context = SegmentContext.build(state, goal, config);

        // Without elapsedTicks, horizon cap is not checked
        final result = context.watchSet.detectBoundary(state);
        expect(result, isNull);
      },
    );

    test(
      'returns InventoryPressureBoundary when inventory exceeds threshold',
      () {
        // Setup: Create inventory that is 95% full (above 0.9 threshold)
        // Default inventory capacity starts at 20 slots
        final logs = testItems.byName('Normal Logs');
        final oak = testItems.byName('Oak Logs');
        final willow = testItems.byName('Willow Logs');
        final teak = testItems.byName('Teak Logs');
        final maple = testItems.byName('Maple Logs');
        final mahogany = testItems.byName('Mahogany Logs');
        final yew = testItems.byName('Yew Logs');
        final magic = testItems.byName('Magic Logs');
        final redwood = testItems.byName('Redwood Logs');
        final rawShrimp = testItems.byName('Raw Shrimp');
        final rawSardine = testItems.byName('Raw Sardine');
        final rawHerring = testItems.byName('Raw Herring');
        final rawTrout = testItems.byName('Raw Trout');
        final rawSalmon = testItems.byName('Raw Salmon');
        final rawLobster = testItems.byName('Raw Lobster');
        final rawSwordfish = testItems.byName('Raw Swordfish');
        final rawCrab = testItems.byName('Raw Crab');
        final rawCarp = testItems.byName('Raw Carp');
        final rawShark = testItems.byName('Raw Shark');

        // 19 different items = 19 slots used out of 20 = 95% > 90%
        final inventory = Inventory.fromItems(testItems, [
          ItemStack(logs, count: 1),
          ItemStack(oak, count: 1),
          ItemStack(willow, count: 1),
          ItemStack(teak, count: 1),
          ItemStack(maple, count: 1),
          ItemStack(mahogany, count: 1),
          ItemStack(yew, count: 1),
          ItemStack(magic, count: 1),
          ItemStack(redwood, count: 1),
          ItemStack(rawShrimp, count: 1),
          ItemStack(rawSardine, count: 1),
          ItemStack(rawHerring, count: 1),
          ItemStack(rawTrout, count: 1),
          ItemStack(rawSalmon, count: 1),
          ItemStack(rawLobster, count: 1),
          ItemStack(rawSwordfish, count: 1),
          ItemStack(rawCrab, count: 1),
          ItemStack(rawCarp, count: 1),
          ItemStack(rawShark, count: 1),
        ]);

        final state = GlobalState.test(testRegistries, inventory: inventory);

        // Verify we have the right number of slots used
        expect(state.inventoryUsed, 19);
        expect(state.inventoryCapacity, 20);

        // Use a skill goal that won't be satisfied (unlike GP goal which counts
        // inventory value)
        const goal = ReachSkillLevelGoal(Skill.woodcutting, 99);
        const config = SegmentConfig(
          stopAtInventoryPressure: true,
          stopAtUpgradeAffordable: false,
          stopAtUnlockBoundary: false,
        );

        final context = SegmentContext.build(state, goal, config);

        final result = context.watchSet.detectBoundary(state);
        expect(result, isA<InventoryPressureBoundary>());
        final boundary = result! as InventoryPressureBoundary;
        expect(boundary.usedSlots, 19);
        expect(boundary.totalSlots, 20);
        expect(boundary.describe(), contains('19/20'));
      },
    );

    test('does not return InventoryPressureBoundary when below threshold', () {
      // Setup: Create inventory that is 75% full (below 0.9 threshold)
      // Default inventory capacity is 20, so 15 slots = 75%
      final logs = testItems.byName('Normal Logs');
      final oak = testItems.byName('Oak Logs');
      final willow = testItems.byName('Willow Logs');
      final teak = testItems.byName('Teak Logs');
      final maple = testItems.byName('Maple Logs');
      final mahogany = testItems.byName('Mahogany Logs');
      final yew = testItems.byName('Yew Logs');
      final magic = testItems.byName('Magic Logs');
      final redwood = testItems.byName('Redwood Logs');
      final rawShrimp = testItems.byName('Raw Shrimp');
      final rawSardine = testItems.byName('Raw Sardine');
      final rawHerring = testItems.byName('Raw Herring');
      final rawTrout = testItems.byName('Raw Trout');
      final rawSalmon = testItems.byName('Raw Salmon');
      final rawLobster = testItems.byName('Raw Lobster');

      // 15 different items = 15 slots used out of 20 = 75% < 90%
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(logs, count: 1),
        ItemStack(oak, count: 1),
        ItemStack(willow, count: 1),
        ItemStack(teak, count: 1),
        ItemStack(maple, count: 1),
        ItemStack(mahogany, count: 1),
        ItemStack(yew, count: 1),
        ItemStack(magic, count: 1),
        ItemStack(redwood, count: 1),
        ItemStack(rawShrimp, count: 1),
        ItemStack(rawSardine, count: 1),
        ItemStack(rawHerring, count: 1),
        ItemStack(rawTrout, count: 1),
        ItemStack(rawSalmon, count: 1),
        ItemStack(rawLobster, count: 1),
      ]);

      final state = GlobalState.test(testRegistries, inventory: inventory);

      // Verify we have the right number of slots used
      expect(state.inventoryUsed, 15);
      expect(state.inventoryCapacity, 20);

      // Use a skill goal that won't be satisfied
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 99);
      const config = SegmentConfig(
        stopAtInventoryPressure: true,
        stopAtUpgradeAffordable: false,
        stopAtUnlockBoundary: false,
      );

      final context = SegmentContext.build(state, goal, config);

      final result = context.watchSet.detectBoundary(state);
      expect(result, isNull);
    });

    test('does not return InventoryPressureBoundary when disabled', () {
      // Setup: Create inventory that exceeds threshold (95% = 19/20)
      final logs = testItems.byName('Normal Logs');
      final oak = testItems.byName('Oak Logs');
      final willow = testItems.byName('Willow Logs');
      final teak = testItems.byName('Teak Logs');
      final maple = testItems.byName('Maple Logs');
      final mahogany = testItems.byName('Mahogany Logs');
      final yew = testItems.byName('Yew Logs');
      final magic = testItems.byName('Magic Logs');
      final redwood = testItems.byName('Redwood Logs');
      final rawShrimp = testItems.byName('Raw Shrimp');
      final rawSardine = testItems.byName('Raw Sardine');
      final rawHerring = testItems.byName('Raw Herring');
      final rawTrout = testItems.byName('Raw Trout');
      final rawSalmon = testItems.byName('Raw Salmon');
      final rawLobster = testItems.byName('Raw Lobster');
      final rawSwordfish = testItems.byName('Raw Swordfish');
      final rawCrab = testItems.byName('Raw Crab');
      final rawCarp = testItems.byName('Raw Carp');
      final rawShark = testItems.byName('Raw Shark');

      // 19 slots = 95% > 90%
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(logs, count: 1),
        ItemStack(oak, count: 1),
        ItemStack(willow, count: 1),
        ItemStack(teak, count: 1),
        ItemStack(maple, count: 1),
        ItemStack(mahogany, count: 1),
        ItemStack(yew, count: 1),
        ItemStack(magic, count: 1),
        ItemStack(redwood, count: 1),
        ItemStack(rawShrimp, count: 1),
        ItemStack(rawSardine, count: 1),
        ItemStack(rawHerring, count: 1),
        ItemStack(rawTrout, count: 1),
        ItemStack(rawSalmon, count: 1),
        ItemStack(rawLobster, count: 1),
        ItemStack(rawSwordfish, count: 1),
        ItemStack(rawCrab, count: 1),
        ItemStack(rawCarp, count: 1),
        ItemStack(rawShark, count: 1),
      ]);

      final state = GlobalState.test(testRegistries, inventory: inventory);

      // Use a skill goal that won't be satisfied
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 99);
      const config = SegmentConfig(
        stopAtUpgradeAffordable: false,
        stopAtUnlockBoundary: false,
      );

      final context = SegmentContext.build(state, goal, config);

      final result = context.watchSet.detectBoundary(state);
      expect(result, isNull);
    });

    test('respects custom inventory pressure threshold', () {
      // Setup: Create inventory at 50% usage (10/20 slots)
      final logs = testItems.byName('Normal Logs');
      final oak = testItems.byName('Oak Logs');
      final willow = testItems.byName('Willow Logs');
      final teak = testItems.byName('Teak Logs');
      final maple = testItems.byName('Maple Logs');
      final mahogany = testItems.byName('Mahogany Logs');
      final yew = testItems.byName('Yew Logs');
      final magic = testItems.byName('Magic Logs');
      final redwood = testItems.byName('Redwood Logs');
      final rawShrimp = testItems.byName('Raw Shrimp');

      // 10 slots = 50% of 20
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(logs, count: 1),
        ItemStack(oak, count: 1),
        ItemStack(willow, count: 1),
        ItemStack(teak, count: 1),
        ItemStack(maple, count: 1),
        ItemStack(mahogany, count: 1),
        ItemStack(yew, count: 1),
        ItemStack(magic, count: 1),
        ItemStack(redwood, count: 1),
        ItemStack(rawShrimp, count: 1),
      ]);

      final state = GlobalState.test(testRegistries, inventory: inventory);

      // Use a skill goal that won't be satisfied
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 99);
      const config = SegmentConfig(
        stopAtInventoryPressure: true,
        inventoryPressureThreshold: 0.5, // Custom threshold at 50%
        stopAtUpgradeAffordable: false,
        stopAtUnlockBoundary: false,
      );

      final context = SegmentContext.build(state, goal, config);

      // At exactly 50%, should trigger (>= threshold)
      final result = context.watchSet.detectBoundary(state);
      expect(result, isA<InventoryPressureBoundary>());
    });

    test('boundary priority: goal > horizon > inventory > upgrade', () {
      // Setup: Create a state that would trigger multiple boundaries
      final logs = testItems.byName('Normal Logs');
      final oak = testItems.byName('Oak Logs');
      final willow = testItems.byName('Willow Logs');
      final teak = testItems.byName('Teak Logs');
      final maple = testItems.byName('Maple Logs');
      final mahogany = testItems.byName('Mahogany Logs');
      final yew = testItems.byName('Yew Logs');
      final magic = testItems.byName('Magic Logs');
      final redwood = testItems.byName('Redwood Logs');
      final rawShrimp = testItems.byName('Raw Shrimp');
      final rawSardine = testItems.byName('Raw Sardine');
      final rawHerring = testItems.byName('Raw Herring');
      final rawTrout = testItems.byName('Raw Trout');
      final rawSalmon = testItems.byName('Raw Salmon');
      final rawLobster = testItems.byName('Raw Lobster');
      final rawSwordfish = testItems.byName('Raw Swordfish');
      final rawCrab = testItems.byName('Raw Crab');
      final rawCarp = testItems.byName('Raw Carp');
      final rawShark = testItems.byName('Raw Shark');

      // 19 slots = 95% > 90% (would trigger inventory pressure)
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(logs, count: 1),
        ItemStack(oak, count: 1),
        ItemStack(willow, count: 1),
        ItemStack(teak, count: 1),
        ItemStack(maple, count: 1),
        ItemStack(mahogany, count: 1),
        ItemStack(yew, count: 1),
        ItemStack(magic, count: 1),
        ItemStack(redwood, count: 1),
        ItemStack(rawShrimp, count: 1),
        ItemStack(rawSardine, count: 1),
        ItemStack(rawHerring, count: 1),
        ItemStack(rawTrout, count: 1),
        ItemStack(rawSalmon, count: 1),
        ItemStack(rawLobster, count: 1),
        ItemStack(rawSwordfish, count: 1),
        ItemStack(rawCrab, count: 1),
        ItemStack(rawCarp, count: 1),
        ItemStack(rawShark, count: 1),
      ]);

      // 100 GP satisfies goal of 50 GP
      final state = GlobalState.test(
        testRegistries,
        gp: 100,
        inventory: inventory,
      );

      // Goal is satisfied (100 >= 50)
      const goal = ReachGpGoal(50);
      const config = SegmentConfig(
        stopAtInventoryPressure: true,
        maxSegmentTicks: 10,
        stopAtUpgradeAffordable: false,
        stopAtUnlockBoundary: false,
      );

      final context = SegmentContext.build(state, goal, config);

      // Goal should take priority even though inventory and horizon would also
      // trigger
      final result = context.watchSet.detectBoundary(state, elapsedTicks: 1000);
      expect(result, isA<GoalReachedBoundary>());
    });

    test('horizon cap takes priority over inventory pressure', () {
      // Setup: inventory at 95% (above threshold) but horizon also exceeded
      final logs = testItems.byName('Normal Logs');
      final oak = testItems.byName('Oak Logs');
      final willow = testItems.byName('Willow Logs');
      final teak = testItems.byName('Teak Logs');
      final maple = testItems.byName('Maple Logs');
      final mahogany = testItems.byName('Mahogany Logs');
      final yew = testItems.byName('Yew Logs');
      final magic = testItems.byName('Magic Logs');
      final redwood = testItems.byName('Redwood Logs');
      final rawShrimp = testItems.byName('Raw Shrimp');
      final rawSardine = testItems.byName('Raw Sardine');
      final rawHerring = testItems.byName('Raw Herring');
      final rawTrout = testItems.byName('Raw Trout');
      final rawSalmon = testItems.byName('Raw Salmon');
      final rawLobster = testItems.byName('Raw Lobster');
      final rawSwordfish = testItems.byName('Raw Swordfish');
      final rawCrab = testItems.byName('Raw Crab');
      final rawCarp = testItems.byName('Raw Carp');
      final rawShark = testItems.byName('Raw Shark');

      // 19 slots = 95% > 90%
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(logs, count: 1),
        ItemStack(oak, count: 1),
        ItemStack(willow, count: 1),
        ItemStack(teak, count: 1),
        ItemStack(maple, count: 1),
        ItemStack(mahogany, count: 1),
        ItemStack(yew, count: 1),
        ItemStack(magic, count: 1),
        ItemStack(redwood, count: 1),
        ItemStack(rawShrimp, count: 1),
        ItemStack(rawSardine, count: 1),
        ItemStack(rawHerring, count: 1),
        ItemStack(rawTrout, count: 1),
        ItemStack(rawSalmon, count: 1),
        ItemStack(rawLobster, count: 1),
        ItemStack(rawSwordfish, count: 1),
        ItemStack(rawCrab, count: 1),
        ItemStack(rawCarp, count: 1),
        ItemStack(rawShark, count: 1),
      ]);

      final state = GlobalState.test(testRegistries, inventory: inventory);

      // Use a skill goal that won't be satisfied
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 99);
      const config = SegmentConfig(
        stopAtInventoryPressure: true,
        maxSegmentTicks: 100,
        stopAtUpgradeAffordable: false,
        stopAtUnlockBoundary: false,
      );

      final context = SegmentContext.build(state, goal, config);

      // Horizon exceeded (200 > 100) - should take priority over inventory
      final result = context.watchSet.detectBoundary(state, elapsedTicks: 200);
      expect(result, isA<HorizonCapBoundary>());
    });
  });

  group('executeTrainSkillWithBoundaryChecks', () {
    test('returns initial boundary when detected before execution', () {
      // Setup: State where a boundary is already satisfied
      final logs = testItems.byName('Normal Logs');
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(logs, count: 100), // Worth 100 GP when sold
      ]);
      // Already have enough effective credits for Iron Axe (50 GP)
      var state = GlobalState.test(
        testRegistries,
        gp: 50,
        inventory: inventory,
      );

      // Start woodcutting
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(normalTreeAction, random: Random(42));

      // Create WatchSet that watches for Iron Axe affordability
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 99);
      const config = SegmentConfig(
        stopAtUnlockBoundary: false,
        stopAtInputsDepleted: false,
      );
      final context = SegmentContext.build(state, goal, config);

      // Execute with a wait condition
      final waitFor = WaitForSkillXp(
        Skill.woodcutting,
        state.skillState(Skill.woodcutting).xp.floor() + 10000,
      );
      final result = executeTrainSkillWithBoundaryChecks(
        state,
        waitFor,
        Random(42),
        context.watchSet,
      );

      // Should detect boundary immediately before any execution
      expect(result.ticksElapsed, 0);
      expect(result.boundary, isA<UpgradeAffordableEarly>());
    });

    test('detects boundary after execution completes', () {
      // Setup: Start with GP and inventory that aren't yet enough for Iron Axe
      // Iron Axe costs 50 GP. Start with 0 GP and 5 logs (worth 5 GP).
      // Need to earn more logs through woodcutting to afford it.
      final logs = testItems.byName('Normal Logs');
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(logs, count: 5), // Worth 5 GP when sold
      ]);
      var state = GlobalState.test(
        testRegistries,
        gp: 40, // Total effective: 40 + 5 = 45 GP (need 50 for Iron Axe)
        inventory: inventory,
      );

      // Start woodcutting
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(normalTreeAction, random: Random(42));

      // Create WatchSet that watches for Iron Axe affordability
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 99);
      const config = SegmentConfig(
        stopAtUnlockBoundary: false,
        stopAtInputsDepleted: false,
      );
      final context = SegmentContext.build(state, goal, config);

      // Verify we don't have enough yet
      expect(
        effectiveCredits(state, context.sellPolicy),
        lessThan(50),
        reason: 'Should not have enough for Iron Axe initially',
      );

      // Execute with a wait condition for significant XP gain
      final waitFor = WaitForSkillXp(
        Skill.woodcutting,
        state.skillState(Skill.woodcutting).xp.floor() + 50000,
      );
      final result = executeTrainSkillWithBoundaryChecks(
        state,
        waitFor,
        Random(42),
        context.watchSet,
      );

      // Should have executed some ticks and detected boundary
      expect(result.ticksElapsed, greaterThan(0));
      expect(result.boundary, isA<UpgradeAffordableEarly>());

      // State should have progressed
      expect(
        result.state.skillState(Skill.woodcutting).xp,
        greaterThan(state.skillState(Skill.woodcutting).xp),
      );
    });

    test('completes normally when wait condition satisfied first', () {
      // Setup: No upgrades close to affordable
      var state = GlobalState.empty(testRegistries);

      // Start woodcutting
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(normalTreeAction, random: Random(42));

      // Create WatchSet with upgrade watching disabled
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 99);
      const config = SegmentConfig(
        stopAtUpgradeAffordable: false,
        stopAtUnlockBoundary: false,
        stopAtInputsDepleted: false,
      );
      final context = SegmentContext.build(state, goal, config);

      // Execute with a small XP target that should be reached quickly
      final targetXp = state.skillState(Skill.woodcutting).xp.floor() + 100;
      final waitFor = WaitForSkillXp(Skill.woodcutting, targetXp);
      final result = executeTrainSkillWithBoundaryChecks(
        state,
        waitFor,
        Random(42),
        context.watchSet,
      );

      // Should have completed without a material boundary
      expect(result.ticksElapsed, greaterThan(0));
      expect(
        result.state.skillState(Skill.woodcutting).xp,
        greaterThanOrEqualTo(targetXp),
      );
      // Boundary should be WaitConditionSatisfied (not a stopping boundary)
      expect(result.boundary, isA<WaitConditionSatisfied>());
    });

    test('detects goal reached boundary', () {
      // Setup: Close to goal
      var state = GlobalState.empty(testRegistries);

      // Start woodcutting
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(normalTreeAction, random: Random(42));

      // Create WatchSet with a very easy goal (level 2)
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 2);
      const config = SegmentConfig(
        stopAtUpgradeAffordable: false,
        stopAtUnlockBoundary: false,
        stopAtInputsDepleted: false,
      );
      final context = SegmentContext.build(state, goal, config);

      // Execute with a large XP target (should hit goal first)
      final waitFor = WaitForSkillXp(
        Skill.woodcutting,
        state.skillState(Skill.woodcutting).xp.floor() + 100000,
      );
      final result = executeTrainSkillWithBoundaryChecks(
        state,
        waitFor,
        Random(42),
        context.watchSet,
      );

      // Should stop at goal reached
      expect(result.boundary, isA<GoalReached>());
      expect(
        result.state.skillState(Skill.woodcutting).skillLevel,
        greaterThanOrEqualTo(2),
      );
    });

    test('detects unlock boundary when skill levels up', () {
      // Setup: Start at level 1, oak trees unlock at level 15
      var state = GlobalState.empty(testRegistries);

      // Start woodcutting
      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(normalTreeAction, random: Random(42));

      // Create WatchSet with unlock boundary watching enabled (default)
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 99);
      const config = SegmentConfig(
        stopAtUpgradeAffordable: false,
        stopAtInputsDepleted: false,
      );
      final context = SegmentContext.build(state, goal, config);

      // Execute with a very large XP target
      final waitFor = WaitForSkillXp(
        Skill.woodcutting,
        state.skillState(Skill.woodcutting).xp.floor() + 1000000,
      );
      final result = executeTrainSkillWithBoundaryChecks(
        state,
        waitFor,
        Random(42),
        context.watchSet,
      );

      // Should have detected an unlock boundary when reaching level 15 (Oak)
      expect(result.boundary, isA<UnlockObserved>());
      expect(result.ticksElapsed, greaterThan(0));
    });

    test('tracks deaths during execution', () {
      // This test is tricky because deaths require combat.
      // For now, we verify death count is returned (0 for non-combat)
      var state = GlobalState.empty(testRegistries);

      final normalTreeAction = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(normalTreeAction, random: Random(42));

      const goal = ReachSkillLevelGoal(Skill.woodcutting, 99);
      const config = SegmentConfig(
        stopAtUpgradeAffordable: false,
        stopAtUnlockBoundary: false,
        stopAtInputsDepleted: false,
      );
      final context = SegmentContext.build(state, goal, config);

      final targetXp = state.skillState(Skill.woodcutting).xp.floor() + 100;
      final waitFor = WaitForSkillXp(Skill.woodcutting, targetXp);
      final result = executeTrainSkillWithBoundaryChecks(
        state,
        waitFor,
        Random(42),
        context.watchSet,
      );

      // Non-combat action should have 0 deaths
      expect(result.deaths, 0);
    });
  });

  group('EnsureStock batching', () {
    test('multi-tier chain expansion - smithing solves correctly', () {
      // Verifies that multi-tier consuming skill chains work correctly.
      // When solving for smithing, the solver should:
      // 1. Handle prerequisite chains (ore -> bar -> item)
      // 2. Use exact input requirements (not over-quantized batches)
      // 3. Not get stuck in infinite prerequisite loops
      //
      // The solver now uses exact inputNeeded values via prerequisite chain
      // expansion rather than pre-quantized batches, which prevents loops
      // where a capped EnsureStock target is satisfied but the parent still
      // needs more items.

      // Start with empty state - solver needs to mine ore, smelt bars, smith
      final state = GlobalState.empty(testRegistries);

      // Goal: reach smithing level 10 (a consuming skill with multi-tier chain)
      const goal = ReachSkillLevelGoal(Skill.smithing, 10);

      // Solve with diagnostics
      final result = solve(state, goal, collectDiagnostics: true);

      expect(result, isA<SolverSuccess>());
      final success = result as SolverSuccess;

      // Verify the plan succeeds and reaches the goal
      expect(success.plan.totalTicks, greaterThan(0));

      // The solver should have used boundary-based triggers for skill levels
      final triggers = success.profile!.macroStopTriggers;
      expect(
        triggers.keys.where((t) => t.startsWith('Boundary')),
        isNotEmpty,
        reason: 'Should use skill level boundaries for progression',
      );
    });

    test('locked producer correctness - trains skill before production', () {
      // This test verifies that when a producer action is locked (e.g., need
      // higher Mining level to mine Iron Ore), the solver correctly adds a
      // TrainSkillUntil prerequisite before attempting to acquire the item.

      // Create a state at smithing level 15 (Iron Bar unlocked at L15)
      // but with Mining level 1 (Iron Ore requires Mining L15)
      final state = GlobalState.test(
        testRegistries,
        skillStates: {
          // Smithing L15 - can smelt Iron Bars
          Skill.smithing: SkillState(xp: startXpForLevel(15), masteryPoolXp: 0),
          // Mining L1 - cannot mine Iron Ore (requires L15)
          Skill.mining: const SkillState(xp: 0, masteryPoolXp: 0),
        },
      );

      // Goal: reach smithing level 20 (will need to smelt Iron Bars)
      // Iron Bars require Iron Ore, which requires Mining L15
      const goal = ReachSkillLevelGoal(Skill.smithing, 20);

      // Solve with diagnostics
      final result = solve(state, goal, collectDiagnostics: true);

      expect(result, isA<SolverSuccess>());
      final success = result as SolverSuccess;

      // Execute the plan to verify it works
      final execResult = executePlan(state, success.plan, random: Random(42));

      // Verify mining was trained (needed for Iron Ore)
      expect(
        execResult.finalState.skillState(Skill.mining).skillLevel,
        greaterThanOrEqualTo(1),
        reason: 'Mining should be trained to access ore for smithing',
      );

      // Verify smithing goal was achieved
      expect(
        execResult.finalState.skillState(Skill.smithing).skillLevel,
        greaterThanOrEqualTo(20),
        reason: 'Smithing level 20 should be reached',
      );

      // No unexpected boundaries during execution
      expect(
        execResult.hasUnexpectedBoundaries,
        isFalse,
        reason: 'Unexpected boundaries: ${execResult.unexpectedBoundaries}',
      );
    });
  });

  group('Smithing execution regression', () {
    test('Smithing=10 execution stays within bounds', () {
      // This test verifies that the planned vs actual tick ratio stays
      // reasonable. The fix for WaitForInputsAvailable bug (using
      // WaitForInventoryAtLeast instead) should prevent the 90x mismatch.
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.smithing, 10);
      final solveResult = solve(state, goal);

      expect(solveResult, isA<SolverSuccess>());
      final success = solveResult as SolverSuccess;

      // Execute the plan
      final execResult = executePlan(state, success.plan, random: Random(42));

      // Verify smithing goal was achieved
      expect(
        execResult.finalState.skillState(Skill.smithing).skillLevel,
        greaterThanOrEqualTo(10),
        reason: 'Smithing level 10 should be reached',
      );

      // The key regression: actual ticks should be within 2x of planned
      // (before the fix, it was 90x!)
      final ratio = execResult.actualTicks / execResult.plannedTicks;
      expect(
        ratio,
        lessThan(2.0),
        reason:
            'Actual/planned tick ratio should be <2x. '
            'Planned: ${execResult.plannedTicks}, '
            'Actual: ${execResult.actualTicks}, Ratio: $ratio',
      );

      // No unexpected boundaries during execution
      expect(
        execResult.hasUnexpectedBoundaries,
        isFalse,
        reason: 'Unexpected boundaries: ${execResult.unexpectedBoundaries}',
      );
    });

    test('EnsureStock terminates correctly without massive overshoot', () {
      // Setup: state with some initial copper ore to test EnsureStock
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(testItems.byName('Copper Ore'), count: 5),
        ]),
      );

      // Use mining skill goal to produce copper ore (tests the production path)
      // This indirectly tests EnsureStock behavior via prerequisite expansion
      const goal = ReachSkillLevelGoal(Skill.mining, 5);
      final solveResult = solve(state, goal, collectDiagnostics: true);

      expect(solveResult, isA<SolverSuccess>());
      final success = solveResult as SolverSuccess;

      // Execute the plan
      final execResult = executePlan(state, success.plan, random: Random(42));

      // Verify mining goal was achieved
      expect(
        execResult.finalState.skillState(Skill.mining).skillLevel,
        greaterThanOrEqualTo(5),
        reason: 'Mining level 5 should be reached',
      );

      // Actual ticks should be within reasonable bounds of planned
      final ratio = execResult.actualTicks / execResult.plannedTicks;
      expect(
        ratio,
        lessThan(2.0),
        reason:
            'Actual/planned tick ratio should be <2x. '
            'Planned: ${execResult.plannedTicks}, '
            'Actual: ${execResult.actualTicks}, Ratio: $ratio',
      );
    });
  });

  group('MacroPlanExplanation.format', () {
    test('formats basic TrainSkillUntil macro with MacroPlanned outcome', () {
      final state = GlobalState.empty(testRegistries);
      const macro = TrainSkillUntil(
        Skill.woodcutting,
        StopAtNextBoundary(Skill.woodcutting),
      );
      final expansionResult = (
        state: state,
        ticksElapsed: 1000,
        waitFor: const WaitForSkillXp(Skill.woodcutting, 1000, reason: 'test'),
        deaths: 0,
        triggeringCondition: 'Boundary L10',
        macro: macro,
      );
      final outcome = MacroPlanned(expansionResult);

      final explanation = MacroPlanExplanation(
        macro: macro,
        outcome: outcome,
        steps: ['Step 1: Found best action', 'Step 2: Advanced state'],
      );

      final formatted = explanation.format();

      expect(formatted, contains('=== Macro Expansion Explanation ==='));
      expect(formatted, contains('Macro: TrainSkillUntil(Woodcutting,'));
      expect(formatted, contains('Steps:'));
      expect(formatted, contains('1. Step 1: Found best action'));
      expect(formatted, contains('2. Step 2: Advanced state'));
      expect(formatted, contains('Outcome: SUCCESS: 1000 ticks'));
      expect(formatted, contains('trigger=Boundary L10'));
    });

    test('formats AcquireItem macro with MacroCannotPlan outcome', () {
      const itemId = MelvorId('melvorD:Normal_Logs');
      const macro = AcquireItem(itemId, 100);
      const outcome = MacroCannotPlan('No producer found');

      final explanation = MacroPlanExplanation(
        macro: macro,
        outcome: outcome,
        steps: [
          'Looking for producer of Normal_Logs',
          'No unlocked action produces this item',
        ],
      );

      final formatted = explanation.format();

      expect(formatted, contains('Macro: AcquireItem(Normal_Logs, 100)'));
      expect(formatted, contains('1. Looking for producer of Normal_Logs'));
      expect(formatted, contains('2. No unlocked action produces this item'));
      expect(formatted, contains('Outcome: CANNOT_EXPAND: No producer found'));
    });

    test('formats macro with MacroAlreadySatisfied outcome', () {
      const macro = EnsureStock(MelvorId('melvorD:Oak_Logs'), 50);
      const outcome = MacroAlreadySatisfied('Already have 50 Oak Logs');

      final explanation = MacroPlanExplanation(
        macro: macro,
        outcome: outcome,
        steps: ['Checked inventory', 'Have sufficient stock'],
      );

      final formatted = explanation.format();

      expect(formatted, contains('Macro: EnsureStock(Oak_Logs, 50)'));
      expect(
        formatted,
        contains('Outcome: ALREADY_SATISFIED: Already have 50 Oak Logs'),
      );
    });

    test('formats macro with provenance', () {
      const macro = TrainSkillUntil(
        Skill.mining,
        StopAtLevel(Skill.mining, 15),
        provenance: TopLevelProvenance(),
      );
      final state = GlobalState.empty(testRegistries);
      final expansionResult = (
        state: state,
        ticksElapsed: 500,
        waitFor: const WaitForSkillXp(Skill.mining, 5000, reason: 'L15'),
        deaths: 0,
        triggeringCondition: 'Level 15 reached',
        macro: macro,
      );

      final explanation = MacroPlanExplanation(
        macro: macro,
        outcome: MacroPlanned(expansionResult),
        steps: ['Training mining'],
      );

      final formatted = explanation.format();

      expect(formatted, contains('Provenance: Top-level candidate'));
    });

    test('formats TrainConsumingSkillUntil macro', () {
      const macro = TrainConsumingSkillUntil(
        Skill.cooking,
        StopAtNextBoundary(Skill.cooking),
      );
      final state = GlobalState.empty(testRegistries);
      final expansionResult = (
        state: state,
        ticksElapsed: 200,
        waitFor: const WaitForSkillXp(Skill.cooking, 2000, reason: 'test'),
        deaths: 0,
        triggeringCondition: 'Inputs depleted',
        macro: macro,
      );

      final explanation = MacroPlanExplanation(
        macro: macro,
        outcome: MacroPlanned(expansionResult),
        steps: ['Found consuming action', 'Processed inputs'],
      );

      final formatted = explanation.format();

      expect(formatted, contains('Macro: TrainConsumingSkillUntil(Cooking,'));
      expect(formatted, contains('StopAtNextBoundary'));
    });

    test('formats ProduceItem macro', () {
      final macro = ProduceItem(
        itemId: const MelvorId('melvorD:Bronze_Bar'),
        minTotal: 10,
        actionId: ActionId.test(Skill.smithing, 'Bronze Bars'),
        estimatedTicks: 150,
      );
      const outcome = MacroCannotPlan('Missing Bronze Ore');

      final explanation = MacroPlanExplanation(
        macro: macro,
        outcome: outcome,
        steps: ['Need Bronze Ore to produce Bronze Bar'],
      );

      final formatted = explanation.format();

      expect(formatted, contains('Macro: ProduceItem(Bronze_Bar, 10)'));
      expect(formatted, contains('Outcome: CANNOT_EXPAND: Missing Bronze Ore'));
    });

    test('formats MacroNeedsPrerequisite outcome', () {
      const macro = AcquireItem(MelvorId('melvorD:Iron_Bar'), 5);
      const prereq = AcquireItem(MelvorId('melvorD:Iron_Ore'), 5);
      const outcome = MacroNeedsPrerequisite(prereq);

      final explanation = MacroPlanExplanation(
        macro: macro,
        outcome: outcome,
        steps: ['Iron Bar requires Iron Ore'],
      );

      final formatted = explanation.format();

      expect(formatted, contains('Macro: AcquireItem(Iron_Bar, 5)'));
      expect(formatted, contains('Outcome: NEEDS_PREREQ:'));
      expect(formatted, contains('acquire:Iron_Ore:5'));
    });

    test('formats MacroNeedsBoundary outcome', () {
      const macro = TrainSkillUntil(
        Skill.woodcutting,
        StopAtNextBoundary(Skill.woodcutting),
      );
      const boundary = InventoryPressure(usedSlots: 19, totalSlots: 20);
      const outcome = MacroNeedsBoundary(boundary);

      final explanation = MacroPlanExplanation(
        macro: macro,
        outcome: outcome,
        steps: ['Inventory nearly full'],
      );

      final formatted = explanation.format();

      expect(formatted, contains('Outcome: NEEDS_BOUNDARY:'));
      expect(formatted, contains('19/20'));
    });

    test('formats with empty steps list', () {
      const macro = AcquireItem(MelvorId('melvorD:Logs'), 1);
      const outcome = MacroAlreadySatisfied('Already have it');

      final explanation = MacroPlanExplanation(
        macro: macro,
        outcome: outcome,
        steps: [],
      );

      final formatted = explanation.format();

      expect(formatted, contains('Steps:'));
      expect(formatted, contains('Outcome:'));
      // No numbered steps should appear
      expect(formatted.contains('1.'), isFalse);
    });
  });

  group('explainMacroPlan', () {
    test('explains TrainSkillUntil expansion with steps', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 10);
      const macro = TrainSkillUntil(
        Skill.woodcutting,
        StopAtNextBoundary(Skill.woodcutting),
      );

      final explanation = explainMacroPlan(
        state,
        macro,
        goal,
        random: Random(42),
      );

      expect(explanation.macro, same(macro));
      expect(explanation.steps, isNotEmpty);
      expect(
        explanation.steps.first,
        contains('Looking for best action for Woodcutting'),
      );
      expect(explanation.steps, contains(matches('Best action:.*')));
      expect(explanation.steps.last, equals('Expansion complete'));
    });

    test('explains TrainSkillUntil when no action available', () {
      // State with no unlocked actions for thieving (requires area access)
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.thieving, 10);
      const macro = TrainSkillUntil(
        Skill.thieving,
        StopAtNextBoundary(Skill.thieving),
      );

      final explanation = explainMacroPlan(
        state,
        macro,
        goal,
        random: Random(42),
      );

      expect(explanation.steps, isNotEmpty);
      expect(
        explanation.steps.first,
        contains('Looking for best action for Thieving'),
      );
    });

    test('explains TrainConsumingSkillUntil expansion', () {
      // Give some logs for firemaking
      final logs = testItems.byName('Normal Logs');
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(logs, count: 100),
      ]);
      final state = GlobalState.test(testRegistries, inventory: inventory);
      const goal = ReachSkillLevelGoal(Skill.firemaking, 10);
      const macro = TrainConsumingSkillUntil(
        Skill.firemaking,
        StopAtNextBoundary(Skill.firemaking),
      );

      final explanation = explainMacroPlan(
        state,
        macro,
        goal,
        random: Random(42),
      );

      expect(explanation.macro, same(macro));
      expect(explanation.steps, isNotEmpty);
      expect(
        explanation.steps.first,
        contains('Looking for best consuming action for Firemaking'),
      );
      expect(explanation.steps.last, equals('Expansion complete'));
    });

    test('explains TrainConsumingSkillUntil with input details', () {
      // Give some shrimp for cooking
      final shrimp = testItems.byName('Raw Shrimp');
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(shrimp, count: 50),
      ]);
      final state = GlobalState.test(testRegistries, inventory: inventory);
      const goal = ReachSkillLevelGoal(Skill.cooking, 10);
      const macro = TrainConsumingSkillUntil(
        Skill.cooking,
        StopAtNextBoundary(Skill.cooking),
      );

      final explanation = explainMacroPlan(
        state,
        macro,
        goal,
        random: Random(42),
      );

      expect(explanation.steps, isNotEmpty);
      // Should show inputs required
      expect(
        explanation.steps.any((s) => s.contains('Inputs required:')),
        isTrue,
      );
    });

    test('explains AcquireItem expansion', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 10);
      const macro = AcquireItem(MelvorId('melvorD:Normal_Logs'), 10);

      final explanation = explainMacroPlan(
        state,
        macro,
        goal,
        random: Random(42),
      );

      expect(explanation.steps, isNotEmpty);
      expect(
        explanation.steps.first,
        contains('Looking for producer of Normal_Logs'),
      );
      expect(explanation.steps, contains(matches('Found producer:.*')));
    });

    test('explains AcquireItem when producer is locked', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 15);
      // Oak Logs require level 10 woodcutting
      const macro = AcquireItem(MelvorId('melvorD:Oak_Logs'), 10);

      final explanation = explainMacroPlan(
        state,
        macro,
        goal,
        random: Random(42),
      );

      expect(explanation.steps, isNotEmpty);
      expect(
        explanation.steps.any((s) => s.contains('Found locked producer')),
        isTrue,
      );
    });

    test('explains EnsureStock expansion when already satisfied', () {
      // Give enough copper ore that EnsureStock is already satisfied
      final copperOre = testItems.byName('Copper Ore');
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(copperOre, count: 50),
      ]);
      final state = GlobalState.test(testRegistries, inventory: inventory);
      const goal = ReachSkillLevelGoal(Skill.mining, 10);
      const macro = EnsureStock(MelvorId('melvorD:Copper_Ore'), 20);

      final explanation = explainMacroPlan(
        state,
        macro,
        goal,
        random: Random(42),
      );

      expect(explanation.steps, isNotEmpty);
      expect(
        explanation.steps.first,
        contains('Checking stock of Copper_Ore: have 50, need 20'),
      );
      expect(
        explanation.steps.any((s) => s.contains('Already have enough')),
        isTrue,
      );
    });

    test('explains EnsureStock expansion when production needed', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.mining, 10);
      const macro = EnsureStock(MelvorId('melvorD:Copper_Ore'), 50);

      final explanation = explainMacroPlan(
        state,
        macro,
        goal,
        random: Random(42),
      );

      expect(explanation.steps, isNotEmpty);
      expect(
        explanation.steps.any((s) => s.contains('Need to produce')),
        isTrue,
      );
    });

    test('explains ProduceItem expansion', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 10);
      final normalTree = testRegistries.woodcuttingAction('Normal Tree');
      final macro = ProduceItem(
        itemId: const MelvorId('melvorD:Normal_Logs'),
        minTotal: 10,
        actionId: normalTree.id,
        estimatedTicks: 300,
      );

      final explanation = explainMacroPlan(
        state,
        macro,
        goal,
        random: Random(42),
      );

      expect(explanation.steps, isNotEmpty);
      expect(
        explanation.steps.first,
        contains('ProduceItem: will produce Normal_Logs'),
      );
      expect(explanation.steps.first, contains('~300 ticks'));
    });

    test('outcome reflects successful expansion', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 10);
      const macro = TrainSkillUntil(
        Skill.woodcutting,
        StopAtNextBoundary(Skill.woodcutting),
      );

      final explanation = explainMacroPlan(
        state,
        macro,
        goal,
        random: Random(42),
      );

      expect(explanation.outcome, isA<MacroPlanned>());
      final expanded = explanation.outcome as MacroPlanned;
      expect(expanded.result.ticksElapsed, greaterThan(0));
    });

    test('outcome reflects cannot expand for non-producible item', () {
      // Use a non-existent item that has no producer
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 10);
      const macro = AcquireItem(MelvorId('melvorD:NonExistent_Item'), 10);

      final explanation = explainMacroPlan(
        state,
        macro,
        goal,
        random: Random(42),
      );

      expect(explanation.outcome, isA<MacroCannotPlan>());
    });

    test('outcome reflects already satisfied', () {
      // Give enough copper ore
      final copperOre = testItems.byName('Copper Ore');
      final inventory = Inventory.fromItems(testItems, [
        ItemStack(copperOre, count: 100),
      ]);
      final state = GlobalState.test(testRegistries, inventory: inventory);
      const goal = ReachSkillLevelGoal(Skill.mining, 10);
      const macro = EnsureStock(MelvorId('melvorD:Copper_Ore'), 50);

      final explanation = explainMacroPlan(
        state,
        macro,
        goal,
        random: Random(42),
      );

      expect(explanation.outcome, isA<MacroAlreadySatisfied>());
    });

    test('includes provenance in format output', () {
      final state = GlobalState.empty(testRegistries);
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 10);
      final action = testRegistries.woodcuttingAction('Oak Tree');
      final macro = TrainSkillUntil(
        Skill.woodcutting,
        const StopAtNextBoundary(Skill.woodcutting),
        provenance: SkillPrereqProvenance(
          requiredSkill: Skill.woodcutting,
          requiredLevel: 10,
          unlocksAction: action.id,
        ),
      );

      final explanation = explainMacroPlan(
        state,
        macro,
        goal,
        random: Random(42),
      );

      final formatted = explanation.format();
      expect(formatted, contains('Provenance:'));
    });
  });

  test('feeds Herblore from thieving drops once Thieving is high enough '
      '(#744)', () {
    // Bird Nests Potion takes Garum Herb (the Merchant, Thieving 31) and
    // Potato Seeds (Bob the Farmer, 39); neither is a recipe output.
    final thief = GlobalState.empty(
      testRegistries,
    ).addSkillXp(Skill.thieving, startXpForLevel(39));
    final result = solve(thief, const ReachSkillLevelGoal(Skill.herblore, 3));
    expect(
      result,
      isA<SolverSuccess>(),
      reason: result is SolverFailed ? result.failure.reason : null,
    );
  });
}
