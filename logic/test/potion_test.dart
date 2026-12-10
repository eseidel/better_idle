import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  late Item birdNestPotionI;
  late Item birdNestPotionII;
  late Item normalLogs;
  late Action normalTree;

  setUpAll(() async {
    await loadTestRegistries();
    birdNestPotionI = testItems.byName('Bird Nest Potion I');
    birdNestPotionII = testItems.byName('Bird Nest Potion II');
    normalLogs = testItems.byName('Normal Logs');
    normalTree = testRegistries.woodcuttingAction('Normal Tree');
  });

  group('Item potion properties', () {
    test('potion items have correct properties', () {
      expect(birdNestPotionI.isPotion, isTrue);
      expect(birdNestPotionI.potionCharges, isNotNull);
      expect(birdNestPotionI.potionCharges, greaterThan(0));
      expect(birdNestPotionI.potionTier, 0); // Tier I = 0
      expect(birdNestPotionI.potionAction, Skill.woodcutting.id);
    });

    test('higher tier potions have correct tier values', () {
      // Tier I = 0, Tier II = 1
      expect(birdNestPotionI.potionTier, 0);
      expect(birdNestPotionII.potionTier, 1);
      // Note: Tiers I-III often have the same charges, IV has more
      expect(birdNestPotionII.potionCharges, isNotNull);
    });

    test('non-potion items have null potion properties', () {
      expect(normalLogs.isPotion, isFalse);
      expect(normalLogs.potionCharges, isNull);
      expect(normalLogs.potionTier, isNull);
      expect(normalLogs.potionAction, isNull);
    });
  });

  // PotionManager.usePotion takes a bottle out of the bank and starts the
  // potion with all its charges; removePotion drops it, charges and all.
  group('Potion selection state', () {
    final woodcutting = Skill.woodcutting.id;
    GlobalState withBottles(int count) => GlobalState.test(
      testRegistries,
      inventory: Inventory.fromItems(testItems, [
        ItemStack(birdNestPotionI, count: count),
      ]),
    );

    test('using a potion drinks a bottle from the bank', () {
      final state = withBottles(
        2,
      ).selectPotion(woodcutting, birdNestPotionI.id);
      expect(state.selectedPotions[woodcutting], birdNestPotionI.id);
      expect(state.inventory.countOfItem(birdNestPotionI), 1);
      expect(
        state.potionChargesLeftForSkill(woodcutting),
        birdNestPotionI.potionCharges,
      );
    });

    test('a potion with no bottle in the bank cannot be used', () {
      expect(
        () => withBottles(0).selectPotion(woodcutting, birdNestPotionI.id),
        throwsStateError,
      );
    });

    test('using the same potion again refills it from a new bottle', () {
      final state = withBottles(2)
          .selectPotion(woodcutting, birdNestPotionI.id)
          .copyWith(potionChargesLeft: {woodcutting: 3})
          .selectPotion(woodcutting, birdNestPotionI.id);
      expect(state.inventory.countOfItem(birdNestPotionI), 0);
      expect(
        state.potionChargesLeftForSkill(woodcutting),
        birdNestPotionI.potionCharges,
      );
    });

    test('clearSelectedPotion stops the potion, losing its charges', () {
      final state = withBottles(
        1,
      ).selectPotion(woodcutting, birdNestPotionI.id);
      final cleared = state.clearSelectedPotion(woodcutting);
      expect(cleared.selectedPotions[woodcutting], isNull);
      expect(cleared.potionChargesLeftForSkill(woodcutting), 0);
      expect(cleared.inventory.countOfItem(birdNestPotionI), 0);
    });

    test('selectedPotionForSkill returns the potion in use', () {
      final state = withBottles(
        1,
      ).selectPotion(woodcutting, birdNestPotionI.id);
      expect(state.selectedPotionForSkill(woodcutting), birdNestPotionI);
      expect(state.activePotionForSkill(woodcutting), birdNestPotionI);
      expect(
        GlobalState.test(testRegistries).selectedPotionForSkill(woodcutting),
        isNull,
      );
    });
  });

  group('Potion uses remaining', () {
    final woodcutting = Skill.woodcutting.id;

    test('counts the potion in use and the bottles in the bank', () {
      final charges = birdNestPotionI.potionCharges!;
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(birdNestPotionI, count: 2),
        ]),
        selectedPotions: {woodcutting: birdNestPotionI.id},
        potionChargesLeft: {woodcutting: 5},
      );
      expect(state.potionUsesRemaining(woodcutting), 5 + charges * 2);
      expect(state.currentPotionChargesRemaining(woodcutting), 5);
    });

    test('without auto-reuse counts only the potion in use', () {
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(birdNestPotionI, count: 2),
        ]),
        selectedPotions: {woodcutting: birdNestPotionI.id},
        potionChargesLeft: {woodcutting: 5},
      ).setPotionAutoReuse(woodcutting, reuse: false);
      expect(state.potionUsesRemaining(woodcutting), 5);
    });

    test('is 0 when no potion is in use', () {
      final state = GlobalState.test(testRegistries);
      expect(state.potionUsesRemaining(woodcutting), 0);
    });
  });

  group('Potion state serialization', () {
    final woodcutting = Skill.woodcutting.id;

    test('the potion in use, its charges and auto-reuse round-trip', () {
      final state = GlobalState.test(
        testRegistries,
        selectedPotions: {woodcutting: birdNestPotionI.id},
        potionChargesLeft: {woodcutting: 10},
      ).setPotionAutoReuse(woodcutting, reuse: false);

      final loaded = GlobalState.fromJson(testRegistries, state.toJson());

      expect(loaded.selectedPotions[woodcutting], birdNestPotionI.id);
      expect(loaded.potionChargesLeftForSkill(woodcutting), 10);
      expect(loaded.potionAutoReuses(woodcutting), isFalse);
      expect(loaded.potionAutoReuses(Skill.fishing.id), isTrue);
    });
  });

  group('Potion charge consumption', () {
    final woodcutting = Skill.woodcutting.id;

    // Melvor (`PotionManager.getPotionCharges`): (charges + flat) scaled by
    // potionCharges percent, floored, at least 1.
    test('modifiedPotionCharges applies flat then percent', () {
      expect(modifiedPotionCharges(20, flat: 0, percent: 0), 20);
      expect(modifiedPotionCharges(20, flat: 4, percent: 0), 24);
      expect(modifiedPotionCharges(20, flat: 0, percent: 50), 30);
      expect(modifiedPotionCharges(20, flat: 10, percent: 10), 33);
      expect(modifiedPotionCharges(1, flat: 0, percent: -90), 1);
    });

    GlobalState inUse({
      required int left,
      required int bottles,
      Equipment equipment = const Equipment.empty(),
    }) => GlobalState.test(
      testRegistries,
      equipment: equipment,
      inventory: Inventory.fromItems(testItems, [
        if (bottles > 0) ItemStack(birdNestPotionI, count: bottles),
      ]),
      selectedPotions: {woodcutting: birdNestPotionI.id},
      potionChargesLeft: {woodcutting: left},
    );

    GlobalState consume(GlobalState state) {
      final builder = StateUpdateBuilder(state)
        ..consumePotionCharge(
          ConsumesOnType.woodcuttingAction,
          normalTree as SkillAction,
          Random(42),
        );
      return builder.build();
    }

    test('a charge spent comes off the potion in use', () {
      final state = consume(inUse(left: 5, bottles: 2));
      expect(state.potionChargesLeftForSkill(woodcutting), 4);
      expect(state.inventory.countOfItem(birdNestPotionI), 2);
    });

    test('the last charge drinks another bottle from the bank', () {
      final state = consume(inUse(left: 1, bottles: 2));
      expect(state.inventory.countOfItem(birdNestPotionI), 1);
      expect(
        state.potionChargesLeftForSkill(woodcutting),
        birdNestPotionI.potionCharges,
      );
      expect(state.selectedPotions[woodcutting], birdNestPotionI.id);
    });

    test('the refill gets flatPotionCharges', () {
      final state = consume(
        inUse(
          left: 1,
          bottles: 1,
          equipment: ringWithModifier('flatPotionCharges', 5),
        ),
      );
      expect(
        state.potionChargesLeftForSkill(woodcutting),
        birdNestPotionI.potionCharges! + 5,
      );
    });

    test('the last charge with no bottle left stops the potion', () {
      final state = consume(inUse(left: 1, bottles: 0));
      expect(state.selectedPotions[woodcutting], isNull);
      expect(state.potionChargesLeftForSkill(woodcutting), 0);
    });

    test('without auto-reuse the last charge stops the potion', () {
      final state = consume(
        inUse(
          left: 1,
          bottles: 2,
        ).setPotionAutoReuse(woodcutting, reuse: false),
      );
      expect(state.selectedPotions[woodcutting], isNull);
      expect(state.inventory.countOfItem(birdNestPotionI), 2);
    });

    test(
      'the displayed charges follow flatPotionCharges and potionCharges',
      () {
        final base = birdNestPotionI.potionCharges!;
        expect(
          GlobalState.test(
            testRegistries,
          ).potionDisplayCharges(birdNestPotionI),
          base,
        );
        final longer = GlobalState.test(
          testRegistries,
          equipment: ringWithModifier('flatPotionCharges', 5),
        );
        expect(longer.potionDisplayCharges(birdNestPotionI), base + 5);
        final percent = GlobalState.test(
          testRegistries,
          equipment: ringWithModifier('potionCharges', 100),
        );
        expect(percent.potionDisplayCharges(birdNestPotionI), base * 2);
      },
    );

    test('consumePotionCharge does nothing when no potion selected', () {
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(birdNestPotionI, count: 2),
        ]),
      );
      final newState = consume(state);
      expect(newState.inventory.countOfItem(birdNestPotionI), 2);
      expect(newState.potionChargesLeft, isEmpty);
    });
  });

  group('Potion modifiers', () {
    test('potion items have modifiers', () {
      // Bird Nest Potion should have modifiers defined
      expect(birdNestPotionI.modifiers.modifiers, isNotEmpty);
    });

    test('bird nest potion provides randomProductChance modifier', () {
      // Verify the potion has the expected modifier
      final modifiers = birdNestPotionI.modifiers.modifiers;
      expect(modifiers.length, 1);
      expect(modifiers.first.name, 'randomProductChance');
      // Tier I gives +5% random product chance
      expect(modifiers.first.entries.first.value, 5);
    });

    test('resolveSkillModifiers includes potion randomProductChance', () {
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(birdNestPotionI, count: 1),
        ]),
      ).selectPotion(Skill.woodcutting.id, birdNestPotionI.id);

      final action = normalTree as SkillAction;
      final modifiers = state.testModifiersFor(action);
      // Bird Nest Potion I gives +5% randomProductChance for bird nest item
      expect(
        modifiers.randomProductChance(
          skillId: action.skill.id,
          itemId: const MelvorId('melvorD:Bird_Nest'),
        ),
        5,
      );
    });

    test('createModifierProvider works with potion selected', () {
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(birdNestPotionI, count: 1),
        ]),
      ).selectPotion(Skill.woodcutting.id, birdNestPotionI.id);

      // Should not throw when resolving modifiers with potion
      final action = normalTree as SkillAction;
      final modifiers = state.testModifiersFor(action);
      expect(modifiers, isNotNull);
    });

    test('createModifierProvider works when no potions in inventory', () {
      final state = GlobalState.test(
        testRegistries,
        selectedPotions: {Skill.woodcutting.id: birdNestPotionI.id},
        potionChargesLeft: {Skill.woodcutting.id: 3},
      );

      // No potions in inventory
      expect(state.inventory.countOfItem(birdNestPotionI), 0);

      // Modifiers should still resolve without error
      final action = normalTree as SkillAction;
      final modifiers = state.testModifiersFor(action);
      expect(modifiers, isNotNull);
    });
  });

  group('Active potion recipes in ConditionContext', () {
    test('modifier provider includes active potion recipe IDs', () {
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(birdNestPotionI, count: 1),
        ]),
      ).selectPotion(Skill.woodcutting.id, birdNestPotionI.id);

      final action = normalTree as SkillAction;
      final modifiers = state.testModifiersFor(action);

      // The herblore recipe for Bird Nest Potion should be in the
      // condition context's activePotionRecipes.
      final recipeId = testRegistries.herblore.recipeIdForPotionItem(
        birdNestPotionI.id,
      );
      expect(recipeId, isNotNull);
      expect(
        modifiers.conditionContext.activePotionRecipes,
        contains(recipeId),
      );
    });

    test('no active recipes when no potion selected', () {
      final state = GlobalState.test(testRegistries);
      final action = normalTree as SkillAction;
      final modifiers = state.testModifiersFor(action);

      expect(modifiers.conditionContext.activePotionRecipes, isEmpty);
    });
  });

  group('Bird nest potion effect on drops', () {
    late Item birdNest;

    setUpAll(() {
      birdNest = testItems.byName('Bird Nest');
    });

    test('bird nest potion increases bird nest drop rate', () {
      // This test verifies that the randomProductChance modifier from
      // bird nest potion actually increases the bird nest drop rate.
      //
      // Base bird nest drop rate is 0.5% (0.005).
      // With Bird Nest Potion I (+5% randomProductChance), the effective
      // rate should be higher.

      // Create state with potion selected
      final stateWithPotion = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(birdNestPotionI, count: 10),
        ]),
      ).selectPotion(Skill.woodcutting.id, birdNestPotionI.id);

      // Create state without potion
      final stateWithoutPotion = GlobalState.test(testRegistries);

      // Use a seeded random for reproducibility
      const iterations = 10000;
      var nestsWithPotion = 0;
      var nestsWithoutPotion = 0;

      // Simulate woodcutting actions and count bird nests
      for (var i = 0; i < iterations; i++) {
        final random = Random(i);

        // With potion
        final builderWith = StateUpdateBuilder(stateWithPotion);
        final modifiersWith = stateWithPotion.testModifiersFor(
          normalTree as SkillAction,
        );
        rollAndCollectDrops(
          builderWith,
          normalTree as SkillAction,
          modifiersWith,
          random,
          const NoSelectedRecipe(),
        );
        nestsWithPotion += builderWith.state.inventory.countOfItem(birdNest);

        // Without potion (use same seed for fair comparison)
        final randomWithout = Random(i);
        final builderWithout = StateUpdateBuilder(stateWithoutPotion);
        final modifiersWithout = stateWithoutPotion.testModifiersFor(
          normalTree as SkillAction,
        );
        rollAndCollectDrops(
          builderWithout,
          normalTree as SkillAction,
          modifiersWithout,
          randomWithout,
          const NoSelectedRecipe(),
        );
        nestsWithoutPotion += builderWithout.state.inventory.countOfItem(
          birdNest,
        );
      }

      // With potion, we expect more bird nests due to randomProductChance
      // The potion gives +5% bonus, so:
      // - Without potion: ~0.5% chance = ~50 nests per 10000 actions
      // - With potion: effective rate should be higher
      //
      // If randomProductChance is working correctly, nestsWithPotion should
      // be noticeably higher than nestsWithoutPotion.
      expect(
        nestsWithPotion,
        greaterThan(nestsWithoutPotion),
        reason:
            'Bird nest potion should increase bird nest drops, but got '
            '$nestsWithPotion with potion vs $nestsWithoutPotion without',
      );
    });
  });
}
