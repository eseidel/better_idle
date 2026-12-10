import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/completion_log.dart';
import 'package:ui/src/services/ui_preferences.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('shows overall completion and each category', (t) async {
    final state = t.state();
    await t.pumpRoute('/completion_log', state);

    expect(
      find.text(
        'Completion: ${formatCompletionPercent(state.completionPercent)}',
      ),
      findsOneWidget,
    );
    for (final tab in CompletionLogTab.values) {
      expect(find.text(tab.labelWithPercent(state.completion)), findsOneWidget);
    }
  });

  testScreen('item log filters found and missing items', (t) async {
    final logs = t.registries.items.byName('Normal Logs');
    final state = GlobalState.test(
      t.registries,
      // Found, then sold: still in the log.
      inventory: Inventory.empty(
        t.registries.items,
      ).adding(ItemStack(logs, count: 1)).removing(ItemStack(logs, count: 1)),
    );
    await t.pumpRoute('/completion_log', state);
    await t.tap(find.textContaining('Items '));

    await t.tap(find.text('Done'));
    expect(find.byTooltip('Normal Logs'), findsOneWidget);
    expect(find.byTooltip('Oak Logs'), findsNothing);

    await t.tap(find.text('Missing'));
    expect(find.byTooltip('Normal Logs'), findsNothing);
    expect(find.byTooltip('Oak Logs'), findsOneWidget);
  });

  testScreen('monster log shows kill counts', (t) async {
    final state = GlobalState.test(
      t.registries,
      statistics: Statistics(
        monsterKills: {const MelvorId('melvorD:Chicken'): 3},
      ),
    );
    await t.pumpRoute('/completion_log', state);
    await t.tap(find.textContaining('Monsters '));
    await t.tap(find.text('Done'));

    expect(find.byTooltip('Chicken\n3 kills'), findsOneWidget);
  });

  testScreen('tapping a monster shows its lifetime stats', (t) async {
    const chicken = MelvorId('melvorD:Chicken');
    final state = GlobalState.test(
      t.registries,
      statistics: const Statistics.empty().adding(
        StatisticsTally()
          ..recordMonsterKill(chicken)
          ..recordMonsterKill(chicken)
          ..recordMonsterKill(chicken)
          ..addMonster(chicken, MonsterStat.seen, 4)
          ..addMonster(chicken, MonsterStat.ranAway),
      ),
    );
    await t.pumpRoute('/completion_log', state);
    await t.tap(find.textContaining('Monsters '));
    await t.tap(find.text('Done'));
    await t.tap(find.byTooltip('Chicken\n3 kills'));

    expect(find.byType(AlertDialog), findsOneWidget);
    Finder inDialog(String text) => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text(text),
    );
    for (final label in ['Seen', 'Ran away', 'Killed', 'Damage dealt']) {
      expect(inDialog(label), findsOneWidget);
    }
    // Killed 3, seen 4, ran away 1; every other counter is zero.
    expect(inDialog('3'), findsOneWidget);
    expect(inDialog('4'), findsOneWidget);
    expect(inDialog('1'), findsOneWidget);
  });

  testScreen('remembers the tab and filter across navigation', (t) async {
    await t.pumpRoute('/completion_log', t.state());
    await t.tap(find.textContaining('Pets '));
    await t.tap(find.text('Missing'));

    await t.goTo('/bank');
    await t.goTo('/completion_log');

    final tabBar = t.tester.widget<TabBar>(find.byType(TabBar));
    expect(tabBar.controller!.index, CompletionLogTab.pets.index);
    // Saved the way every remembered tab is (createRememberedTabController).
    expect(
      uiPreferences.getInt(CompletionLogTab.preferenceKey),
      CompletionLogTab.pets.index,
    );
    final filter = t.tester.widget<SegmentedButton<CompletionLogFilter>>(
      find.byType(SegmentedButton<CompletionLogFilter>),
    );
    expect(filter.selected, {CompletionLogFilter.missing});
  });

  testScreen('offers no scope picker without expansions', (t) async {
    await t.pumpRoute('/completion_log', t.state());
    expect(find.byType(DropdownButton<CompletionScope>), findsNothing);
  });

  testScreen('picks and remembers a completion scope', (t) async {
    final throne = (await t.tester.runAsync(
      () => loadCachedRegistries(
        cacheDir: Directory('.cache'),
        expansions: {Expansion.throneOfTheHerald},
      ),
    ))!;
    await t.pumpRoute('/completion_log', GlobalState.test(throne));
    expect(find.text('Base Game'), findsOneWidget);

    await t.tap(find.byType(DropdownButton<CompletionScope>));
    await t.tap(find.text('Throne of the Herald').last);

    await t.goTo('/bank');
    await t.goTo('/completion_log');
    final picker = t.tester.widget<DropdownButton<CompletionScope>>(
      find.byType(DropdownButton<CompletionScope>),
    );
    expect(picker.value, CompletionScope.throneOfTheHerald);
  });
}
