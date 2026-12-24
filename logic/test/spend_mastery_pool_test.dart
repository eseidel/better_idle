import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(() async {
    await loadTestRegistries();
  });

  group('spendMasteryPoolXp', () {
    test('raises action mastery to next level', () {
      final normalTree = testRegistries.woodcuttingAction('Normal Tree');
      var state = GlobalState.empty(testRegistries);

      // Give pool XP to spend.
      state = state.addSkillMasteryXp(Skill.woodcutting, 100000);

      // Action starts at mastery level 1 (0 XP). Cost to level 2 is 83 XP.
      final cost = state.masteryLevelUpCost(normalTree.id);
      expect(cost, 83);

      final poolBefore = state.skillState(Skill.woodcutting).masteryPoolXp;
      final newState = state.spendMasteryPoolXp(
        Skill.woodcutting,
        normalTree.id,
      );
      expect(newState, isNotNull);

      // Pool decreased by cost.
      expect(
        newState!.skillState(Skill.woodcutting).masteryPoolXp,
        poolBefore - 83,
      );
      // Action mastery is now level 2.
      expect(newState.actionState(normalTree.id).masteryLevel, 2);
    });

    test('returns null when pool is insufficient', () {
      final normalTree = testRegistries.woodcuttingAction('Normal Tree');
      var state = GlobalState.empty(testRegistries);

      // Give only 10 pool XP (need 83).
      state = state.addSkillMasteryXp(Skill.woodcutting, 10);

      final result = state.spendMasteryPoolXp(Skill.woodcutting, normalTree.id);
      expect(result, isNull);
    });

    test('returns null when already at max mastery', () {
      final normalTree = testRegistries.woodcuttingAction('Normal Tree');
      var state = GlobalState.empty(testRegistries);

      // Set action mastery to max (level 99).
      state = state.addActionMasteryXp(normalTree.id, maxMasteryXp);
      state = state.addSkillMasteryXp(Skill.woodcutting, 100000);

      expect(state.masteryLevelUpCost(normalTree.id), isNull);
      final result = state.spendMasteryPoolXp(Skill.woodcutting, normalTree.id);
      expect(result, isNull);
    });
  });

  group('masteryLevelUpCostForLevels', () {
    test('calculates cost for multiple levels', () {
      final normalTree = testRegistries.woodcuttingAction('Normal Tree');
      final state = GlobalState.empty(testRegistries);

      // Action starts at level 1. Cost to level 2 is 83, to level 3 is 174.
      final cost1 = state.masteryLevelUpCostForLevels(normalTree.id, 1);
      expect(cost1, 83); // Same as masteryLevelUpCost

      final cost2 = state.masteryLevelUpCostForLevels(normalTree.id, 2);
      expect(cost2, 174); // XP needed to reach level 3

      final cost5 = state.masteryLevelUpCostForLevels(normalTree.id, 5);
      expect(cost5, 512); // XP needed to reach level 6
    });

    test('returns null for zero or negative levels', () {
      final normalTree = testRegistries.woodcuttingAction('Normal Tree');
      final state = GlobalState.empty(testRegistries);

      expect(state.masteryLevelUpCostForLevels(normalTree.id, 0), isNull);
      expect(state.masteryLevelUpCostForLevels(normalTree.id, -1), isNull);
    });

    test('returns null when already at max mastery', () {
      final normalTree = testRegistries.woodcuttingAction('Normal Tree');
      var state = GlobalState.empty(testRegistries);

      // Set action mastery to max (level 99).
      state = state.addActionMasteryXp(normalTree.id, maxMasteryXp);

      expect(state.masteryLevelUpCostForLevels(normalTree.id, 1), isNull);
    });

    test('clamps to max level 99', () {
      final normalTree = testRegistries.woodcuttingAction('Normal Tree');
      var state = GlobalState.empty(testRegistries);

      // Set action mastery to level 98 (one below max).
      state = state.addActionMasteryXp(normalTree.id, startXpForLevel(98));

      // Requesting 5 levels should only give cost for 1 level (to 99).
      final cost = state.masteryLevelUpCostForLevels(normalTree.id, 5);
      final costFor1 = state.masteryLevelUpCost(normalTree.id);
      expect(cost, costFor1);
    });
  });

  group('masteryPoolCheckpointCrossed', () {
    test('detects crossing a checkpoint', () {
      var state = GlobalState.empty(testRegistries);
      final maxPoolXp = maxMasteryPoolXpForSkill(
        testRegistries,
        Skill.woodcutting,
      );

      // Set pool to exactly 25% of max.
      final poolXp = (maxPoolXp * 0.25).toInt();
      state = state.addSkillMasteryXp(Skill.woodcutting, poolXp);

      // Spending 1 XP would cross the 25% checkpoint.
      final crossed = state.masteryPoolCheckpointCrossed(Skill.woodcutting, 1);
      expect(crossed, 25);
    });

    test('returns null when no checkpoint crossed', () {
      var state = GlobalState.empty(testRegistries);
      final maxPoolXp = maxMasteryPoolXpForSkill(
        testRegistries,
        Skill.woodcutting,
      );

      // Set pool to 60% of max (between 50% and 95% checkpoints).
      final poolXp = (maxPoolXp * 0.60).toInt();
      state = state.addSkillMasteryXp(Skill.woodcutting, poolXp);

      // Spending 1 XP stays well above 50%, no crossing.
      final crossed = state.masteryPoolCheckpointCrossed(Skill.woodcutting, 1);
      expect(crossed, isNull);
    });
  });

  group('spreadMasteryPoolXp', () {
    test('levels up cheapest actions first', () {
      var state = GlobalState.empty(testRegistries);
      state = state.addSkillMasteryXp(Skill.woodcutting, 100000);

      final result = state.spreadMasteryPoolXp(Skill.woodcutting);
      expect(result, isNotNull);
      expect(result!.levelsAdded, greaterThan(0));
      expect(result.xpSpent, greaterThan(0));

      // All actions should have been raised above level 1.
      final actions = testRegistries.actionsForSkill(Skill.woodcutting);
      for (final action in actions) {
        expect(
          result.state.actionState(action.id).masteryLevel,
          greaterThan(1),
        );
      }
    });

    test('spreads levels evenly across actions', () {
      var state = GlobalState.empty(testRegistries);
      state = state.addSkillMasteryXp(Skill.woodcutting, 5000);

      final result = state.spreadMasteryPoolXp(Skill.woodcutting);
      expect(result, isNotNull);

      final actions = testRegistries.actionsForSkill(Skill.woodcutting);
      final levels = actions
          .map((a) => result!.state.actionState(a.id).masteryLevel)
          .toList();

      // No action should be more than 1 level ahead of any other.
      final minLevel = levels.reduce(min);
      final maxLevel = levels.reduce(max);
      expect(maxLevel - minLevel, lessThanOrEqualTo(1));
    });

    test('stops before crossing active checkpoint', () {
      var state = GlobalState.empty(testRegistries);
      final maxPoolXp = maxMasteryPoolXpForSkill(
        testRegistries,
        Skill.woodcutting,
      );

      // Set pool to just above 25%.
      final poolXp = (maxPoolXp * 0.26).toInt();
      state = state.addSkillMasteryXp(Skill.woodcutting, poolXp);

      final result = state.spreadMasteryPoolXp(
        Skill.woodcutting,
        floorPercent: 25,
      );
      // Pool should remain >= 25%.
      if (result != null) {
        final remainingPool = result.state
            .skillState(Skill.woodcutting)
            .masteryPoolXp;
        expect(remainingPool, greaterThanOrEqualTo((maxPoolXp * 0.25).ceil()));
      }
    });

    test('returns null when pool is empty', () {
      final state = GlobalState.empty(testRegistries);
      final result = state.spreadMasteryPoolXp(Skill.woodcutting);
      expect(result, isNull);
    });

    test('returns null when all actions at max', () {
      var state = GlobalState.empty(testRegistries);
      state = state.addSkillMasteryXp(Skill.woodcutting, 999999999);

      final actions = testRegistries.actionsForSkill(Skill.woodcutting);
      for (final action in actions) {
        state = state.addActionMasteryXp(action.id, maxMasteryXp);
      }

      final result = state.spreadMasteryPoolXp(Skill.woodcutting);
      expect(result, isNull);
    });

    test('spends freely when below all checkpoints', () {
      var state = GlobalState.empty(testRegistries);
      final maxPoolXp = maxMasteryPoolXpForSkill(
        testRegistries,
        Skill.woodcutting,
      );

      // Set pool to 5% (below 10% checkpoint).
      final poolXp = (maxPoolXp * 0.05).toInt();
      state = state.addSkillMasteryXp(Skill.woodcutting, poolXp);

      final result = state.spreadMasteryPoolXp(Skill.woodcutting);
      if (result != null) {
        expect(result.xpSpent, greaterThan(0));
      }
    });

    test('accounts for actions with different starting levels', () {
      final normalTree = testRegistries.woodcuttingAction('Normal Tree');
      var state = GlobalState.empty(testRegistries);

      // Give one action a head start to level 10.
      state = state.addActionMasteryXp(normalTree.id, startXpForLevel(10));
      state = state.addSkillMasteryXp(Skill.woodcutting, 50000);

      final result = state.spreadMasteryPoolXp(Skill.woodcutting);
      expect(result, isNotNull);

      // Other actions should have caught up (been leveled).
      final otherActions = testRegistries
          .actionsForSkill(Skill.woodcutting)
          .where((a) => a.id != normalTree.id);
      for (final action in otherActions) {
        final level = result!.state.actionState(action.id).masteryLevel;
        expect(level, greaterThan(1));
      }
    });
  });

  test('spreading matches buying the cheapest level one at a time', () {
    final actions = testRegistries.masteryActionsForSkill(Skill.smithing);
    var state = GlobalState.empty(
      testRegistries,
    ).addSkillMasteryXp(Skill.smithing, 2000000.5);
    for (final (i, action) in actions.indexed) {
      state = state.addActionMasteryXp(action.id, (i * 977.3) % 30000);
    }
    var expected = state;
    var levels = 0;
    while (true) {
      ActionId? cheapest;
      for (final action in actions) {
        final cost = expected.masteryLevelUpCost(action.id);
        if (cost == null) continue;
        if (cheapest == null || cost < expected.masteryLevelUpCost(cheapest)!) {
          cheapest = action.id;
        }
      }
      final next = expected.spendMasteryPoolXp(Skill.smithing, cheapest!);
      if (next == null) break;
      expected = next;
      levels++;
    }

    final result = state.spreadMasteryPoolXp(Skill.smithing)!;
    expect(state.canSpreadMasteryPoolXp(Skill.smithing), isTrue);
    expect(result.state.canSpreadMasteryPoolXp(Skill.smithing), isFalse);
    expect(result.levelsAdded, levels);
    expect(
      result.state.skillState(Skill.smithing).masteryPoolXp,
      closeTo(expected.skillState(Skill.smithing).masteryPoolXp, 1e-3),
    );
    for (final action in actions) {
      expect(
        result.state.actionState(action.id).masteryLevel,
        expected.actionState(action.id).masteryLevel,
      );
    }
  });

  group('spreadMasteryPoolXpClaimingTokens', () {
    test('keeps claiming tokens as spreading makes room', () {
      const tokenId = MelvorId('melvorD:Mastery_Token_Woodcutting');
      final token = testRegistries.items.byId(tokenId);
      final empty = GlobalState.empty(testRegistries);
      final perPool =
          empty.masteryPoolCap(Skill.woodcutting) ~/
          empty.masteryTokenXpPerClaim(Skill.woodcutting);
      // Three pools' worth of tokens and an empty pool.
      final state = empty.copyWith(
        inventory: empty.inventory.adding(ItemStack(token, count: perPool * 3)),
      );
      expect(state.spreadMasteryPoolXp(Skill.woodcutting), isNull);

      final result = state.spreadMasteryPoolXpClaimingTokens(
        Skill.woodcutting,
      )!;
      // One pool's worth, claimed and spent, then more claimed after it.
      final onePool = state.claimAllMasteryTokens(Skill.woodcutting);
      final onePoolLevels = onePool
          .spreadMasteryPoolXp(Skill.woodcutting)!
          .levelsAdded;
      expect(result.levelsAdded, greaterThan(onePoolLevels));
      expect(result.state.inventory.countOfItem(token), lessThan(perPool * 2));
    });

    test('null with no pool XP and no tokens', () {
      final state = GlobalState.empty(testRegistries);
      expect(
        state.spreadMasteryPoolXpClaimingTokens(Skill.woodcutting),
        isNull,
      );
    });
  });

  // Melvor's levelUpMasteryWithPoolXP spends a whole increment or nothing;
  // we buy as many of the levels as the pool covers.
  group('spendMasteryPoolXpOnLevels', () {
    test('buys as many levels as the pool covers', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final threeLevels = startXpForLevel(4);
      final state = GlobalState.empty(
        testRegistries,
      ).addSkillMasteryXp(Skill.woodcutting, threeLevels + 10);
      expect(state.affordableMasteryLevels(Skill.woodcutting, tree.id, 5), 3);

      final spent = state.spendMasteryPoolXpOnLevels(
        Skill.woodcutting,
        tree.id,
        5,
      )!;
      expect(spent.actionState(tree.id).masteryLevel, 4);
      expect(spent.skillState(Skill.woodcutting).masteryPoolXp, 10);
    });

    test('buys the whole increment when the pool covers it', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final state = GlobalState.empty(
        testRegistries,
      ).addSkillMasteryXp(Skill.woodcutting, 1000000);
      final spent = state.spendMasteryPoolXpOnLevels(
        Skill.woodcutting,
        tree.id,
        5,
      )!;
      expect(spent.actionState(tree.id).masteryLevel, 6);
    });

    test('stops at 99', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final state = GlobalState.empty(testRegistries)
          .addActionMasteryXp(tree.id, startXpForLevel(97))
          .addSkillMasteryXp(Skill.woodcutting, 100000000);
      expect(state.affordableMasteryLevels(Skill.woodcutting, tree.id, 5), 2);
      final spent = state.spendMasteryPoolXpOnLevels(
        Skill.woodcutting,
        tree.id,
        5,
      )!;
      expect(spent.actionState(tree.id).masteryLevel, 99);
    });

    test('null when not even one level is affordable', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final state = GlobalState.empty(
        testRegistries,
      ).addSkillMasteryXp(Skill.woodcutting, 10);
      expect(state.affordableMasteryLevels(Skill.woodcutting, tree.id, 5), 0);
      expect(
        state.spendMasteryPoolXpOnLevels(Skill.woodcutting, tree.id, 5),
        isNull,
      );
    });
  });
}
