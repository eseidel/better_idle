// cspell:ignore Fishermans
import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/item_effects.dart';

import '../helpers/ui_harness.dart';

/// Item sheets say what an item is and does without another tap.
void main() {
  Future<void> show(UiTester t, Item item) =>
      t.pump(Scaffold(body: ItemEffects(item: item)), t.state());

  testScreen('the item sheet shows the description', (t) async {
    final items = t.registries.items;
    final icing = items.byName('Magical Icing');
    await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(items, [ItemStack(icing, count: 1)]),
      ),
    );
    await t.tap(find.byTooltip('Magical Icing'));
    expect(find.text(icing.description!), findsOneWidget);
  });

  testScreen('markup in a description is not shown', (t) async {
    // Ends in a highlighted line about the whole outfit.
    await show(t, t.registries.items.byName('Fishermans Hat'));
    expect(find.textContaining('Fishing Skill XP\n'), findsOneWidget);
    expect(find.textContaining('<'), findsNothing);
  });

  testScreen('modifiers show when there is no description', (t) async {
    final item = t.registries.items.all.firstWhere(
      (item) => item.description == null && item.modifiers.modifiers.isNotEmpty,
    );
    await show(t, item);
    final line = t.registries.modifierMetadata
        .describeModifiers(item.modifiers, numberMultiplier: 10)
        .first;
    expect(find.text(line), findsOneWidget);
  });

  testScreen('special attacks show their chance and effect', (t) async {
    final item = t.registries.items.all.firstWhere(
      (item) => item.specialAttacks.any(
        (a) => t.registries.combatEffects.attack(a.attackId).name == 'Rend',
      ),
    );
    await show(t, item);
    expect(find.textContaining('Rend (30%): Hits for 100%'), findsOneWidget);
  });
}
