import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/bank.dart';

import '../helpers/ui_harness.dart';

/// Selling from the bank is one tap with an Undo; only valuable stacks ask
/// to confirm first. Wide layout: the details are a side panel (on phones
/// the same panel opens as a drawer).
void main() {
  Future<void> sell(UiTester t, String name) async {
    await t.tap(find.byTooltip(name));
    await t.tap(find.widgetWithText(ElevatedButton, 'Sell'));
  }

  testScreen('an ordinary sale happens at once and can be undone', (t) async {
    final items = t.registries.items;
    final logs = items.byName('Normal Logs');
    final oak = items.byName('Oak Logs');
    await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(items, [
          ItemStack(logs, count: 10),
          ItemStack(oak, count: 4),
        ]),
      ),
    );

    await sell(t, 'Normal Logs');
    expect(find.text('Confirm Sell'), findsNothing);
    expect(t.store.state.inventory.countOfItem(logs), 0);
    expect(t.store.state.gp, greaterThan(0));
    expect(find.textContaining('Sold 10 Normal Logs'), findsOneWidget);

    await t.tap(find.text('Undo'));
    expect(t.store.state.inventory.countOfItem(logs), 10);
    expect(t.store.state.gp, 0);
    // Back where it was, ahead of the oak logs.
    expect(t.store.state.inventory.items.first.item, logs);
  }, size: UiTester.wide);

  testScreen('a valuable stack asks to confirm first', (t) async {
    final items = t.registries.items;
    final nest = items.byName('Bird Nest');
    final count = (confirmSaleAtGp / nest.sellsFor).ceil();
    await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(items, [ItemStack(nest, count: count)]),
      ),
    );

    await sell(t, 'Bird Nest');
    expect(find.text('Confirm Sell'), findsOneWidget);
    expect(t.store.state.inventory.countOfItem(nest), count);

    await t.tap(find.text('Confirm Sell'));
    expect(t.store.state.inventory.countOfItem(nest), 0);
    expect(find.text('Undo'), findsOneWidget);
  }, size: UiTester.wide);

  // Before: long-press one stack, tap each other stack, Sell, confirm
  // (N + 2 taps). After: the item, Sell all Logs, confirm (3 taps).
  testScreen('sells every unlocked stack of the item type at once', (t) async {
    final items = t.registries.items;
    final logs = items.byName('Normal Logs');
    final oak = items.byName('Oak Logs');
    final willow = items.byName('Willow Logs');
    final ore = items.byName('Copper Ore');
    await t.pumpRoute(
      '/bank',
      t
          .state(
            inventory: Inventory.fromItems(items, [
              ItemStack(logs, count: 10),
              ItemStack(oak, count: 4),
              ItemStack(willow, count: 2),
              ItemStack(ore, count: 7),
            ]),
          )
          .setItemsLocked([willow], locked: true),
    );

    await t.tap(find.byTooltip('Normal Logs'));
    await t.tap(find.text('Sell all Logs (2)'));
    await t.tap(find.text('Confirm Sell'));

    final inventory = t.store.state.inventory;
    expect(inventory.countOfItem(logs), 0);
    expect(inventory.countOfItem(oak), 0);
    // Locked and other types stay.
    expect(inventory.countOfItem(willow), 2);
    expect(inventory.countOfItem(ore), 7);
    expect(t.store.state.gp, greaterThan(0));
  }, size: UiTester.wide);

  testScreen('no sell-all-of-type when it would sell one stack', (t) async {
    final items = t.registries.items;
    await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(items, [
          ItemStack(items.byName('Normal Logs'), count: 10),
          ItemStack(items.byName('Copper Ore'), count: 7),
        ]),
      ),
    );
    await t.tap(find.byTooltip('Normal Logs'));
    expect(find.textContaining('Sell all Logs'), findsNothing);
  }, size: UiTester.wide);
}
