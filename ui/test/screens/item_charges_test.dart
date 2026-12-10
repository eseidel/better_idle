import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/equipment_slots.dart';

import '../helpers/ui_harness.dart';

const _glovesId = MelvorId('melvorF:Thieving_Gloves');

GlobalState _withGloves(UiTester t, int charges) => GlobalState.test(
  t.registries,
  equipment: Equipment(
    foodSlots: const [null, null, null],
    selectedFoodSlot: 0,
    gearSlots: {EquipmentSlot.gloves: t.registries.items.byId(_glovesId)},
  ),
  itemCharges: {_glovesId: charges},
);

void main() {
  testScreen('equipment grid shows the charges left on worn gloves', (t) async {
    await t.pump(const EquipmentGridDialog(), _withGloves(t, 485));

    expect(find.text('485'), findsOneWidget);
    expect(find.byTooltip('Thieving Gloves\n485 charges left'), findsOneWidget);
  });

  test('chargesLabel handles singular and depleted', () {
    expect(chargesLabel(1), '1 charge left');
    expect(chargesLabel(0), 'No charges left');
  });
}
