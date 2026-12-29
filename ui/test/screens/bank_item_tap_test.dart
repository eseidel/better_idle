import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

/// A bank tap opens the item at once: nothing on a cell listens for a double
/// tap, which would hold every single tap for kDoubleTapTimeout (#736).
/// Equipping lives in the item's details.
void main() {
  testScreen('tapping an item opens its details without waiting', (t) async {
    final items = t.registries.items;
    final dagger = items.byName('Bronze Dagger');
    await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(items, [ItemStack(dagger, count: 1)]),
      ),
    );

    // No time passes between the tap and these frames: the details only show
    // if the tap resolved on pointer up.
    await t.tester.tap(find.byTooltip('Bronze Dagger'));
    await t.tester.pump();
    await t.tester.pump();
    expect(find.widgetWithText(ElevatedButton, 'Equip'), findsOneWidget);
  });

  testScreen('equipping is a button in the details', (t) async {
    final items = t.registries.items;
    final dagger = items.byName('Bronze Dagger');
    await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(items, [ItemStack(dagger, count: 1)]),
      ),
    );

    await t.tap(find.byTooltip('Bronze Dagger'));
    await t.tap(find.widgetWithText(ElevatedButton, 'Equip'));
    expect(t.store.state.equipment.gearInSlot(EquipmentSlot.weapon), dagger);
  });

  testScreen('an item reopens on the upgrade picked for it last', (t) async {
    final items = t.registries.items;
    // An item that two upgrades use, neither needing Herblore mastery.
    final byItem = <MelvorId, List<ItemUpgrade>>{};
    for (final upgrade in t.registries.itemUpgrades.all) {
      if (upgrade.isDowngrade || items.byId(upgrade.upgradedItemId).isPotion) {
        continue;
      }
      for (final cost in upgrade.itemCosts) {
        byItem.putIfAbsent(cost.itemId, () => []).add(upgrade);
      }
    }
    final MapEntry(key: rootId, value: choices) = byItem.entries.firstWhere(
      (e) => e.value.length > 1,
    );
    final root = items.byId(rootId);
    final picked = choices[1];
    final pickedItem = items.byId(picked.upgradedItemId);
    final state = t.state(
      inventory: Inventory.fromItems(items, [
        for (final id in {
          for (final upgrade in choices)
            for (final cost in upgrade.itemCosts) cost.itemId,
        })
          ItemStack(items.byId(id), count: 1000),
      ]),
      currencies: {for (final c in Currency.values) c: 1000000000},
    );
    await t.pumpRoute('/bank', state);

    await t.tap(find.byTooltip(root.name));
    expect(find.text('Choose an upgrade:'), findsOneWidget);
    await t.tap(find.widgetWithText(ListTile, pickedItem.name));
    expect(find.text('Choose different upgrade'), findsOneWidget);

    await t.goTo('/woodcutting');
    await t.goTo('/bank');
    await t.tap(find.byTooltip(root.name));
    expect(find.text('Choose an upgrade:'), findsNothing);
    expect(find.text('Choose different upgrade'), findsOneWidget);
  });

  testScreen('shift-clicking an item starts multi-select', (t) async {
    final items = t.registries.items;
    final dagger = items.byName('Bronze Dagger');
    final logs = items.byName('Normal Logs');
    await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(items, [
          ItemStack(dagger, count: 1),
          ItemStack(logs, count: 1),
        ]),
      ),
    );

    await t.tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.tap(find.byTooltip('Bronze Dagger'));
    await t.tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.widgetWithText(ElevatedButton, 'Equip'), findsNothing);

    await t.tap(find.byTooltip('Normal Logs'));
    expect(find.text('2 selected'), findsOneWidget);
  });

  testScreen('selected items show sell, not details, in the side panel', (
    t,
  ) async {
    final items = t.registries.items;
    final logs = items.byName('Normal Logs');
    await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(items, [ItemStack(logs, count: 10)]),
      ),
    );

    await t.tap(find.byTooltip('Normal Logs'));
    expect(find.widgetWithText(FilledButton, 'Sell'), findsNothing);

    await t.tester.longPress(find.byTooltip('Normal Logs'));
    await t.settle();
    expect(find.text('1 selected'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Sell'));
    expect(find.text('Confirm Sale'), findsOneWidget);
  }, size: UiTester.wide);
}
