import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/screens/bank.dart';
import 'package:ui/src/widgets/item_image.dart';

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

  testScreen('sell by type sells that type only, skipping locked items', (
    t,
  ) async {
    final items = t.registries.items;
    final logs = logsOf(t);
    final oak = items.byName('Oak Logs');
    final willow = items.byName('Willow Logs');
    final ore = items.byName('Copper Ore');
    final state = t
        .state(
          inventory: Inventory.fromItems(items, [
            for (final item in [logs, oak, willow, ore])
              ItemStack(item, count: 5),
          ]),
        )
        .setItemsLocked([willow], locked: true);
    final store = await t.pump(const BankPage(), state);
    await t.tap(find.byTooltip('Tab actions'));
    await t.tap(find.text('Sell by type'));
    expect(find.text('Ore (1)'), findsOneWidget);
    await t.tap(find.text('Logs (2)'));
    await t.tap(find.text('Confirm Sell'));
    final inventory = store.state.inventory;
    expect([logs, oak, willow, ore].map(inventory.countOfItem), [0, 0, 5, 5]);
  });

  testScreen('long press selects, then items can move to another tab', (
    t,
  ) async {
    final store = await t.pump(const BankPage(), bankState(t));
    await t.tester.longPress(find.byTooltip('Normal Logs'));
    await t.settle();
    await t.tap(find.widgetWithText(OutlinedButton, 'Move to tab'));
    await t.tap(find.text('Tab 2'));
    expect(store.state.bankTabs.tabOf(logsOf(t).id), 1);
    expect(store.state.stacksInTab(1), hasLength(2));
  });

  testScreen('renaming a tab shows its name; blank goes back to its number', (
    t,
  ) async {
    final store = await t.pump(const BankPage(), bankState(t).selectBankTab(1));
    await t.tap(find.byTooltip('Tab actions'));
    await t.tap(find.text('Rename tab'));
    await t.tester.enterText(find.byType(TextField), 'Food');
    await t.tap(find.text('Save'));
    expect(store.state.bankTabs.nameOf(1), 'Food');
    expect(find.text('Food (1)'), findsOneWidget);

    // The move-to-tab sheet uses the name too.
    await t.tester.longPress(find.byTooltip('Lobster'));
    await t.settle();
    await t.tap(find.widgetWithText(OutlinedButton, 'Move to tab'));
    expect(find.text('Food'), findsOneWidget);
    await t.tap(find.text('Tab 1'));

    await t.tap(find.text('Food (0)'));
    await t.tap(find.byTooltip('Tab actions'));
    await t.tap(find.text('Rename tab'));
    await t.tester.enterText(find.byType(TextField), '  ');
    await t.tap(find.text('Save'));
    expect(store.state.bankTabs.nameOf(1), isNull);
    expect(find.text('2 (0)'), findsOneWidget);
  });

  testScreen('a tab shows its first item, or the icon picked for it', (
    t,
  ) async {
    final logs = logsOf(t);
    final oak = t.registries.items.byName('Oak Logs');
    final state = bankState(t);
    final store = await t.pump(
      const BankPage(),
      state.copyWith(
        inventory: state.inventory.adding(ItemStack(oak, count: 2)),
      ),
    );
    ChoiceChip chip(String label) =>
        t.tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label));
    ItemImage? avatarOf(String label) => chip(label).avatar as ItemImage?;
    expect(avatarOf('1 (2)')?.item, logs);
    expect(avatarOf('2 (1)')?.item, lobsterOf(t));

    await t.tap(find.byTooltip('Tab actions'));
    await t.tap(find.text('Set tab icon'));
    await t.tap(find.byTooltip('Oak Logs').last);
    expect(store.state.bankTabs.iconOf(0), oak.id);
    expect(avatarOf('1 (2)')?.item, oak);

    await t.tap(find.byTooltip('Tab actions'));
    await t.tap(find.text('Set tab icon'));
    await t.tap(find.text('First item in the tab'));
    expect(store.state.bankTabs.iconOf(0), isNull);
    expect(avatarOf('1 (2)')?.item, logs);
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

    await t.tap(find.byTooltip('Sort order'));
    await t.tap(entry('Stack value: high to low'));
    expect(store.state.inventory.items.map((s) => s.item), [logs, lobster]);

    await t.tap(find.byTooltip('Sort order'));
    await t.tap(entry('Item value: high to low'));
    expect(store.state.inventory.items.map((s) => s.item), [lobster, logs]);

    // A fresh bank page opens the menu with the last order ticked.
    await t.pump(const BankPage(), store.state);
    await t.tap(find.byTooltip('Sort order'));
    final checked = t.tester.widget<CheckedPopupMenuItem<BankSortOrder>>(
      entry('Item value: high to low'),
    );
    expect(checked.checked, isTrue);
  });

  testScreen('one tap on sort sorts by the last order picked', (t) async {
    final logs = logsOf(t);
    final lobster = lobsterOf(t);
    final store = await t.pump(
      const BankPage(),
      t.state(
        inventory: Inventory.fromItems(t.registries.items, [
          ItemStack(lobster, count: 1),
          ItemStack(logs, count: 1000),
        ]),
      ),
    );
    await t.tap(find.byTooltip('Sort order'));
    await t.tap(
      find.widgetWithText(
        CheckedPopupMenuItem<BankSortOrder>,
        'Stack value: high to low',
      ),
    );
    store.dispatch(MoveBankItemAction(item: lobster, onto: logs));
    await t.settle();
    expect(store.state.inventory.items.first.item, lobster);

    await t.tap(find.byTooltip('Sort: Stack value: high to low'));
    expect(store.state.inventory.items.map((s) => s.item), [logs, lobster]);
  });

  testScreen('rearranging drags an item into place; Custom restores it', (
    t,
  ) async {
    final logs = logsOf(t);
    final lobster = lobsterOf(t);
    final oak = t.registries.items.byName('Oak Logs');
    final state = t.state(
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(logs, count: 1),
        ItemStack(oak, count: 1),
        ItemStack(lobster, count: 1),
      ]),
    );
    final store = await t.pump(const BankPage(), state);
    List<Item> order() => [
      for (final stack in store.state.inventory.items) stack.item,
    ];

    await t.tap(find.byTooltip('Tab actions'));
    await t.tap(find.text('Rearrange items'));
    expect(find.text('Done'), findsOneWidget);

    // Long-press Lobster and drop it on Normal Logs.
    final gesture = await t.tester.startGesture(
      t.tester.getCenter(find.byTooltip('Lobster')),
    );
    await t.tester.pump(const Duration(milliseconds: 300));
    await gesture.moveTo(t.tester.getCenter(find.byTooltip('Normal Logs')));
    await t.tester.pump();
    await gesture.up();
    await t.tester.pumpAndSettle();
    expect(order(), [lobster, logs, oak]);
    // Rearranging doesn't start a multi-select.
    expect(find.text('1 selected'), findsNothing);

    await t.tap(find.text('Done'));
    expect(find.text('Done'), findsNothing);

    Finder entry(String label) =>
        find.widgetWithText(CheckedPopupMenuItem<BankSortOrder>, label);
    await t.tap(find.byTooltip('Sort order'));
    await t.tap(entry('Item value: low to high'));
    expect(order().first, logs);
    await t.tap(find.byTooltip('Sort order'));
    await t.tap(entry('Custom'));
    expect(order(), [lobster, logs, oak]);
  });
}
