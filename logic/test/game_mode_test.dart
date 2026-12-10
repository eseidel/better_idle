import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  GameMode mode(String id) => testRegistries.gameModes.byId(MelvorId(id));

  group('game mode data', () {
    test('loads Standard from the demo data and the rest from full', () {
      final ids = testRegistries.gameModes.all.map((m) => m.id.fullId);
      expect(
        ids,
        containsAll([
          'melvorD:Standard',
          'melvorF:Hardcore',
          'melvorF:Adventure',
          'melvorF:Chaos',
        ]),
      );
      expect(testRegistries.gameModes.standard.id, GameModeRegistry.standardId);
    });

    test('only modes that are not expired events are selectable', () {
      final selectable = testRegistries.gameModes.selectable.map(
        (m) => m.id.fullId,
      );
      expect(selectable, [
        'melvorD:Standard',
        'melvorF:Hardcore',
        'melvorF:Adventure',
      ]);
    });

    test('Standard has every skill unlocked and regenerates', () {
      final standard = testRegistries.gameModes.standard;
      expect(standard.isPermadeath, isFalse);
      expect(standard.hasRegen, isTrue);
      expect(standard.combatTriangle, CombatTriangleType.standard);
      expect(standard.hasSkillLocks, isFalse);
      expect(standard.skillUnlockCosts, isEmpty);
      expect(standard.startingItems, isEmpty);
    });

    test('Hardcore is permadeath with no regen', () {
      final hardcore = mode('melvorF:Hardcore');
      expect(hardcore.isPermadeath, isTrue);
      expect(hardcore.hasRegen, isFalse);
      expect(hardcore.combatTriangle, CombatTriangleType.hardcore);
      expect(hardcore.hasSkillLocks, isFalse);
    });

    test('Adventure starts with melee skills and a sword', () {
      final adventure = mode('melvorF:Adventure');
      expect(adventure.isPermadeath, isFalse);
      expect(adventure.capNonCombatSkillLevels, isTrue);
      expect(adventure.startingSkills, {
        Skill.attack,
        Skill.strength,
        Skill.defence,
        Skill.hitpoints,
      });
      expect(adventure.skillUnlockCosts.first, 10000);
      expect(adventure.startingItems, const [
        ItemCost(itemId: MelvorId('melvorD:Bronze_Sword'), quantity: 1),
        ItemCost(itemId: MelvorId('melvorD:Shrimp'), quantity: 10),
      ]);
    });

    test('modes needing missing systems are not selectable', () {
      Map<String, dynamic> json(Map<String, dynamic> extra) => {
        'id': 'Relics',
        'name': 'Relics',
        'isEvent': false,
        'combatTriangle': 'Standard',
        'hitpointMultiplier': 10,
        ...extra,
      };
      GameMode parse(Map<String, dynamic> extra) =>
          GameMode.fromJson(json(extra), namespace: 'test');

      expect(parse({}).isSelectable, isTrue);
      expect(
        parse({'levelCapCost': <String, dynamic>{}}).isSelectable,
        isFalse,
      );
      // Mode modifiers are applied, so they no longer block a mode.
      final speedy = parse({
        'playerModifiers': {'masteryXP': 800},
      });
      expect(speedy.isSelectable, isTrue);
      expect(speedy.playerModifiers.byName('masteryXP'), isNotNull);
      // Skills this game lacks are dropped rather than failing the load.
      expect(
        parse({
          'startingSkills': ['melvorD:Attack', 'melvorItA:Not_A_Skill'],
        }).startingSkills,
        {Skill.attack},
      );
    });

    test('byId throws for an unknown mode', () {
      expect(
        () => testRegistries.gameModes.byId(const MelvorId('test:Nope')),
        throwsStateError,
      );
    });

    test('an empty registry still has a Standard mode', () {
      const registry = GameModeRegistry.empty();
      expect(registry.standard, GameMode.defaultStandard);
      expect(registry.selectable, [GameMode.defaultStandard]);
      expect(registry.byId(GameModeRegistry.standardId), registry.standard);
    });
  });

  group('game mode in state', () {
    test('a new save defaults to Standard', () {
      final state = GlobalState.empty(testRegistries);
      expect(state.gameMode, testRegistries.gameModes.standard);
      expect(state.inventory.items, isEmpty);
    });

    test('a new save gets its mode starting items', () {
      final state = GlobalState.empty(
        testRegistries,
        gameMode: mode('melvorF:Adventure'),
      );
      expect(
        state.inventory.countById(const MelvorId('melvorD:Bronze_Sword')),
        1,
      );
      expect(state.inventory.countById(const MelvorId('melvorD:Shrimp')), 10);
    });

    test('the mode round-trips through JSON and survives copyWith', () {
      final hardcore = mode('melvorF:Hardcore');
      final state = GlobalState.empty(
        testRegistries,
        gameMode: hardcore,
      ).copyWith(attackStyle: AttackStyle.slash);
      expect(state.gameMode, hardcore);
      final loaded = GlobalState.fromJson(testRegistries, state.toJson());
      expect(loaded.gameMode, hardcore);
    });

    test('a save without a mode loads as Standard', () {
      final json = GlobalState.empty(testRegistries).toJson()
        ..remove('gameMode');
      final loaded = GlobalState.fromJson(testRegistries, json);
      expect(loaded.gameMode, testRegistries.gameModes.standard);
    });
  });

  test('CombatTriangleType parses Melvor names', () {
    expect(
      CombatTriangleType.fromJson('InvertedHardcore'),
      CombatTriangleType.invertedHardcore,
    );
    expect(() => CombatTriangleType.fromJson('Nope'), throwsArgumentError);
  });
}
