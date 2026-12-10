import 'package:logic/logic.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// `EquipStatCompareCondition` / `DamageTypeEquipStatCompareCondition`
/// (conditionalModifiers.js): the player's equipment stat compared with the
/// enemy's, met only in a fight.
void main() {
  setUpAll(loadTestRegistries);

  const lessResistance = {
    'type': 'EquipStatCompare',
    'statKey': 'resistance',
    'damageType': 'melvorD:Normal',
    'operator': '<',
  };

  ConditionContext fighting({required int player, required int enemy}) =>
      ConditionContext(
        playerEquipment: EquipmentStats({'damageReduction': player}),
        enemyEquipment: EquipmentStats({'damageReduction': enemy}),
      );

  group('parsing', () {
    test('a per-damage-type stat keeps its damage type', () {
      final condition = ModifierCondition.fromJson(
        lessResistance,
        namespace: 'melvorTotH',
      );
      expect(
        condition,
        isA<EquipStatCompareCondition>()
            .having((c) => c.statKey, 'statKey', 'resistance')
            .having((c) => c.damageType, 'damageType', DamageType.normal)
            .having((c) => c.operator, 'operator', ComparisonOperator.lessThan),
      );
    });

    test('a stat without a damage type reads its key', () {
      final condition = ModifierCondition.fromJson(const {
        'type': 'EquipStatCompare',
        'statKey': 'attackSpeed',
        'operator': '>',
      }, namespace: 'test');
      expect(
        condition,
        isA<EquipStatCompareCondition>().having(
          (c) => c.damageType,
          'damageType',
          isNull,
        ),
      );
      expect(
        const ConditionContext(
          playerEquipment: EquipmentStats({'attackSpeed': 3000}),
          enemyEquipment: EquipmentStats({'attackSpeed': 2400}),
        ).evaluate(condition),
        isTrue,
      );
    });

    test('abyssal resistance compares the abyssal stat', () {
      final condition = ModifierCondition.fromJson(const {
        'type': 'EquipStatCompare',
        'statKey': 'resistance',
        'damageType': 'melvorItA:Abyssal',
        'operator': '<',
      }, namespace: 'melvorItA');
      ConditionContext abyssal({required int player, required int enemy}) =>
          ConditionContext(
            playerEquipment: EquipmentStats.fromJson([
              {
                'key': 'resistance',
                'value': player,
                'damageType': 'melvorItA:Abyssal',
              },
            ]),
            enemyEquipment: EquipmentStats.fromJson([
              {
                'key': 'resistance',
                'value': enemy,
                'damageType': 'melvorItA:Abyssal',
              },
            ]),
          );
      expect(abyssal(player: 1, enemy: 5).evaluate(condition), isTrue);
      expect(abyssal(player: 5, enemy: 5).evaluate(condition), isFalse);
      // Normal resistance does not count toward abyssal.
      expect(fighting(player: 0, enemy: 50).evaluate(condition), isFalse);
    });
  });

  group('evaluate', () {
    final condition = ModifierCondition.fromJson(
      lessResistance,
      namespace: 'test',
    );

    test('compares the player stat with the enemy stat', () {
      expect(fighting(player: 4, enemy: 5).evaluate(condition), isTrue);
      expect(fighting(player: 5, enemy: 5).evaluate(condition), isFalse);
      expect(fighting(player: 6, enemy: 5).evaluate(condition), isFalse);
    });

    test('is never met outside a fight', () {
      expect(ConditionContext.empty.evaluate(condition), isFalse);
    });

    test('a monster-held condition compares from the monster side', () {
      // The monster (4) has less resistance than the player (6).
      expect(
        fighting(player: 6, enemy: 4).mirrored.evaluate(condition),
        isTrue,
      );
    });
  });

  test('EquipmentStats.sum adds stats key by key', () {
    final total = EquipmentStats.sum(const [
      EquipmentStats({'damageReduction': 2, 'attackSpeed': 2400}),
      EquipmentStats({'damageReduction': 3}),
    ]);
    expect(total.valueOfKey('damageReduction'), 5);
    expect(total.valueOfKey('attackSpeed'), 2400);
    expect(EquipmentStats.sum(const []).valueOfKey('damageReduction'), 0);
    final abyssal = EquipmentStats.fromJson(const [
      {'key': 'resistance', 'value': 2, 'damageType': 'melvorItA:Abyssal'},
    ]);
    expect(
      EquipmentStats.sum([abyssal, abyssal]).resistance(DamageType.abyssal),
      4,
    );
  });

  test('a fight compares worn gear with the monster', () {
    final monster = testRegistries.combatAction('Black Dragon');
    expect(monster.equipmentStats.valueOfKey('damageReduction'), 5);
    final state = GlobalState.test(
      testRegistries,
      equipment: Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {
          EquipmentSlot.helmet: testItems.byName('Ice Helmet'),
          EquipmentSlot.boots: testItems.byName('Ice Boots'),
        },
      ),
    );
    final context = state.buildCombatConditionContext(
      enemyAction: monster,
      enemyCurrentHp: monster.maxHp(10),
    );
    expect(context.playerEquipment!.valueOfKey('damageReduction'), 6);
    final condition = ModifierCondition.fromJson(
      lessResistance,
      namespace: 'test',
    );
    expect(context.evaluate(condition), isFalse);
  });

  test("Throne of the Herald's Yak + Spectre synergy uses it", () async {
    final throne = await loadCachedRegistries(
      expansions: {Expansion.throneOfTheHerald},
    );
    final synergy = throne.summoningSynergies.findSynergy(
      const MelvorId('melvorF:Yak'),
      const MelvorId('melvorTotH:Spectre'),
    )!;
    expect(
      synergy.conditionalModifiers.single.condition,
      isA<EquipStatCompareCondition>(),
    );
  });
}
