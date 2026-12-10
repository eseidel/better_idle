// Parsers meet structures only expansions use. These tests pin down that
// each one parses to something inert rather than crashing or, worse,
// unlocking content for free.
import 'package:logic/logic.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  group('ShopRequirement', () {
    test('a level in an unimplemented skill is never met', () {
      final requirement = ShopRequirement.fromJson({
        'type': 'SkillLevel',
        'skillID': 'melvorItA:Corruption',
        'level': 1,
      }, namespace: 'melvorItA');
      expect(requirement, isA<UnsupportedRequirement>());
      expect(requirement!.isMet(GlobalState.test(testRegistries)), isFalse);
    });

    test('a level in a known skill still parses as a skill level', () {
      final requirement = ShopRequirement.fromJson({
        'type': 'SkillLevel',
        'skillID': 'melvorD:Woodcutting',
        'level': 1,
      }, namespace: 'melvorD');
      expect(
        requirement,
        const SkillLevelRequirement(skill: Skill.woodcutting, level: 1),
      );
    });
  });

  group('slayer', () {
    test('expansion area requirements keep the area locked', () {
      final area = SlayerArea.fromJson(const {
        'id': 'Locked',
        'name': 'Locked',
        'monsterIDs': <String>[],
        'entryRequirements': [
          {
            'type': 'AbyssDepthCompletion',
            'depthID': 'melvorItA:D1',
            'count': 1,
          },
        ],
      }, namespace: 'melvorItA');
      expect(area.entryRequirements.single, isA<UnsupportedRequirement>());
      final state = GlobalState.test(testRegistries);
      expect(state.meetsEntryRequirements(area), isFalse);
    });

    test('keeps plain and scoped area modifiers', () {
      final effect = SlayerAreaEffect.fromJson(const {
        'target': 'Player',
        'magnitude': 10,
        'modifiers': {
          'attackInterval': 1,
          'damageTaken': [
            {'effectGroupID': 'melvorD:Sleep', 'value': 1},
          ],
        },
      }, namespace: 'melvorTotH');
      expect(effect.modifiers.byName('attackInterval')!.totalValue, 1);
      expect(
        effect.modifiers
            .byName('damageTaken')!
            .entries
            .single
            .scope!
            .effectGroupId,
        const MelvorId('melvorD:Sleep'),
      );
    });

    test('a combat level range may be open-ended', () {
      final selection = MonsterSelection.fromJson(const {
        'type': 'CombatLevel',
        'minLevel': 1000,
      });
      selection as CombatLevelSelection;
      expect(selection.maxLevel, isNull);
      expect(selection.contains(999), isFalse);
      expect(selection.contains(5000), isTrue);
    });

    test('parses abyss task selections', () {
      expect(
        MonsterSelection.fromJson(const {
          'type': 'Abyss',
          'areaID': 'melvorItA:Depth1',
        }),
        isA<AbyssSelection>().having(
          (s) => s.areaId,
          'areaId',
          const MelvorId('melvorItA:Depth1'),
        ),
      );
    });
  });

  test('expansion-only modifier conditions are never met', () {
    final condition = ModifierCondition.fromJson(const {
      'type': 'CharacterValue',
      'character': 'Enemy',
    }, namespace: 'melvorAoD');
    expect(condition, isA<UnsupportedCondition>());
    expect(ConditionContext.empty.evaluate(condition), isFalse);
  });

  group('astrology', () {
    final enemyModifier = AstrologyModifier.fromJson(
      const {
        'enemyModifiers': {
          'flatResistance': [
            {'damageTypeID': 'melvorD:Normal', 'value': -1},
          ],
        },
        'maxCount': 5,
        'costs': [1, 2, 3, 4, 5],
      },
      AstrologyModifierType.unique,
      namespace: 'melvorTotH',
    );

    test('parses enemy modifiers as enemy-targeting', () {
      expect(enemyModifier.targetsEnemy, isTrue);
      expect(enemyModifier.modifiers.modifiers.single.name, 'flatResistance');
    });

    test("Ashtar's unique modifier lowers the enemy's resistance, not "
        "the player's (Astrology.addAstroModProvidedStats)", () async {
      final throne = await loadCachedRegistries(
        expansions: {Expansion.throneOfTheHerald},
      );
      const ashtar = MelvorId('melvorTotH:Ashtar');
      final constellation = throne.astrology.byId(ashtar)!;
      final index = constellation.uniqueModifiers.indexWhere(
        (m) => m.targetsEnemy,
      );
      expect(index, isNonNegative);
      final state = GlobalState.test(
        throne,
        astrology: AstrologyState(
          constellationStates: {
            ashtar: ConstellationModifierState(
              uniqueLevels: List.filled(index + 1, 0)..[index] = 2,
            ),
          },
        ),
      );
      expect(
        state.enemyModifiers(ConditionContext.empty)('flatResistance'),
        -2,
      );
      expect(
        state
            .createCombatModifierProvider(
              conditionContext: ConditionContext.empty,
            )
            .flatResistance,
        0,
      );
    });

    test('does not apply enemy modifiers to the player', () {
      final constellation = AstrologyAction(
        id: ActionId.test(Skill.astrology, 'Test'),
        name: 'Test',
        unlockLevel: 1,
        xp: 1,
        media: '',
        skillIds: const [],
        standardModifiers: const [],
        uniqueModifiers: [enemyModifier],
      );
      const state = ConstellationModifierState(uniqueLevels: [3]);
      expect(state.activeModifiers(constellation), isEmpty);
      expect(
        state.activeModifiers(constellation, enemy: true).single.name,
        'flatResistance',
      );
    });
  });

  test('parses Into the Abyss currencies', () {
    expect(
      Currency.fromId(const MelvorId('melvorItA:AbyssalSlayerCoins')),
      Currency.abyssalSlayerCoins,
    );
    expect(
      Currency.fromIdString('melvorItA:AbyssalPieces'),
      Currency.abyssalPieces,
    );
  });

  test('parses expansion Township task categories', () {
    expect(
      TaskCategory.fromString('melvorTotH:TotH'),
      TaskCategory.throneOfTheHerald,
    );
    expect(
      TaskCategory.fromString('melvorAoD:AoD'),
      TaskCategory.atlasOfDiscovery,
    );
    expect(TaskCategory.fromString('melvorItA:ItA'), TaskCategory.intoTheAbyss);
  });
}
