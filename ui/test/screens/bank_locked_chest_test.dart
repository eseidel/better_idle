import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

/// The Locked Chest opens only with its key, one key per chest
/// (Bank.processItemOpen).
void main() {
  Future<void> openChestDetails(UiTester t, {required int keys}) async {
    final items = t.registries.items;
    await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(items, [
          ItemStack(items.byName('Locked Chest'), count: 2),
          if (keys > 0)
            ItemStack(items.byName('Locked Chest Key'), count: keys),
        ]),
      ),
    );
    await t.tap(find.byTooltip('Locked Chest'));
  }

  ElevatedButton openButton() =>
      find.widgetWithText(ElevatedButton, 'Open').evaluate().single.widget
          as ElevatedButton;

  testScreen('without a key the chest cannot be opened', (t) async {
    await openChestDetails(t, keys: 0);
    expect(find.text('Each one uses 1 Locked Chest Key'), findsOneWidget);
    expect(openButton().onPressed, isNull);
  });

  testScreen('with a key the chest opens and uses it up', (t) async {
    await openChestDetails(t, keys: 1);
    expect(openButton().onPressed, isNotNull);
    await t.tap(find.widgetWithText(ElevatedButton, 'Open'));
    final items = t.registries.items;
    expect(
      t.store.state.inventory.countOfItem(items.byName('Locked Chest')),
      1,
    );
  });
}
