import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

void main() {
  bool isBold(String text) =>
      (find.text(text).evaluate().single.widget as Text).style?.fontWeight ==
      FontWeight.bold;

  testScreen('a bow with no style picked shows a ranged style selected', (
    t,
  ) async {
    final bow = t.registries.items.byName('Normal Shortbow');
    final (equipment, _) = const Equipment.empty().equipGear(
      bow,
      EquipmentSlot.weapon,
    );
    await t.pumpRoute('/combat', t.state(equipment: equipment));

    expect(find.text('Accurate'), findsOneWidget);
    expect(isBold('Accurate'), isTrue);
    expect(find.text('Stab'), findsNothing);

    await t.tap(find.text('Rapid'));
    expect(t.store.state.attackStyle, AttackStyle.rapid);
    expect(isBold('Rapid'), isTrue);
    expect(isBold('Accurate'), isFalse);
  });
}
