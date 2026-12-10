import 'package:logic/logic.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

// Behavior from itemSynergies.js (ItemSynergy) and player.js
// computeItemSynergies / addEquippedItemModifiers.

const _woodcutting = MelvorId('melvorD:Woodcutting');
const _mining = MelvorId('melvorD:Mining');

Equipment _equip(Map<EquipmentSlot, String> items) => Equipment(
  foodSlots: const [null, null, null],
  selectedFoodSlot: 0,
  gearSlots: {
    for (final e in items.entries) e.key: testItems.byId(MelvorId(e.value)),
  },
);

ModifierProvider _provider(Equipment equipment) => GlobalState.test(
  testRegistries,
  equipment: equipment,
).createGlobalModifierProvider(conditionContext: ConditionContext.empty);

const Map<EquipmentSlot, String> _javelin = {
  EquipmentSlot.quiver: 'melvorF:Dragon_Javelin',
};
const Map<EquipmentSlot, String> _powerGloves = {
  EquipmentSlot.gloves: 'melvorF:Throwing_Power_Gloves',
};
const Map<EquipmentSlot, String> _bobsRake = {
  EquipmentSlot.weapon: 'melvorD:Bobs_Rake',
};
const Map<EquipmentSlot, String> _bobsGloves = {
  EquipmentSlot.gloves: 'melvorF:Bobs_Gloves',
};
const Map<EquipmentSlot, String> _woodcutterSet = {
  EquipmentSlot.helmet: 'melvorF:Woodcutters_Hat',
  EquipmentSlot.platebody: 'melvorF:Woodcutters_Body',
  EquipmentSlot.platelegs: 'melvorF:Woodcutters_Leggings',
  EquipmentSlot.boots: 'melvorF:Woodcutters_Boots',
};

void main() {
  setUpAll(loadTestRegistries);

  test('loads every synergy in the data', () {
    expect(testRegistries.itemSynergies.all, hasLength(23));
  });

  test('requirements parse item ids and weapon classes', () {
    final all = testRegistries.itemSynergies.all;
    final throwing = all.firstWhere(
      (s) => s.requirements.any((r) => r is AnyThrowingWeapon),
    );
    expect(throwing.requirements, hasLength(2));
    expect(
      all.any((s) => s.requirements.any((r) => r is AnyTwoHandedMeleeWeapon)),
      isTrue,
    );
  });

  group('activeFor', () {
    test('needs every item', () {
      expect(
        testRegistries.itemSynergies.activeFor(_equip(_bobsGloves)),
        isEmpty,
      );
    });

    test('is active with both items equipped', () {
      final active = testRegistries.itemSynergies.activeFor(
        _equip({..._bobsRake, ..._bobsGloves}),
      );
      expect(active, hasLength(1));
      expect(
        active.single.name(testItems.byId),
        "Bob's Rake + Bob's Gloves Synergy",
      );
    });

    test('a throwing weapon class matches javelins', () {
      final active = testRegistries.itemSynergies.activeFor(
        _equip({..._powerGloves, ..._javelin}),
      );
      expect(active, hasLength(1));
    });

    test('a bow is not a throwing weapon', () {
      final active = testRegistries.itemSynergies.activeFor(
        _equip({
          ..._powerGloves,
          EquipmentSlot.weapon: 'melvorF:Willow_Longbow',
        }),
      );
      expect(active, isEmpty);
    });

    test('empty equipment gives the shared empty list', () {
      expect(
        testRegistries.itemSynergies.activeFor(const Equipment.empty()),
        same(const <ItemSynergy>[]),
      );
    });
  });

  test('describes a synergy for display', () {
    final synergy = testRegistries.itemSynergies
        .activeFor(_equip({..._bobsRake, ..._bobsGloves}))
        .single;
    final lines = testRegistries.modifierMetadata.describeModifiers(
      synergy.modifiers,
      numberMultiplier: 10,
    );
    expect(lines, hasLength(1));
    expect(lines.single, contains('25'));
  });

  group('as a modifier source', () {
    test('adds the synergy bonus when both items are worn', () {
      int chance(Map<EquipmentSlot, String> gear) =>
          _provider(_equip(gear)).compostPreservationChance;
      expect(
        chance({..._bobsRake, ..._bobsGloves}) -
            chance(_bobsRake) -
            chance(_bobsGloves),
        25,
      );
    });

    test('adds the synergy equipment stats', () {
      num strength(Map<EquipmentSlot, String> gear) =>
          _provider(_equip(gear)).getModifier('flatRangedStrengthBonus');
      final together = strength({..._powerGloves, ..._javelin});
      expect(
        together - strength(_powerGloves) - strength(_javelin),
        20,
        reason: 'the synergy gives +20 ranged strength',
      );
      expect(
        _provider(_equip({..._powerGloves, ..._javelin})).minHitBasedOnMaxHit,
        15,
      );
    });

    test('scopes a skill bonus to its skill', () {
      final set = _provider(_equip(_woodcutterSet));
      final hatOnly = _provider(
        _equip({EquipmentSlot.helmet: 'melvorF:Woodcutters_Hat'}),
      );
      expect(
        set.masteryXP(skillId: _woodcutting) -
            hatOnly.masteryXP(skillId: _woodcutting),
        8,
      );
      expect(
        set.masteryXP(skillId: _mining) - hatOnly.masteryXP(skillId: _mining),
        0,
      );
    });
  });
}
