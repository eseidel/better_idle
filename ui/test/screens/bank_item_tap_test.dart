import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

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
    expect(find.text('Equip Gear'), findsOneWidget);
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
    await t.tap(find.textContaining('Equip in'));
    expect(t.store.state.equipment.gearInSlot(EquipmentSlot.weapon), dagger);
  });
}
