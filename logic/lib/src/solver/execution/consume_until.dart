/// Consume-until logic for executing plans with goal-aware waiting.
///
/// Provides [consumeUntil] which runs the game simulation until a wait
/// condition is satisfied.
library;

import 'dart:math';

import 'package:logic/src/consume_ticks.dart';
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/solver/analysis/replan_boundary.dart';
import 'package:logic/src/solver/analysis/wait_for.dart';
import 'package:logic/src/solver/core/solver.dart' show findProducersFor;
import 'package:logic/src/solver/execution/state_advance.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/tick.dart' show Tick;
import 'package:logic/src/types/equipment.dart';
import 'package:logic/src/types/time_away.dart';

/// Result of consuming ticks until a goal is reached.
class ConsumeUntilResult {
  ConsumeUntilResult({
    required this.state,
    required this.ticksElapsed,
    required this.deathCount,
    this.boundary,
  }) {
    assertValidState(state);
  }

  final GlobalState state;
  final int ticksElapsed;
  final int deathCount;

  /// The boundary that caused execution to pause, or null if the wait
  /// condition was satisfied normally.
  ///
  /// Expected boundaries (like [InputsDepleted]) are part of normal online
  /// execution. Unexpected boundaries may indicate bugs.
  final ReplanBoundary? boundary;
}

/// Longest a wait may run with no progress before it is declared stuck, when
/// the caller has no estimate: 10 hours.
const int defaultStuckWindowTicks = 360000;

/// Shortest stuck window, so a step planned at a few ticks still gets time to
/// show progress: 5 minutes.
const int minStuckWindowTicks = 3000;

/// How long a step planned to take [plannedTicks] may run without progress
/// before execution gives up on it: a small multiple of the plan, bounded
/// by [minStuckWindowTicks] and [defaultStuckWindowTicks].
///
/// A wait whose action never started (inputs missing, wrong action running)
/// makes no progress at all, so without this cap it burned the full 10h
/// default before execution could replan.
int stuckWindowFor(int plannedTicks) =>
    (plannedTicks * 3).clamp(minStuckWindowTicks, defaultStuckWindowTicks);

/// Deaths in a row without progress on the wait before [consumeUntil] stops
/// respawning and returns a [Death] boundary.
const int maxFruitlessDeaths = 5;

