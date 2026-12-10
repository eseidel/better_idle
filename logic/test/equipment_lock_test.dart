import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Equipment changes during dungeon and stronghold runs
/// (Melvor: `Player.checkIfCantEquip`).
void main() {
  late Item bronzeHelmet;
  late Item ironHelmet;
  late Item shrimp;
  late Dungeon dungeon;
  late Stronghold stronghold;

  const extraSet = MelvorId('melvorD:Extra_Equipment_Set_I');
  const dungeonSwapping = MelvorId('melvorD:Dungeon_Equipment_Swapping');
  const strongholdSwapping = MelvorId('melvorF:Stronghold_Equipment_Swapping');

  setUpAll(() async {
    await loadTestRegistries();
    bronzeHelmet = testItems.byName('Bronze Helmet');
    ironHelmet = testItems.byName('Iron Helmet');
    shrimp = testItems.byName('Shrimp');
    dungeon = testRegistries.combat.dungeons.all.first;
    stronghold = testRegistries.combat.strongholds.all.first;
  });

  /// Wearing a bronze helmet and shrimp, with an iron helmet and more shrimp
  /// in the bank and a second equipment set.
  GlobalState geared({Set<MelvorId> purchases = const {}}) {
    var shop = const ShopState.empty().withPurchase(extraSet);
    for (final id in purchases) {
      shop = shop.withPurchase(id);
    }
    return GlobalState.test(
      testRegistries,
      shop: shop,
      inventory: Inventory.fromItems(testItems, [
        ItemStack(ironHelmet, count: 1),
        ItemStack(shrimp, count: 10),
      ]),
      equipment: const Equipment.empty()
          .equipGear(bronzeHelmet, EquipmentSlot.helmet)
          .$1
          .equipFood(ItemStack(shrimp, count: 5)),
    );
  }

  GlobalState inDungeon(GlobalState state) => state
      .meetingEntryRequirementsOf(dungeon)
      .startDungeon(dungeon, random: Random(0));

  GlobalState inStronghold(GlobalState state) => state
      .meetingEntryRequirementsOf(stronghold)
      .startStronghold(stronghold, random: Random(0));

  test('nothing is locked outside a dungeon or stronghold', () {
    final state = geared();
    expect(state.equipmentLockReason, isNull);
    expect(state.gearSlotChangeError(EquipmentSlot.helmet), isNull);
    expect(state.equipmentSetSwitchError(1), isNull);
  });

  group('during a dungeon', () {
    test('gear, food, food slot and equipment set are locked', () {
      final state = inDungeon(geared());
      expect(state.equipmentLockReason, contains('dungeon'));
      expect(state.gearSlotChangeError(EquipmentSlot.helmet), isNotNull);
      expect(state.equipmentSetSwitchError(1), contains('dungeon'));

      expect(
        () => state.equipGear(ironHelmet, EquipmentSlot.helmet),
        throwsStateError,
      );
      expect(() => state.unequipGear(EquipmentSlot.helmet), throwsStateError);
      expect(
        () => state.equipFood(ItemStack(shrimp, count: 1)),
        throwsStateError,
      );
      expect(() => state.unequipFood(0), throwsStateError);
      expect(() => state.selectFoodSlot(1), throwsStateError);
      expect(() => state.switchEquipmentSet(1), throwsStateError);
    });

    test('eating is still allowed', () {
      final hurt = inDungeon(
        geared(),
      ).copyWith(health: const HealthState(lostHp: 50));
      final fed = hurt.eatSelectedFood(Random(0));
      expect(fed, isNotNull);
      expect(fed!.equipment.selectedFood?.count, 4);
    });

    test('the Dungeon Equipment Swapping purchase unlocks changes', () {
      final state = inDungeon(geared(purchases: {dungeonSwapping}));
      expect(state.equipmentLockReason, isNull);
      final swapped = state.equipGear(ironHelmet, EquipmentSlot.helmet);
      expect(swapped.equipment.gearInSlot(EquipmentSlot.helmet), ironHelmet);
      expect(state.switchEquipmentSet(1).equipmentSets.selected, 1);
    });

    test('stronghold swapping does not unlock dungeons', () {
      final state = inDungeon(geared(purchases: {strongholdSwapping}));
      expect(state.equipmentLockReason, isNotNull);
    });
  });

  group('during a stronghold', () {
    test('equipment is locked', () {
      final state = inStronghold(geared());
      expect(state.equipmentLockReason, contains('stronghold'));
      expect(() => state.unequipGear(EquipmentSlot.helmet), throwsStateError);
    });

    test('the Stronghold Equipment Swapping purchase unlocks changes', () {
      final state = inStronghold(geared(purchases: {strongholdSwapping}));
      expect(state.equipmentLockReason, isNull);
      expect(state.unequipGear(EquipmentSlot.helmet), isNotNull);
    });

    test('dungeon swapping does not unlock strongholds', () {
      final state = inStronghold(geared(purchases: {dungeonSwapping}));
      expect(state.equipmentLockReason, isNotNull);
    });
  });

  test('gearSlotChangeError allows re-equipping the same item', () {
    final state = geared();
    expect(
      state.gearSlotChangeError(
        EquipmentSlot.helmet,
        replacement: bronzeHelmet,
      ),
      isNull,
    );
  });
}
