import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  late Item bronzeHelmet;
  late Item ironHelmet;
  late Item bronzeArrows;
  late Item shrimp;
  late MelvorId extraSetI;

  setUpAll(() async {
    await loadTestRegistries();
    bronzeHelmet = testItems.byName('Bronze Helmet');
    ironHelmet = testItems.byName('Iron Helmet');
    bronzeArrows = testItems.byName('Bronze Arrows');
    shrimp = testItems.byName('Shrimp');
    extraSetI = const MelvorId('melvorD:Extra_Equipment_Set_I');
  });

  /// A state with one extra equipment set bought, so there are two sets.
  GlobalState twoSets({
    Equipment equipment = const Equipment.empty(),
    SpellSelection spellSelection = const SpellSelection.empty(),
  }) => GlobalState.test(
    testRegistries,
    equipment: equipment,
    spellSelection: spellSelection,
    skillStates: const {
      Skill.prayer: SkillState(xp: 13034431, masteryPoolXp: 0),
    },
    prayer: const PrayerState(points: 100),
    shop: const ShopState.empty().withPurchase(extraSetI),
  );

  // Melvor's EquipmentSet holds prayerSelection and spellSelection, so
  // Player.changeEquipmentSet switches them with the gear.
  group('prayers and spells per set', () {
    Prayer prayer(String localId) =>
        testRegistries.prayers.byId(MelvorId('melvorF:$localId'));
    const fireSpells = SpellSelection(
      attackSpellId: MelvorId('melvorD:FireSurge'),
    );

    test('each set keeps its own prayers', () {
      final thickSkin = prayer('Thick_Skin');
      final rapidHeal = prayer('Rapid_Heal');
      var state = twoSets().togglePrayer(thickSkin).switchEquipmentSet(1);
      expect(state.prayer.active, isEmpty);

      state = state.togglePrayer(rapidHeal).switchEquipmentSet(0);
      expect(state.prayer.active, {thickSkin.id});
      expect(state.switchEquipmentSet(1).prayer.active, {rapidHeal.id});
    });

    test('prayers the player can no longer afford stay off', () {
      final thickSkin = prayer('Thick_Skin');
      var state = twoSets()
          .switchEquipmentSet(1)
          .togglePrayer(thickSkin)
          .switchEquipmentSet(0);
      state = state.copyWith(prayer: state.prayer.copyWith(points: 0));
      expect(state.switchEquipmentSet(1).prayer.active, isEmpty);
    });

    test('each set keeps its own spells', () {
      var state = twoSets(spellSelection: fireSpells).switchEquipmentSet(1);
      expect(state.spellSelection, const SpellSelection.empty());

      state = state.switchEquipmentSet(0);
      expect(state.spellSelection, fireSpells);
    });

    test('a stored set keeps its prayers and spells through JSON', () {
      final thickSkin = prayer('Thick_Skin');
      final state = twoSets(
        spellSelection: fireSpells,
      ).togglePrayer(thickSkin).switchEquipmentSet(1);

      final loaded = GlobalState.fromJson(testRegistries, state.toJson());
      final stored = loaded.equipmentSets.loadoutOf(0);
      expect(stored.prayers, {thickSkin.id});
      expect(stored.spells, fireSpells);
    });
  });

  group('equipmentSetCount', () {
    test('is one without Extra Equipment Set purchases', () {
      expect(GlobalState.test(testRegistries).equipmentSetCount, 1);
    });

    test('grows with each Extra Equipment Set purchase', () {
      expect(twoSets().equipmentSetCount, 2);
    });
  });

  group('switchEquipmentSet', () {
    test('swaps gear and keeps food shared (Player.changeEquipmentSet)', () {
      final worn = const Equipment.empty()
          .equipFood(ItemStack(shrimp, count: 5))
          .equipGear(bronzeHelmet, EquipmentSlot.helmet)
          .$1
          .equipStackedItem(bronzeArrows, EquipmentSlot.quiver, 50)
          .$1;
      var state = twoSets(equipment: worn);

      state = state.switchEquipmentSet(1);
      expect(state.equipmentSets.selected, 1);
      expect(state.equipment.gearSlots, isEmpty);
      expect(state.equipment.foodSlots.first?.item, shrimp);
      expect(state.equipment.foodSlots.first?.count, 5);

      state = state.switchEquipmentSet(0);
      expect(state.equipmentSets.selected, 0);
      expect(state.equipment.gearInSlot(EquipmentSlot.helmet), bronzeHelmet);
      expect(state.equipment.gearInSlot(EquipmentSlot.quiver), bronzeArrows);
      expect(state.equipment.stackCountInSlot(EquipmentSlot.quiver), 50);
      expect(state.equipment.foodSlots.first?.count, 5);
    });

    test('each set keeps its own gear', () {
      var state = twoSets().copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(bronzeHelmet, count: 1),
          ItemStack(ironHelmet, count: 1),
        ]),
      );
      state = state.equipGear(bronzeHelmet, EquipmentSlot.helmet);
      state = state.switchEquipmentSet(1);
      state = state.equipGear(ironHelmet, EquipmentSlot.helmet);

      expect(state.equipment.gearInSlot(EquipmentSlot.helmet), ironHelmet);
      state = state.switchEquipmentSet(0);
      expect(state.equipment.gearInSlot(EquipmentSlot.helmet), bronzeHelmet);
      expect(
        state.equipmentSets.loadoutOf(1).gear.gearSlots[EquipmentSlot.helmet],
        ironHelmet,
      );
    });

    test('switching changes the modifiers worn gear provides', () {
      final worn = const Equipment.empty()
          .equipGear(bronzeHelmet, EquipmentSlot.helmet)
          .$1;
      final state = twoSets(equipment: worn);
      final before = computePlayerStats(
        state,
        conditionContext: ConditionContext.empty,
      );
      final after = computePlayerStats(
        state.switchEquipmentSet(1),
        conditionContext: ConditionContext.empty,
      );
      expect(after.meleeEvasion, lessThan(before.meleeEvasion));
    });

    test('rejects a set the player has not unlocked', () {
      final state = GlobalState.test(testRegistries);
      expect(state.equipmentSetSwitchError(1), isNotNull);
      expect(() => state.switchEquipmentSet(1), throwsStateError);
    });

    test('switching to the selected set is a no-op', () {
      final state = twoSets();
      expect(identical(state.switchEquipmentSet(0), state), isTrue);
    });

    test('blocks a set missing the slayer area required item', () {
      final area = testRegistries.slayer.areas.all.firstWhere(
        (a) => a.entryRequirements.any((r) => r is SlayerItemRequirement),
      );
      final itemId = area.entryRequirements
          .whereType<SlayerItemRequirement>()
          .first
          .itemId;
      final required = testItems.byId(itemId);
      final worn = const Equipment.empty()
          .equipGear(required, required.validSlots.first)
          .$1;
      final state = twoSets(equipment: worn).copyWith(
        activeActivity: CombatActivity(
          context: SlayerAreaCombatContext(
            slayerAreaId: area.id,
            monsterId: area.monsterIds.first,
          ),
          progress: const CombatProgressState(
            monsterHp: 100,
            playerAttackTicksRemaining: 10,
            monsterAttackTicksRemaining: 10,
          ),
          progressTicks: 0,
          totalTicks: 10,
        ),
      );
      final error = state.equipmentSetSwitchError(1);
      expect(error, contains(required.name));
      expect(() => state.switchEquipmentSet(1), throwsStateError);
    });
  });

  group('renameEquipmentSet', () {
    test('names a set and a blank name restores the default', () {
      var state = twoSets();
      expect(state.equipmentSets.nameOf(1), 'Set 2');
      state = state.renameEquipmentSet(1, '  Slayer  ');
      expect(state.equipmentSets.nameOf(1), 'Slayer');
      state = state.renameEquipmentSet(1, ' ');
      expect(state.equipmentSets.nameOf(1), 'Set 2');
    });

    test('clips long names', () {
      final state = twoSets().renameEquipmentSet(0, 'x' * 50);
      expect(state.equipmentSets.nameOf(0).length, EquipmentSets.maxNameLength);
    });
  });

  test('sets, selection and names survive a JSON round trip', () {
    final worn = const Equipment.empty()
        .equipGear(bronzeHelmet, EquipmentSlot.helmet)
        .$1
        .equipStackedItem(bronzeArrows, EquipmentSlot.quiver, 50)
        .$1;
    final state = twoSets(
      equipment: worn,
    ).switchEquipmentSet(1).renameEquipmentSet(0, 'Ranged');

    final loaded = GlobalState.fromJson(testRegistries, state.toJson());
    expect(loaded.equipmentSets.selected, 1);
    expect(loaded.equipmentSets.nameOf(0), 'Ranged');
    final stored = loaded.equipmentSets.loadoutOf(0).gear;
    expect(stored.gearSlots[EquipmentSlot.helmet], bronzeHelmet);
    expect(stored.gearSlots[EquipmentSlot.quiver], bronzeArrows);
    expect(stored.stackCounts[EquipmentSlot.quiver], 50);

    final back = loaded.switchEquipmentSet(0);
    expect(back.equipment.gearInSlot(EquipmentSlot.helmet), bronzeHelmet);
    expect(back.equipment.stackCountInSlot(EquipmentSlot.quiver), 50);
  });

  test('a save without equipment sets loads with one selected set', () {
    final json = GlobalState.test(testRegistries).toJson()
      ..remove('equipmentSets');
    final loaded = GlobalState.fromJson(testRegistries, json);
    expect(loaded.equipmentSets.selected, 0);
    expect(loaded.equipmentSets.stored, isEmpty);
  });
}
