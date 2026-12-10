/// End-to-end planned-vs-actual measurement for the solver.
///
/// Runs the solver on a goal from a fresh state, executes the result with
/// replanning, and records how the plan compared with what happened. The
/// end-to-end test suite and `bin/solver_e2e.dart` share this so the numbers
/// in a test failure and in the CLI table are the same numbers.
library;

import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/solver/analysis/skill_goal_lp.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/core/solver.dart';
import 'package:logic/src/solver/execution/execute_plan.dart';
import 'package:logic/src/state.dart';
import 'package:meta/meta.dart';

/// One goal to measure, with the limits that keep a run bounded.
@immutable
class PlanVsActualCase {
  const PlanVsActualCase({
    required this.name,
    required this.goal,
    this.maxExpandedNodes = 20000,
    this.maxTotalTicks = 2000000,
    this.maxReplans = 50,
  });

  /// Short label for tables and test names.
  final String name;

  /// The goal to reach from a fresh state.
  final Goal goal;

  /// Node cap for each solve, so a hopeless search fails in seconds.
  final int maxExpandedNodes;

  /// Tick budget across all executed segments.
  final int maxTotalTicks;

  /// Replan budget across the run.
  final int maxReplans;
}

/// What one [PlanVsActualCase] run produced.
@immutable
class PlanVsActualReport {
  const PlanVsActualReport({
    required this.testCase,
    required this.goalReached,
    required this.plannedTicks,
    required this.actualTicks,
    required this.replanCount,
    required this.wallTime,
    this.lowerBoundTicks,
    this.failureReason,
  });

  final PlanVsActualCase testCase;

  /// Whether execution reached the goal.
  final bool goalReached;

  /// Ticks the first plan expected to take, or null if no plan was found.
  final int? plannedTicks;

  /// Ticks execution took across all segments.
  final int actualTicks;

  /// Number of replans during execution.
  final int replanCount;

  /// Wall-clock time for solving and executing.
  final Duration wallTime;

  /// Admissible lower bound on ticks to the goal ([SkillGoalLp]), or null
  /// for goals it doesn't cover or can't reach. No plan can beat it, so
  /// planned ticks over this bounds how far a plan is from optimal.
  final int? lowerBoundTicks;

  /// Why the run stopped short of the goal, if it did.
  final String? failureReason;

  /// Actual over planned ticks, or null if there was no plan.
  double? get driftRatio {
    final planned = plannedTicks;
    if (planned == null || planned == 0) return null;
    return actualTicks / planned;
  }

  /// Whether actual ticks were within [tolerance] (a fraction) of planned.
  bool withinTolerance(double tolerance) {
    final ratio = driftRatio;
    return ratio != null && (ratio - 1).abs() <= tolerance;
  }

  /// One-line summary for logs and test failure messages.
  String describe() {
    final ratio = driftRatio;
    final drift = ratio == null
        ? 'n/a'
        : '${((ratio - 1) * 100).toStringAsFixed(1)}%';
    final outcome = goalReached ? 'reached' : 'FAILED: $failureReason';
    return '${testCase.name}: $outcome; planned=${plannedTicks ?? '-'} '
        'actual=$actualTicks bound=${lowerBoundTicks ?? '-'} drift=$drift '
        'replans=$replanCount '
        'wall=${wallTime.inMilliseconds}ms';
  }
}

/// Solves [testCase] from [initial] and executes it with replanning.
///
/// Planned ticks come from the first plan the solver produced, before any
/// execution, so drift between plan and execution shows up in
/// [PlanVsActualReport.driftRatio].
PlanVsActualReport runPlanVsActual(
  GlobalState initial,
  PlanVsActualCase testCase, {
  int seed = 42,
}) {
  final stopwatch = Stopwatch()..start();
  final result = solveWithReplanning(
    initial,
    testCase.goal,
    random: Random(seed),
    maxExpandedNodes: testCase.maxExpandedNodes,
    config: ReplanConfig(
      maxReplans: testCase.maxReplans,
      maxTotalTicks: testCase.maxTotalTicks,
    ),
  );
  stopwatch.stop();
  return PlanVsActualReport(
    testCase: testCase,
    goalReached: result.goalReached,
    plannedTicks: result.initialPlanTicks,
    actualTicks: result.totalTicks,
    replanCount: result.replanCount,
    wallTime: stopwatch.elapsed,
    lowerBoundTicks: SkillGoalLp.forGoal(
      initial.registries,
      testCase.goal,
    )?.solve(initial)?.ticks,
    failureReason: result.terminatingBoundary?.describe(),
  );
}

