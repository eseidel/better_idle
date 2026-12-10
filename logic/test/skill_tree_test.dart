import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Skill trees (skillTree.js): points from abyssal levels, unlocking nodes,
/// and unlocked nodes as a modifier source.
void main() {
  late Registries abyss;
  late SkillTree smithing;

  const smithingId = MelvorId('melvorD:Smithing');
  SkillTreeNode node(String id) => smithing.node(MelvorId('melvorItA:$id'))!;

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    smithing = abyss.skillTrees.forSkill(Skill.smithing).single;
  });

  /// A smith at [abyssalLevel] in the ItA data.
  GlobalState smith({int abyssalLevel = 1}) => GlobalState.test(
    abyss,
    skillStates: {
      Skill.smithing: SkillState(
        xp: startXpForLevel(99),
        masteryPoolXp: 0,
        abyssalXp: startXpForAbyssalLevel(abyssalLevel),
      ),
    },
  );

  group('data', () {
    test('each skill with abyssal levels has an Abyssal tree', () {
      expect(smithing.id, const MelvorId('melvorItA:Abyssal'));
      expect(smithing.nodes, hasLength(21));
      expect(node('NodeA1').isRoot, isTrue);
      expect(node('NodeA2').parents, [const MelvorId('melvorItA:NodeA1')]);
      expect(node('NodeA2').points, 2);
      expect(abyss.skillTrees.forSkill(Skill.woodcutting), hasLength(1));
    });

    test('the base game has none', () {
      expect(testRegistries.skillTrees.isEmpty, isTrue);
      expect(
        GlobalState.test(testRegistries).skillTreesFor(Skill.smithing),
        isEmpty,
      );
    });
  });

  group('points', () {
    test('one per abyssal level past the first', () {
      // Skill.onAbyssalLevelUp: addPoints(newLevel - oldLevel).
      expect(smith().skillTreePoints(smithing), 0);
      expect(smith(abyssalLevel: 5).skillTreePoints(smithing), 4);
    });

    test('unlocking spends the node cost', () {
      final state = smith(
        abyssalLevel: 5,
      ).unlockSkillTreeNode(smithing, node('NodeA1'));
      expect(state.isSkillTreeNodeUnlocked(smithing, node('NodeA1')), isTrue);
      expect(state.skillTreePointsSpent(smithing), 1);
      expect(state.skillTreePoints(smithing), 3);
    });
  });

  group('unlocking', () {
    // SkillTree.unlockNode and SkillTreeNode.canUnlock.
    test('needs the parents first', () {
      final state = smith(abyssalLevel: 10);
      expect(
        state.cannotUnlockSkillTreeNodeReason(smithing, node('NodeA2')),
        'Unlock the nodes before it first',
      );
      final withParent = state.unlockSkillTreeNode(smithing, node('NodeA1'));
      expect(
        withParent.cannotUnlockSkillTreeNodeReason(smithing, node('NodeA2')),
        isNull,
      );
    });

    test('needs every parent of a joining node', () {
      var state = smith(abyssalLevel: 20);
      for (final id in ['NodeA1', 'NodeA2', 'NodeB1']) {
        state = state.unlockSkillTreeNode(smithing, node(id));
      }
      expect(
        state.cannotUnlockSkillTreeNodeReason(smithing, node('NodeAB1')),
        isNotNull,
      );
      state = state.unlockSkillTreeNode(smithing, node('NodeB2'));
      expect(
        state.cannotUnlockSkillTreeNodeReason(smithing, node('NodeAB1')),
        isNull,
      );
    });

    test('needs the points', () {
      final state = smith();
      expect(
        state.cannotUnlockSkillTreeNodeReason(smithing, node('NodeA1')),
        'Needs 1 points (have 0)',
      );
      expect(
        () => state.unlockSkillTreeNode(smithing, node('NodeA1')),
        throwsStateError,
      );
    });

    test('a node unlocks once', () {
      final state = smith(
        abyssalLevel: 5,
      ).unlockSkillTreeNode(smithing, node('NodeA1'));
      expect(
        state.cannotUnlockSkillTreeNodeReason(smithing, node('NodeA1')),
        'Already unlocked',
      );
    });
  });

  group('modifiers', () {
    // Skill.addProvidedStats adds each unlocked node's stats.
    test('an unlocked node grants its modifiers', () {
      const query = ModifierQuery(skillId: smithingId);
      final before = smith(abyssalLevel: 5);
      expect(before.modifierTable.sum('abyssalSkillXP', query), 0);
      final after = before.unlockSkillTreeNode(smithing, node('NodeA1'));
      expect(after.modifierTable.sum('abyssalSkillXP', query), 5);
    });

    test('realm-scoped node modifiers apply in their realm only', () {
      final state = smith(
        abyssalLevel: 5,
      ).unlockSkillTreeNode(smithing, node('NodeB1'));
      expect(
        state.modifierTable.sum(
          'masteryXP',
          const ModifierQuery(skillId: smithingId),
        ),
        0,
      );
      expect(
        state.modifierTable.sum(
          'masteryXP',
          const ModifierQuery(skillId: smithingId, realm: Realm.abyssal),
        ),
        5,
      );
    });
  });

  group('saving', () {
    test('round trips the unlocked nodes', () {
      final state = smith(
        abyssalLevel: 5,
      ).unlockSkillTreeNode(smithing, node('NodeA1'));
      final json = state.toJson();
      expect(json['skillTrees'], {
        'melvorD:Smithing': {
          'melvorItA:Abyssal': ['melvorItA:NodeA1'],
        },
      });
      final loaded = GlobalState.fromJson(abyss, json);
      expect(loaded.isSkillTreeNodeUnlocked(smithing, node('NodeA1')), isTrue);
      expect(loaded.skillTreePoints(smithing), 3);
    });

    test('a save without nodes has no skillTrees key', () {
      expect(smith().toJson().containsKey('skillTrees'), isFalse);
    });
  });
}
