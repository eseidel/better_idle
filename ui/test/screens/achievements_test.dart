import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/game_store.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/screens/completion_log.dart' show CompletionLogFilter;
import 'package:ui/src/services/toast_service.dart';

import '../helpers/ui_harness.dart';

const _welcome = MelvorId('melvorF:NEW_ACHIEVEMENT_1_0');
const _lemon = MelvorId('melvorF:NEW_ACHIEVEMENT_2_20');

void main() {
  testScreen('lists achievements with the earned count', (t) async {
    final state = GlobalState.test(
      t.registries,
      earnedAchievements: {_welcome},
    );
    await t.pumpRoute('/achievements', state);

    final available = t.registries.achievements.all
        .where((a) => a.isAvailableIn(state))
        .length;
    expect(find.text('Earned: 1 / $available'), findsOneWidget);
    expect(find.text('Welcome to Melvor'), findsOneWidget);
    await t.tester.scrollUntilVisible(find.text('Other game modes'), 500);
    expect(find.text('Other game modes'), findsOneWidget);
  });

  testScreen('filter shows only earned and remembers it', (t) async {
    final state = GlobalState.test(
      t.registries,
      earnedAchievements: {_welcome},
    );
    await t.pumpRoute('/achievements', state);
    await t.tap(find.text('Done'));

    expect(find.text('Welcome to Melvor'), findsOneWidget);
    expect(find.text('99 Attack'), findsNothing);
    expect(find.text('Other game modes'), findsNothing);

    await t.goTo('/bank');
    await t.goTo('/achievements');
    final filter = t.tester.widget<SegmentedButton<CompletionLogFilter>>(
      find.byType(SegmentedButton<CompletionLogFilter>),
    );
    expect(filter.selected, {CompletionLogFilter.done});
  });

  testScreen('an earned achievement shows a toast', (t) async {
    await t.pumpRoute('/achievements', t.state());
    toastService.showAchievement(t.registries.achievements.byId(_lemon)!);
    await t.tester.pump();
    await t.tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Achievement: Lemon'), findsOneWidget);
    // Let the toast's hide timer finish.
    await t.tester.pump(const Duration(seconds: 3));
  });

  testScreen('the store earns achievements as state changes', (t) async {
    final earned = <Achievement>[];
    final store = Store<GlobalState>(
      initialState: GlobalState.test(t.registries),
      wrapReduce: EarnAchievements(onEarned: earned.add),
    );
    final lemon = t.registries.items.byId(const MelvorId('melvorD:Lemon'));
    await store.dispatchAndWait(DebugAddItemAction(item: lemon));

    expect(earned.map((a) => a.id), [_lemon]);
    expect(store.state.earnedAchievements, contains(_lemon));

    // Nothing relevant changed, so nothing more is earned.
    await store.dispatchAndWait(DebugAddItemAction(item: lemon));
    expect(earned, hasLength(1));
  });

  testScreen('a loaded save earns what it already meets, silently', (t) async {
    final store = createGameStore(
      initialState: GlobalState.empty(t.registries),
    );
    expect(store.state.earnedAchievements, contains(_welcome));
  });
}
