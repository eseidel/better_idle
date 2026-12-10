/// End-to-end planned-vs-actual tests over the goals from the solver study.
///
/// Each goal runs the real solver and executes the plan with replanning from
/// a fresh state. A goal is expected either to reach its target with actual
/// ticks close to planned, or to fail quickly with a reason. Goals the solver
/// gets wrong today are [_KnownBad]: the test asserts they still miss their
/// target, so fixing one fails the test until the expectation is flipped,
/// and the count of known-bad cases measures progress.
library;

import 'package:logic/logic.dart';
import 'package:logic/src/solver/execution/plan_vs_actual.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

/// How far actual ticks may stray from planned before a run counts as wrong.
const _tolerance = 0.15;

sealed class _Expectation {
  const _Expectation();

  /// Null if [report] meets this expectation, else why not.
  String? check(PlanVsActualReport report);
}

/// The goal is reached, with actual ticks within [_tolerance] of planned.
class _Reaches extends _Expectation {
  const _Reaches();

  @override
  String? check(PlanVsActualReport report) {
    if (!report.goalReached) return 'did not reach goal';
    if (!report.withinTolerance(_tolerance)) {
      return 'drift outside ±${(_tolerance * 100).round()}%';
    }
    return null;
  }
}

/// The goal is infeasible and the solver says so quickly, naming [reason].
class _FailsFast extends _Expectation {
  const _FailsFast(this.reason);

  final String reason;

  @override
  String? check(PlanVsActualReport report) {
    if (report.goalReached) return 'unexpectedly reached goal';
    if (report.wallTime > const Duration(seconds: 2)) return 'slow failure';
    if (!(report.failureReason ?? '').contains(reason)) {
      return 'failure reason does not mention "$reason"';
    }
    return null;
  }
}

/// The solver should meet [target] but does not yet; see [issue].
class _KnownBad extends _Expectation {
  const _KnownBad(this.issue, this.target);

  final int issue;
  final _Expectation target;

  @override
  String? check(PlanVsActualReport report) {
    if (target.check(report) == null) {
      return 'now meets its target; mark it fixed (was #$issue)';
    }
    return null;
  }
}

const _issueBase = 'https://github.com/eseidel/better_idle/issues';

final Map<String, _Expectation> _expectations = {
  'WC 10': const _Reaches(),
  'WC 50': const _Reaches(),
  'FM 30': const _Reaches(),
  'Cook 30': const _Reaches(),
  'Smith 2': const _Reaches(),
  'Smith 30': const _Reaches(),
  'WC 50 + FM 50': const _Reaches(),
  // The plan charges no time for resting HP back after failed steals; the
  // run does (#388).
  'Thieving 30': const _KnownBad(388, _Reaches()),
  // Garum Herb needs Thieving 31 (or Farming) first, which the solver does
  // not plan (#305); failing fast with the reason is right for now.
  'Herblore 20': const _FailsFast('Garum Herb'),
  'WC 20 + Fish 20 + Cook 20': const _Reaches(),
  'Thieving 4 + Fletch 3 + Herb 5': const _FailsFast('Garum Herb'),
  // The A* doesn't buy inputs from the shop; the strategic layer does.
  'Craft 20': const _FailsFast('Leather'),
  // The A* has no farming model; the strategic layer plans crops (#443).
  'Farming 30': const _FailsFast('Farming'),
};

void main() {
  late GlobalState fresh;

  setUpAll(() async {
    await loadTestRegistries();
    fresh = GlobalState.empty(testRegistries);
  });

  test('every standard case has an expectation', () {
    expect(
      standardPlanVsActualCases.map((c) => c.name).toSet(),
      _expectations.keys.toSet(),
    );
  });

  test('long milestones are separate, with long budgets', () {
    // Run by `bin/solver_e2e.dart --long`, not here: they take minutes.
    final standard = standardPlanVsActualCases.map((c) => c.name).toSet();
    expect(longPlanVsActualCases.map((c) => c.name), [
      'WC 99',
      'Gathering 99',
      'Gathering 99 + Farming',
    ]);
    for (final c in longPlanVsActualCases) {
      expect(standard, isNot(contains(c.name)));
      expect(
        c.maxTotalTicks,
        greaterThan(standardPlanVsActualCases.first.maxTotalTicks),
      );
    }
  });

  for (final testCase in standardPlanVsActualCases) {
    final expectation = _expectations[testCase.name];
    if (expectation == null) continue;
    final label = expectation is _KnownBad
        ? '${testCase.name} (known bad: $_issueBase/${expectation.issue})'
        : testCase.name;
    test(label, () {
      final report = runPlanVsActual(fresh, testCase);
      final problem = expectation.check(report);
      expect(problem, isNull, reason: report.describe());
      // The lower bound is admissible: no plan or run beats it.
      final bound = report.lowerBoundTicks;
      if (bound != null && report.goalReached) {
        expect(bound, lessThanOrEqualTo(report.plannedTicks!));
        expect(bound, lessThanOrEqualTo(report.actualTicks));
      }
    });
  }
}
