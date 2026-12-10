import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';

import '../helpers/ui_harness.dart';

void main() {
  const mistId = MelvorId('melvorF:Into_the_Mist');

  ElevatedButton enterButton(UiTester t) => t.tester.widget<ElevatedButton>(
    find.byKey(ValueKey('enter-${mistId.localId}')),
  );

  Future<void> openDungeons(UiTester t, GlobalState state) async {
    await t.pumpRoute('/combat', state);
    await t.tap(find.text('Dungeon'));
    await t.tester.scrollUntilVisible(
      find.byKey(const ValueKey('enter-Into_the_Mist')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
  }

  testScreen('a locked dungeon lists what it needs', (t) async {
    await openDungeons(t, t.state());

    expect(enterButton(t).onPressed, isNull);
    expect(find.text('Complete Fire God Dungeon once'), findsOneWidget);
    expect(find.text('Slayer level 90'), findsWidgets);
  });

  testScreen('starting a locked dungeon toasts its first need', (t) async {
    final store = await t.pumpRoute('/combat', t.state());
    final mist = t.registries.dungeons.byId(mistId);
    await store.dispatchAndWait(StartDungeonAction(dungeon: mist));
    await t.tester.pump();

    expect(store.state.activeActivity, isNull);
    expect(
      find.textContaining('Into the Mist requires: Complete Fire God'),
      findsOneWidget,
    );
  });

  // Melvor: CombatManager.isCurrentDamageTypeDisallowed.
  testScreen('a dungeon refuses a damage type it does not allow', (t) async {
    final coop = t.registries.dungeons.byId(
      const MelvorId('melvorD:Chicken_Coop'),
    );
    const abyssalSword = Item(
      id: MelvorId('melvorD:Test_Abyssal_Sword'),
      name: 'Abyssal Sword',
      itemType: 'Weapon',
      sellsFor: 0,
      validSlots: [EquipmentSlot.weapon],
      attackType: AttackType.melee,
      damageType: DamageType.abyssal,
      equipmentStats: EquipmentStats({'attackSpeed': 2400}),
    );
    final state = t.state().copyWith(
      equipment: const Equipment(
        foodSlots: [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.weapon: abyssalSword},
      ),
    );
    final store = await t.pumpRoute('/combat', state);
    await store.dispatchAndWait(StartDungeonAction(dungeon: coop));
    await t.tester.pump();

    expect(store.state.activeActivity, isNull);
    expect(find.text('Chicken Coop only allows Normal Damage'), findsOneWidget);
  });

  testScreen('a dungeon opens once its requirements are met', (t) async {
    final mist = t.registries.dungeons.byId(mistId);
    await openDungeons(t, t.state().meetingEntryRequirementsOf(mist));

    expect(enterButton(t).onPressed, isNotNull);
    await t.tap(find.byKey(const ValueKey('enter-Into_the_Mist')));
    final run =
        (t.store.state.activeActivity! as CombatActivity).context
            as SequenceCombatContext;
    expect(run.sequenceId, mistId);
  });
}
