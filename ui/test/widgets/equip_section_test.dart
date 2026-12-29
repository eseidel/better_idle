import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/equip_section.dart';

import '../helpers/ui_harness.dart';

/// The item sheet shows what an item would replace, whatever its slot.
void main() {
  testScreen('gear swaps with what is worn, then unequips', (t) async {
    final items = t.registries.items;
    final bronze = items.byName('Bronze Helmet');
    final iron = items.byName('Iron Helmet');
    var closed = 0;
    await t.pump(
      Scaffold(
        body: EquipSection(item: iron, onClose: () => closed++),
      ),
      t.state(
        inventory: Inventory.fromItems(items, [ItemStack(iron, count: 2)]),
        equipment: const Equipment.empty()
            .equipGear(bronze, EquipmentSlot.helmet)
            .$1,
      ),
    );
    Item? worn() => t.store.state.equipment.gearInSlot(EquipmentSlot.helmet);

    expect(find.text('Bronze Helmet'), findsOneWidget);
    await t.tap(find.text('Swap'));
    expect(worn(), iron);
    expect(closed, 1);

    expect(find.text('Iron Helmet'), findsOneWidget);
    await t.tap(find.text('Unequip'));
    expect(worn(), isNull);
    expect(find.text('Empty'), findsOneWidget);
    expect(find.text('Equip'), findsNWidgets(2));
  });
}
