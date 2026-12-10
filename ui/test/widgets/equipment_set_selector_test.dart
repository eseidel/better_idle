import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

void main() {
  /// Two equipment sets, a bronze helmet worn in the first.
  GlobalState twoSets(UiTester t) {
    final helmet = t.registries.items.byName('Bronze Helmet');
    return GlobalState.test(
      t.registries,
      shop: const ShopState.empty().withPurchase(
        const MelvorId('melvorD:Extra_Equipment_Set_I'),
      ),
      equipment: const Equipment.empty()
          .equipGear(helmet, EquipmentSlot.helmet)
          .$1,
    );
  }

  testScreen('combat screen hides the set picker with only one set', (t) async {
    await t.pumpRoute('/combat', t.state());
    expect(find.byKey(const ValueKey('equipment-set-0')), findsNothing);
  });

  testScreen('one tap on the combat screen swaps sets and the choice is '
      'remembered across navigation', (t) async {
    await t.pumpRoute('/combat', twoSets(t));
    expect(find.text('Set 1'), findsOneWidget);

    await t.tap(find.text('Set 2'));
    expect(t.store.state.equipmentSets.selected, 1);
    expect(t.store.state.equipment.gearInSlot(EquipmentSlot.helmet), isNull);

    await t.goTo('/woodcutting');
    await t.goTo('/combat');
    final chip = t.tester.widget<ChoiceChip>(
      find.byKey(const ValueKey('equipment-set-1')),
    );
    expect(chip.selected, isTrue);

    // The selection is saved with the game, too.
    final reloaded = GlobalState.fromJson(t.registries, t.store.state.toJson());
    expect(reloaded.equipmentSets.selected, 1);
  });

  testScreen('equipment dialog swaps sets and renames by long-press', (
    t,
  ) async {
    await t.pumpRoute('/combat', twoSets(t));
    await t.tap(find.byTooltip('Equipment'));
    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);

    await t.tester.longPress(
      find.descendant(of: dialog, matching: find.text('Set 2')),
    );
    await t.settle();
    await t.tester.enterText(find.byType(TextField), 'Slayer');
    await t.tap(find.text('Save'));
    expect(t.store.state.equipmentSets.nameOf(1), 'Slayer');

    await t.tap(find.descendant(of: dialog, matching: find.text('Slayer')));
    expect(t.store.state.equipmentSets.selected, 1);
  });

  testScreen('mid-dungeon a set swap is refused with a toast', (t) async {
    final dungeon = t.registries.combat.dungeons.all.first;
    await t.pumpRoute(
      '/combat',
      twoSets(t).startDungeon(dungeon, random: Random(0)),
    );
    await t.tap(find.text('Set 2'));
    expect(t.store.state.equipmentSets.selected, 0);
    expect(
      find.text('Cannot change equipment during a dungeon'),
      findsOneWidget,
    );
  });

  testScreen('the pencil renames the worn set', (t) async {
    await t.pumpRoute('/combat', twoSets(t));
    await t.tap(find.byTooltip('Rename Set 1'));
    await t.tester.enterText(find.byType(TextField), 'Tank');
    await t.tap(find.text('Save'));
    expect(t.store.state.equipmentSets.nameOf(0), 'Tank');
    expect(find.text('Tank'), findsOneWidget);
  });
}
