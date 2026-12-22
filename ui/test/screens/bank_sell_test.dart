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

  testScreen('a single item has no quantity slider and still sells', (t) async {
    final items = t.registries.items;
    final dagger = items.byName('Bronze Dagger');
    final logs = items.byName('Normal Logs');
    final store = await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(items, [
          ItemStack(dagger, count: 1),
          ItemStack(logs, count: 5),
        ]),
      ),
    );

    await t.tap(find.byTooltip('Normal Logs'));
    expect(find.byType(Slider), findsWidgets);

    await t.tap(find.byTooltip('Bronze Dagger'));
    expect(find.byType(Slider), findsNothing);
    await t.tap(find.widgetWithText(ElevatedButton, 'Sell'));
    expect(store.state.inventory.countOfItem(dagger), 0);
  }, size: UiTester.wide);

  testScreen('the last row scrolls clear of the sale snack bar', (t) async {
    final items = t.registries.items;
    final sellable = items.all.where((i) => i.sellsFor > 0).take(120).toList();
    await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(items, [
          for (final item in sellable) ItemStack(item, count: 1),
        ]),
      ),
    );
    await sell(t, sellable.first.name);
    expect(find.byType(SnackBar), findsOneWidget);

    final grid = find.byType(GridView);
    await t.tester.drag(grid, const Offset(0, -100000));
    await t.tester.pump();
    final last = find.byTooltip(sellable.last.name);
    expect(
      t.tester.getRect(last).bottom,
      lessThanOrEqualTo(t.tester.getRect(find.byType(SnackBar)).top),
    );
  }, size: UiTester.wide);
}
