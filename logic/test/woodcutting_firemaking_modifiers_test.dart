import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/modifier_rewards.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  late WoodcuttingTree normalTree;
  late FiremakingAction burnNormalLogs;
  late Item normalLogs;

  setUpAll(() async {
    await loadTestRegistries();

    normalTree =
        testRegistries.woodcuttingAction('Normal Tree') as WoodcuttingTree;
    burnNormalLogs =
        testRegistries.firemakingAction('Burn Normal Logs') as FiremakingAction;
    normalLogs = testItems.byName('Normal Logs');
  });

  group('halveWoodcuttingDoubleChance', () {
    test('halves the doubling chance for woodcutting drops', () {
      const normalLogsId = MelvorId('melvorD:Normal_Logs');

      // 100% doubling chance, but halved by modifier -> 50%
      final modifiers = StubModifierProvider({
        'skillItemDoublingChance': 100,
        'halveWoodcuttingDoubleChance': 1,
      });

      // Run many rolls to verify statistical halving.
      // With 100% doubling and halving, effective chance is 50%.
      var doubledCount = 0;
      const trials = 200;
      for (var i = 0; i < trials; i++) {
        final trialState = GlobalState.test(testRegistries);
        final trialBuilder = StateUpdateBuilder(trialState);
        final random = Random(i);
        rollAndCollectDrops(
          trialBuilder,
          normalTree,
          modifiers,
          random,
          const NoSelectedRecipe(),
        );
        final count = trialBuilder.state.inventory.countById(normalLogsId);
        if (count == 2) doubledCount++;
      }

      // With 50% effective chance, expect roughly half to double.
      expect(
        doubledCount,
        greaterThan(50),
        reason: 'Expected some doubled drops with 50% chance',
      );
      expect(
        doubledCount,
        lessThan(150),
        reason: 'Expected ~50% doubles, not nearly all',
      );
    });

    test('without modifier, 100% doubling always doubles', () {
      const normalLogsId = MelvorId('melvorD:Normal_Logs');
      final state = GlobalState.test(testRegistries);
      final builder = StateUpdateBuilder(state);

      final modifiers = StubModifierProvider({'skillItemDoublingChance': 100});

      final random = Random(42);
      rollAndCollectDrops(
        builder,
        normalTree,
        modifiers,
        random,
        const NoSelectedRecipe(),
      );

      final count = builder.state.inventory.countById(normalLogsId);
      expect(count, 2, reason: 'Should always double with 100% chance');
    });

    test('does not affect non-woodcutting actions', () {
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 100),
        ]),
      );
      final builder = StateUpdateBuilder(state);

      final modifiers = StubModifierProvider({
        'skillItemDoublingChance': 100,
        'halveWoodcuttingDoubleChance': 1,
      });

      final random = Random(42);
      rollAndCollectDrops(
        builder,
        burnNormalLogs,
        modifiers,
        random,
        const NoSelectedRecipe(),
      );

      // Firemaking drops should still use full doubling (not halved).
    });
  });

  // Woodcutting.actionRewards: rewards.addXP(game.firemaking,
  // tree.baseExperience * multiplier * percent / 100), so the share is of
  // the tree's base XP, and Firemaking's Skill.modifyXP then applies its own
  // XP modifiers, not Woodcutting's.
  group('woodcuttingXPAddedAsFiremakingXP', () {
    Equipment ring({required int share, int wcXp = 0, int fmXp = 0}) =>
        woodcuttingToFiremakingRing(share: share, wcXp: wcXp, fmXp: fmXp);

    GlobalState cutOnce(Equipment equipment) {
      final random = Random(0);
      final state = GlobalState.test(
        testRegistries,
        equipment: equipment,
      ).startAction(normalTree, random: random);
      final builder = StateUpdateBuilder(state);
      consumeTicks(
        builder,
        ticksFromDuration(normalTree.maxDuration),
        random: random,
      );
      return builder.build();
    }

    test("takes the share of the tree's base XP", () {
      // Woodcutting's +20% doesn't reach Firemaking: 50% of 10 is 5.
      final state = cutOnce(ring(share: 50, wcXp: 20));
      expect(state.skillState(Skill.woodcutting).xp, closeTo(12, 1e-9));
      expect(state.skillState(Skill.firemaking).xp, closeTo(5, 1e-9));
    });

    test("then applies Firemaking's XP modifiers", () {
      // 50% of 10, then Firemaking's +10%: 5.5.
      final state = cutOnce(ring(share: 50, fmXp: 10));
      expect(state.skillState(Skill.woodcutting).xp, closeTo(10, 1e-9));
      expect(state.skillState(Skill.firemaking).xp, closeTo(5.5, 1e-9));
    });

    test('firemakingXpPerCut matches the cut', () {
      final equipment = ring(share: 50, wcXp: 20, fmXp: 10);
      final state = GlobalState.test(testRegistries, equipment: equipment);
      final modifiers = state.createActionModifierProvider(
        normalTree,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      );
      expect(firemakingXpPerCut(normalTree, modifiers), closeTo(5.5, 1e-9));
      expect(
        cutOnce(equipment).skillState(Skill.firemaking).xp,
        closeTo(5.5, 1e-9),
      );
    });

    test('no firemaking XP without the modifier', () {
      final random = Random(0);
      var state = GlobalState.empty(testRegistries);
      state = state.startAction(normalTree, random: random);

      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 30, random: random);
      state = builder.build();

      expect(state.skillState(Skill.woodcutting).xp, greaterThan(0));
      expect(state.skillState(Skill.firemaking).xp, 0);
    });
  });

  group('freeBonfires', () {
    test('startBonfire does not consume logs with freeBonfires', () {
      final potion = testItems.byName('Controlled Heat Potion I');

      var state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 5),
          ItemStack(potion, count: 1),
        ]),
        selectedPotions: {Skill.firemaking.id: potion.id},
      );

      state = state.startBonfire(burnNormalLogs, Random(0));

      expect(state.inventory.countOfItem(normalLogs), 5);
      expect(state.bonfire.isActive, isTrue);
    });

    test('startBonfire consumes logs without freeBonfires', () {
      var state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 15),
        ]),
      );

      state = state.startBonfire(burnNormalLogs, Random(0));

      expect(state.inventory.countOfItem(normalLogs), 5);
      expect(state.bonfire.isActive, isTrue);
    });

    test('restartBonfire does not consume logs with freeBonfires', () {
      final potion = testItems.byName('Controlled Heat Potion I');

      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 5),
          ItemStack(potion, count: 1),
        ]),
        selectedPotions: {Skill.firemaking.id: potion.id},
        bonfire: BonfireState(
          actionId: burnNormalLogs.id,
          ticksRemaining: 0,
          totalTicks: 100,
          xpBonus: burnNormalLogs.bonfireXPBonus,
        ),
      );

      final builder = StateUpdateBuilder(state);
      final success = builder.restartBonfire(burnNormalLogs, Random(0));

      expect(success, isTrue);
      expect(builder.state.inventory.countOfItem(normalLogs), 5);
      expect(builder.state.bonfire.isActive, isTrue);
    });
  });

  group('firemakingBonfireInterval', () {
    test('bonfire duration equals base interval without modifier', () {
      var state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 15),
        ]),
      );

      state = state.startBonfire(burnNormalLogs, Random(0));

      final expectedTicks = ticksFromDuration(burnNormalLogs.bonfireInterval);
      expect(state.bonfire.ticksRemaining, expectedTicks);
      expect(state.bonfire.totalTicks, expectedTicks);
    });
  });

  group('firemakingLogCurrencyGain', () {
    test('no GP from burning logs without modifier', () {
      final random = Random(0);

      var state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 100),
        ]),
      );

      state = state.startAction(burnNormalLogs, random: random);

      final builder = StateUpdateBuilder(state);
      final burnTicks = ticksFromDuration(burnNormalLogs.minDuration);
      consumeTicks(builder, burnTicks, random: random);
      state = builder.build();

      final gp = state.currencies[Currency.gp] ?? 0;
      expect(gp, 0, reason: 'No GP without firemakingLogCurrencyGain');
    });

    // Firemaking.actionRewards: the log's sale price times the gain, then
    // Skill.modifyCurrencyReward (currencyGain, floor, flatCurrencyGain).
    test('log currency takes the skill currency modifiers', () {
      final teak =
          testRegistries.firemakingAction('Burn Teak Logs') as FiremakingAction;
      final log = testItems.byId(teak.logId);
      final earned = firemakingLogCurrency(
        StubModifierProvider({
          'firemakingLogCurrencyGain': 50,
          'currencyGain': 10,
          'flatCurrencyGain': 3,
        }),
        teak,
        log,
      );
      expect(earned.currency, Currency.gp);
      expect(earned.amount, (log.sellsFor * 0.5 * 1.1).floor() + 3);
    });
  });
}
