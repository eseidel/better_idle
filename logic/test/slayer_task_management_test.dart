import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Behaviour from slayer.js: SlayerTask.extendTask, getExtensionCosts,
// getRollCosts and selectTask.

void main() {
  setUpAll(loadTestRegistries);

  SlayerTaskCategory category(String name) => testRegistries
      .slayer
      .taskCategories
      .all
      .firstWhere((c) => c.name == name);

  const slayerCoins = Currency.slayerCoins;

  GlobalState stateWith({
    int slayerLevelXp = 1000000,
    int coins = 100000,
    SlayerTask? task,
    Item? ring,
  }) => GlobalState.test(
    testRegistries,
    skillStates: {
      Skill.slayer: SkillState(xp: slayerLevelXp, masteryPoolXp: 0),
    },
    currencies: {slayerCoins: coins},
    slayerTask: task,
    equipment: Equipment(
      foodSlots: const [null, null, null],
      selectedFoodSlot: 0,
      gearSlots: {if (ring != null) EquipmentSlot.ring: ring},
    ),
  );

  SlayerTask normalTask({bool extended = false}) => SlayerTask(
    categoryId: category('Normal').id,
    monsterId: testRegistries.combat.monsters
        .firstWhere((m) => m.combatLevel >= 50 && m.canSlayer)
        .id
        .localId,
    killsRequired: 40,
    killsCompleted: 15,
    extended: extended,
  );

  Item costRing(Map<String, int> percents) => Item(
    id: const MelvorId('test:slayerCostRing'),
    name: 'Test Ring',
    itemType: 'Equipment',
    sellsFor: 0,
    validSlots: const [EquipmentSlot.ring],
    modifiers: ModifierDataSet([
      for (final e in percents.entries)
        ModifierData(
          name: e.key,
          entries: [ModifierEntry(value: e.value)],
        ),
    ]),
  );

  group('extendSlayerTask', () {
    test('adds the multiplier times 10 plus a fifth of the level', () {
      final normal = category('Normal');
      final state = stateWith(task: normalTask());
      final level = state.skillState(Skill.slayer).skillLevel;

      final extended = state.extendSlayerTask();

      final extra = normal.extensionMultiplier * (10 + level ~/ 5);
      expect(extended.slayerTask!.killsRequired, 40 + extra);
      expect(extended.slayerTask!.killsCompleted, 15);
      expect(extended.slayerTask!.extended, isTrue);
    });

    test('charges the extension cost', () {
      final normal = category('Normal');
      final extended = stateWith(task: normalTask()).extendSlayerTask();
      expect(
        extended.currency(slayerCoins),
        100000 - normal.extensionCost.costFor(slayerCoins),
      );
    });

    test('a task can only be extended once', () {
      final state = stateWith(task: normalTask(extended: true));
      expect(state.canExtendSlayerTask, isFalse);
      expect(state.extendSlayerTask, throwsStateError);
    });

    test('needs the coins', () {
      final state = stateWith(coins: 10, task: normalTask());
      expect(state.canExtendSlayerTask, isFalse);
      expect(state.extendSlayerTask, throwsArgumentError);
    });

    test('needs a task', () {
      expect(stateWith().canExtendSlayerTask, isFalse);
      expect(stateWith().extendSlayerTask, throwsStateError);
    });

    test('slayerTaskExtensionCost scales the fee and floors it', () {
      final normal = category('Normal');
      final ring = costRing({'slayerTaskExtensionCost': -10});
      final state = stateWith(task: normalTask(), ring: ring);
      final base = normal.extensionCost.costFor(slayerCoins);

      expect(
        state.slayerExtensionCost(normal).costFor(slayerCoins),
        (base * 0.9).floor(),
      );
      expect(
        state.extendSlayerTask().currency(slayerCoins),
        100000 - (base * 0.9).floor(),
      );
    });

    test('the cost never goes below zero', () {
      final normal = category('Normal');
      final ring = costRing({'slayerTaskExtensionCost': -300});
      final state = stateWith(task: normalTask(), ring: ring);
      expect(state.slayerExtensionCost(normal).costFor(slayerCoins), 0);
    });
  });

  group('rerolling', () {
    test('slayerTaskCost scales the roll cost', () {
      final normal = category('Normal');
      final ring = costRing({'slayerTaskCost': -25});
      final state = stateWith(ring: ring);
      final base = normal.rollCost.costFor(slayerCoins);

      final rolled = state.startSlayerTask(category: normal, random: Random(1));

      expect(rolled.currency(slayerCoins), 100000 - (base * 0.75).floor());
    });

    test('a new task never repeats the monster it replaces', () {
      final normal = category('Normal');
      final old = normalTask();
      final state = stateWith(task: old);
      for (var seed = 0; seed < 40; seed++) {
        final rolled = state.rollSlayerTask(
          category: normal,
          random: Random(seed),
        )!;
        expect(rolled.monsterId, isNot(old.monsterId));
        expect(rolled.extended, isFalse);
      }
    });
  });

  group('SlayerTask.extended', () {
    test('survives a save and load, and defaults to false', () {
      final task = normalTask(extended: true);
      expect(SlayerTask.fromJson(task.toJson()).extended, isTrue);
      expect(normalTask().recordKill().extended, isFalse);
      expect(normalTask(extended: true).recordKill().extended, isTrue);
    });
  });
}
