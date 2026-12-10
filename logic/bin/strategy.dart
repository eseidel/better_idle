// Plans a skill goal with the strategic layer and runs the plan on the
// engine, printing planned vs actual ticks, the investments and wall time.
//
// Usage:
//   dart run bin/strategy.dart woodcutting=99 firemaking=99 [--seed N]
//   dart run bin/strategy.dart --all 99 [--plan-only] [--stages]
//
// --all takes every skill the strategic layer trains to the given level.
// --plan-only skips the run. --stages prints the projection's stages.
// ignore_for_file: avoid_print

import 'dart:math';

import 'package:args/args.dart';
import 'package:logic/logic.dart';
import 'package:logic/src/data/registries_io.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/strategy/controller.dart';
import 'package:logic/src/solver/strategy/investments.dart';

/// The skills `--all` trains: every non-combat skill the stage LP covers.
const List<Skill> allSkills = [
  Skill.woodcutting,
  Skill.firemaking,
  Skill.fishing,
  Skill.cooking,
  Skill.mining,
  Skill.smithing,
  Skill.thieving,
  Skill.fletching,
  Skill.crafting,
  Skill.herblore,
  Skill.runecrafting,
  Skill.agility,
  Skill.astrology,
];

Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addOption('seed', defaultsTo: '1', help: 'Random seed for the run')
    ..addOption('all', help: 'Train every skill in allSkills to this level')
    ..addFlag('plan-only', help: 'Plan without running the plan')
    ..addFlag('stages', help: "Print the projection's stages");
  final results = parser.parse(args);
  final all = results['all'] as String?;
  final goal = MultiSkillGoal.fromMap({
    if (all != null)
      for (final skill in allSkills) skill: int.parse(all),
    for (final arg in results.rest)
      Skill.values.firstWhere(
        (s) => s.name.toLowerCase() == arg.split('=')[0].toLowerCase(),
      ): int.parse(
        arg.split('=')[1],
      ),
  });

  final registries = await loadRegistries();
  final state = GlobalState.empty(registries);
  final stopwatch = Stopwatch()..start();
  final StrategicPlan? plan;
  StrategicRun? run;
  if (results['plan-only'] as bool) {
    plan = planInvestments(state, goal);
  } else {
    run = runStrategy(
      state,
      goal,
      random: Random(int.parse(results['seed'] as String)),
    );
    plan = run.plan;
  }
  if (plan == null) {
    print('no plan: the stage LP cannot reach the goal');
    return;
  }
  final planned = plan.projection.ticks.round();
  print('goal: ${goal.describe()}');
  print(
    'plan=$planned baseline=${plan.baselineTicks.round()} '
    'purchases=${plan.purchases.length}',
  );
  if (run != null) {
    final drift = ((run.ticks / planned - 1) * 100).toStringAsFixed(1);
    print(
      'actual=${run.ticks} drift=$drift% '
      '${run.goalReached ? 'reached' : 'failed: ${run.failure}'} '
      'solves=${run.solves}',
    );
  }
  print('wall=${stopwatch.elapsedMilliseconds}ms');
  for (final p in plan.purchases) {
    print('  $p at ${plan.projection.purchaseTicks[p.purchase]?.round()}');
  }
  if (plan.rejected.isNotEmpty) {
    print('rejected: ${plan.rejected.take(5).join(', ')}');
  }
  if (results['stages'] as bool) {
    for (final stage in plan.projection.stages) {
      final shares = stage.shares.map(
        (action, share) => MapEntry(action.name, (share * 100).round()),
      );
      print('  @${stage.startTick.round()} +${stage.ticks.round()} $shares');
    }
  }
}
