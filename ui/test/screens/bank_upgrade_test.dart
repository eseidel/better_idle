import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/bank.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('the upgrade quantity starts at as many as affordable', (t) async {
    final helmet = t.registries.items.byName('Bronze Helmet');
    final silver = t.registries.items.byName('Silver Bar');
    // Each upgrade costs a helmet, 10 Silver Bars and 5,000 GP: 3 affordable.
    final state = t.state(
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(helmet, count: 3),
        ItemStack(silver, count: 40),
      ]),
      currencies: {Currency.gp: 20000},
    );
    final store = await t.pumpRoute('/bank', state);

    await t.tap(
      find.byWidgetPredicate((w) => w is StackCell && w.stack.item == helmet),
    );
    expect(find.text('Quantity: 3'), findsOneWidget);
    await t.tap(find.text('Upgrade x3'));

    expect(store.state.inventory.countById(helmet.id), 0);
    expect(store.state.inventory.countById(silver.id), 10);
  }, size: UiTester.wide);

  testScreen('an unaffordable upgrade shows what one costs', (t) async {
    final helmet = t.registries.items.byName('Bronze Helmet');
    await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(t.registries.items, [
          ItemStack(helmet, count: 1),
        ]),
      ),
    );
    await t.tap(find.byTooltip('Bronze Helmet'));
    expect(find.text('10 Silver Bar'), findsOneWidget);
  }, size: UiTester.wide);

  testScreen('an upgrade the full bank has no room for says so', (t) async {
    final helmet = t.registries.items.byName('Bronze Helmet');
    final silver = t.registries.items.byName('Silver Bar');
    // One upgrade leaves both of its costs in the bank.
    final base = t.state(currencies: {Currency.gp: 5000});
    final upgraded = t.registries.itemUpgrades
        .upgradesForItem(helmet.id)
        .map((u) => u.upgradedItemId);
    final state = base.copyWith(
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(helmet, count: 3),
        ItemStack(silver, count: 40),
        for (final item
            in t.registries.items.all
                .where(
                  (i) => i != helmet && i != silver && !upgraded.contains(i.id),
                )
                .take(base.inventoryCapacity - 2))
          ItemStack(item, count: 1),
      ]),
    );
    await t.pumpRoute('/bank', state);

    await t.tap(
      find.byWidgetPredicate((w) => w is StackCell && w.stack.item == helmet),
    );
    expect(find.text('Your bank is full'), findsOneWidget);
    expect(
      t.tester
          .widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Upgrade'),
          )
          .enabled,
      isFalse,
    );
  }, size: UiTester.wide);

  testScreen('perfect food downgrades to its plain version', (t) async {
    final perfect = t.registries.items.byName('Shrimp (Perfect)');
    final plain = t.registries.items.byName('Shrimp');
    final store = await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(t.registries.items, [
          ItemStack(perfect, count: 3),
        ]),
      ),
    );
    await t.tap(find.byTooltip(perfect.name));
    expect(find.text('Downgrade Item'), findsOneWidget);
    await t.tap(find.text('Downgrade x3'));

    expect(store.state.inventory.countById(perfect.id), 0);
    expect(store.state.inventory.countById(plain.id), 3);
  }, size: UiTester.wide);

  testScreen('the lock button locks and unlocks an item', (t) async {
    final helmet = t.registries.items.byName('Bronze Helmet');
    final store = await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(t.registries.items, [
          ItemStack(helmet, count: 1),
        ]),
      ),
    );
    await t.tap(find.byTooltip(helmet.name));
    await t.tap(find.byTooltip("Lock, so it can't be sold"));
    expect(store.state.bankTabs.isLocked(helmet.id), isTrue);
    await t.tap(find.byTooltip('Unlock, so it can be sold'));
    expect(store.state.bankTabs.isLocked(helmet.id), isFalse);
  }, size: UiTester.wide);
}
