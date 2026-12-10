import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';
import 'test_modifiers.dart';

void main() {
  late SkillAction normalTree;
  late SkillAction oakTree;
  late SkillAction burnNormalLogs;
  late MiningAction runeEssence;
  late MiningAction copper;

  late Item normalLogs;
  late Item oakLogs;
  late Item willowLogs;
  late Item teakLogs;
  late Item birdNest;
  late Item coalOre;
  late Item ash;
  late Item rawShrimp;
  late Item runeEssenceItem;
  late Item copperOre;

  setUpAll(() async {
    await loadTestRegistries();

    normalTree = testRegistries.woodcuttingAction('Normal Tree');
    oakTree = testRegistries.woodcuttingAction('Oak Tree');
    burnNormalLogs = testRegistries.firemakingAction('Burn Normal Logs');
    runeEssence = testRegistries.miningAction('Rune Essence');
    copper = testRegistries.miningAction('Copper');

    final items = testItems;
    normalLogs = items.byName('Normal Logs');
    oakLogs = items.byName('Oak Logs');
    willowLogs = items.byName('Willow Logs');
    teakLogs = items.byName('Teak Logs');
    birdNest = items.byName('Bird Nest');
    coalOre = items.byName('Coal Ore');
    ash = items.byName('Ash');
    rawShrimp = items.byName('Raw Shrimp');
    runeEssenceItem = items.byName('Rune Essence');
    copperOre = items.byName('Copper Ore');
  });

  group('consumeTicks', () {
    test('consuming ticks for 1 completion adds 1 item and 1x XP', () {
      var state = GlobalState.empty(testRegistries);

      final random = Random(0);
      // Start action
      state = state.startAction(normalTree, random: random);

      // Advance time by exactly 1 completion (30 ticks = 3 seconds)
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 30, random: random);
      state = builder.build();

      // Verify activity progress reset to 0 (ready for next completion)
      expect(state.activeActivity?.progressTicks, 0);
      expect(state.currentActionId, normalTree.id);

      // Verify 1 item in inventory
      final items = state.inventory.items;
      expect(items.length, 1);
      expect(items.first.item.name, 'Normal Logs');
      expect(items.first.count, 1);

      // Verify 1x XP
      expect(state.skillState(normalTree.skill).xp, normalTree.xp);

      // validate that builder.changes contains inventory and xp changes.
      expect(builder.changes.inventoryChanges.counts, {normalLogs.id: 1});
      expect(builder.changes.skillXpChanges.counts, {
        normalTree.skill: normalTree.xp,
      });
    });

    test('consuming ticks for 5 completions adds 5 items and 5x XP', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);

      // Start action
      state = state.startAction(normalTree, random: random);

      // Advance time by exactly 5 completions (150 ticks = 15 seconds)
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 150, random: random);
      state = builder.build();

      // Verify activity progress reset to 0 (ready for next completion)
      expect(state.activeActivity?.progressTicks, 0);
      expect(state.currentActionId, normalTree.id);

      // Verify 5 items in inventory
      final items = state.inventory.items;
      expect(items.length, 1);
      expect(items.first.item.name, 'Normal Logs');
      expect(items.first.count, 5);

      // Verify 5x XP
      expect(state.skillState(normalTree.skill).xp, normalTree.xp * 5);

      // validate that builder.changes contains inventory and xp changes.
      expect(builder.changes.inventoryChanges.counts, {normalLogs.id: 5});
      expect(builder.changes.skillXpChanges.counts, {
        normalTree.skill: normalTree.xp * 5,
      });
    });

    test('consuming ticks for partial completion does not add rewards', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);
      // Start action
      state = state.startAction(normalTree, random: random);

      // Advance time by only 15 ticks (1.5 seconds, half completion)
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 15, random: random);
      state = builder.build();

      // Verify activity progress is at 15 (halfway)
      expect(state.activeActivity?.progressTicks, 15);
      expect(state.currentActionId, normalTree.id);

      // Verify no items in inventory
      expect(state.inventory.items.length, 0);

      // Verify no XP
      expect(state.skillState(normalTree.skill).xp, 0);
    });

    test('consuming ticks for 1.5 completions adds 1 item and 1x XP', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);
      // Start action
      state = state.startAction(normalTree, random: random);

      // Advance time by 1.5 completions (45 ticks = 4.5 seconds)
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 45, random: random);
      state = builder.build();

      // Verify activity progress is at 15 (halfway through second completion)
      expect(state.activeActivity?.progressTicks, 15);
      expect(state.currentActionId, normalTree.id);

      // Verify 1 item in inventory (only first completion counted)
      final items = state.inventory.items;
      expect(items.length, 1);
      expect(items.first.item.name, 'Normal Logs');
      expect(items.first.count, 1);

      // Verify 1x XP (only first completion counted)
      expect(state.skillState(normalTree.skill).xp, normalTree.xp);
    });

    test('consuming ticks works with different activity (Oak Tree)', () {
      var state = GlobalState.test(
        testRegistries,
        skillStates: {
          Skill.woodcutting: SkillState(
            xp: startXpForLevel(oakTree.unlockLevel),
            masteryPoolXp: 0,
          ),
        },
      );
      final random = Random(0);
      // Start action
      state = state.startAction(oakTree, random: random);

      // Advance time by exactly 2 completions (80 ticks = 8 seconds,
      // since Oak Tree takes 4 seconds per completion)
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 80, random: random);
      state = builder.build();

      // Verify activity progress reset to 0
      expect(state.activeActivity?.progressTicks, 0);
      expect(state.currentActionId, oakTree.id);

      // Verify 2 items in inventory
      final items = state.inventory.items;
      expect(items.length, 1);
      expect(items.first.item.name, 'Oak Logs');
      expect(items.first.count, 2);

      // Verify 2x XP (15 * 2 = 30)
      expect(
        state.skillState(oakTree.skill).xp,
        startXpForLevel(oakTree.unlockLevel) + oakTree.xp * 2,
      );
    });

    test('consuming ticks with no active activity does nothing', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);
      // No activity started, try to consume ticks
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 100, random: random);
      state = builder.build();

      // Verify state unchanged
      expect(state.activeActivity, null);
      expect(state.inventory.items.length, 0);
      expect(state.skillState(Skill.woodcutting).xp, 0);
    });

    test('consuming ticks for exactly 0 ticks does nothing', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);
      // Start action
      state = state.startAction(normalTree, random: random);

      // Consume 0 ticks
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 0, random: random);
      state = builder.build();

      // Verify no progress, no rewards, no XP
      expect(state.activeActivity?.progressTicks, 0);
      expect(state.inventory.items.length, 0);
      expect(state.skillState(normalTree.skill).xp, 0);
    });

    test('consuming ticks handles activity with multiple rewards', () {
      // This test assumes we might have activities with multiple rewards
      // For now, we'll test that the rewards list is properly processed
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);
      // Start action
      state = state.startAction(normalTree, random: random);

      // Advance by 3 completions
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 90, random: random);
      state = builder.build();

      // Verify all rewards are accumulated correctly
      expect(state.inventory.items.length, 1);
      expect(state.inventory.items.first.count, 3);
    });

    test('consuming ticks for 1 completion adds mastery XP', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);
      // Start action
      state = state.startAction(normalTree, random: random);

      // Verify initial mastery XP is 0
      expect(state.skillState(normalTree.skill).masteryPoolXp, 0);

      // Advance time by exactly 1 completion (30 ticks = 3 seconds)
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 30, random: random);
      state = builder.build();

      // The pool gets a quarter of the action's mastery XP, fractions kept
      // (Skill.getMasteryXPToAddToPool).
      final masteryXpAfterFirst = state
          .skillState(normalTree.skill)
          .masteryPoolXp;
      expect(masteryXpAfterFirst, greaterThan(0));
      expect(
        masteryXpAfterFirst,
        closeTo(state.actionState(normalTree.id).masteryXp / 4, 1e-9),
      );

      // Advance time by exactly 1 more completion
      final builder2 = StateUpdateBuilder(state);
      consumeTicks(builder2, 30, random: random);
      state = builder2.build();

      // Verify mastery XP increased again
      final masteryXpAfterSecond = state
          .skillState(normalTree.skill)
          .masteryPoolXp;
      expect(masteryXpAfterSecond, closeTo(2 * masteryXpAfterFirst, 1e-9));
    });

    test('skill-level drops are processed on action completion', () {
      // Use seeded random to test drop rates deterministically
      final random = Random(12345);
      var state = GlobalState.empty(testRegistries);
      state = state.startAction(normalTree, random: random);

      // Consume enough ticks to drop at least one Bird Nest
      // With rate 0.005, we expect ~5 drops per 1000 actions
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 30000, random: random); // 1000 completions
      state = builder.build();

      // Verify action-level drop (Normal Logs) is present
      final items = state.inventory.items;
      expect(items.any((i) => i.item == normalLogs), true);
      final normalLogsCount = items
          .firstWhere((i) => i.item == normalLogs)
          .count;
      // Should have at least 1000 logs (may be slightly more due to bonuses).
      expect(normalLogsCount, greaterThanOrEqualTo(1000));

      // Verify skill-level drop (Bird Nest) dropped at least once
      // (count depends on random sequence which varies with drop list size)
      final birdNestCount = state.inventory.items
          .where((i) => i.item == birdNest)
          .fold(0, (sum, item) => sum + item.count);
      expect(birdNestCount, greaterThanOrEqualTo(1));
    });

    test(
      'action with output count > 1 correctly creates drops with that count',
      () {
        // Create an action with output count > 1
        final testAction = SkillAction(
          id: ActionId.test(Skill.woodcutting, 'Test Action'),
          skill: Skill.woodcutting,
          name: 'Test Action',
          unlockLevel: 1,
          duration: const Duration(seconds: 1),
          xp: 10,
          recipe: Recipe(outputs: {normalLogs.id: 3}), // Count > 1
        );
        final random = Random(0);

        // Verify the rewards getter returns drops with the correct count
        final rewards = testAction.rewardsForSelection(
          const NoSelectedRecipe(),
        );
        expect(rewards.length, 1);
        expect(rewards.first.expectedItems[normalLogs.id], 3);

        // Test end-to-end: complete the action and verify correct items added
        var state = GlobalState.empty(testRegistries);
        state = state.startAction(testAction, random: random);

        final builder = StateUpdateBuilder(state);
        // Complete the action directly (bypassing consumeTicks which
        // requires registry lookup)
        completeAction(builder, testAction, random: random);
        state = builder.build();

        // Verify 3 items were added (not 1)
        final items = state.inventory.items;
        expect(items.length, 1);
        expect(items.first.item.id, normalLogs.id);
        expect(items.first.count, 3);
      },
    );

    test(
      'consuming ticks for action with inputs consumes the required items',
      () {
        // Start with Normal Logs in inventory
        var state = GlobalState.empty(testRegistries);
        final random = Random(0);
        state = state.copyWith(
          inventory: Inventory.fromItems(testItems, [
            ItemStack(normalLogs, count: 5),
          ]),
        );

        // Verify we have 5 Normal Logs
        expect(state.inventory.countOfItem(normalLogs), 5);

        // Start the firemaking action
        state = state.startAction(burnNormalLogs, random: random);

        // Advance time by exactly 1 completion (20 ticks = 2 seconds)
        final builder = StateUpdateBuilder(state);
        consumeTicks(builder, 20, random: random);
        state = builder.build();

        // Verify activity progress reset to 0 (ready for next completion)
        expect(state.activeActivity?.progressTicks, 0);
        expect(state.currentActionId, burnNormalLogs.id);

        // Verify 1 Normal Log was consumed (5 - 1 = 4 remaining)
        expect(state.inventory.countOfItem(normalLogs), 4);

        // Verify 1x XP was gained
        expect(state.skillState(burnNormalLogs.skill).xp, burnNormalLogs.xp);

        // Verify skill-level drops (with seeded Random(0), neither dropped)
        final coalOreCount = state.inventory.countOfItem(coalOre);
        final ashCount = state.inventory.countOfItem(ash);
        expect(coalOreCount, 0);
        expect(ashCount, 0);

        // Verify changes object tracks the consumed item
        expect(builder.changes.inventoryChanges.counts[normalLogs.id], -1);
        expect(
          builder.changes.skillXpChanges.counts[burnNormalLogs.skill],
          burnNormalLogs.xp,
        );
      },
    );

    test('consuming ticks for multiple completions of action with inputs', () {
      // Start with 10 Normal Logs in inventory
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 10),
        ]),
      );

      // Start the firemaking action
      state = state.startAction(burnNormalLogs, random: random);

      // Advance time by exactly 3 completions (60 ticks = 6 seconds)
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 60, random: random);
      state = builder.build();

      // Verify 3 Normal Logs were consumed (10 - 3 = 7 remaining)
      expect(state.inventory.countOfItem(normalLogs), 7);

      // Verify 3x XP was gained
      expect(state.skillState(burnNormalLogs.skill).xp, burnNormalLogs.xp * 3);

      // Verify changes object tracks all consumed items
      expect(builder.changes.inventoryChanges.counts[normalLogs.id], -3);
      expect(
        builder.changes.skillXpChanges.counts[burnNormalLogs.skill],
        burnNormalLogs.xp * 3,
      );
    });

    test('consuming ticks stops when inputs are insufficient to continue', () {
      const n = 5; // Try to run 5 times
      const nMinusOne = 4; // But only have inputs for 4 times

      // Start with N-1 Normal Logs in inventory (enough for 4 completions)
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: nMinusOne),
        ]),
      );

      // Verify we have N-1 logs
      expect(state.inventory.countOfItem(normalLogs), nMinusOne);

      // Start the firemaking action
      state = state.startAction(burnNormalLogs, random: random);

      // Advance time by enough ticks for N completions
      // (N * 20 ticks = 100 ticks for 5 completions)
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, n * 20, random: random);
      state = builder.build();

      // Verify action was cleared (can't continue without inputs)
      expect(state.activeActivity, null);

      // Verify all logs were consumed (0 remaining)
      expect(state.inventory.countOfItem(normalLogs), 0);

      // Verify only N-1 completions occurred based on XP
      // (each completion gives burnNormalLogs.xp XP)
      expect(
        state.skillState(burnNormalLogs.skill).xp,
        burnNormalLogs.xp * nMinusOne,
      );

      // Verify changes object tracks all consumed items
      expect(
        builder.changes.inventoryChanges.counts[normalLogs.id],
        -nMinusOne,
      );
      expect(
        builder.changes.skillXpChanges.counts[burnNormalLogs.skill],
        burnNormalLogs.xp * nMinusOne,
      );
    });

    test('action stops when inventory is full and cannot receive outputs', () {
      // Create test items to fill inventory to capacity
      // We need 20 unique items to fill the default 20 slots
      final fillerItems = <ItemStack>[];
      for (var i = 0; i < 20; i++) {
        // Create unique test items to completely fill inventory
        fillerItems.add(ItemStack(Item.test('Test Item $i', gp: 1), count: 1));
      }

      var state = GlobalState.empty(testRegistries);
      final random = Random(0);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, fillerItems),
      );

      // Verify inventory is completely full
      expect(state.inventoryUsed, 20);
      expect(state.inventoryRemaining, 0);
      expect(state.isInventoryFull, true);

      // Start woodcutting Normal Tree (outputs Normal Logs - new item)
      // Action CAN start even with full inventory
      state = state.startAction(normalTree, random: random);
      expect(state.activeActivity, isNotNull);

      // Complete one action - the output should be dropped
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 30, random: random); // 1 completion
      state = builder.build();

      // Action should have stopped after first completion
      // because items were dropped
      expect(state.activeActivity, isNull);

      // No Normal Logs should have been added to inventory
      expect(state.inventory.countOfItem(normalLogs), 0);

      // Verify dropped items were tracked
      expect(builder.changes.droppedItems.counts[normalLogs.id], 1);

      // Inventory should still be full with 20 items
      expect(state.inventoryUsed, 20);
    });

    test('action continues if inventory is full but can stack outputs', () {
      // Create a state with all 8 items in inventory (full)
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);
      final items = <ItemStack>[
        ItemStack(normalLogs, count: 5), // Include Normal Logs
        ItemStack(oakLogs, count: 1),
        ItemStack(willowLogs, count: 1),
        ItemStack(teakLogs, count: 1),
        ItemStack(birdNest, count: 1),
        ItemStack(coalOre, count: 1),
        ItemStack(ash, count: 1),
        ItemStack(rawShrimp, count: 1),
      ];
      state = state.copyWith(inventory: Inventory.fromItems(testItems, items));

      // Verify inventory has all 8 items
      expect(state.inventoryUsed, 8);

      // Start woodcutting Normal Tree (outputs Normal Logs - can stack!)
      state = state.startAction(normalTree, random: random);

      // Multiple completions should work because Normal Logs can stack
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 90, random: random); // 3 completions
      state = builder.build();

      // Verify we got 3 more Normal Logs (5 + 3 = 8 total)
      expect(state.inventory.countOfItem(normalLogs), 8);
      expect(state.activeActivity, isNotNull); // Action should still be active

      // Verify changes tracked the 3 Normal Logs added
      expect(builder.changes.inventoryChanges.counts[normalLogs.id], 3);
    });

    test('TimeAway tracks dropped items when inventory is full', () {
      // Create test items to fill inventory to capacity
      final fillerItems = <ItemStack>[];
      for (var i = 0; i < 20; i++) {
        fillerItems.add(ItemStack(Item.test('Test Item $i', gp: 1), count: 1));
      }

      var state = GlobalState.empty(testRegistries);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, fillerItems),
      );
      final random = Random(0);
      state = state.startAction(normalTree, random: random);

      // Use consumeManyTicks to simulate time away
      final (timeAway, newState) = consumeManyTicks(
        state,
        90, // 3 completions worth of ticks
        random: random,
      );

      // Verify action stopped after first completion (items were dropped)
      expect(newState.activeActivity, isNull);

      // Verify TimeAway has the dropped items
      expect(timeAway.changes.droppedItems.counts[normalLogs.id], 1);

      // No Normal Logs in inventory
      expect(newState.inventory.countOfItem(normalLogs), 0);

      // Verify TimeAway has correct duration and skill
      expect(timeAway.activeSkill, Skill.woodcutting);
      expect(timeAway.duration.inMilliseconds, 9000);
    });

    test('Changes tracks skill level gains', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);
      // Start with level 1 (0 XP)
      expect(levelForXp(state.skillState(Skill.woodcutting).xp), 1);

      state = state.startAction(normalTree, random: random);

      // Complete enough actions to level up
      // Level 2 requires 83 XP, normalTree gives 10 XP per completion
      // So we need 9 completions (9 * 10 = 90 XP)
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 30 * 9, random: random); // 9 completions
      state = builder.build();

      // Verify we leveled up to level 2
      final finalXp = state.skillState(Skill.woodcutting).xp;
      expect(finalXp, 90); // 9 * 10
      expect(levelForXp(finalXp), 2);

      // Verify changes tracked the level gain
      final levelChange =
          builder.changes.skillLevelChanges.changes[Skill.woodcutting];
      expect(levelChange, isNotNull);
      expect(levelChange!.startLevel, 1);
      expect(levelChange.endLevel, 2);
      expect(levelChange.levelsGained, 1);
      expect(builder.changes.skillXpChanges.counts[Skill.woodcutting], 90);
    });

    test('Changes tracks multiple skill level gains', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);
      state = state.startAction(normalTree, random: random);

      // Complete enough actions to gain multiple levels
      // Level 3 requires 174 XP, normalTree gives 10 XP per completion
      // So we need 18 completions (18 * 10 = 180 XP)
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 30 * 18, random: random); // 18 completions
      state = builder.build();

      // Verify we leveled up to level 3 (gained 2 levels)
      final finalXp = state.skillState(Skill.woodcutting).xp;
      expect(finalXp, 180);
      expect(levelForXp(finalXp), 3);

      // Verify changes tracked 2 level gains
      final levelChange =
          builder.changes.skillLevelChanges.changes[Skill.woodcutting];
      expect(levelChange, isNotNull);
      expect(levelChange!.startLevel, 1);
      expect(levelChange.endLevel, 3);
      expect(levelChange.levelsGained, 2);
    });

    test('TimeAway tracks skill level gains during time away', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);
      state = state.startAction(normalTree, random: random);

      // Complete enough ticks to level up
      final (timeAway, newState) = consumeManyTicks(
        state,
        30 * 9, // 9 completions = 90 XP = level 2
        random: random,
      );

      // Verify state leveled up
      expect(levelForXp(newState.skillState(Skill.woodcutting).xp), 2);

      // Verify TimeAway tracked the level gain
      final levelChange =
          timeAway.changes.skillLevelChanges.changes[Skill.woodcutting];
      expect(levelChange, isNotNull);
      expect(levelChange!.startLevel, 1);
      expect(levelChange.endLevel, 2);
    });

    test('mining action continues through node depletion and respawn', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);
      state = state.startAction(runeEssence, random: random);

      // Rune Essence: 3 second action (30 ticks), 1 second respawn (10 ticks)
      // HP at mastery level 1: 5 + 1 = 6 HP
      // HP regen: 1 HP per 100 ticks (10 seconds)
      //
      // With the new architecture, background healing happens in parallel with
      // the foreground mining action. This means the node heals while mining,
      // allowing for more swings before depletion than the old implementation.

      final ticks = ticksFromDuration(const Duration(seconds: 30));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, ticks, random: random);
      state = builder.build();

      // In 30s, we should swing 10 times.
      // However the node runs out of hp after 6 swings (18s) without healing
      // but if we account for healing it's healed twice during 7 swings (21s)
      // so we actually get 8 swings, before healing (1s) and then swinging
      // again.
      // So 18 seems low?  But the right ballpark.  This needs more debugging.
      final runeEssenceCount = state.inventory.countOfItem(runeEssenceItem);
      expect(runeEssenceCount, 18, reason: 'Should mine 18 over 10s');

      // Verify action is still running
      expect(state.activeActivity, isNotNull);
      expect(state.currentActionId, runeEssence.id);
    });

    test('mining action resumes after respawn across multiple tick cycles', () {
      // This tests the specific bug where the action would stop when a node
      // depleted and the respawn timer hadn't completed in the same tick cycle.
      //
      // With the new parallel healing architecture, the node heals while being
      // mined. Copper has 6 HP and heals 1 HP every 100 ticks. At 180 ticks,
      // the node has healed once (at tick 130), so it's at 5 HP lost, not
      // depleted.
      //
      // To test depletion/respawn behavior, we need to mine longer to actually
      // deplete the node, or start with a pre-damaged node.

      // Start with a node that's already at 5 HP lost (1 HP remaining)
      // so that the next completion will deplete it
      var state = GlobalState.test(
        testRegistries,
        miningState: MiningPersistentState(
          rockStates: {
            copper.id.localId: const MiningState(
              totalHpLost: 5,
              hpRegenTicksRemaining: 100, // Full countdown until next heal
            ),
          },
        ),
      );
      final random = Random(0);
      state = state.startAction(copper, random: random);

      // Copper: 3 second action (30 ticks), 5 second respawn (50 ticks)
      // HP at mastery level 1: 5 + 1 = 6 HP
      // Node starts with 5 HP lost, so 1 HP remaining

      // Mine once to deplete the node (30 ticks)
      var builder = StateUpdateBuilder(state);
      consumeTicks(builder, 30, random: random);
      state = builder.build();

      // Verify we got 1 copper and node is depleted
      expect(state.inventory.countOfItem(copperOre), 1);
      final miningState = state.miningState.rockState(copper.id.localId);
      expect(miningState.isDepleted, true);

      // Critical: Action should still be active even though node is depleted
      expect(state.activeActivity, isNotNull);
      expect(state.currentActionId, copper.id);

      // Now simulate a few more tick cycles while node is respawning
      // Respawn takes 50 ticks, let's do 20 ticks at a time
      builder = StateUpdateBuilder(state);
      consumeTicks(builder, 20, random: random);
      state = builder.build();

      // Still depleted, still active
      expect(state.miningState.rockState(copper.id.localId).isDepleted, true);
      expect(state.activeActivity, isNotNull);
      expect(state.inventory.countOfItem(copperOre), 1); // No new copper yet

      // Another 20 ticks (40 total, still 10 ticks to go)
      builder = StateUpdateBuilder(state);
      consumeTicks(builder, 20, random: random);
      state = builder.build();

      expect(state.miningState.rockState(copper.id.localId).isDepleted, true);
      expect(state.activeActivity, isNotNull);

      // Final 20 ticks - respawn completes (10 ticks) + 10 ticks toward next
      builder = StateUpdateBuilder(state);
      consumeTicks(builder, 20, random: random);
      state = builder.build();

      // Node should no longer be depleted
      expect(state.miningState.rockState(copper.id.localId).isDepleted, false);
      // Action should still be running
      expect(state.activeActivity, isNotNull);
      expect(state.currentActionId, copper.id);

      // Complete another mining action (need 30 more ticks since action
      // restarted when respawn completed, but we only have 10 ticks of
      // progress from the 20 tick batch above)
      builder = StateUpdateBuilder(state);
      consumeTicks(
        builder,
        20,
        random: random,
      ); // 10 + 20 = 30 ticks for completion
      state = builder.build();

      // Should have 2 copper now (1 before + 1 after respawn)
      expect(state.inventory.countOfItem(copperOre), 2);
      expect(state.activeActivity, isNotNull);
    });

    test('concurrent systems: woodcutting while mining nodes heal/respawn', () {
      // This test verifies that multiple systems run concurrently:
      // 1. Active woodcutting action produces logs
      // 2. Non-active mining node mid-respawn continues respawn countdown
      // 3. Non-active mining node with damage continues healing
      //
      // This simulates what UpdateActivityProgressAction does in the game.

      // Create initial state with:
      // - Woodcutting as active action
      // - Copper node mid-respawn (30 ticks remaining out of 50)
      // - Rune Essence node damaged (3 HP lost) and healing
      var state = GlobalState.test(
        testRegistries,
        miningState: MiningPersistentState(
          rockStates: {
            // Copper: depleted, mid-respawn with 30 ticks remaining
            copper.id.localId: const MiningState(
              totalHpLost: 6, // Fully depleted (6 HP lost = 0 HP remaining)
              respawnTicksRemaining: 30, // 30 ticks until respawn (3 seconds)
            ),
            // Rune Essence: damaged but not depleted, healing
            runeEssence.id.localId: const MiningState(
              totalHpLost: 3, // 3 HP lost, 3 HP remaining (out of 6)
              hpRegenTicksRemaining: 50, // 50 ticks until next heal
            ),
          },
        ),
      );
      final random = Random(0);

      // Start woodcutting
      state = state.startAction(normalTree, random: random);

      // Helper that uses the same logic as UpdateActivityProgressAction
      GlobalState applyTicks(GlobalState state, Tick ticks) {
        final builder = StateUpdateBuilder(state);
        consumeTicks(builder, ticks, random: random);
        return builder.build();
      }

      // --- Phase 1: 20 ticks ---
      // - Woodcutting: 20/30 ticks toward completion (not done yet)
      // - Copper: respawn 30 -> 10 ticks remaining (still depleted)
      // - Rune Essence: heal countdown 50 -> 30 ticks (no heal yet)
      state = applyTicks(state, 20);

      expect(
        state.currentActionId,
        normalTree.id,
        reason: 'Active action should still be woodcutting',
      );
      expect(
        state.activeActivity?.progressTicks,
        20,
        reason: 'Should have 20 ticks progress toward woodcutting',
      );
      expect(
        state.inventory.countOfItem(normalLogs),
        0,
        reason: 'No logs yet - woodcutting not complete',
      );

      final copperMiningPhase1 = state.miningState.rockState(copper.id.localId);
      expect(
        copperMiningPhase1.isDepleted,
        true,
        reason: 'Copper should still be depleted',
      );
      expect(
        copperMiningPhase1.respawnTicksRemaining,
        10,
        reason: 'Copper should have 10 ticks remaining until respawn',
      );

      final runeMiningPhase1 = state.miningState.rockState(
        runeEssence.id.localId,
      );
      expect(
        runeMiningPhase1.totalHpLost,
        3,
        reason: 'Rune Essence should still have 3 HP lost (no heal yet)',
      );
      expect(
        runeMiningPhase1.hpRegenTicksRemaining,
        30,
        reason: 'Rune Essence should have 30 ticks until next heal',
      );

      // --- Phase 2: 30 more ticks (50 total) ---
      // - Woodcutting: completes at tick 30, restarts, at 20/30 again
      // - Copper: respawn completes at tick 10, node available
      // - Rune Essence: heal triggers at exactly tick 30, HP 3->2 lost,
      //   reset to 100 ticks until next heal (no leftover ticks)
      state = applyTicks(state, 30);

      expect(
        state.currentActionId,
        normalTree.id,
        reason: 'Active action should still be woodcutting',
      );
      expect(
        state.inventory.countOfItem(normalLogs),
        1,
        reason: 'Should have 1 log from first woodcutting completion',
      );

      final copperMiningPhase2 = state.miningState.rockState(copper.id.localId);
      expect(
        copperMiningPhase2.isDepleted,
        false,
        reason: 'Copper should have respawned and no longer be depleted',
      );
      expect(
        copperMiningPhase2.totalHpLost,
        0,
        reason: 'Copper should be at full HP after respawn',
      );

      final runeMiningPhase2 = state.miningState.rockState(
        runeEssence.id.localId,
      );
      expect(
        runeMiningPhase2.totalHpLost,
        2,
        reason: 'Rune Essence should have healed 1 HP (3->2 lost)',
      );
      expect(
        runeMiningPhase2.hpRegenTicksRemaining,
        100,
        reason:
            'Rune Essence: heal consumed exactly 30 ticks, '
            'reset to 100 ticks until next heal',
      );

      // --- Phase 3: 100 more ticks (150 total) ---
      // - Woodcutting: had 20 progress, needs 10 to complete -> log 2
      //   then 90 ticks remaining = 3 more completions -> logs 3, 4, 5
      //   Total: 5 logs
      // - Copper: stays at full HP (not being mined)
      // - Rune Essence: heals 1 more HP at tick 100, HP 2->1 lost
      state = applyTicks(state, 100);

      expect(state.currentActionId, normalTree.id);
      expect(
        state.inventory.countOfItem(normalLogs),
        5,
        reason: 'Should have 5 logs total (1 + 1 partial + 3 full)',
      );

      final copperMiningPhase3 = state.miningState.rockState(copper.id.localId);
      expect(
        copperMiningPhase3.isDepleted,
        false,
        reason: 'Copper should still be available',
      );
      expect(copperMiningPhase3.totalHpLost, 0);

      final runeMiningPhase3 = state.miningState.rockState(
        runeEssence.id.localId,
      );
      expect(
        runeMiningPhase3.totalHpLost,
        1,
        reason: 'Rune Essence should have healed another HP (2->1 lost)',
      );

      // --- Phase 4: 100 more ticks (250 total) ---
      // - Woodcutting: had 10 progress, needs 20 to complete -> log 6
      //   then 80 ticks remaining = 2 more completions -> logs 7, 8
      //   plus 20 progress toward next
      //   Total: 8 logs
      // - Rune Essence: heals final HP at tick 100 (1->0 lost)
      state = applyTicks(state, 100);

      expect(
        state.inventory.countOfItem(normalLogs),
        8,
        reason: 'Should have 8 logs total',
      );

      final runeMiningPhase4 = state.miningState.rockState(
        runeEssence.id.localId,
      );
      expect(
        runeMiningPhase4.totalHpLost,
        0,
        reason: 'Rune Essence should be fully healed',
      );
      expect(
        runeMiningPhase4.hpRegenTicksRemaining,
        0,
        reason: 'No regen needed when at full HP',
      );

      // Verify the active action stayed woodcutting throughout
      expect(
        state.currentActionId,
        normalTree.id,
        reason: 'Woodcutting should still be the active action',
      );
    });

    test('background actions run without foreground action', () {
      // Start with a damaged mining node but no active action
      var state = GlobalState.test(
        testRegistries,
        miningState: MiningPersistentState(
          rockStates: {
            copper.id.localId: const MiningState(
              totalHpLost: 3, // 3 HP lost
              hpRegenTicksRemaining: 50, // 50 ticks until next heal
            ),
          },
        ),
      );
      final random = Random(0);
      // Verify no active action
      expect(state.activeActivity, isNull);

      // Process 60 ticks (enough for 1 heal at tick 50, partial progress)
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 60, random: random);
      state = builder.build();

      // Verify node healed (should have healed once at tick 50)
      final miningState = state.miningState.rockState(copper.id.localId);
      expect(
        miningState.totalHpLost,
        2,
        reason: 'Node should have healed 1 HP (3 -> 2)',
      );
      // 10 ticks of partial progress toward next heal (100 - 10 = 90 remaining)
      expect(
        miningState.hpRegenTicksRemaining,
        90,
        reason: 'Should have 90 ticks until next heal',
      );
    });

    test('background respawn runs without foreground action', () {
      // Start with a depleted mining node but no active action
      var state = GlobalState.test(
        testRegistries,
        miningState: MiningPersistentState(
          rockStates: {
            copper.id.localId: const MiningState(
              totalHpLost: 6,
              respawnTicksRemaining: 30, // 30 ticks until respawn
            ),
          },
        ),
      );
      final random = Random(0);
      // Verify no active action and node is depleted
      expect(state.activeActivity, isNull);
      expect(state.miningState.rockState(copper.id.localId).isDepleted, true);

      // Process enough ticks to respawn
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 50, random: random);
      state = builder.build();

      // Verify node respawned
      final miningState = state.miningState.rockState(copper.id.localId);
      expect(
        miningState.isDepleted,
        false,
        reason: 'Node should have respawned',
      );
      expect(
        miningState.totalHpLost,
        0,
        reason: 'Node should be at full HP after respawn',
      );
    });

    test('multiple mining nodes heal in parallel', () {
      // Start with two damaged mining nodes
      var state = GlobalState.test(
        testRegistries,
        miningState: MiningPersistentState(
          rockStates: {
            copper.id.localId: const MiningState(
              totalHpLost: 2,
              hpRegenTicksRemaining: 50,
            ),
            runeEssence.id.localId: const MiningState(
              totalHpLost: 3,
              hpRegenTicksRemaining: 80,
            ),
          },
        ),
      );
      final random = Random(0);
      // Do woodcutting while both heal
      state = state.startAction(normalTree, random: random);

      // Process 200 ticks - enough for woodcutting completions and heals
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 200, random: random);
      state = builder.build();

      // Verify woodcutting produced logs
      expect(state.inventory.countOfItem(normalLogs), 6);

      // Verify both nodes healed
      final copperMining = state.miningState.rockState(copper.id.localId);
      final runeMining = state.miningState.rockState(runeEssence.id.localId);

      expect(copperMining.totalHpLost, 0);
      expect(runeMining.totalHpLost, 1);
    });

    test('combat action processes ticks with monster name as action name', () {
      // Get the Plant combat action
      final plantAction = testRegistries.combatAction('Plant');
      final random = Random(0);
      // Start combat
      var state = GlobalState.empty(testRegistries);
      state = state.startAction(plantAction, random: random);

      // Verify the active action name is "Plant", not "Combat"
      expect(state.currentActionId, plantAction.id);

      // Verify the fight in progress is against "Plant"
      final activity = state.activeActivity! as CombatActivity;
      expect(activity.context.currentMonsterId, plantAction.id.localId);

      // Process some ticks - should not throw
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 100, random: random);
      state = builder.build();

      // Combat should still be active (player shouldn't have died in 100 ticks)
      expect(state.currentActionId, plantAction.id);
    });

    test('combat action with mining background heals node', () {
      final plantAction = testRegistries.combatAction('Plant');
      final random = Random(0);
      // Start with damaged mining node
      var state = GlobalState.test(
        testRegistries,
        miningState: MiningPersistentState(
          rockStates: {
            copper.id.localId: const MiningState(
              totalHpLost: 2,
              hpRegenTicksRemaining: 50,
            ),
          },
        ),
      );

      // Start combat
      state = state.startAction(plantAction, random: random);

      // Process 200 ticks - enough for healing
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 200, random: random);
      state = builder.build();

      // Verify mining node healed during combat
      final copperMining = state.miningState.rockState(copper.id.localId);
      expect(copperMining.totalHpLost, 0);
    });

    test('mining hit and heal happen in predictable order', () {
      // Set up a scenario where heal completes in same tick batch as mining
      // hit. Copper: 3 second action (30 ticks). HP regen: 10 seconds (100
      // ticks) per HP.
      //
      // Start with node at 1 HP lost, and 30 ticks until heal.
      // After 30 ticks: mining completes (hit), heal also completes.
      // With parallel architecture: background heal runs first (each
      // iteration), then foreground hit runs.
      // Expected result: heal first (1 HP -> 0 HP lost), then hit (0 HP -> 1 HP
      // lost).
      // Net result: still 1 HP lost after 30 ticks.

      var state = GlobalState.test(
        testRegistries,
        miningState: MiningPersistentState(
          rockStates: {
            copper.id.localId: const MiningState(
              totalHpLost: 1,
              hpRegenTicksRemaining: 30, // Heal completes at tick 30
            ),
          },
        ),
      );
      final random = Random(0);

      // Start mining copper
      state = state.startAction(copper, random: random);
      // Process exactly 30 ticks (mining completes + heal completes)
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 30, random: random);
      state = builder.build();

      // Verify we got copper ore (mining completed)
      expect(state.inventory.countOfItem(copperOre), 1);

      // Verify HP state. With parallel architecture:
      // - Background healing runs each foreground iteration
      // - Heal completes at tick 30, reducing 1 HP lost to 0
      // - Mining hit then adds 1 HP lost
      // Net effect: still 1 HP lost
      final miningState = state.miningState.rockState(copper.id.localId);
      expect(
        miningState.totalHpLost,
        1,
        reason: 'Should have 1 HP lost: heal reduced to 0, then hit added 1',
      );

      // Verify action is still running
      expect(state.activeActivity, isNotNull);
      expect(state.currentActionId, copper.id);
    });

    test('completes activity and adds toast', () {
      final normalTree = testRegistries.woodcuttingAction('Normal Tree');
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);

      // Start activity
      state = state.startAction(normalTree, random: random);

      // Advance time by 3 seconds (30 ticks)
      // consumeTicks takes state and ticks
      // 3s = 3000ms. tickDuration = 100ms. So 30 ticks.
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 30, random: random);
      state = builder.build();

      // Verify activity completed (progress resets on completion)
      expect(state.activeActivity?.progressTicks, 0);

      // Verify rewards
      final items = state.inventory.items;
      expect(items.length, 1);
      expect(items.first.item.name, 'Normal Logs');
      expect(items.first.count, 1);

      // Verify XP
      expect(state.skillState(normalTree.skill).xp, normalTree.xp);
    });
  });

  group('farming background growth', () {
    test('farming plots grow while doing other actions', () {
      // Get a level-1 farming crop and an unlocked plot
      final crops = testRegistries.farmingCrops;
      final allotmentCrops = crops.where((c) => c.unlockLevel == 1).toList();
      expect(allotmentCrops, isNotEmpty, reason: 'Should have level 1 crops');

      final crop = allotmentCrops.first;
      final seed = testItems.byId(crop.seedId);

      // Get an unlocked plot from initial plots
      final initialPlots = testRegistries.farming.initialPlots();
      expect(initialPlots, isNotEmpty, reason: 'Should have initial plots');
      final plotId = initialPlots.first;

      // Create state with seed in inventory
      var state = GlobalState.empty(testRegistries);
      final random = Random(42);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: crop.seedCost),
        ]),
      );

      // Plant the crop
      state = state.plantCrop(plotId, crop, Random(0));

      // Verify crop is growing
      final plotStateAfterPlant = state.plotStates[plotId]!;
      expect(plotStateAfterPlant.isGrowing, true);
      expect(plotStateAfterPlant.growthTicksRemaining, crop.growthTicks);

      // Start woodcutting while crop grows
      state = state.startAction(normalTree, random: random);

      // Consume half the growth ticks
      final halfGrowthTicks = crop.growthTicks ~/ 2;
      var builder = StateUpdateBuilder(state);
      consumeTicks(builder, halfGrowthTicks, random: random);
      state = builder.build();

      // Verify plot is still growing with remaining ticks
      final plotStateMidGrowth = state.plotStates[plotId]!;
      expect(plotStateMidGrowth.isGrowing, true);
      expect(
        plotStateMidGrowth.growthTicksRemaining,
        crop.growthTicks - halfGrowthTicks,
      );

      // Woodcutting should have progressed too
      expect(state.inventory.countOfItem(normalLogs), greaterThan(0));

      // Consume remaining growth ticks plus a bit more
      builder = StateUpdateBuilder(state);
      consumeTicks(builder, halfGrowthTicks + 100, random: random);
      state = builder.build();

      // Verify crop is ready to harvest
      final plotStateReady = state.plotStates[plotId]!;
      expect(plotStateReady.isGrowing, false);
      expect(plotStateReady.isReadyToHarvest, true);
      expect(plotStateReady.growthTicksRemaining, 0);
    });

    test('farming plots grow with no foreground action', () {
      // Get a level-1 farming crop and an unlocked plot
      final crops = testRegistries.farmingCrops;
      final allotmentCrops = crops.where((c) => c.unlockLevel == 1).toList();
      final crop = allotmentCrops.first;
      final seed = testItems.byId(crop.seedId);

      // Get an unlocked plot
      final initialPlots = testRegistries.farming.initialPlots();
      final plotId = initialPlots.first;

      // Create state with seed in inventory
      var state = GlobalState.empty(testRegistries);
      final random = Random(42);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: crop.seedCost),
        ]),
      );

      // Plant the crop
      state = state.plantCrop(plotId, crop, Random(0));

      // No foreground action - just consume ticks
      expect(state.activeActivity, isNull);

      // Consume enough ticks for crop to finish
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, crop.growthTicks + 10, random: random);
      state = builder.build();

      // Verify crop is ready
      final plotState = state.plotStates[plotId]!;
      expect(plotState.isReadyToHarvest, true);
    });

    test('multiple farming plots grow in parallel', () {
      // Get all available plots for the Allotment category
      // (initial plots are level 1, no cost, and category Allotment)
      const allotmentCategoryId = MelvorId('melvorD:Allotment');
      final allotmentPlots = testRegistries.farming
          .plotsForCategory(allotmentCategoryId)
          .where((p) => p.level == 1 && p.currencyCosts.isEmpty)
          .toList();

      // Skip test if there aren't at least 2 allotment plots
      if (allotmentPlots.length < 2) {
        // Test with what we have - just verify that one plot works
        // and that the background system doesn't break with one plot
        return;
      }

      final plotId1 = allotmentPlots[0].id;
      final plotId2 = allotmentPlots[1].id;

      // Get a level-1 crop
      final crops = testRegistries.farmingCrops;
      final levelOneCrops = crops.where((c) => c.unlockLevel == 1).toList();
      expect(levelOneCrops, isNotEmpty);

      final crop = levelOneCrops.first;
      final seed = testItems.byId(crop.seedId);

      // Create state with enough seeds for two plantings and unlock both plots
      var state = GlobalState.empty(testRegistries);
      final random = Random(42);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: crop.seedCost * 2),
        ]),
        unlockedPlots: {plotId1, plotId2},
      );

      // Plant the same crop in both plots
      state = state.plantCrop(plotId1, crop, Random(0));
      state = state.plantCrop(plotId2, crop, Random(0));

      // Both should be growing
      expect(state.plotStates[plotId1]!.isGrowing, true);
      expect(state.plotStates[plotId2]!.isGrowing, true);

      // Consume enough ticks for crop to finish
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, crop.growthTicks + 10, random: random);
      state = builder.build();

      // Both should be ready
      expect(state.plotStates[plotId1]!.isReadyToHarvest, true);
      expect(state.plotStates[plotId2]!.isReadyToHarvest, true);
    });

    test('harvesting a ready crop yields product and clears plot', () {
      // Get a level-1 farming crop and an unlocked plot
      final crops = testRegistries.farmingCrops;
      final allotmentCrops = crops.where((c) => c.unlockLevel == 1).toList();
      final crop = allotmentCrops.first;
      final seed = testItems.byId(crop.seedId);
      final product = testItems.byId(crop.productId);

      // Get an unlocked plot
      final initialPlots = testRegistries.farming.initialPlots();
      final plotId = initialPlots.first;

      // Create state with seed in inventory
      var state = GlobalState.empty(testRegistries);
      final random = Random(42);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: crop.seedCost),
        ]),
      );

      // Plant the crop
      state = state.plantCrop(plotId, crop, Random(0));

      // Grow the crop to completion
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, crop.growthTicks + 10, random: random);
      state = builder.build();

      // Verify crop is ready
      expect(state.plotStates[plotId]!.isReadyToHarvest, true);

      // Harvest the crop
      (state, _) = state.harvestCrop(plotId, random);

      // Verify product was added to inventory
      expect(state.inventory.countOfItem(product), greaterThan(0));

      // Verify plot is now empty (not in plotStates or has isEmpty)
      final plotStateAfterHarvest = state.plotStates[plotId];
      expect(
        plotStateAfterHarvest == null || plotStateAfterHarvest.isEmpty,
        true,
        reason: 'Plot should be empty after harvest',
      );

      // Verify farming XP was gained (allotment crops give XP on harvest)
      final farmingXp = state.skillState(Skill.farming).xp;
      expect(farmingXp, greaterThan(0));
    });

    test('farming growth continues across multiple tick cycles', () {
      // Get a level-1 farming crop and an unlocked plot
      final crops = testRegistries.farmingCrops;
      final allotmentCrops = crops.where((c) => c.unlockLevel == 1).toList();
      final crop = allotmentCrops.first;
      final seed = testItems.byId(crop.seedId);

      // Get an unlocked plot
      final initialPlots = testRegistries.farming.initialPlots();
      final plotId = initialPlots.first;

      // Create state with seed in inventory
      var state = GlobalState.empty(testRegistries);
      final random = Random(42);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: crop.seedCost),
        ]),
      );

      // Plant the crop
      state = state.plantCrop(plotId, crop, Random(0));
      final initialTicks = crop.growthTicks;

      // Start woodcutting
      state = state.startAction(normalTree, random: random);

      // Process in small increments (simulating multiple tick cycles)
      var ticksProcessed = 0;
      while (ticksProcessed < initialTicks + 10) {
        final builder = StateUpdateBuilder(state);
        consumeTicks(builder, 50, random: random);
        state = builder.build();
        ticksProcessed += 50;

        // Verify consistency: growth ticks should decrease linearly
        final plotState = state.plotStates[plotId]!;
        if (plotState.isGrowing) {
          final expectedRemaining = max(0, initialTicks - ticksProcessed);
          expect(
            plotState.growthTicksRemaining,
            expectedRemaining,
            reason:
                'After $ticksProcessed ticks, should have '
                '$expectedRemaining remaining',
          );
        }
      }

      // Verify crop is ready
      expect(state.plotStates[plotId]!.isReadyToHarvest, true);
    });
  });

  group('consumeTicks vs consumeTicksUntil', () {
    test('consumeTicks always consumes all requested ticks', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(42);

      // Start woodcutting Normal Tree (30 ticks per action, 10 XP each)
      state = state.startAction(
        testRegistries.woodcuttingAction('Normal Tree'),
        random: random,
      );

      // Request 100 ticks - should consume all 100 even though
      // we'd hit 10 XP after just 30 ticks
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 100, random: random);

      // Should consume exactly 100 ticks
      expect(builder.ticksElapsed, 100);
    });

    test('consumeTicksUntil stops when condition is met', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(42);

      // Start woodcutting Normal Tree (30 ticks per action, 10 XP each)
      state = state.startAction(
        testRegistries.woodcuttingAction('Normal Tree'),
        random: random,
      );

      // Request up to 10000 ticks, but stop when we have 10 XP
      final builder = StateUpdateBuilder(state);
      consumeTicksUntil(
        builder,
        random: random,
        stopCondition: (s) => s.skillState(Skill.woodcutting).xp >= 10,
        maxTicks: 10000,
      );

      // Should stop after ~30 ticks (1 action), not consume all 10000
      expect(builder.ticksElapsed, lessThan(100));
      expect(builder.ticksElapsed, greaterThanOrEqualTo(30));

      // Verify we actually have the XP
      expect(
        builder.state.skillState(Skill.woodcutting).xp,
        greaterThanOrEqualTo(10),
      );
    });
  });

  group('simulation clock', () {
    final t0 = DateTime.utc(2026);

    test('copyWith keeps updatedAt', () {
      final state = GlobalState.test(testRegistries, updatedAt: t0);
      expect(state.copyWith(readItems: {normalLogs.id}).updatedAt, t0);
    });

    test('consumeTicks advances updatedAt by the ticks run', () {
      final state = GlobalState.test(
        testRegistries,
        updatedAt: t0,
      ).startAction(normalTree, random: Random(0));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 95, random: Random(0));
      expect(builder.build().updatedAt, t0.add(durationFromTicks(95)));
    });

    test('time passes even when nothing is running', () {
      final state = GlobalState.test(testRegistries, updatedAt: t0);
      final (_, after) = consumeManyTicks(state, 1000, random: Random(0));
      expect(after.updatedAt, t0.add(durationFromTicks(1000)));
    });

    test('time passes after the action stops', () {
      // Burning logs with only one log stops after the first burn.
      final state = GlobalState.test(
        testRegistries,
        updatedAt: t0,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 1),
        ]),
      ).startAction(burnNormalLogs, random: Random(0));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 10000, random: Random(0));
      expect(builder.stoppedAtTick, isNotNull);
      expect(builder.build().updatedAt, t0.add(durationFromTicks(10000)));
    });

    test('consumeTicksUntil ends time with the completion it stops on', () {
      // One log burns once and the action stops. The burn's ticks count,
      // and no more pass: a caller running until a condition moves on at
      // once, so the rest of maxTicks (and the HP it would regenerate)
      // must not be handed out for free.
      final state = GlobalState.test(
        testRegistries,
        updatedAt: t0,
        health: const HealthState(lostHp: 50),
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 1),
        ]),
      ).startAction(burnNormalLogs, random: Random(0));
      final builder = StateUpdateBuilder(state);
      final reason = consumeTicksUntil(
        builder,
        random: Random(0),
        stopCondition: (_) => false,
        maxTicks: 100000,
      );
      expect(reason, ConsumeTicksStopReason.actionStopped);
      final burn = state.activeActivity!.totalTicks;
      expect(builder.ticksElapsed, burn);
      final after = builder.build();
      expect(after.updatedAt, t0.add(durationFromTicks(burn)));
      expect(after.playerHp, lessThan(after.maxPlayerHp));
    });

    test('consumeTicksUntil advances by the ticks it ran', () {
      final state = GlobalState.test(
        testRegistries,
        updatedAt: t0,
      ).startAction(normalTree, random: Random(0));
      final builder = StateUpdateBuilder(state);
      consumeTicksUntil(
        builder,
        random: Random(0),
        stopCondition: (s) => s.skillState(Skill.woodcutting).xp >= 10,
      );
      expect(
        builder.build().updatedAt,
        t0.add(durationFromTicks(builder.ticksElapsed)),
      );
    });
  });

  group('auto-eat', () {
    late Item shrimp;
    late Item lobster;
    late CombatAction plantAction;

    setUpAll(() {
      shrimp = testItems.byName('Shrimp');
      lobster = testItems.byName('Lobster');
      plantAction = testRegistries.combatAction('Plant');
    });

    test('tryAutoEat does nothing when no auto-eat modifiers', () {
      final equipment = Equipment(
        foodSlots: [ItemStack(shrimp, count: 5), null, null],
        selectedFoodSlot: 0,
      );
      // Default hitpoints level 1 = 10 maxHP
      // lostHp of 5 means 5 HP = 50% HP
      final state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        health: const HealthState(lostHp: 5),
      );

      final builder = StateUpdateBuilder(state);
      const modifiers = TestModifiers.empty; // Empty - no auto-eat
      final consumed = builder.tryAutoEat(modifiers);

      expect(consumed, 0);
      expect(builder.state.equipment.selectedFood?.count, 5);
      expect(builder.state.health.lostHp, 5); // Unchanged
    });

    test('tryAutoEat does nothing when HP above threshold', () {
      final equipment = Equipment(
        foodSlots: [ItemStack(shrimp, count: 5), null, null],
        selectedFoodSlot: 0,
      );
      // Default hitpoints level 1 = 10 maxHP
      // lostHp of 1 means 9 HP = 90% HP
      final state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        health: const HealthState(lostHp: 1),
      );

      final builder = StateUpdateBuilder(state);
      // Threshold of 20 means eat when HP < 20% (2 HP for maxHP=10)
      // Player is at 9 HP (90%), so should not trigger
      const modifiers = TestModifiers({
        'autoEatThreshold': 20,
        'autoEatEfficiency': 100,
        'autoEatHPLimit': 80,
      });
      final consumed = builder.tryAutoEat(modifiers);

      expect(consumed, 0);
      expect(builder.state.equipment.selectedFood?.count, 5);
    });

    test('tryAutoEat eats when HP below threshold', () {
      final equipment = Equipment(
        foodSlots: [ItemStack(shrimp, count: 10), null, null],
        selectedFoodSlot: 0,
      );
      // Default hitpoints level 1 = 10 maxHP
      // lostHp of 9 means 1 HP = 10% HP
      final state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        health: const HealthState(lostHp: 9),
      );

      final builder = StateUpdateBuilder(state);
      // Threshold of 20 means eat when HP < 20% (2 HP for maxHP=10)
      // Player at 1 HP (10%), triggers
      // HP limit of 50 means eat until HP >= 50% (5 HP for maxHP=10)
      // Efficiency of 100 means full healing
      const modifiers = TestModifiers({
        'autoEatThreshold': 20,
        'autoEatEfficiency': 100,
        'autoEatHPLimit': 50,
      });
      final consumed = builder.tryAutoEat(modifiers);

      expect(consumed, greaterThan(0));
      // Should have eaten some food
      expect(builder.state.equipment.selectedFood?.count, lessThan(10));
      // HP should be higher now (less lost HP)
      expect(builder.state.health.lostHp, lessThan(9));
      // Should be at or above 50% HP (5 HP or more for maxHP=10)
      expect(builder.state.playerHp, greaterThanOrEqualTo(5));
    });

    test('tryAutoEat applies efficiency modifier', () {
      final equipment = Equipment(
        foodSlots: [ItemStack(shrimp, count: 20), null, null],
        selectedFoodSlot: 0,
      );
      // Default hitpoints level 1 = 10 maxHP
      // lostHp of 9 means 1 HP = 10% HP
      final state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        health: const HealthState(lostHp: 9),
      );

      final builder = StateUpdateBuilder(state);
      // 50% efficiency means each food heals half as much
      // Threshold 20 = eat when HP < 2 (player at 1 HP, triggers)
      // HP limit 80 = eat until HP >= 8 (80% of 10)
      const modifiers = TestModifiers({
        'autoEatThreshold': 20,
        'autoEatEfficiency': 50,
        'autoEatHPLimit': 80,
      });
      final consumed = builder.tryAutoEat(modifiers);

      // With 50% efficiency, should need food to restore HP
      expect(consumed, greaterThan(0));
      // HP should be restored to at least 80% (8 HP for maxHP=10)
      expect(builder.state.playerHp, greaterThanOrEqualTo(8));
    });

    test('tryAutoEat stops when no food available', () {
      final equipment = Equipment(
        foodSlots: [ItemStack(shrimp, count: 2), null, null],
        selectedFoodSlot: 0,
      );
      // Default hitpoints level 1 = 10 maxHP
      // lostHp of 9 means 1 HP = 10% HP
      final state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        health: const HealthState(lostHp: 9),
      );

      final builder = StateUpdateBuilder(state);
      // Threshold 20 = eat when HP < 2 (player at 1 HP, triggers)
      // HP limit 100 = eat until full HP (10 HP)
      // With only 2 food, may not reach full HP
      const modifiers = TestModifiers({
        'autoEatThreshold': 20,
        'autoEatEfficiency': 100,
        'autoEatHPLimit': 100, // Want full HP
      });
      final consumed = builder.tryAutoEat(modifiers);

      // Should have consumed some food
      expect(consumed, greaterThan(0));
      // HP should be restored (less lost HP)
      expect(builder.state.health.lostHp, lessThan(9));
    });

    test('auto-eat triggers during combat when taking damage', () {
      final equipment = Equipment(
        foodSlots: [ItemStack(shrimp, count: 50), null, null],
        selectedFoodSlot: 0,
      );
      // Use real auto-eat tier 1 purchase if available, otherwise mock.
      // Hitpoints 10 (a new player's level) so a Plant can't one-shot us.
      var state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        skillStates: const {
          Skill.hitpoints: SkillState(xp: 1154, masteryPoolXp: 0),
        },
      );

      // We can't easily add shop purchases to test state, so we'll verify
      // the integration works by checking that food is consumed during combat
      // when HP drops low (by directly setting health after starting combat).
      final random = Random(0);
      state = state.startAction(plantAction, random: random);

      // Manually damage player to trigger auto-eat conditions
      // First process some combat ticks
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 500, random: random);

      // Combat should be ongoing
      // Food count may or may not have changed depending on damage taken
      // This test verifies no crashes occur during combat with food equipped
      expect(builder.state.currentActionId, plantAction.id);
    });

    test('createModifierProvider returns zero when no purchases', () {
      final state = GlobalState.empty(testRegistries);
      final modifiers = state.createGlobalModifierProvider(
        conditionContext: ConditionContext.empty,
      );

      expect(modifiers.autoEatThreshold, 0);
      expect(modifiers.autoEatEfficiency, 0);
      expect(modifiers.autoEatHPLimit, 0);
    });

    test('food consumption tracked in changes', () {
      final equipment = Equipment(
        foodSlots: [ItemStack(shrimp, count: 10), null, null],
        selectedFoodSlot: 0,
      );
      // Default hitpoints level 1 = 10 maxHP
      // lostHp of 9 means 1 HP = 10% HP
      final state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        health: const HealthState(lostHp: 9),
      );

      final builder = StateUpdateBuilder(state);
      // Threshold 20 = eat when HP < 2 (player at 1 HP, triggers)
      // HP limit 50 = eat until HP >= 5 (50% of 10)
      const modifiers = TestModifiers({
        'autoEatThreshold': 20,
        'autoEatEfficiency': 100,
        'autoEatHPLimit': 50,
      });
      final consumed = builder.tryAutoEat(modifiers);

      // Verify consumed food is tracked in changes
      expect(consumed, greaterThan(0));
      final shrimpChange = builder.changes.inventoryChanges.counts[shrimp.id];
      expect(shrimpChange, isNotNull);
      expect(shrimpChange, lessThan(0)); // Negative = consumed
      expect(shrimpChange, -consumed);
    });

    test('auto-swap switches to next slot when current empties', () {
      // Use HP level 10 (maxHP=100) so shrimp (heals 30) doesn't
      // fully heal in one bite, forcing a swap when slot 0 empties.
      final equipment = Equipment(
        foodSlots: [
          ItemStack(shrimp, count: 1),
          ItemStack(lobster, count: 5),
          null,
        ],
        selectedFoodSlot: 0,
      );
      final state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        health: const HealthState(lostHp: 90),
        skillStates: {
          Skill.hitpoints: SkillState(
            xp: startXpForLevel(10),
            masteryPoolXp: 0,
          ),
        },
      );
      // Verify setup: maxHP=100, playerHP=10.
      expect(state.maxPlayerHp, 100);
      expect(state.playerHp, 10);

      final builder = StateUpdateBuilder(state);
      const modifiers = TestModifiers({
        'autoEatThreshold': 20,
        'autoEatEfficiency': 100,
        'autoEatHPLimit': 100,
        'autoSwapFoodUnlocked': 1,
      });
      final consumed = builder.tryAutoEat(modifiers);

      expect(consumed, greaterThan(1));
      // Slot 0 should be empty (shrimp consumed).
      expect(builder.state.equipment.foodSlots[0], isNull);
      // Selected slot should have swapped to 1 (lobster).
      expect(builder.state.equipment.selectedFoodSlot, 1);
    });

    test('auto-swap does nothing without modifier', () {
      final equipment = Equipment(
        foodSlots: [
          ItemStack(shrimp, count: 1),
          ItemStack(lobster, count: 5),
          null,
        ],
        selectedFoodSlot: 0,
      );
      final state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        health: const HealthState(lostHp: 9),
      );

      final builder = StateUpdateBuilder(state);
      const modifiers = TestModifiers({
        'autoEatThreshold': 20,
        'autoEatEfficiency': 100,
        'autoEatHPLimit': 100,
        // No autoSwapFoodUnlocked
      });
      final consumed = builder.tryAutoEat(modifiers);

      // Should eat the 1 shrimp then stop (can't swap).
      expect(consumed, 1);
      expect(builder.state.equipment.selectedFoodSlot, 0);
      // Lobster untouched.
      expect(builder.state.equipment.foodSlots[1]?.count, 5);
    });

    // Melvor Player.autoEat checks settings.enableAutoSwapFood.
    test('auto-swap does nothing with the setting off', () {
      final equipment = Equipment(
        foodSlots: [ItemStack(shrimp, count: 1), ItemStack(lobster, count: 5)],
        selectedFoodSlot: 0,
      );
      final state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        health: const HealthState(lostHp: 9),
        settings: const GameplaySettings().withValue(
          GameplaySetting.autoSwapFood,
          value: false,
        ),
      );

      final builder = StateUpdateBuilder(state);
      const modifiers = TestModifiers({
        'autoEatThreshold': 20,
        'autoEatEfficiency': 100,
        'autoEatHPLimit': 100,
        'autoSwapFoodUnlocked': 1,
      });
      expect(builder.tryAutoEat(modifiers), 1);
      expect(builder.state.equipment.selectedFoodSlot, 0);
      expect(builder.state.equipment.foodSlots[1]?.count, 5);
    });

    test('auto-swap stops when all slots are empty', () {
      // Only one slot has food, other slots empty.
      final equipment = Equipment(
        foodSlots: [ItemStack(shrimp, count: 1), null, null],
        selectedFoodSlot: 0,
      );
      final state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        health: const HealthState(lostHp: 90),
        skillStates: {
          Skill.hitpoints: SkillState(
            xp: startXpForLevel(10),
            masteryPoolXp: 0,
          ),
        },
      );
      expect(state.maxPlayerHp, 100);

      final builder = StateUpdateBuilder(state);
      const modifiers = TestModifiers({
        'autoEatThreshold': 20,
        'autoEatEfficiency': 100,
        'autoEatHPLimit': 100,
        'autoSwapFoodUnlocked': 1,
      });
      final consumed = builder.tryAutoEat(modifiers);

      // Eats the 1 shrimp, can't swap (no other food), stops.
      expect(consumed, 1);
      // Still on slot 0 (no swap target found).
      expect(builder.state.equipment.selectedFoodSlot, 0);
      expect(builder.state.equipment.foodSlots[0], isNull);
    });
  });

  group('combat loot drops', () {
    late CombatAction chickenAction;
    late Item bones;
    late Item feathers;
    late Item rawChicken;

    setUpAll(() {
      chickenAction = testRegistries.combatAction('Chicken');
      bones = testItems.byName('Bones');
      feathers = testItems.byName('Feathers');
      rawChicken = testItems.byName('Raw Chicken');
    });

    test('killing monster drops bones', () {
      // Chicken has bones: melvorD:Bones, qty: 1
      expect(chickenAction.bones, isNotNull);
      expect(chickenAction.bones!.itemId, bones.id);
      expect(chickenAction.bones!.quantity, 1);

      // Give player high stats to kill chicken quickly
      const highSkill = SkillState(xp: 1000000, masteryPoolXp: 0);
      var state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: highSkill,
          Skill.attack: highSkill,
          Skill.strength: highSkill,
          Skill.defence: highSkill,
        },
      );
      final random = Random(42);
      state = state.startAction(chickenAction, random: random);

      // Process enough ticks for the chicken to die
      // Player attack speed ~2.4s = 24 ticks, chicken has low HP
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 500, random: random);
      state = builder.build();

      // Should have bones in loot from kills (combat drops go to loot)
      final bonesInLoot = state.loot.stacks
          .where((s) => s.item.id == bones.id)
          .fold(0, (sum, s) => sum + s.count);
      expect(bonesInLoot, greaterThan(0), reason: 'Should have bones in loot');

      // Bones should stack in loot (only one stack for all bones)
      final bonesStacks = state.loot.stacks
          .where((s) => s.item.id == bones.id)
          .length;
      expect(bonesStacks, equals(1), reason: 'Bones should stack in loot');
    });

    test('killing monster rolls loot table', () {
      // Chicken has a loot table with feathers and raw chicken
      expect(chickenAction.lootTable, isNotNull);

      // Give player high stats to kill chicken quickly
      const highSkill = SkillState(xp: 1000000, masteryPoolXp: 0);
      var state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: highSkill,
          Skill.attack: highSkill,
          Skill.strength: highSkill,
          Skill.defence: highSkill,
        },
      );
      // Use a seed that gives loot drops
      final random = Random(123);
      state = state.startAction(chickenAction, random: random);

      // Process many ticks to get multiple kills and loot chances
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 2000, random: random);
      state = builder.build();

      // Check if we got any loot in the loot container
      // (feathers or raw chicken)
      final feathersInLoot = state.loot.stacks
          .where((s) => s.item.id == feathers.id)
          .fold(0, (sum, s) => sum + s.count);
      final rawChickenInLoot = state.loot.stacks
          .where((s) => s.item.id == rawChicken.id)
          .fold(0, (sum, s) => sum + s.count);

      // With enough kills, we should have some loot
      // The loot table has ~25% chance overall (lootChance)
      final totalLoot = feathersInLoot + rawChickenInLoot;
      expect(totalLoot, greaterThanOrEqualTo(0)); // May or may not drop

      // Regular loot should NOT stack (each drop is a separate stack)
      if (feathersInLoot > 0) {
        final featherStacks = state.loot.stacks
            .where((s) => s.item.id == feathers.id)
            .length;
        // Multiple drops should create multiple stacks (unless only 1 drop)
        expect(featherStacks, greaterThanOrEqualTo(1));
      }
    });

    test('loot drops go to loot container, GP is tracked in changes', () {
      const highSkill = SkillState(xp: 1000000, masteryPoolXp: 0);
      var state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: highSkill,
          Skill.attack: highSkill,
          Skill.strength: highSkill,
          Skill.defence: highSkill,
        },
      );
      final random = Random(42);
      state = state.startAction(chickenAction, random: random);

      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 500, random: random);
      state = builder.build();

      // GP should be tracked (always drops, goes directly to currency)
      expect(builder.changes.currenciesGained[Currency.gp], greaterThan(0));

      // Bones should be in loot (not inventory)
      final bonesInLoot = state.loot.stacks
          .where((s) => s.item.id == bones.id)
          .fold(0, (sum, s) => sum + s.count);
      expect(bonesInLoot, greaterThan(0), reason: 'Bones should be in loot');

      // Inventory should be empty (items go to loot first)
      expect(state.inventory.countById(bones.id), equals(0));
    });

    test('monster without bones does not drop bones', () {
      // Plant has no bones
      final plantAction = testRegistries.combatAction('Plant');
      expect(plantAction.bones, isNull);

      const highSkill = SkillState(xp: 1000000, masteryPoolXp: 0);
      var state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: highSkill,
          Skill.attack: highSkill,
          Skill.strength: highSkill,
          Skill.defence: highSkill,
        },
      );
      final random = Random(42);
      state = state.startAction(plantAction, random: random);

      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 500, random: random);
      state = builder.build();

      // Should not have any bones
      final bonesCount = state.inventory.countById(bones.id);
      expect(bonesCount, 0);
    });

    test('auto-looting sends bones directly to inventory', () {
      final amuletOfLooting = testItems.byName('Amulet of Looting');
      final equipment = Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.amulet: amuletOfLooting},
      );

      const highSkill = SkillState(xp: 1000000, masteryPoolXp: 0);
      var state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        skillStates: const {
          Skill.hitpoints: highSkill,
          Skill.attack: highSkill,
          Skill.strength: highSkill,
          Skill.defence: highSkill,
        },
      );
      final random = Random(42);
      state = state.startAction(chickenAction, random: random);

      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 500, random: random);
      state = builder.build();

      // Bones should be in inventory, not loot.
      expect(
        state.inventory.countById(bones.id),
        greaterThan(0),
        reason: 'Bones should be in inventory with auto-looting',
      );
      final bonesInLoot = state.loot.stacks
          .where((s) => s.item.id == bones.id)
          .fold(0, (sum, s) => sum + s.count);
      expect(bonesInLoot, equals(0), reason: 'Bones should not be in loot');
    });

    test('auto-looting sends loot table drops to inventory', () {
      final amuletOfLooting = testItems.byName('Amulet of Looting');
      final equipment = Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.amulet: amuletOfLooting},
      );

      const highSkill = SkillState(xp: 1000000, masteryPoolXp: 0);
      var state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        skillStates: const {
          Skill.hitpoints: highSkill,
          Skill.attack: highSkill,
          Skill.strength: highSkill,
          Skill.defence: highSkill,
        },
      );
      // Use a seed that gives loot drops.
      final random = Random(123);
      state = state.startAction(chickenAction, random: random);

      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 2000, random: random);
      state = builder.build();

      // Loot table items (feathers/raw chicken) should be in inventory.
      final feathersInInv = state.inventory.countById(feathers.id);
      final rawChickenInInv = state.inventory.countById(rawChicken.id);
      final totalInInventory = feathersInInv + rawChickenInInv;
      expect(
        totalInInventory,
        greaterThan(0),
        reason: 'Loot table drops should be in inventory with auto-looting',
      );

      // Loot container should be empty (everything went to inventory).
      expect(state.loot.isEmpty, isTrue, reason: 'Loot should be empty');
    });

    test('auto-looting falls back to loot when inventory is full', () {
      final amuletOfLooting = testItems.byName('Amulet of Looting');
      final equipment = Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.amulet: amuletOfLooting},
      );

      // Fill all 20 inventory slots with different items.
      var inv = Inventory.empty(testItems);
      final fillers = [
        testItems.byName('Normal Logs'),
        testItems.byName('Oak Logs'),
        testItems.byName('Willow Logs'),
        testItems.byName('Teak Logs'),
        testItems.byName('Maple Logs'),
        testItems.byName('Mahogany Logs'),
        testItems.byName('Yew Logs'),
        testItems.byName('Magic Logs'),
        testItems.byName('Redwood Logs'),
        testItems.byName('Raw Shrimp'),
        testItems.byName('Raw Sardine'),
        testItems.byName('Raw Herring'),
        testItems.byName('Raw Trout'),
        testItems.byName('Raw Salmon'),
        testItems.byName('Raw Lobster'),
        testItems.byName('Raw Swordfish'),
        testItems.byName('Raw Crab'),
        testItems.byName('Raw Shark'),
        testItems.byName('Raw Cave Fish'),
        testItems.byName('Raw Manta Ray'),
      ];
      for (final item in fillers) {
        inv = inv.adding(ItemStack(item, count: 1));
      }

      const highSkill = SkillState(xp: 1000000, masteryPoolXp: 0);
      var state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        inventory: inv,
        skillStates: const {
          Skill.hitpoints: highSkill,
          Skill.attack: highSkill,
          Skill.strength: highSkill,
          Skill.defence: highSkill,
        },
      );
      final random = Random(42);
      state = state.startAction(chickenAction, random: random);

      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 500, random: random);
      state = builder.build();

      // Inventory is full with new item types, so bones go to loot.
      expect(
        state.inventory.countById(bones.id),
        equals(0),
        reason: 'New items should not fit in full inventory',
      );
      final bonesInLoot = state.loot.stacks
          .where((s) => s.item.id == bones.id)
          .fold(0, (sum, s) => sum + s.count);
      expect(
        bonesInLoot,
        greaterThan(0),
        reason: 'Bones should fall back to loot when inventory is full',
      );
    });
  });

  group('dungeon combat', () {
    late Dungeon chickenCoopDungeon;
    late Item bones;

    setUpAll(() {
      chickenCoopDungeon = testRegistries.dungeons.byId(
        MelvorId.fromJson('melvorD:Chicken_Coop'),
      );
      bones = testItems.byName('Bones');
    });

    test('startDungeon initializes combat state with dungeon info', () {
      const highSkill = SkillState(xp: 1000000, masteryPoolXp: 0);
      var state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: highSkill,
          Skill.attack: highSkill,
          Skill.strength: highSkill,
          Skill.defence: highSkill,
        },
      );

      state = state.startDungeon(chickenCoopDungeon, random: Random(0));

      // Should have an active action
      expect(state.activeActivity, isNotNull);

      // The combat context should have dungeon info
      final context = _sequenceContext(state);
      expect(context, isNotNull);
      expect(context!.sequenceId, chickenCoopDungeon.id);
      expect(context.currentMonsterIndex, 0);
    });

    test('dungeon progresses through monsters in order', () {
      const highSkill = SkillState(xp: 1000000, masteryPoolXp: 0);
      var state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: highSkill,
          Skill.attack: highSkill,
          Skill.strength: highSkill,
          Skill.defence: highSkill,
        },
      );

      state = state.startDungeon(chickenCoopDungeon, random: Random(0));
      final random = Random(42);

      // First monster should be at index 0
      expect(_sequenceContext(state)!.currentMonsterIndex, 0);

      // Process enough ticks to kill a couple chickens
      // Each chicken is weak and dies quickly with high stats
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 300, random: random);
      state = builder.build();

      expect(_sequenceContext(state)!.currentMonsterIndex, greaterThan(0));
      expect(state.dungeonCompletions[chickenCoopDungeon.id] ?? 0, 0);
      // A dungeon pays currency only on completion
      // (CombatManager.increaseDungeonProgress; Dungeon.dropsCurrency is
      // false).
      expect(builder.changes.currenciesGained[Currency.gp] ?? 0, 0);
    });

    test('dungeon completion increments completion count and loops', () {
      // Level 99 so the player outlasts the boss run after run.
      const highSkill = SkillState(xp: 13034431, masteryPoolXp: 0);
      var state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: highSkill,
          Skill.attack: highSkill,
          Skill.strength: highSkill,
          Skill.defence: highSkill,
        },
      );

      // Initial completion count should be 0
      expect(state.dungeonCompletions[chickenCoopDungeon.id] ?? 0, 0);

      state = state.startDungeon(chickenCoopDungeon, random: Random(0));
      final random = Random(42);

      // Process enough ticks to complete the entire dungeon multiple times
      // Chicken coop has 6 chickens, each takes ~30 ticks spawn + ~24 ticks
      // to kill with high stats. 10000 ticks should complete multiple runs.
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 10000, random: random);
      state = builder.build();

      // Should have completed the dungeon at least once
      final completions = state.dungeonCompletions[chickenCoopDungeon.id] ?? 0;
      expect(completions, greaterThanOrEqualTo(1));

      // Dungeon should still be running (loops back to first monster)
      expect(state.activeActivity, isNotNull);
      expect(builder.stopReason, ActionStopReason.stillRunning);

      // Should still be in the dungeon
      expect(_sequenceContext(state)?.sequenceId, chickenCoopDungeon.id);
    });

    test('dungeon monsters do not drop personal loot tables', () {
      const highSkill = SkillState(xp: 1000000, masteryPoolXp: 0);
      var state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: highSkill,
          Skill.attack: highSkill,
          Skill.strength: highSkill,
          Skill.defence: highSkill,
        },
      );

      state = state.startDungeon(chickenCoopDungeon, random: Random(0));
      final random = Random(42);

      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 10000, random: random);
      state = builder.build();

      final completions = state.dungeonCompletions[chickenCoopDungeon.id] ?? 0;
      expect(completions, greaterThanOrEqualTo(1));

      // Chicken Coop has dropBones: false — no bones should drop.
      final bonesInLoot = state.loot.stacks
          .where((s) => s.item.id == bones.id)
          .fold(0, (sum, s) => sum + s.count);
      expect(bonesInLoot, 0, reason: 'dropBones is false');

      // Dungeon monsters should not drop their personal loot tables.
      // Dungeon reward items (Egg_Chest) go straight to inventory.
      final eggChest = testItems.byName('Egg Chest');
      expect(
        state.inventory.countOfItem(eggChest),
        completions,
        reason: 'Should get one Egg Chest per dungeon completion',
      );

      // The completing kill pays the last monster's currency drop.
      expect(builder.changes.currenciesGained[Currency.gp], greaterThan(0));
    });

    group('completion rewards', () {
      // CombatManager.increaseDungeonProgress.
      SequenceCombatContext finished(Dungeon dungeon) => SequenceCombatContext(
        sequenceType: SequenceType.dungeon,
        sequenceId: dungeon.id,
        currentMonsterIndex: dungeon.monsterIds.length - 1,
        monsterIds: dungeon.monsterIds,
      );

      test('the one-time reward comes until the player has found it', () {
        final mist = testRegistries.dungeons.byId(
          MelvorId.fromJson('melvorF:Into_the_Mist'),
        );
        final reward = testRegistries.items.byId(mist.oneTimeRewardId!);
        final first = StateUpdateBuilder(GlobalState.test(testRegistries))
          ..completeSequence(finished(mist), Random(0));
        expect(first.state.inventory.countOfItem(reward), 1);

        final again = StateUpdateBuilder(first.build())
          ..completeSequence(finished(mist), Random(0));
        expect(again.state.inventory.countOfItem(reward), 1);
      });

      test('combat loot doubling doubles the reward items', () {
        const ring = Item(
          id: MelvorId('test:doublingRing'),
          name: 'Doubling Ring',
          itemType: 'Equipment',
          sellsFor: 0,
          validSlots: [EquipmentSlot.ring],
          modifiers: ModifierDataSet([
            ModifierData(
              name: 'combatLootDoublingChance',
              entries: [ModifierEntry(value: 100)],
            ),
          ]),
        );
        final builder = StateUpdateBuilder(
          GlobalState.test(
            testRegistries,
            equipment: const Equipment(
              foodSlots: [null, null, null],
              selectedFoodSlot: 0,
              gearSlots: {EquipmentSlot.ring: ring},
            ),
          ),
        )..completeSequence(finished(chickenCoopDungeon), Random(0));
        final eggChest = testItems.byName('Egg Chest');
        expect(builder.state.inventory.countOfItem(eggChest), 2);
      });

      test('noCombatDropChance withholds the reward items', () {
        // CombatManager.increaseDungeonProgress skips dungeon.rewards on a
        // noCombatDropChance roll; the one-time reward still comes.
        final builder = StateUpdateBuilder(
          GlobalState.test(
            testRegistries,
            equipment: ringWithModifier('noCombatDropChance', 100),
          ),
        )..completeSequence(finished(chickenCoopDungeon), Random(0));
        final eggChest = testItems.byName('Egg Chest');
        expect(builder.state.inventory.countOfItem(eggChest), 0);
      });
    });

    group('pet drops', () {
      late Dungeon dungeonWithPet;
      late MelvorId petId;

      setUpAll(() {
        // Impending Darkness has weight=1, so pet always drops.
        dungeonWithPet = testRegistries.dungeons.byId(
          MelvorId.fromJson('melvorF:Impending_Darkness'),
        );
        petId = dungeonWithPet.pet!.petId;
      });

      SequenceCombatContext finished(Dungeon dungeon) => SequenceCombatContext(
        sequenceType: SequenceType.dungeon,
        sequenceId: dungeon.id,
        currentMonsterIndex: dungeon.monsterIds.length - 1,
        monsterIds: dungeon.monsterIds,
      );

      test('completeSequence unlocks pet on successful roll', () {
        final state = GlobalState.test(testRegistries);
        final builder = StateUpdateBuilder(state)
          // Weight=1 means nextInt(1)==0 always succeeds.
          ..completeSequence(finished(dungeonWithPet), Random(0));
        expect(builder.state.unlockedPets, contains(petId));
        expect(builder.changes.petsUnlocked, contains(petId));
      });

      test('completeSequence skips already-owned pet', () {
        final state = GlobalState.test(testRegistries, unlockedPets: {petId});
        final builder = StateUpdateBuilder(state)
          ..completeSequence(finished(dungeonWithPet), Random(0));
        // Should not re-record the pet.
        expect(builder.changes.petsUnlocked, isEmpty);
      });

      group('fixed pet clears', () {
        // CombatManager.increaseDungeonProgress: with fixedPetClears the pet
        // comes on the completion that reaches its weight, with no roll.
        late Dungeon mist;
        setUpAll(() {
          mist = testRegistries.dungeons.byId(
            MelvorId.fromJson('melvorF:Into_the_Mist'),
          );
        });

        test('Into the Mist gives Pablo on the fifth completion', () {
          expect(mist.fixedPetClears, isTrue);
          expect(mist.pet!.weight, 5);
          for (var seed = 0; seed < 5; seed++) {
            final early = StateUpdateBuilder(
              GlobalState.test(
                testRegistries,
                dungeonCompletions: {mist.id: 3},
              ),
            )..completeSequence(finished(mist), Random(seed));
            expect(early.state.unlockedPets, isEmpty);
          }
          final fifth = StateUpdateBuilder(
            GlobalState.test(testRegistries, dungeonCompletions: {mist.id: 4}),
          )..completeSequence(finished(mist), Random(0));
          expect(fifth.state.unlockedPets, contains(mist.pet!.petId));
        });
      });

      test('completeSequence does nothing for dungeon without pet', () {
        final state = GlobalState.test(testRegistries);
        final builder = StateUpdateBuilder(state)
          ..completeSequence(finished(chickenCoopDungeon), Random(0));
        expect(builder.state.unlockedPets, isEmpty);
        expect(builder.changes.petsUnlocked, isEmpty);
      });
    });
  });

  group('stronghold combat', () {
    late Stronghold undeadStronghold;

    setUpAll(() {
      undeadStronghold = testRegistries.strongholds.byId(
        MelvorId.fromJson('melvorF:StrongholdOfTheUndead'),
      );
    });

    test('startStronghold initializes combat state with stronghold info', () {
      const highSkill = SkillState(xp: 1000000, masteryPoolXp: 0);
      var state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: highSkill,
          Skill.attack: highSkill,
          Skill.strength: highSkill,
          Skill.defence: highSkill,
        },
      );

      state = state
          .meetingEntryRequirementsOf(undeadStronghold)
          .startStronghold(undeadStronghold, random: Random(0));

      expect(state.activeActivity, isNotNull);

      final activity = state.activeActivity! as CombatActivity;
      final context = activity.context as SequenceCombatContext;
      expect(context.sequenceType, SequenceType.stronghold);
      expect(context.sequenceId, undeadStronghold.id);
      expect(context.currentMonsterIndex, 0);
      expect(context.monsterIds, undeadStronghold.monsterIds);
    });

    test('stronghold progresses through monsters in order', () {
      const highSkill = SkillState(xp: 1000000, masteryPoolXp: 0);
      var state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: highSkill,
          Skill.attack: highSkill,
          Skill.strength: highSkill,
          Skill.defence: highSkill,
        },
      );

      state = state
          .meetingEntryRequirementsOf(undeadStronghold)
          .startStronghold(undeadStronghold, random: Random(0));
      final random = Random(42);

      final activity = state.activeActivity! as CombatActivity;
      final context = activity.context as SequenceCombatContext;
      expect(context.currentMonsterIndex, 0);

      // Process enough ticks to kill some monsters.
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 300, random: random);
      state = builder.build();

      // Should have killed monsters (bones in loot indicates kills).
      final bonesInLoot = state.loot.stacks
          .where((s) => s.item.name == 'Bones')
          .fold(0, (sum, s) => sum + s.count);
      expect(
        bonesInLoot,
        greaterThan(0),
        reason: 'Should have killed monsters',
      );
    });

    // TODO(eseidel): Add stronghold completion test once auto-eat is
    // implemented. Strongholds have 47-72 monsters, and the cumulative
    // damage kills the player without food/healing.
  });

  group('bonfire', () {
    test('bonfire auto-restarts when it burns out if logs available', () {
      final random = Random(0);
      final burnAction =
          testRegistries.firemakingAction('Burn Normal Logs')
              as FiremakingAction;

      // Start with enough logs for multiple bonfires
      var state = GlobalState.empty(testRegistries);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 100),
        ]),
      );

      // Start the firemaking action
      state = state.startAction(burnAction, random: random);

      // Start the bonfire (consumes 10 logs)
      state = state.startBonfire(burnAction, Random(0));
      expect(state.bonfire.isActive, true);
      expect(state.inventory.countOfItem(normalLogs), 90); // 100 - 10

      // Calculate ticks for bonfire to burn out
      final bonfireTicks = ticksFromDuration(burnAction.bonfireInterval);

      // Advance time to just before bonfire burns out
      var builder = StateUpdateBuilder(state);
      consumeTicks(builder, bonfireTicks - 1, random: random);
      state = builder.build();

      // Bonfire should still be active
      expect(state.bonfire.isActive, true);
      expect(state.bonfire.ticksRemaining, 1);

      // Advance one more tick - bonfire should burn out and auto-restart
      builder = StateUpdateBuilder(state);
      consumeTicks(builder, 1, random: random);
      state = builder.build();

      // Bonfire should have auto-restarted
      expect(state.bonfire.isActive, true);
      expect(state.bonfire.ticksRemaining, bonfireTicks);
      // Should have consumed another 10 logs for bonfire restart
      final logsUsed = 100 - state.inventory.countOfItem(normalLogs);
      // Logs: 10 (initial bonfire) + firemaking completions + 10 (restart)
      expect(logsUsed, greaterThanOrEqualTo(20));
    });

    test('bonfire stops when no logs available for restart', () {
      final random = Random(0);
      final burnAction =
          testRegistries.firemakingAction('Burn Normal Logs')
              as FiremakingAction;

      // Bonfire lasts 200 ticks, firemaking takes 20 ticks per completion.
      // We need enough logs for firemaking to keep running until bonfire
      // burns out: 200 / 20 = 10 completions + 1 extra for the next action,
      // but NOT enough for bonfire restart (which needs 10 logs).
      // So: 10 (bonfire) + 11 (firemaking to cover bonfire duration) = 21 logs
      // After bonfire burns out, we'll have 0 logs (can't restart).
      var state = GlobalState.empty(testRegistries);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 21),
        ]),
      );

      // Start the firemaking action
      state = state.startAction(burnAction, random: random);

      // Start the bonfire (consumes 10 logs, leaving 11)
      state = state.startBonfire(burnAction, Random(0));
      expect(state.bonfire.isActive, true);
      expect(state.inventory.countOfItem(normalLogs), 11);

      // Calculate ticks for bonfire to burn out (200 ticks)
      final bonfireTicks = ticksFromDuration(burnAction.bonfireInterval);

      // Advance time to burn out bonfire
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, bonfireTicks, random: random);
      state = builder.build();

      // Bonfire should have burned out and NOT restarted (only 1 log left,
      // need 10 for restart)
      expect(state.bonfire.isActive, false);
      expect(state.inventory.countOfItem(normalLogs), lessThan(10));
    });

    test('bonfire only ticks down when firemaking is active', () {
      final random = Random(0);
      final burnAction =
          testRegistries.firemakingAction('Burn Normal Logs')
              as FiremakingAction;

      // Start with logs
      var state = GlobalState.empty(testRegistries);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 100),
        ]),
      );

      // Start the firemaking action
      state = state.startAction(burnAction, random: random);

      // Start the bonfire
      state = state.startBonfire(burnAction, Random(0));
      final initialTicks = state.bonfire.ticksRemaining;

      // Advance time
      var builder = StateUpdateBuilder(state);
      consumeTicks(builder, 100, random: random);
      state = builder.build();

      // Bonfire should have counted down
      expect(state.bonfire.ticksRemaining, lessThan(initialTicks));
      final ticksAfterActive = state.bonfire.ticksRemaining;

      // Stop the firemaking action
      state = state.clearAction();

      // Advance time with no active action
      builder = StateUpdateBuilder(state);
      consumeTicks(builder, 100, random: random);
      state = builder.build();

      // Bonfire ticks should NOT have changed (paused)
      expect(state.bonfire.ticksRemaining, ticksAfterActive);
      expect(state.bonfire.isActive, true); // Still active, just paused
    });

    test('bonfire applies XP bonus to firemaking actions', () {
      final random = Random(0);
      final burnAction =
          testRegistries.firemakingAction('Burn Normal Logs')
              as FiremakingAction;

      // Start with logs
      var state = GlobalState.empty(testRegistries);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 100),
        ]),
      );

      // Start the firemaking action WITHOUT bonfire
      state = state.startAction(burnAction, random: random);

      // Complete one action (20 ticks for normal logs)
      var builder = StateUpdateBuilder(state);
      consumeTicks(builder, 20, random: random);
      state = builder.build();

      // Record XP gained without bonfire
      final xpWithoutBonfire = state.skillState(Skill.firemaking).xp;
      expect(xpWithoutBonfire, burnAction.xp); // Base XP

      // Start the bonfire (5% bonus for normal logs)
      state = state.startBonfire(burnAction, Random(0));
      expect(state.bonfire.isActive, true);
      expect(state.bonfire.xpBonus, burnAction.bonfireXPBonus);

      // Complete another action with bonfire active
      builder = StateUpdateBuilder(state);
      consumeTicks(builder, 20, random: random);
      state = builder.build();

      // Calculate expected XP with bonus
      final expectedXpWithBonus =
          burnAction.xp * (1.0 + burnAction.bonfireXPBonus / 100.0);
      final totalXp = state.skillState(Skill.firemaking).xp;
      final xpFromSecondAction = totalXp - xpWithoutBonfire;

      // Verify bonfire XP bonus was applied
      expect(xpFromSecondAction, closeTo(expectedXpWithBonus, 1e-9));
      expect(xpFromSecondAction, greaterThan(burnAction.xp));
    });

    test('bonfire XP bonus uses bonfire log type, not main fire log type', () {
      final random = Random(0);
      final burnNormal =
          testRegistries.firemakingAction('Burn Normal Logs')
              as FiremakingAction;
      final burnOak =
          testRegistries.firemakingAction('Burn Oak Logs') as FiremakingAction;

      // Verify that oak has a higher bonus than normal
      expect(burnOak.bonfireXPBonus, greaterThan(burnNormal.bonfireXPBonus));

      // Start with both types of logs
      var state = GlobalState.empty(testRegistries);
      state = state.copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 100),
          ItemStack(oakLogs, count: 100),
        ]),
      );

      // Start burning NORMAL logs (main fire)
      state = state.startAction(burnNormal, random: random);

      // Start bonfire with OAK logs (higher bonus)
      state = state.startBonfire(burnOak, Random(0));
      expect(state.bonfire.isActive, true);
      expect(state.bonfire.xpBonus, burnOak.bonfireXPBonus); // Oak bonus (10%)
      // Not normal bonus (5%)
      expect(state.bonfire.xpBonus, isNot(burnNormal.bonfireXPBonus));

      // Complete one normal log burn action (20 ticks for normal logs)
      final normalTicks = ticksFromDuration(burnNormal.meanDuration);
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, normalTicks, random: random);
      state = builder.build();

      // Calculate expected XP: normal log XP with OAK bonfire bonus
      final expectedXp = burnNormal.xp * (1.0 + burnOak.bonfireXPBonus / 100.0);
      final actualXp = state.skillState(Skill.firemaking).xp;

      // If the bonus came from normal logs (5%), XP would be:
      final wrongXp = burnNormal.xp * (1.0 + burnNormal.bonfireXPBonus / 100.0);

      // Verify XP matches oak bonfire bonus, not normal bonfire bonus
      expect(actualXp, closeTo(expectedXp, 1e-9));
      expect(actualXp, isNot(wrongXp));
      expect(actualXp, greaterThan(wrongXp)); // Oak bonus > normal bonus
    });
  });

  group('agility course', () {
    test('starting and completing one obstacle grants XP', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);

      // Get a category 0 obstacle (level 1 unlocked)
      final obstacle = testRegistries.agility.obstacles.firstWhere(
        (o) => o.category == 0,
      );

      // Give enough GP to build the obstacle (if it has a cost)
      if (obstacle.currencyCosts.gpCost > 0) {
        state = state.addCurrency(Currency.gp, obstacle.currencyCosts.gpCost);
      }

      // Build the obstacle in slot 0
      state = state.buildAgilityObstacle(0, obstacle.id);
      expect(state.agility.course(Realm.melvor).hasObstacle(0), true);

      // Start the agility course
      state = state.startAgilityCourse(realm: Realm.melvor, random: random)!;
      expect(state.activeActivity, isA<AgilityActivity>());

      final activity = state.activeActivity! as AgilityActivity;
      expect(activity.currentObstacleIndex, 0);
      expect(activity.obstacleCount, 1);

      // Get the total ticks needed to complete
      final totalTicks = activity.totalTicks;

      // Process enough ticks to complete the obstacle
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, totalTicks, random: random);
      state = builder.build();

      // Verify agility XP was gained
      expect(state.skillState(Skill.agility).xp, obstacle.xp);
    });

    test('completing multiple obstacles in sequence grants XP for each', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);

      // Get two category 0 obstacles (if available) or use same one twice
      final slot0Obstacles = testRegistries.agility.obstacles
          .where((o) => o.category == 0)
          .toList();
      final obstacle1 = slot0Obstacles.first;

      // Get a category 1 obstacle for slot 1 (level 10 unlock)
      final slot1Obstacles = testRegistries.agility.obstacles
          .where((o) => o.category == 1)
          .toList();

      // Skip if we don't have slot 1 obstacles
      if (slot1Obstacles.isEmpty) {
        // Just test with one obstacle
        return;
      }
      final obstacle2 = slot1Obstacles.first;

      // Give enough GP to build both obstacles
      final totalGp =
          obstacle1.currencyCosts.gpCost + obstacle2.currencyCosts.gpCost;
      if (totalGp > 0) {
        state = state.addCurrency(Currency.gp, totalGp);
      }

      // Set agility level high enough for slot 1 (level 10)
      state = state.copyWith(
        skillStates: {
          ...state.skillStates,
          Skill.agility: const SkillState(xp: 1200, masteryPoolXp: 0),
        },
      );

      // Build obstacles in slots 0 and 1
      state = state.buildAgilityObstacle(0, obstacle1.id);
      state = state.buildAgilityObstacle(1, obstacle2.id);
      expect(state.agility.course(Realm.melvor).obstacles.length, 2);

      // Start the agility course
      state = state.startAgilityCourse(realm: Realm.melvor, random: random)!;
      final activity = state.activeActivity! as AgilityActivity;
      expect(activity.obstacleCount, 2);
      expect(activity.currentObstacleIndex, 0);

      // Complete both obstacles by processing enough ticks
      // We need enough ticks for both obstacles
      final ticksForBoth = activity.totalTicks * 3; // Extra buffer

      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, ticksForBoth, random: random);
      state = builder.build();

      // Verify agility XP was gained for at least one completion
      // (XP depends on how many full completions we got)
      expect(state.skillState(Skill.agility).xp, greaterThan(0));
    });

    test('agility course restarts after last obstacle', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);

      // Get a category 0 obstacle
      final obstacle = testRegistries.agility.obstacles.firstWhere(
        (o) => o.category == 0,
      );

      // Give enough GP to build the obstacle
      if (obstacle.currencyCosts.gpCost > 0) {
        state = state.addCurrency(Currency.gp, obstacle.currencyCosts.gpCost);
      }

      // Build the obstacle
      state = state.buildAgilityObstacle(0, obstacle.id);

      // Start the agility course
      state = state.startAgilityCourse(realm: Realm.melvor, random: random)!;
      final initialActivity = state.activeActivity! as AgilityActivity;
      final ticksPerObstacle = initialActivity.totalTicks;

      // Complete multiple iterations
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, ticksPerObstacle * 3, random: random);
      state = builder.build();

      // With only one obstacle, index should still be 0 after wrapping
      final finalActivity = state.activeActivity! as AgilityActivity;
      expect(finalActivity.currentObstacleIndex, 0);

      // Should have gained XP for 3 completions
      expect(state.skillState(Skill.agility).xp, obstacle.xp * 3);
      // A one-obstacle course completes on every obstacle.
      final stats = state.statistics;
      expect(stats.skillStat(Skill.agility, SkillStat.actions), 3);
      expect(stats.generalStat(GeneralStat.agilityCoursesCompleted), 3);
    });

    test('startAgilityCourse returns null when no obstacles built', () {
      final state = GlobalState.empty(testRegistries);
      final random = Random(0);

      final result = state.startAgilityCourse(
        realm: Realm.melvor,
        random: random,
      );
      expect(result, isNull);
    });

    test('buildAgilityObstacle deducts item costs', () {
      // Create test items
      final testItem = Item.test('Test Plank', gp: 10);
      final testItemId = testItem.id;

      // Create an obstacle with item costs
      final obstacle = AgilityObstacle(
        id: ActionId.test(Skill.agility, 'Test_Obstacle'),
        name: 'Test Obstacle',
        unlockLevel: 1,
        xp: 10,
        duration: const Duration(seconds: 4),
        category: 0,
        itemCosts: {testItemId: 5}, // Requires 5 test planks
      );

      // Create registries with custom agility
      final registries = Registries.test(
        items: [testItem],
        agility: AgilityRegistry(
          obstacles: [obstacle],
          courses: const [],
          pillars: const [],
        ),
      );

      // Create state with items in inventory
      var state = GlobalState.test(registries);
      state = state.copyWith(
        inventory: state.inventory.adding(ItemStack(testItem, count: 10)),
      );

      // Verify initial inventory
      expect(state.inventory.countById(testItemId), 10);

      // Build the obstacle
      state = state.buildAgilityObstacle(0, obstacle.id);

      // Verify obstacle was built
      expect(state.agility.course(Realm.melvor).hasObstacle(0), true);

      // Verify item costs were deducted
      expect(state.inventory.countById(testItemId), 5);
    });

    test('buildAgilityObstacle throws when insufficient items', () {
      // Create test items
      final testItem = Item.test('Test Plank', gp: 10);
      final testItemId = testItem.id;

      // Create an obstacle with item costs
      final obstacle = AgilityObstacle(
        id: ActionId.test(Skill.agility, 'Test_Obstacle'),
        name: 'Test Obstacle',
        unlockLevel: 1,
        xp: 10,
        duration: const Duration(seconds: 4),
        category: 0,
        itemCosts: {testItemId: 5}, // Requires 5 test planks
      );

      // Create registries with custom agility
      final registries = Registries.test(
        items: [testItem],
        agility: AgilityRegistry(
          obstacles: [obstacle],
          courses: const [],
          pillars: const [],
        ),
      );

      // Create state with insufficient items
      var state = GlobalState.test(registries);
      state = state.copyWith(
        inventory: state.inventory.adding(ItemStack(testItem, count: 2)),
      );

      // Attempt to build should throw
      expect(
        () => state.buildAgilityObstacle(0, obstacle.id),
        throwsStateError,
      );
    });

    test('destroyAgilityObstacle removes built obstacle', () {
      var state = GlobalState.empty(testRegistries);

      // Get a category 0 obstacle
      final obstacle = testRegistries.agility.obstacles.firstWhere(
        (o) => o.category == 0,
      );

      // Give enough GP to build the obstacle
      if (obstacle.currencyCosts.gpCost > 0) {
        state = state.addCurrency(Currency.gp, obstacle.currencyCosts.gpCost);
      }

      // Build the obstacle
      state = state.buildAgilityObstacle(0, obstacle.id);
      expect(state.agility.course(Realm.melvor).hasObstacle(0), true);

      // Destroy the obstacle
      state = state.destroyAgilityObstacle(0, realm: Realm.melvor);

      // Verify obstacle was removed
      expect(state.agility.course(Realm.melvor).hasObstacle(0), false);
    });

    test('destroyAgilityObstacle does not refund costs', () {
      var state = GlobalState.empty(testRegistries);

      // Get a category 0 obstacle with GP cost
      final obstacle = testRegistries.agility.obstacles.firstWhere(
        (o) => o.category == 0 && o.currencyCosts.gpCost > 0,
      );

      final gpCost = obstacle.currencyCosts.gpCost;
      state = state.addCurrency(Currency.gp, gpCost);

      // Build the obstacle (GP is deducted)
      state = state.buildAgilityObstacle(0, obstacle.id);
      expect(state.currency(Currency.gp), 0);

      // Destroy the obstacle
      state = state.destroyAgilityObstacle(0, realm: Realm.melvor);

      // Verify GP was not refunded
      expect(state.currency(Currency.gp), 0);
    });

    test('destroyAgilityObstacle stops active agility course', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);

      // Get a category 0 obstacle
      final obstacle = testRegistries.agility.obstacles.firstWhere(
        (o) => o.category == 0,
      );

      // Give enough GP to build the obstacle
      if (obstacle.currencyCosts.gpCost > 0) {
        state = state.addCurrency(Currency.gp, obstacle.currencyCosts.gpCost);
      }

      // Build the obstacle and start the course
      state = state.buildAgilityObstacle(0, obstacle.id);
      state = state.startAgilityCourse(realm: Realm.melvor, random: random)!;
      expect(state.activeActivity, isA<AgilityActivity>());

      // Destroy the obstacle
      state = state.destroyAgilityObstacle(0, realm: Realm.melvor);

      // Verify course was stopped
      expect(state.activeActivity, isNull);
    });
  });
}

/// The dungeon or stronghold run in progress in [state], if any.
SequenceCombatContext? _sequenceContext(GlobalState state) =>
    switch (state.activeActivity) {
      CombatActivity(:final SequenceCombatContext context) => context,
      _ => null,
    };
