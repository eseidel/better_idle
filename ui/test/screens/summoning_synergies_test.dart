import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

void main() {
  SummoningAction familiar(UiTester t, String name) =>
      t.registries.summoning.actions.firstWhere((a) => a.name.contains(name));

  /// Opens the Synergies tab narrowed to [name]'s synergies.
  Future<void> openFor(UiTester t, GlobalState state, String name) async {
    await t.pumpRoute('/summoning', state);
    await t.tap(find.text('Synergies'));
    await t.tap(find.text('Any familiar'));
    await t.tap(find.text(familiar(t, name).name).last);
  }

  // Melvor's SynergySearchMenuElement lists every synergy; a locked one
  // shows the marks it still needs (Summoning.isSynergyUnlocked).
  testScreen('a locked synergy shows the marks it needs and its effect', (
    t,
  ) async {
    final thief = familiar(t, 'Golbin Thief');
    final occultist = familiar(t, 'Occultist');
    final state = GlobalState.test(
      t.registries,
      summoning: const SummoningState.empty().withMarks(thief.productId, 3),
    );
    await openFor(t, state, 'Golbin Thief');

    final title = '${thief.name} + ${occultist.name}';
    expect(find.text(title), findsOneWidget);
    final thiefNeeds = state.synergyMarksNeeded(thief, occultist);
    final occultistNeeds = state.synergyMarksNeeded(occultist, thief);
    final needs =
        '${thief.name}: $thiefNeeds more marks, '
        '${occultist.name}: $occultistNeeds more marks';
    expect(find.text(needs), findsOneWidget);

    await t.tap(find.text(title));
    final synergy = t.registries.summoningSynergies.findSynergy(
      thief.summonId,
      occultist.summonId,
    )!;
    final effect = t.registries.modifierMetadata
        .describeModifiers(synergy.modifiers, numberMultiplier: 10)
        .first;
    expect(find.text(effect), findsOneWidget);
    expect(find.text('Equip'), findsNothing);
  });

  testScreen('an unlocked synergy equips in one tap from its details', (
    t,
  ) async {
    final thief = familiar(t, 'Golbin Thief');
    final occultist = familiar(t, 'Occultist');
    final thiefTablet = t.registries.items.byId(thief.productId);
    final occultistTablet = t.registries.items.byId(occultist.productId);
    final state = GlobalState.test(
      t.registries,
      summoning: const SummoningState.empty()
          .withMarks(thief.productId, 61)
          .withMarks(occultist.productId, 61),
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(thiefTablet, count: 10),
        ItemStack(occultistTablet, count: 10),
      ]),
    );
    await openFor(t, state, 'Golbin Thief');

    final title = '${thief.name} + ${occultist.name}';
    await t.tap(find.widgetWithText(ChoiceChip, 'Unlocked'));
    expect(find.text(title), findsOneWidget);
    await t.tap(find.text(title));
    await t.tap(find.text('Equip'));

    final equipment = t.store.state.equipment;
    expect(equipment.gearInSlot(EquipmentSlot.summon1), thiefTablet);
    expect(equipment.gearInSlot(EquipmentSlot.summon2), occultistTablet);
    expect(t.store.state.getActiveSynergy(), isNotNull);
  });

  testScreen('the filter and familiar are remembered', (t) async {
    final thief = familiar(t, 'Golbin Thief');
    await openFor(t, t.state(), 'Golbin Thief');
    await t.tap(find.widgetWithText(ChoiceChip, 'Locked'));

    await t.goTo('/bank');
    await t.goTo('/summoning');

    final locked = t.tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Locked'),
    );
    expect(locked.selected, isTrue);
    final dropdown = t.tester.widget<DropdownButton<String?>>(
      find.byType(DropdownButton<String?>),
    );
    expect(dropdown.value, thief.productId.toJson());
  });

  testScreen('the list keeps its scroll position', (t) async {
    await t.pumpRoute('/summoning', t.state());
    await t.tap(find.text('Synergies'));
    ScrollPosition position() => t.tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    await t.tester.drag(find.byType(ListView), const Offset(0, -400));
    await t.settle();
    final offset = position().pixels;
    expect(offset, greaterThan(0));

    await t.goTo('/bank');
    await t.goTo('/summoning');
    expect(position().pixels, offset);
  });
}
