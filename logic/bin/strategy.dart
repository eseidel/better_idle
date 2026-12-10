// Plans a skill goal with the strategic layer and runs the plan on the
// engine, printing planned vs actual ticks, the investments and wall time.
//
// Usage:
//   dart run bin/strategy.dart woodcutting=99 firemaking=99 [--seed N]
//   dart run bin/strategy.dart --all 99 [--plan-only] [--stages]
//
// --all takes every skill the strategic layer trains to the given level.
// --order searches for a milestone order before planning
// investments (lib/src/solver/strategy/milestones.dart). --rescore K
// (with --order) runs the joint plan and the K best orders on the engine
// and keeps the fastest there.
// --plan-only skips the run. --stages prints the projection's stages.
// --by-action prints planned vs actual ticks on each action (#1085).
// ignore_for_file: avoid_print

import 'dart:math';

import 'package:args/args.dart';
import 'package:logic/logic.dart';
import 'package:logic/src/data/registries_io.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/strategy/controller.dart';
import 'package:logic/src/solver/strategy/investments.dart';
import 'package:logic/src/solver/strategy/milestones.dart';
import 'package:logic/src/solver/prof.dart';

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
    ..addFlag('stages', help: "Print the projection's stages")
    ..addFlag('by-action', help: 'Print planned vs actual ticks on each action')
    ..addFlag('order', help: 'Search for a milestone order first')
    ..addOption(
      'rescore',
      defaultsTo: '0',
      help:
          'With --order: run this many of the best orders and keep the '
          'fastest on the engine',
    );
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
  final seed = int.parse(results['seed'] as String);
  StrategicPlan? plan;
  StrategicPlan? joint;
  StrategicRun? run;
  if (results['order'] as bool) {
    final ordered = planWithMilestones(
      state,
      goal,
      rescore: int.parse(results['rescore'] as String),
      seed: seed,
    );
    if (ordered != null) {
      final search = ordered.search;
      joint = ordered.joint;
      plan = ordered.plan;
      print(
        'joint plan=${joint.projection.ticks.round()} '
        'orders=${search.scored.length} '
        'wall=${stopwatch.elapsedMilliseconds}ms',
      );
      final ranked = [...search.scored]
        ..sort(
          (a, b) => (a.ticks ?? double.infinity).compareTo(
            b.ticks ?? double.infinity,
          ),
        );
      for (final order in ranked.take(8)) {
        print('  $order');
      }
      print('best order: ${search.best}');
      for (final rescored in ordered.rescored) {
        print('  ran $rescored');
        if (identical(rescored.plan, plan)) run = rescored.run;
      }
      print('chosen: ${plan.milestones.map((m) => m.describe()).join(' -> ')}');
    }
  } else {
    plan = planInvestments(state, goal);
  }
  if (plan == null) {
    print('no plan: the stage LP cannot reach the goal');
    return;
  }
  final planWall = stopwatch.elapsedMilliseconds;
  print(profReport());
  print(profCounts);
  if (run == null && !(results['plan-only'] as bool)) {
    if (joint != null && !identical(joint, plan)) {
      final jointRun = runStrategy(
        state,
        goal,
        random: Random(seed),
        given: joint,
      );
      print(
        'joint actual=${jointRun.ticks} '
        '${jointRun.goalReached ? 'reached' : 'failed: ${jointRun.failure}'}',
      );
    }
    run = runStrategy(state, goal, random: Random(seed), given: plan);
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
  print('wall=${stopwatch.elapsedMilliseconds}ms (plan ${planWall}ms)');
  for (final p in plan.purchases) {
    print('  $p at ${plan.projection.purchaseTicks[p.purchase]?.round()}');
  }
  if (plan.rejected.isNotEmpty) {
    print('rejected: ${plan.rejected.take(5).join(', ')}');
  }
  if (run != null && (results['by-action'] as bool)) {
    final planned = plan.projection.ticksByAction;
    final actions = {...planned.keys, ...run.ticksByAction.keys}.toList()
      ..sort(
        (a, b) =>
            (run!.ticksByAction[b] ?? 0).compareTo(run.ticksByAction[a] ?? 0),
      );
    print('action: planned actual (diff)');
    for (final action in actions) {
      final p = planned[action] ?? 0;
      final a = run.ticksByAction[action] ?? 0;
      print('  ${action.name}: ${p.round()} $a (${(a - p).round()})');
    }
  }
  if (results['stages'] as bool) {
    for (final stage in plan.projection.stages) {
      final shares = stage.shares.map(
        (action, share) => MapEntry(action.name, (share * 100).round()),
      );
      print(
        '  @${stage.startTick.round()} +${stage.ticks.round()} $shares '
        '(${stage.end})',
      );
    }
  }
}
