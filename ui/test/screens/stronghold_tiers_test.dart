import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

void main() {
  const undeadId = MelvorId('melvorF:StrongholdOfTheUndead');

  ElevatedButton enterButton(UiTester t, StrongholdTier tier) =>
      t.tester.widget<ElevatedButton>(
        find.byKey(ValueKey('enter-${undeadId.localId}-${tier.name}')),
      );

  /// A state that meets the Stronghold of the Undead's entry requirements.
  GlobalState unlocked(UiTester t, {Equipment? equipment}) => t
      .state(equipment: equipment ?? const Equipment.empty())
      .meetingEntryRequirementsOf(t.registries.strongholds.byId(undeadId));

  testScreen('a locked stronghold lists what it needs', (t) async {
    await t.pumpRoute('/combat', t.state());
    await t.tap(find.text('Stronghold'));

    for (final tier in StrongholdTier.values) {
      expect(enterButton(t, tier).onPressed, isNull);
    }
    expect(find.text('Slayer level 10'), findsOneWidget);
    expect(find.text('Complete Undead Graveyard 25 times'), findsOneWidget);
  });

  testScreen('locked tiers say which items to equip', (t) async {
    await t.pumpRoute('/combat', unlocked(t));
    await t.tap(find.text('Stronghold'));

    expect(enterButton(t, StrongholdTier.standard).onPressed, isNotNull);
    expect(enterButton(t, StrongholdTier.augmented).onPressed, isNull);
    expect(enterButton(t, StrongholdTier.superior).onPressed, isNull);
    expect(find.textContaining('Equip: Undead Enhancement'), findsWidgets);
    expect(find.textContaining('(1% chance)'), findsWidgets);
  });

  testScreen('one tap enters a tier the player has the items for', (t) async {
    final undead = t.registries.strongholds.byId(undeadId);
    var equipment = const Equipment.empty();
    for (final id in undead.tier(StrongholdTier.augmented).requiredItemIds) {
      final item = t.registries.items.byId(id);
      equipment = equipment.equipGear(item, item.validSlots.first).$1;
    }
    await t.pumpRoute('/combat', unlocked(t, equipment: equipment));
    await t.tap(find.text('Stronghold'));
    await t.tap(
      find.byKey(
        ValueKey('enter-${undeadId.localId}-${StrongholdTier.augmented.name}'),
      ),
    );

    final run =
        (t.store.state.activeActivity! as CombatActivity).context
            as SequenceCombatContext;
    expect(run.sequenceId, undeadId);
    expect(run.strongholdTier, StrongholdTier.augmented);
    expect(find.text('Augmented ${undead.name}'), findsOneWidget);
  });
}