/// Advances state until a condition is satisfied.
///
/// Uses [consumeTicksUntil] to efficiently process ticks, checking the
/// condition after each action iteration. Automatically restarts the activity
/// after death and tracks how many deaths occurred.
///
/// Returns the final state, actual ticks elapsed, death count, and any
/// [ReplanBoundary] that caused execution to pause.
///
/// [maxTicks] is the stuck window: if a window passes with no progress on
/// [waitFor], the result is [NoProgressPossible]. Windows that make progress
/// keep going. Defaults to [defaultStuckWindowTicks]; plan steps pass
/// [stuckWindowFor] their planned ticks.
///
/// ## Boundary Handling
///
/// - [Death]: Auto-restarts the activity and continues (expected)
/// - [InputsDepleted]: For consuming actions, switches to producer to gather
///   more inputs, then continues (expected)
/// - [InventoryFull]: Returns with boundary set (caller decides what to do)
/// - [WaitConditionSatisfied]: Normal completion, boundary is null
///
/// Unexpected boundaries indicate potential bugs in the planner.
ConsumeUntilResult consumeUntil(
  GlobalState originalState,
  WaitFor waitFor, {
  required Random random,
  Tick? maxTicks,
}) {
  assertValidState(originalState);

  var state = originalState;
  final alreadySatisfied = waitFor.findSatisfied(state);
  if (alreadySatisfied != null) {
    // Already satisfied - return immediately with 0 ticks elapsed.
    // This can happen when a previous step in the plan already satisfied
    // the condition (e.g., multiple macros targeting the same boundary).
    return ConsumeUntilResult(
      state: state,
      ticksElapsed: 0,
      deathCount: 0,
      boundary: WaitConditionSatisfied(satisfiedWaitFor: alreadySatisfied),
    );
  }

  final originalActivityId = state.currentActionId;
  final registries = state.registries;
  var totalTicksElapsed = 0;
  var deathCount = 0;
  final stuckWindow = maxTicks ?? defaultStuckWindowTicks;
  var fruitlessDeaths = 0;

  // Keep running until the condition is satisfied, restarting after deaths
  while (true) {
    final builder = StateUpdateBuilder(state);
    final progressBefore = waitFor.progress(state);

    // Use consumeTicksUntil which checks the condition after each action
    final stopReason = consumeTicksUntil(
      builder,
      random: random,
      stopCondition: (s) => waitFor.isSatisfied(s),
      maxTicks: stuckWindow,
    );

    state = builder.build();
    totalTicksElapsed += builder.ticksElapsed;

    // If we hit maxTicks without progress, we're stuck
    if (stopReason == ConsumeTicksStopReason.maxTicksReached) {
      final progressAfter = waitFor.progress(state);
      if (progressAfter <= progressBefore) {
        return ConsumeUntilResult(
          state: state,
          ticksElapsed: totalTicksElapsed,
          deathCount: deathCount,
          boundary: NoProgressPossible(
            reason:
                'Made no progress on ${waitFor.describe()} '
                'in $stuckWindow ticks',
          ),
        );
      }
      // Made some progress but not enough - continue
    }

    // Check if we're done
    final satisfied = waitFor.findSatisfied(state);
    if (satisfied != null) {
      return ConsumeUntilResult(
        state: state,
        ticksElapsed: totalTicksElapsed,
        deathCount: deathCount,
        boundary: WaitConditionSatisfied(satisfiedWaitFor: satisfied),
      );
    }

    // Check if activity stopped
    if (builder.stopReason != ActionStopReason.stillRunning) {
      if (builder.stopReason == ActionStopReason.playerDied) {
        deathCount++;

        // Respawn and continue: death ends the activity, so restart it, as
        // a player would. Stop with a Death boundary only if the activity
        // can't restart or several lives in a row made no progress (dying
        // in a loop).
        final action = originalActivityId == null
            ? null
            : registries.actionById(originalActivityId);
        fruitlessDeaths = waitFor.progress(state) > progressBefore
            ? 0
            : fruitlessDeaths + 1;
        if (action != null &&
            fruitlessDeaths < maxFruitlessDeaths &&
            state.canStartAction(action)) {
          state = state.startAction(action, random: random);
          continue;
        }
        return ConsumeUntilResult(
          state: state,
          ticksElapsed: totalTicksElapsed,
          deathCount: deathCount,
          boundary: Death(
            actionId: originalActivityId,
            lostItem: builder.lastDeathPenalty?.itemLost,
            slotRolled: builder.lastDeathPenalty?.slotRolled,
          ),
        );
      }

      // For other stop reasons (outOfInputs, inventoryFull), try to adapt.
      // For skill goals with consuming actions, switch to producer to gather
      // inputs.
      if (waitFor is WaitForSkillXp && originalActivityId != null) {
        final currentAction = registries.actionById(originalActivityId);

        // Check if this is a consuming action (has inputs)
        if (currentAction is SkillAction &&
            currentAction.recipe.inputs.isNotEmpty) {
          // Find producers for the inputs this action needs
          final producers = findProducersFor(state, currentAction, registries);

          if (producers.isNotEmpty) {
            final producer = producers.first;
            final inputItemId = currentAction.recipe.inputs.keys.first;

            // Calculate buffer: enough to consume for ~5 minutes
            final consumptionRate = currentAction.recipe.inputs.values.first;
            final ticksPerConsume =
                (currentAction.minDuration.inMilliseconds /
                        Duration.millisecondsPerSecond *
                        10)
                    .round();
            const bufferTicks = 3000; // 5 minutes at 100ms/tick
            final bufferCount =
                ((bufferTicks / ticksPerConsume) * consumptionRate).ceil();

            // Switch to producer (this is an expected InputsDepleted boundary)
            state = state.startAction(producer, random: random);

            // Gather inputs
            final gatherResult = consumeUntil(
              state,
              WaitForInventoryAtLeast(inputItemId, bufferCount),
              random: random,
            );
            state = gatherResult.state;
            totalTicksElapsed += gatherResult.ticksElapsed;
            deathCount += gatherResult.deathCount;

            // Try to switch back to consumer
            try {
              state = state.startAction(currentAction, random: random);
              continue; // Continue consuming
            } on Exception {
              // Can't restart consumer (still missing inputs) - fall through
              // to return the boundary
            }
          }
        }
      }

      // Cannot adapt - return with the boundary that caused the stop
      final inputItemId = originalActivityId != null
          ? () {
              final action = registries.actionById(originalActivityId);
              if (action is SkillAction && action.recipe.inputs.isNotEmpty) {
                return action.recipe.inputs.keys.first;
              }
              return null;
            }()
          : null;

      final boundary = boundaryFromStopReason(
        builder.stopReason,
        actionId: originalActivityId,
        missingItemId: inputItemId,
      );

      return ConsumeUntilResult(
        state: state,
        ticksElapsed: totalTicksElapsed,
        deathCount: deathCount,
        boundary: boundary,
      );
    }

    // Zero ticks with action still running is an engine bug - the condition
    // wasn't satisfied but no ticks were consumed and the action didn't stop.
    if (builder.ticksElapsed == 0) {
      throw StateError(
        'consumeTicksUntil returned 0 ticks without satisfying condition '
        'and action still running: ${waitFor.describe()}',
      );
    }
  }
}

/// Creates a [ReplanBoundary] from an [ActionStopReason].
ReplanBoundary boundaryFromStopReason(
  ActionStopReason stopReason, {
  ActionId? actionId,
  MelvorId? missingItemId,
  DeathPenaltyResult? deathPenalty,
}) {
  return switch (stopReason) {
    ActionStopReason.stillRunning => const WaitConditionSatisfied(),
    ActionStopReason.playerDied => Death(
      actionId: actionId,
      lostItem: deathPenalty?.itemLost,
      slotRolled: deathPenalty?.slotRolled,
    ),
    ActionStopReason.outOfInputs =>
      actionId != null && missingItemId != null
          ? InputsDepleted(actionId: actionId, missingItemId: missingItemId)
          : const NoProgressPossible(reason: 'Out of inputs'),
    ActionStopReason.inventoryFull => const InventoryFull(),
    ActionStopReason.slayerTaskComplete ||
    ActionStopReason.combatEventAreaComplete => const WaitConditionSatisfied(),
    ActionStopReason.outOfRunes => const NoProgressPossible(
      reason: 'Out of runes',
    ),
    ActionStopReason.outOfAmmo => const NoProgressPossible(
      reason: 'Out of ammo',
    ),
    ActionStopReason.wrongDamageType => const NoProgressPossible(
      reason: 'Wrong damage type',
    ),
    ActionStopReason.stunned ||
    ActionStopReason.sequenceComplete => const WaitConditionSatisfied(),
  };
}
