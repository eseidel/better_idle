import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

import '../helpers/ui_harness.dart';

/// The combat page's Quick Equip button: gear from the bank in two taps,
/// combat gear first.
void main() {
  testScreen('Quick Equip on the combat page equips a weapon', (t) async {
    final items = t.registries.items;
    final sword = items.byName('Bronze Sword');
    await t.pumpRoute(
      '/combat',
      t.state(
        inventory: Inventory.fromItems(items, [ItemStack(sword, count: 1)]),
      ),
    );

    await t.tap(find.byTooltip('Quick Equip'));
    // The weapon slot opens by itself: the sword has combat stats.
    await t.tap(find.text(sword.name));
    expect(t.store.state.equipment.gearInSlot(EquipmentSlot.weapon), sword);
  });
}