/// The goals the solver study measured, from a fresh state.
///
/// Each is cheap enough to run in CI: the node cap bounds search time and
/// the tick budget bounds execution time.
final List<PlanVsActualCase> standardPlanVsActualCases = [
  _skill('WC 10', Skill.woodcutting, 10),
  _skill('WC 50', Skill.woodcutting, 50),
  _skill('FM 30', Skill.firemaking, 30),
  _skill('Cook 30', Skill.cooking, 30),
  _skill('Smith 2', Skill.smithing, 2),
  _skill('Smith 30', Skill.smithing, 30),
  _multi('WC 50 + FM 50', {Skill.woodcutting: 50, Skill.firemaking: 50}),
  _skill('Thieving 30', Skill.thieving, 30),
  _skill('Herblore 20', Skill.herblore, 20),
  _multi('WC 20 + Fish 20 + Cook 20', {
    Skill.woodcutting: 20,
    Skill.fishing: 20,
    Skill.cooking: 20,
  }),
  // Herblore needs another skill trained first; the feasibility check
  // rejects it before searching.
  _multi('Thieving 4 + Fletch 3 + Herb 5', {
    Skill.thieving: 4,
    Skill.fletching: 3,
    Skill.herblore: 5,
  }),
  // Crafting's inputs come from the shop, which only the strategic layer
  // buys from (#787).
  _skill('Craft 20', Skill.crafting, 20),
  // Crops grow in plots beside the actions; only the strategic layer plans
  // them (#443).
  _skill('Farming 30', Skill.farming, 30),
];

/// Long-horizon milestones toward "fastest path to 100% completion"
/// (doc/solver/redesign.md, section 5). Too slow for the unit tests; run
/// with `dart run bin/solver_e2e.dart --long`.
///
/// "Gathering" is the gathering skills the A* can train; Agility and
/// Astrology join once the strategic layer plans them.
final List<PlanVsActualCase> longPlanVsActualCases = [
  _skill('WC 99', Skill.woodcutting, 99, long: true),
  _multi('Gathering 99', {
    Skill.woodcutting: 99,
    Skill.fishing: 99,
    Skill.mining: 99,
    Skill.thieving: 99,
  }, long: true),
  // Only the strategic layer plans Farming (#443); the A* fails it fast.
  _multi('Gathering 99 + Farming', {
    Skill.woodcutting: 99,
    Skill.fishing: 99,
    Skill.mining: 99,
    Skill.thieving: 99,
    Skill.farming: 99,
  }, long: true),
];

/// Goals only the strategic layer plans: the Agility course (#1002) and
/// melee fights (#1047). `bin/solver_e2e.dart` runs them in its strategic
/// table.
final List<PlanVsActualCase> strategicOnlyCases = [
  _skill('Agility 30', Skill.agility, 30),
  _skill('Attack 20', Skill.attack, 20),
  _skill('Strength 20', Skill.strength, 20),
  _skill('Defence 20', Skill.defence, 20),
  _skill('Hitpoints 15', Skill.hitpoints, 15),
];

/// Budgets for the long cases: enough ticks for months of game time.
const _longTicks = 200000000;
const _longReplans = 500;

PlanVsActualCase _skill(
  String name,
  Skill skill,
  int level, {
  bool long = false,
}) => _case(name, ReachSkillLevelGoal(skill, level), long: long);

PlanVsActualCase _multi(
  String name,
  Map<Skill, int> levels, {
  bool long = false,
}) => _case(name, MultiSkillGoal.fromMap(levels), long: long);

PlanVsActualCase _case(String name, Goal goal, {required bool long}) => long
    ? PlanVsActualCase(
        name: name,
        goal: goal,
        maxTotalTicks: _longTicks,
        maxReplans: _longReplans,
      )
    : PlanVsActualCase(name: name, goal: goal);
