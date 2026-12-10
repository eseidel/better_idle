import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

/// Using a potion drinks a bottle from the bank, and auto-reuse is a
/// remembered choice (PotionManager.usePotion, toggleAutoReusePotion).
void main() {
  testScreen('using a potion drinks a bottle; auto-reuse toggles', (t) async {
    final items = t.registries.items;
    final potion = items.byName('Bird Nest Potion I');
    await t.pumpRoute(
      '/woodcutting',
      t.state(
        inventory: Inventory.fromItems(items, [ItemStack(potion, count: 2)]),
      ),
    );
    // The potion button follows the active skill.
    await t.tap(find.text('Normal Tree'));

    await t.tap(find.byTooltip('Potions'));
    await t.tap(find.text('Bird Nest Potion I'));
    final woodcutting = Skill.woodcutting.id;
    expect(t.store.state.selectedPotions[woodcutting], potion.id);
    expect(t.store.state.inventory.countOfItem(potion), 1);

    await t.tap(find.byTooltip('Potions'));
    expect(t.store.state.potionAutoReuses(woodcutting), isTrue);
    await t.tap(find.byType(Switch));
    expect(t.store.state.potionAutoReuses(woodcutting), isFalse);
  });
}
