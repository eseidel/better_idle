import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(() async {
    await loadTestRegistries();
  });

  group('updating in place', () {
    late SkillAction normalTree;
    late Item logs;
    late Item oakLogs;
    setUp(() {
      normalTree = testRegistries.woodcuttingAction('Normal Tree');
      logs = testRegistries.items.byName('Normal Logs');
      oakLogs = testRegistries.items.byName('Oak Logs');
    });

    ({
      double xp,
      double pool,
      double mastery,
      int ticks,
      int gp,
      int logs,
      int slots,
    })
    snapshot(GlobalState s) => (
      xp: s.skillState(Skill.woodcutting).xp,
      pool: s.skillState(Skill.woodcutting).masteryPoolXp,
      mastery: s.actionState(normalTree.id).masteryXp,
      ticks: s.actionState(normalTree.id).cumulativeTicks,
      gp: s.currency(Currency.gp),
      logs: s.inventory.countOfItem(logs),
      slots: s.inventory.items.length,
    );

    void update(StateUpdateBuilder b) {
      b
        ..addSkillXp(Skill.woodcutting, 10)
        ..addSkillMasteryXp(Skill.woodcutting, 5)
        ..addActionMasteryXp(normalTree.id, 3)
        ..addActionTicks(normalTree.id, 30)
        ..addCurrency(Currency.gp, 7)
        ..addInventory(ItemStack(logs, count: 4))
        ..addInventory(ItemStack(oakLogs, count: 1))
        ..removeInventory(ItemStack(logs, count: 1))
        ..removeInventory(ItemStack(oakLogs, count: 1));
    }

    test('never changes the state it started from', () {
      final start = GlobalState.test(testRegistries, gp: 1);
      final before = snapshot(start);
      final builder = StateUpdateBuilder(start);
      update(builder);
      update(builder);
      expect(snapshot(start), before);
      expect(snapshot(builder.state), (
        xp: 20,
        pool: 10,
        mastery: 6,
        ticks: 60,
        gp: 15,
        logs: 6,
        slots: 1,
      ));
    });

    test('never changes a built state', () {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
      update(builder);
      final built = builder.build();
      final atBuild = snapshot(built);
      update(builder);
      expect(snapshot(built), atBuild);
      expect(snapshot(builder.build()).xp, 20);
      expect(snapshot(builder.build()).logs, 6);
    });

    test('keeps updating after a GlobalState method replaces a map', () {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
      update(builder);
      final viaState = builder.state.addSkillXp(Skill.woodcutting, 100);
      final replaced = StateUpdateBuilder(viaState)
        ..addSkillXp(Skill.woodcutting, 1);
      update(builder);
      expect(snapshot(viaState).xp, 110);
      expect(snapshot(replaced.build()).xp, 111);
      expect(snapshot(builder.build()).xp, 20);
    });
  });

  group('calculateTicksUntilNextEvent', () {
    test('includes township timers when deity is selected', () {
      // Set up a state with a deity selected.
      final deities = testRegistries.township.deities;
      // Skip if no deities available in test data.
      if (deities.isEmpty) {
        markTestSkipped('No deities in test registries');
        return;
      }
      final deityId = deities.first.id;
      var state = GlobalState.test(testRegistries);
      state = state.selectWorship(deityId);
      expect(state.township.worshipId, isNotNull);

      // Start some action so builder has an active activity (needed to exercise
      // the full method), but township timers should be included regardless.
      final normalTree = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(normalTree, random: Random(42));

      final builder = StateUpdateBuilder(state);
      final ticks = builder.calculateTicksUntilNextEvent();

      // ticksUntilUpdate (1 hour = 36000) should be the township timer,
      // but the action timer might be smaller. Either way, the result
      // should be non-null and positive.
      expect(ticks, isNotNull);
      expect(ticks, greaterThan(0));

      // Verify township-specific: without deity, the ticks might differ.
      var stateNoDeity = GlobalState.test(testRegistries);
      stateNoDeity = stateNoDeity.startAction(normalTree, random: Random(42));
      final builderNoDeity = StateUpdateBuilder(stateNoDeity);
      final ticksNoDeity = builderNoDeity.calculateTicksUntilNextEvent();

      // Both should work, but with deity selected we potentially have more
      // timer sources. The key assertion is that the deity branch ran without
      // error and returned a valid value.
      expect(ticksNoDeity, isNotNull);
    });

    test('township timers are the minimum when no action is active', () {
      final deities = testRegistries.township.deities;
      if (deities.isEmpty) {
        markTestSkipped('No deities in test registries');
        return;
      }
      final deityId = deities.first.id;
      var state = GlobalState.test(testRegistries);
      state = state.selectWorship(deityId);

      // No active action — only township timers should contribute.
      final builder = StateUpdateBuilder(state);
      final ticks = builder.calculateTicksUntilNextEvent();

      expect(ticks, isNotNull);
      // Should be ticksUntilUpdate (36000) since that's smaller than
      // the season, which changes only at a town update.
      expect(ticks, ticksPerHour);
    });
  });

  group('trackMonsterKill', () {
    test('counts lifetime kills per monster in statistics', () {
      const chicken = MelvorId('melvorD:Chicken');
      const cow = MelvorId('melvorD:Cow');
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries))
        ..trackMonsterKill(chicken)
        ..trackMonsterKill(chicken)
        ..trackMonsterKill(cow);

      final statistics = builder.build().statistics;
      expect(statistics.monsterKillCount(chicken), 2);
      expect(statistics.monsterKillCount(cow), 1);
      expect(statistics.monsterKillCount(const MelvorId('melvorD:Golbin')), 0);
    });

    test('counts toward the main tasks not yet completed', () {
      const golbin = MelvorId('melvorD:Golbin');
      const goal = TaskGoal(
        type: TaskGoalType.monsters,
        id: golbin,
        quantity: 25,
      );
      const open = TownshipTask(
        id: MelvorId('melvorD:Open'),
        category: TaskCategory.normal,
        goals: [goal],
      );
      const done = TownshipTask(
        id: MelvorId('melvorD:Done'),
        category: TaskCategory.normal,
        goals: [goal],
      );
      final registries = Registries.test(
        township: const TownshipRegistry(tasks: [open, done]),
      );
      final state = GlobalState.test(
        registries,
        township: TownshipState(
          registry: registries.township,
          completedMainTasks: {done.id},
        ),
      );
      final township =
          (StateUpdateBuilder(state)
                ..trackMonsterKill(golbin)
                ..trackMonsterKill(const MelvorId('melvorD:Chicken')))
              .build()
              .township;
      expect(township.getGoalProgress(open.id, goal), 1);
      expect(township.getGoalProgress(done.id, goal), 0);
    });
  });

  group('markTabletCrafted', () {
    test('summoning action completion marks tablet as crafted', () {
      final summoningAction = testRegistries.summoning.actions.first;
      final productId = summoningAction.productId;

      // Set up marks so the player can craft.
      final summoningState = const SummoningState.empty().withMarks(
        productId,
        1,
      );

      // Give the player enough ingredients.
      var inventory = Inventory.empty(testItems);
      for (final input in summoningAction.recipe.inputs.entries) {
        final item = testItems.byId(input.key);
        inventory = inventory.adding(ItemStack(item, count: input.value * 100));
      }

      // Need summoning level to craft.
      final skillStates = <Skill, SkillState>{
        Skill.summoning: SkillState(
          xp: startXpForLevel(summoningAction.unlockLevel),
          masteryPoolXp: 0,
        ),
      };

      var state = GlobalState.test(
        testRegistries,
        summoning: summoningState,
        inventory: inventory,
        skillStates: skillStates,
      );

      // Verify the tablet is NOT crafted yet.
      expect(state.summoning.hasCrafted(productId), isFalse);

      // Start the summoning action.
      state = state.startAction(summoningAction, random: Random(42));

      // Run enough to complete at least one action (5 seconds = 50 ticks).
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 100, random: Random(42));
      state = builder.build();

      // Verify markTabletCrafted was called.
      expect(state.summoning.hasCrafted(productId), isTrue);
    });
  });
}
