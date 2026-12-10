import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('mid-dungeon, the Equipment dialog refuses to remove gear', (
    t,
  ) async {
    final helmet = t.registries.items.byName('Bronze Helmet');
    final dungeon = t.registries.combat.dungeons.all.first;
    final state = t
        .state(
          equipment: const Equipment.empty()
              .equipGear(helmet, EquipmentSlot.helmet)
              .$1,
        )
        .startDungeon(dungeon, random: Random(0));
    await t.pumpRoute('/combat', state);

    await t.tap(find.byTooltip('Equipment'));
    await t.tap(find.byTooltip('Bronze Helmet'));
    await t.tap(find.text('Unequip'));

    expect(t.store.state.equipment.gearInSlot(EquipmentSlot.helmet), helmet);
    expect(
      find.text('Cannot change equipment during a dungeon'),
      findsOneWidget,
    );
  });
}
