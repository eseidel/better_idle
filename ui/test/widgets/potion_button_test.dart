import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/potion_button.dart';

import '../helpers/ui_harness.dart';

/// Using a potion drinks a bottle from the bank, and auto-reuse is a
/// remembered choice (PotionManager.usePotion, toggleAutoReusePotion).
/// The app bar's potion button serves the skill on screen, so a fresh
/// brew can be set for a skill before starting it.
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

  testScreen('a skill page sets its potion without the skill running', (
    t,
  ) async {
    final items = t.registries.items;
    final potion = items.byName('Bird Nest Potion I');
    await t.pumpRoute(
      '/woodcutting',
      t.state(
        inventory: Inventory.fromItems(items, [ItemStack(potion, count: 3)]),
      ),
    );
    expect(t.store.state.currentActionId, isNull);

    await t.tap(find.byTooltip('Potions'));
    await t.tap(find.text(potion.name));
    expect(t.store.state.selectedPotions[Skill.woodcutting.id], potion.id);
  });

  testScreen('the page skill wins; combat pages use Combat potions', (t) async {
    // potionSkill() is the fallback off skill pages, and is null when idle.
    final idle = t.state();
    expect(PotionButton.skillFor(idle, '/fishing'), Skill.fishing);
    expect(PotionButton.skillFor(idle, '/combat'), Skill.combat);
    expect(PotionButton.skillFor(idle, '/bank'), isNull);
    expect(PotionButton.skillFor(idle, null), isNull);
  });
}
