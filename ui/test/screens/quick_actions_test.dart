import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/equipment_slots.dart';

import '../helpers/ui_harness.dart';

/// The loops a player repeats all day take as few taps as they can, and
/// default to what the player did last.
void main() {
  testScreen('combat offers the last monster again in one tap', (t) async {
    await t.pumpRoute('/combat', t.state());
    final chicken = t.registries.combat.monsters.firstWhere(
      (m) => m.name == 'Chicken',
    );
    expect(find.text('Fight Chicken'), findsNothing);

    t.store
      ..dispatch(StartCombatAction(combatAction: chicken))
      ..dispatch(StopCombatAction());
    await t.settle();
    expect(t.store.state.isActive, isFalse);

    await t.tap(find.text('Fight Chicken'));
    expect(t.store.state.isActionActive(chicken), isTrue);
    // While fighting there is nothing to repeat.
    expect(find.text('Fight Chicken'), findsNothing);
  });

  testScreen('the combat area dialog opens on the last monster', (t) async {
    final chicken = t.registries.combat.monsters.firstWhere(
      (m) => m.name == 'Chicken',
    );
    await t.pumpRoute('/combat', t.state());
    t.store
      ..dispatch(StartCombatAction(combatAction: chicken))
      ..dispatch(StopCombatAction());
    await t.settle();

    await t.tap(find.text('Combat Area'));
    // Its area is already expanded: the Fight button is right there.
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Chicken'),
      ),
      findsOneWidget,
    );
  });

  testScreen('food is equipped from the combat page', (t) async {
    final shrimp = t.registries.items.byName('Shrimp');
    final trout = t.registries.items.byName('Trout');
    await t.pumpRoute(
      '/combat',
      t.state(
        inventory: Inventory.fromItems(t.registries.items, [
          ItemStack(shrimp, count: 5),
          ItemStack(trout, count: 3),
        ]),
      ),
    );

    await t.tap(find.byTooltip('Equip food'));
    // Best healing first.
    final names = t.tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((tile) => (tile.title! as Text).data)
        .toList();
    expect(names.indexOf('Trout'), lessThan(names.indexOf('Shrimp')));

    await t.tap(find.text('Trout'));
    final food = t.store.state.equipment.selectedFood;
    expect(food?.item, trout);
    expect(food?.count, 3);
    expect(t.store.state.inventory.countOfItem(trout), 0);
  });

  testScreen('the shop remembers how many of a purchase were bought', (
    t,
  ) async {
    await t.pumpRoute('/shop', t.state(currencies: {Currency.gp: 10000000}));
    // The shop list builds lazily; bring the row into view first.
    final row = find.descendant(
      of: find.byType(ListView),
      matching: find.text('Feathers'),
    );
    await t.tester.scrollUntilVisible(
      row,
      300,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await t.tap(row);
    await t.tap(find.widgetWithText(ChoiceChip, '100'));
    await t.tap(find.text('Buy 100'));
    final feathers = t.registries.items.byName('Feathers');
    final bought = t.store.state.inventory.countOfItem(feathers);
    expect(bought, greaterThan(0));

    // Buying again defaults to the same quantity.
    await t.tap(row);
    expect(find.text('Buy 100'), findsOneWidget);
  });

  testScreen('a skill page equips gear in two taps', (t) async {
    final amulet = t.registries.items.byName('Amulet of Fishing');
    await t.pumpRoute(
      '/fishing',
      t.state(
        inventory: Inventory.fromItems(t.registries.items, [
          ItemStack(amulet, count: 1),
        ]),
      ),
    );

    await t.tap(find.byTooltip('Quick Equip'));
    await t.tap(find.text('Amulet of Fishing'));
    expect(t.store.state.equipment.gearInSlot(EquipmentSlot.amulet), amulet);

    // The full equipment grid is one more tap away from the same dialog.
    await t.tap(find.widgetWithText(TextButton, 'Equipment'));
    expect(find.byType(EquipmentGrid), findsOneWidget);
  });
}
