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

  testScreen('sale values include the sale modifiers', (t) async {
    final logs = logsOf(t);
    // A ring worth +100% GP from log sales (Bank.getItemSalePrice).
    const ring = Item(
      id: MelvorId('test:Log_Sale_Ring'),
      name: 'Log Sale Ring',
      itemType: 'Equipment',
      sellsFor: 0,
      validSlots: [EquipmentSlot.ring],
      modifiers: ModifierDataSet([
        ModifierData(
          name: 'currencyGainFromLogSales',
          entries: [ModifierEntry(value: 100)],
        ),
      ]),
    );
    final equipment = const Equipment.empty()
        .equipGear(ring, EquipmentSlot.ring)
        .$1;
    final state = t.state(
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(logs, count: 7),
      ]),
      equipment: equipment,
    );
    await t.pump(const BankPage(), state);
    final doubled = logs.sellsFor * 7 * 2;
    expect(state.salePrice(ItemStack(logs, count: 7)), doubled);
    expect(find.text(approximateCreditString(doubled)), findsOneWidget);
  });

  testScreen('sorts by stack value and ticks that order next time (#311)', (
    t,
  ) async {
    final logs = logsOf(t);
    final lobster = lobsterOf(t);
    // Logs 1000 x 1gp, Lobster 1 x 108gp: stack value puts the logs first.
    final state = t.state(
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(lobster, count: 1),
        ItemStack(logs, count: 1000),
      ]),
    );
    final store = await t.pump(const BankPage(), state);
    // A checked menu item's label ignores pointers; the item takes the tap.
    Finder entry(String label) =>
        find.widgetWithText(CheckedPopupMenuItem<BankSortOrder>, label);

    await t.tap(find.byTooltip('Sort inventory'));
    await t.tap(entry('Stack value: high to low'));
    expect(store.state.inventory.items.map((s) => s.item), [logs, lobster]);

    await t.tap(find.byTooltip('Sort inventory'));
    await t.tap(entry('Item value: high to low'));
    expect(store.state.inventory.items.map((s) => s.item), [lobster, logs]);

    // A fresh bank page opens the menu with the last order ticked.
    await t.pump(const BankPage(), store.state);
    await t.tap(find.byTooltip('Sort inventory'));
    final checked = t.tester.widget<CheckedPopupMenuItem<BankSortOrder>>(
      entry('Item value: high to low'),
    );
    expect(checked.checked, isTrue);
  });
}
