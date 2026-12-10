import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/equipment_slots.dart';

import '../helpers/ui_harness.dart';

Equipment _equipment(UiTester t, Map<EquipmentSlot, String> gear) => Equipment(
  foodSlots: const [null, null, null],
  selectedFoodSlot: 0,
  gearSlots: {
    for (final e in gear.entries)
      e.key: t.registries.items.byId(MelvorId(e.value)),
  },
);

void main() {
  testScreen('equipment dialog lists the active synergies', (t) async {
    final equipment = _equipment(t, {
      EquipmentSlot.weapon: 'melvorD:Bobs_Rake',
      EquipmentSlot.gloves: 'melvorF:Bobs_Gloves',
    });
    await t.pump(const EquipmentGridDialog(), t.state(equipment: equipment));

    expect(find.text('Item Synergies'), findsOneWidget);
    expect(find.text("Bob's Rake + Bob's Gloves Synergy"), findsOneWidget);
  });

  testScreen('shows nothing when no synergy is complete', (t) async {
    final equipment = _equipment(t, {
      EquipmentSlot.gloves: 'melvorF:Bobs_Gloves',
    });
    await t.pump(const EquipmentGridDialog(), t.state(equipment: equipment));

    expect(find.text('Item Synergies'), findsNothing);
  });
}
