import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/equipment_set_selector.dart';
import 'package:ui/src/widgets/equipment_slots.dart';
import 'package:ui/src/widgets/quick_equip_dialog.dart';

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

  testScreen('a skill page shows the charges left on the gloves it uses', (
    t,
  ) async {
    await t.pumpRoute('/thieving', _withGloves(t, 485));
    expect(find.text('485'), findsOneWidget);
    await t.tap(find.byTooltip('Thieving Gloves\n485 charges left'));
    expect(find.byType(EquipmentGridDialog), findsOneWidget);
  });

  testScreen('a skill page leaves out gloves it does not use', (t) async {
    await t.pumpRoute('/mining', _withGloves(t, 485));
    expect(find.text('485'), findsNothing);
  });

  testScreen(
    'equipment views show how much ammo and how many tablets are left',
    (t) async {
      final items = t.registries.items;
      final arrows = items.byName('Bronze Arrows');
      final tablet = items.all.firstWhere((item) => item.isSummonTablet);
      final state = t.state(
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {
            EquipmentSlot.quiver: arrows,
            EquipmentSlot.summon1: tablet,
          },
          summonCounts: const {
            EquipmentSlot.quiver: 321,
            EquipmentSlot.summon1: 45,
          },
        ),
      );
      await t.pump(const EquipmentGridDialog(), state);
      expect(find.text('321'), findsOneWidget);
      expect(find.text('45'), findsOneWidget);
      expect(find.byTooltip('Bronze Arrows\n321 left'), findsOneWidget);

      await t.pump(const QuickEquipDialog(skill: Skill.combat), state);
      expect(find.text('Bronze Arrows · 321 left'), findsOneWidget);
    },
  );

  testScreen('a worn stack can be topped up from the bank and Quick Equip', (
    t,
  ) async {
    final items = t.registries.items;
    final scroll = items.all.firstWhere(
      (item) => item.canEquipInSlot(EquipmentSlot.consumable),
    );
    final state = t.state(
      inventory: Inventory.fromItems(items, [ItemStack(scroll, count: 30)]),
      equipment: Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.consumable: scroll},
        summonCounts: const {EquipmentSlot.consumable: 5},
      ),
    );
    int worn() =>
        t.store.state.equipment.stackCountInSlot(EquipmentSlot.consumable);

    await t.pumpRoute('/bank', state);
    await t.tap(find.byTooltip(scroll.name));
    expect(find.text('5 left'), findsOneWidget);
    await t.tap(find.text('Add 30'));
    expect(worn(), 35);
    expect(t.store.state.inventory.countOfItem(scroll), 0);

    await t.pump(const QuickEquipDialog(skill: Skill.woodcutting), state);
    if (find.text('30 in bank').evaluate().isEmpty) {
      await t.tap(find.text('Consumable'));
    }
    await t.tap(find.text('30 in bank'));
    expect(worn(), 35);
  });

  testScreen('the equipment grid is centered in its dialog', (t) async {
    await t.pump(const EquipmentGridDialog(), t.state());
    final helmet = find.byTooltip('Head (Empty)');
    final dialog = t.tester.getRect(find.byType(EquipmentSetSelector));
    expect(dialog.center.dx, 400);
    // The helmet is in the middle column.
    expect(t.tester.getCenter(helmet).dx, moreOrLessEquals(400, epsilon: 1));
  });

  test('chargesLabel handles singular and depleted', () {
    expect(chargesLabel(1), '1 charge left');
    expect(chargesLabel(0), 'No charges left');
  });
}
