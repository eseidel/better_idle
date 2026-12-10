import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/screens/bank.dart';

import '../helpers/ui_harness.dart';

void main() {
  Item logsOf(UiTester t) => t.registries.items.byName('Normal Logs');
  Item lobsterOf(UiTester t) => t.registries.items.byName('Lobster');

  GlobalState bankState(UiTester t) {
    final logs = logsOf(t);
    final lobster = lobsterOf(t);
    return t
        .state(
          inventory: Inventory.fromItems(t.registries.items, [
            ItemStack(logs, count: 10),
            ItemStack(lobster, count: 4),
          ]),
        )
        .addBankTab()
        .moveItemsToBankTab([lobster], 1)
        .selectBankTab(0);
  }

  testScreen('shows only the selected tab and remembers a tab switch', (
    t,
  ) async {
    final store = await t.pump(const BankPage(), bankState(t));
    expect(find.byType(StackCell), findsOneWidget);
    expect(find.byTooltip('Normal Logs'), findsOneWidget);

    await t.tap(find.text('2 (1)'));
    expect(store.state.bankTabs.selectedTab, 1);
    expect(find.byTooltip('Lobster'), findsOneWidget);
    expect(find.byTooltip('Normal Logs'), findsNothing);
  });

  testScreen('reopens on the remembered tab', (t) async {
    await t.pump(const BankPage(), bankState(t).selectBankTab(1));
    expect(find.byTooltip('Lobster'), findsOneWidget);
  });

  testScreen('locked items show a lock and are skipped by sell all', (t) async {
    final logs = logsOf(t);
    final state = bankState(t).setItemsLocked([logs], locked: true);
    final store = await t.pump(const BankPage(), state);
    expect(find.byIcon(Icons.lock), findsOneWidget);

    // Everything in the tab is locked, so there is nothing to sell.
    await t.tap(find.byTooltip('Tab actions'));
    expect(find.text('Sell all unlocked (0)'), findsOneWidget);
    expect(find.text('Unlock all in tab'), findsOneWidget);

    await t.tap(find.text('Unlock all in tab'));
    expect(store.state.bankTabs.isLocked(logs.id), isFalse);

    await t.tap(find.byTooltip('Tab actions'));
    await t.tap(find.text('Sell all unlocked (1)'));
    await t.tap(find.text('Confirm Sell'));
    expect(store.state.inventory.countOfItem(logs), 0);
    expect(store.state.inventory.countOfItem(lobsterOf(t)), 4);
  });

  testScreen('long press selects, then items can move to another tab', (
    t,
  ) async {
    final store = await t.pump(const BankPage(), bankState(t));
    await t.tester.longPress(find.byTooltip('Normal Logs'));
    await t.settle();
    await t.tap(find.byTooltip('Move to tab'));
    await t.tap(find.text('Tab 2'));
    expect(store.state.bankTabs.tabOf(logsOf(t).id), 1);
    expect(store.state.stacksInTab(1), hasLength(2));
  });

  testScreen('adding a tab selects it', (t) async {
    final store = await t.pump(const BankPage(), bankState(t));
    store.dispatch(AddBankTabAction());
    await t.settle();
    expect(store.state.bankTabs.tabCount, 3);
    expect(store.state.bankTabs.selectedTab, 2);
  });
}
