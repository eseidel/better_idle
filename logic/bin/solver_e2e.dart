// Runs the solver's planned-vs-actual goals and prints a markdown table.
//
// Usage: dart run bin/solver_e2e.dart [--seed N] [--long]
//
// The same cases run in test/solver/plan_vs_actual_test.dart; this prints
// the numbers for comparing before and after a solver change. --long adds
// the long-horizon milestones (99 Woodcutting, 99 in every gathering skill),
// which take minutes. A second table runs the same goals through the
// strategic layer and its controller instead of the A*: the projected ticks
// with no purchases and with the purchases it chose, then what running the
// plan on the engine took, and adds the goals only it plans
// (strategicOnlyCases).
// ignore_for_file: avoid_print

import 'dart:math';

import 'package:args/args.dart';
import 'package:logic/logic.dart';
import 'package:logic/src/data/registries_io.dart';
import 'package:logic/src/solver/analysis/measured_rates.dart';
import 'package:logic/src/solver/execution/plan_vs_actual.dart';
import 'package:logic/src/solver/strategy/controller.dart';

Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addOption('seed', defaultsTo: '42', help: 'Random seed for execution')
    ..addFlag('long', help: 'Also run the long-horizon milestones');
  final results = parser.parse(args);
  final seed = int.parse(results['seed'] as String);

  final registries = await loadRegistries();
  final initial = GlobalState.empty(registries);

  print(
    '| Goal | Outcome | Lower bound | Planned | Actual | Drift | Replans '
    '| Measured | Wall |',
  );
  print('|---|---|---|---|---|---|---|---|---|');
  final oracle = RateOracle.of(registries);
  final cases = [
    ...standardPlanVsActualCases,
    if (results['long'] as bool) ...longPlanVsActualCases,
  ];
  for (final testCase in cases) {
    final measuredBefore = oracle.measurements;
    final r = runPlanVsActual(initial, testCase, seed: seed);
    final measured = oracle.measurements - measuredBefore;
    final ratio = r.driftRatio;
    final drift = ratio == null
        ? '-'
        : '${((ratio - 1) * 100).toStringAsFixed(1)}%';
    final outcome = r.goalReached ? 'reached' : 'failed: ${r.failureReason}';
    print(
      '| ${testCase.name} | $outcome | ${r.lowerBoundTicks ?? '-'} '
      '| ${r.plannedTicks ?? '-'} '
      '| ${r.actualTicks} | $drift | ${r.replanCount} | $measured '
      '| ${r.wallTime.inMilliseconds}ms |',
    );
  }

  print('');
  print(
    '| Goal | Outcome | No purchases | Strategic plan | Actual | Drift '
    '| Solves | Purchases | Wall |',
  );
  print('|---|---|---|---|---|---|---|---|---|');
  for (final testCase in [...cases, ...strategicOnlyCases]) {
    final stopwatch = Stopwatch()..start();
    final run = runStrategy(
      initial,
      testCase.goal,
      random: Random(seed),
      maxTicks: testCase.maxTotalTicks,
    );
    final plan = run.plan;
    final planned = plan?.projection.ticks.round();
    final drift = planned == null || planned == 0
        ? '-'
        : '${((run.ticks / planned - 1) * 100).toStringAsFixed(1)}%';
    final outcome = run.goalReached ? 'reached' : 'failed: ${run.failure}';
    print(
      '| ${testCase.name} | $outcome '
      '| ${plan?.baselineTicks.round() ?? '-'} | ${planned ?? '-'} '
      '| ${run.ticks} | $drift | ${run.solves} | ${run.purchased.length} '
      '| ${stopwatch.elapsedMilliseconds}ms |',
    );
  }
}
