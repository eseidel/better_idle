// Times how long each screen takes to redraw when the state changes, as it
// does on every game tick, with a late-game save. Run from ui/:
//
//   flutter test test/benchmark/redraw_benchmark.dart
//
// These are debug-mode times on the Dart VM: compare them with each other,
// not with a frame budget.
// ignore_for_file: avoid_print
import 'package:async_redux/async_redux.dart';
import 'package:go_router/go_router.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/router.dart';
import 'package:ui/src/widgets/spend_mastery_dialog.dart';

import '../helpers/ui_harness.dart';

const Set<Expansion> _expansions = {
  Expansion.throneOfTheHerald,
  Expansion.atlasOfDiscovery,
};

/// Redraws to take the median of.
const _redraws = 7;

/// A change nothing on screen shows, so only redrawing is timed.
class _Touch extends ReduxAction<GlobalState> {
  @override
  GlobalState reduce() => state.copyWith(
    updatedAt: state.updatedAt.add(const Duration(milliseconds: 1)),
  );
}

GlobalState _lateGame(Registries registries) {
  var state = GlobalState.test(
    registries,
    inventory: Inventory.fromItems(registries.items, [
      for (final item in registries.items.all) ItemStack(item, count: 500),
    ]),
    skillStates: {
      for (final skill in Skill.values)
        skill: SkillState(xp: startXpForLevel(110), masteryPoolXp: 0),
    },
    currencies: {for (final c in Currency.values) c: 1000000000},
  );
  state = state.copyWith(
    actionStates: {
      for (final action in registries.allActions)
        action.id: ActionState(masteryXp: startXpForLevel(40)),
    },
  );
  for (final skill in Skill.values) {
    final cap = maxMasteryPoolXpForSkill(registries, skill);
    if (cap > 0) state = state.addSkillMasteryXp(skill, cap);
  }
  return state;
}

Future<void> _time(UiTester t, String name, Map<String, double> times) async {
  final samples = <int>[];
  for (var i = 0; i < _redraws; i++) {
    final watch = Stopwatch()..start();
    t.store.dispatch(_Touch());
    // The first pump delivers the change to the widgets, the second draws it.
    await t.tester.pump();
    await t.tester.pump();
    samples.add(watch.elapsedMicroseconds);
  }
  samples.sort();
  times[name] = samples[_redraws ~/ 2] / 1000;
}

void main() {
  testScreen('redraw times', (t) async {
    final times = <String, double>{};
    final state = _lateGame(t.registries);
    await t.pumpRoute('/bank', state);
    final routes = <String>{};
    void collect(List<RouteBase> list) {
      for (final route in list) {
        if (route is GoRoute && !route.path.contains(':')) {
          if (route.path != '/') routes.add(route.path);
        }
        collect(route.routes);
      }
    }

    collect(router.configuration.routes);
    for (final route in routes) {
      await t.goTo(route);
      await _time(t, route, times);
      t.tester.takeException();
    }
    for (final skill in Skill.values) {
      if (t.registries.masteryActionsForSkill(skill).isEmpty) continue;
      await t.pump(SpendMasteryDialog(skill: skill), state);
      await _time(t, 'spend mastery: ${skill.name}', times);
    }

    final slowest = times.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    for (final MapEntry(:key, :value) in slowest) {
      print('${value.toStringAsFixed(1).padLeft(8)} ms  $key');
    }
  }, expansions: _expansions);
}
