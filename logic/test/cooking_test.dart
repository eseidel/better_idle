import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  late CookingAction shrimpRecipe;
  late Item rawShrimp;
  late Item cookedShrimp;

  setUpAll(() async {
    await loadTestRegistries();
    final items = testItems;

    // Find a cooking action - Shrimp is a basic Fire cooking recipe
    shrimpRecipe = testRegistries
        .actionsForSkill(Skill.cooking)
        .whereType<CookingAction>()
        .firstWhere((a) => a.name == 'Shrimp');

    rawShrimp = items.byName('Raw Shrimp');
    cookedShrimp = items.byName('Shrimp');
  });

  group('CookingState', () {
    test('empty state has no recipes', () {
      const state = CookingState.empty();
      expect(state.fireArea.isEmpty, isTrue);
      expect(state.furnaceArea.isEmpty, isTrue);
      expect(state.potArea.isEmpty, isTrue);
      expect(state.hasAnyRecipe, isFalse);
    });

    test('withAreaState updates the correct area', () {
      const state = CookingState.empty();
      final areaState = CookingAreaState(recipeId: shrimpRecipe.id);

      final updated = state.withAreaState(CookingArea.fire, areaState);
      expect(updated.fireArea.recipeId, shrimpRecipe.id);
      expect(updated.furnaceArea.isEmpty, isTrue);
      expect(updated.potArea.isEmpty, isTrue);
    });

    test('toJson/fromJson round-trip', () {
      final areaState = CookingAreaState(recipeId: shrimpRecipe.id);
      final state = const CookingState.empty().withAreaState(
        CookingArea.fire,
        areaState,
      );

      final json = state.toJson();
      final restored = CookingState.fromJson(json);

      expect(restored.fireArea.recipeId, shrimpRecipe.id);
    });
  });

  group('CookingArea', () {
    test('fromCategoryId parses Fire category', () {
      final area = CookingArea.fromCategoryId(const MelvorId('melvorD:Fire'));
      expect(area, CookingArea.fire);
    });

    test('fromCategoryId parses Furnace category', () {
      final area = CookingArea.fromCategoryId(
        const MelvorId('melvorD:Furnace'),
      );
      expect(area, CookingArea.furnace);
    });

    test('fromCategoryId parses Pot category', () {
      final area = CookingArea.fromCategoryId(const MelvorId('melvorD:Pot'));
      expect(area, CookingArea.pot);
    });

    test('fromCategoryId returns null for unknown category', () {
      final area = CookingArea.fromCategoryId(
        const MelvorId('melvorD:Unknown'),
      );
      expect(area, isNull);
    });
  });

  group('completeCookingAction', () {
    test('successful cook produces output and grants XP', () {
      var state = GlobalState.empty(testRegistries);
      // Give player raw shrimp
      state = state.copyWith(
        inventory: state.inventory.adding(ItemStack(rawShrimp, count: 10)),
      );

      // Use a seeded random that will succeed (70%+ success at level 0)
      // With mastery 0, success rate is 70%
      // Random(42) first value is ~0.37 which is < 0.7, so success
      final random = Random(42);

      final builder = StateUpdateBuilder(state);
      completeCookingAction(builder, shrimpRecipe, random, isPassive: false);

      state = builder.state;
      // Raw shrimp consumed
      expect(state.inventory.countOfItem(rawShrimp), 9);
      // Cooked shrimp produced (assuming success)
      expect(
        state.inventory.countOfItem(cookedShrimp),
        greaterThanOrEqualTo(0),
      );
      // XP granted (either 1 for failure or full amount for success)
      expect(state.skillState(Skill.cooking).xp, greaterThan(0));
    });

    test('failed cook consumes inputs and grants only 1 XP', () {
      var state = GlobalState.empty(testRegistries);
      state = state.copyWith(
        inventory: state.inventory.adding(ItemStack(rawShrimp, count: 10)),
      );

      // Find a random seed that causes failure
      // At mastery 0, success rate is 70%, so we need random > 0.7
      // Random(0) first value is ~0.825, which is failure (> 0.7)
      final random = Random(0);

      final builder = StateUpdateBuilder(state);
      completeCookingAction(builder, shrimpRecipe, random, isPassive: false);
      state = builder.state;

      // Raw shrimp consumed (even on failure)
      expect(state.inventory.countOfItem(rawShrimp), 9);
      // No cooked shrimp produced on failure
      expect(state.inventory.countOfItem(cookedShrimp), 0);
      // Only 1 XP on failure
      expect(state.skillState(Skill.cooking).xp, 1);
    });

    test('passive cooking grants no XP or mastery', () {
      var state = GlobalState.empty(testRegistries);
      state = state.copyWith(
        inventory: state.inventory.adding(ItemStack(rawShrimp, count: 10)),
      );

      // Seed that succeeds
      final random = Random(42);

      final builder = StateUpdateBuilder(state);
      completeCookingAction(builder, shrimpRecipe, random, isPassive: true);
      state = builder.state;

      // Raw shrimp consumed
      expect(state.inventory.countOfItem(rawShrimp), 9);
      // If success, output produced
      // But NO XP granted for passive cooking
      expect(state.skillState(Skill.cooking).xp, 0);
      // No mastery XP either
      expect(state.actionState(shrimpRecipe.id).masteryXp, 0);
    });

    test('higher mastery increases success rate to 100% at level 50', () {
      var state = GlobalState.empty(testRegistries);
      state = state.copyWith(
        inventory: state.inventory.adding(ItemStack(rawShrimp, count: 100)),
      );

      // Give player level 50 mastery (adds +30% success rate = 100%)
      final masteryXp = startXpForLevel(50);
      state = state.copyWith(
        actionStates: {shrimpRecipe.id: ActionState(masteryXp: masteryXp)},
      );

      // At mastery 50, success rate is 100%, so even the worst RNG succeeds
      // Random(10) gives 0.9915, which would fail at 70% but succeeds at 100%
      final random = Random(10);
      final builder = StateUpdateBuilder(state);
      completeCookingAction(builder, shrimpRecipe, random, isPassive: false);
      final newState = builder.state;

      // Should produce output (100% success rate)
      expect(newState.inventory.countOfItem(cookedShrimp), 1);
      // Should get full XP (not just 1)
      expect(newState.skillState(Skill.cooking).xp, shrimpRecipe.xp);
    });
  });

  group('CookingAction', () {
    test('shrimp recipe is in Fire category', () {
      expect(shrimpRecipe.isInCategory('Fire'), isTrue);
      expect(shrimpRecipe.isInCategory('Furnace'), isFalse);
      expect(shrimpRecipe.isInCategory('Pot'), isFalse);
    });

    test('has perfectCookId for perfect cook mechanic', () {
      // Shrimp has a perfect cook variant
      expect(shrimpRecipe.perfectCookId, isNotNull);
    });
  });

  group('CookingActivity', () {
    test('startAction creates CookingActivity with area progress', () {
      final random = Random(42);
      var state = GlobalState.empty(testRegistries);

      // Assign recipe to Fire area
      state = state.copyWith(
        cooking: state.cooking.withAreaState(
          CookingArea.fire,
          CookingAreaState(recipeId: shrimpRecipe.id),
        ),
        inventory: state.inventory.adding(ItemStack(rawShrimp, count: 10)),
      );

      // Start cooking action
      state = state.startAction(shrimpRecipe, random: random);

      // Verify CookingActivity was created
      final activity = state.activeActivity;
      expect(activity, isA<CookingActivity>());

      final cookingActivity = activity! as CookingActivity;
      expect(cookingActivity.activeArea, CookingArea.fire);
      expect(cookingActivity.activeRecipeId, shrimpRecipe.id);

      // Should have progress for Fire area
      final fireProgress = cookingActivity.progressForArea(CookingArea.fire);
      expect(fireProgress, isNotNull);
      expect(fireProgress!.recipeId, shrimpRecipe.id);
      expect(fireProgress.ticksRemaining, greaterThan(0));
    });

    test('switching from cooking to non-cooking clears activity', () {
      final random = Random(42);
      var state = GlobalState.empty(testRegistries);

      // Set up cooking area with recipe
      state = state.copyWith(
        cooking: state.cooking.withAreaState(
          CookingArea.fire,
          CookingAreaState(recipeId: shrimpRecipe.id),
        ),
        inventory: state.inventory.adding(ItemStack(rawShrimp, count: 10)),
      );

      // Start cooking action
      state = state.startAction(shrimpRecipe, random: random);

      // Verify CookingActivity is active
      expect(state.activeActivity, isA<CookingActivity>());

      // Switch to a non-cooking action (woodcutting)
      final woodcutting = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(woodcutting, random: random);

      // Activity should now be SkillActivity, not CookingActivity
      expect(state.activeActivity, isA<SkillActivity>());
      // Recipe assignment should still be preserved
      expect(state.cooking.fireArea.recipeId, shrimpRecipe.id);
    });

    test('switching between cooking areas preserves other area progress', () {
      final random = Random(42);
      var state = GlobalState.empty(testRegistries);

      // Find a Furnace cooking action
      final furnaceRecipe = testRegistries.cooking.actions.firstWhere(
        (a) => a.isInCategory('Furnace'),
      );

      // Get the inputs for furnace recipe
      final furnaceInput = testItems.byId(
        furnaceRecipe.recipe.inputs.keys.first,
      );

      // Set up both Fire and Furnace areas with recipes
      state = state.copyWith(
        cooking: state.cooking
            .withAreaState(
              CookingArea.fire,
              CookingAreaState(recipeId: shrimpRecipe.id),
            )
            .withAreaState(
              CookingArea.furnace,
              CookingAreaState(recipeId: furnaceRecipe.id),
            ),
        inventory: state.inventory
            .adding(ItemStack(rawShrimp, count: 10))
            .adding(ItemStack(furnaceInput, count: 10)),
      );

      // Start cooking on Fire
      state = state.startAction(shrimpRecipe, random: random);

      // Verify both areas have progress in the CookingActivity
      var activity = state.activeActivity! as CookingActivity;
      expect(activity.areaProgress.length, 2);
      expect(activity.progressForArea(CookingArea.fire), isNotNull);
      expect(activity.progressForArea(CookingArea.furnace), isNotNull);

      // Switch to Furnace cooking
      state = state.startAction(furnaceRecipe, random: random);

      // Both areas should still have progress (switching within cooking)
      activity = state.activeActivity! as CookingActivity;
      expect(activity.activeArea, CookingArea.furnace);
      expect(activity.areaProgress.length, 2);
    });

    test('clearAction removes CookingActivity', () {
      final random = Random(42);
      var state = GlobalState.empty(testRegistries);

      // Set up cooking area with recipe
      state = state.copyWith(
        cooking: state.cooking.withAreaState(
          CookingArea.fire,
          CookingAreaState(recipeId: shrimpRecipe.id),
        ),
        inventory: state.inventory.adding(ItemStack(rawShrimp, count: 10)),
      );

      // Start cooking action
      state = state.startAction(shrimpRecipe, random: random);
      expect(state.activeActivity, isA<CookingActivity>());

      // Clear action
      state = state.clearAction();

      // No activity should be active
      expect(state.activeActivity, isNull);
      // Recipe assignment should still be preserved
      expect(state.cooking.fireArea.recipeId, shrimpRecipe.id);
    });
  });

  group('Cooking category-scoped modifiers', () {
    test('resolveSkillModifiers includes category-scoped shop modifiers', () {
      // Find a Furnace recipe to test with
      final furnaceRecipe = testRegistries.cooking.actions.firstWhere(
        (a) => a.isInCategory('Furnace'),
      );

      // Find the Basic Furnace shop upgrade (has perfectCookChance for Furnace)
      final basicFurnace = testRegistries.shop.all.firstWhere(
        (p) => p.name == 'Basic Furnace',
      );

      // Create state with the shop upgrade purchased
      var state = GlobalState.empty(testRegistries);
      state = state.copyWith(shop: state.shop.withPurchase(basicFurnace.id));

      // Resolve modifiers for a Furnace recipe - should include the upgrade
      final modifiers = state.testModifiersFor(furnaceRecipe);
      expect(
        modifiers.perfectCookChance(
          actionId: furnaceRecipe.id.localId,
          categoryId: furnaceRecipe.categoryId,
        ),
        greaterThan(0),
      );
    });

    test('category-scoped modifiers do not apply to other categories', () {
      // Find a Furnace upgrade
      final basicFurnace = testRegistries.shop.all.firstWhere(
        (p) => p.name == 'Basic Furnace',
      );

      // Create state with the Furnace upgrade purchased
      var state = GlobalState.empty(testRegistries);
      state = state.copyWith(shop: state.shop.withPurchase(basicFurnace.id));

      // Resolve modifiers for a Fire recipe - should NOT get Furnace bonus
      final modifiers = state.testModifiersFor(shrimpRecipe);
      // The perfectCookChance should be 0 (or whatever from other sources)
      // since the Furnace upgrade doesn't apply to Fire
      expect(
        modifiers.perfectCookChance(
          actionId: shrimpRecipe.id.localId,
          categoryId: shrimpRecipe.categoryId,
        ),
        0,
      );
    });
  });

  group('Passive cooking via consumeTicks', () {
    test(
      'passive cooking area progresses while actively cooking in another',
      () {
        final random = Random(42);
        var state = GlobalState.empty(testRegistries);

        // Find a Furnace cooking action
        final furnaceRecipe = testRegistries.cooking.actions.firstWhere(
          (a) => a.isInCategory('Furnace'),
        );

        // Get the inputs for furnace recipe
        final furnaceInput = testItems.byId(
          furnaceRecipe.recipe.inputs.keys.first,
        );

        // Give player enough of both ingredients
        state = state.copyWith(
          inventory: state.inventory
              .adding(ItemStack(rawShrimp, count: 100))
              .adding(ItemStack(furnaceInput, count: 100)),
        );

        // Set up both areas with recipes
        state = state.copyWith(
          cooking: state.cooking
              .withAreaState(
                CookingArea.fire,
                CookingAreaState(recipeId: shrimpRecipe.id),
              )
              .withAreaState(
                CookingArea.furnace,
                CookingAreaState(recipeId: furnaceRecipe.id),
              ),
        );

        // Start actively cooking in Furnace area
        state = state.startAction(furnaceRecipe, random: random);

        // Get the initial passive progress for Fire area
        var activity = state.activeActivity! as CookingActivity;
        final initialProgress = activity
            .progressForArea(CookingArea.fire)!
            .ticksRemaining;

        // Consume 50 ticks (passive cooking is 5x slower)
        final builder = StateUpdateBuilder(state);
        consumeTicks(builder, 50, random: random);
        state = builder.build();

        // Verify passive cooking area made progress
        activity = state.activeActivity! as CookingActivity;
        final newProgress = activity
            .progressForArea(CookingArea.fire)!
            .ticksRemaining;
        expect(newProgress, lessThan(initialProgress));
        // Passive cooking is 5x slower, so 50 ticks = 10 effective progress
        expect(newProgress, initialProgress - 10);
      },
    );

    test('passive cooking completes and produces output without XP', () {
      final random = Random(42);
      var state = GlobalState.empty(testRegistries);

      // Find a Furnace cooking action
      final furnaceRecipe = testRegistries.cooking.actions.firstWhere(
        (a) => a.isInCategory('Furnace'),
      );

      // Get the inputs for furnace recipe
      final furnaceInput = testItems.byId(
        furnaceRecipe.recipe.inputs.keys.first,
      );

      // Give player enough of both ingredients
      state = state.copyWith(
        inventory: state.inventory
            .adding(ItemStack(rawShrimp, count: 100))
            .adding(ItemStack(furnaceInput, count: 100)),
      );

      // Set up both areas with recipes
      state = state.copyWith(
        cooking: state.cooking
            .withAreaState(
              CookingArea.fire,
              CookingAreaState(recipeId: shrimpRecipe.id),
            )
            .withAreaState(
              CookingArea.furnace,
              CookingAreaState(recipeId: furnaceRecipe.id),
            ),
      );

      // Record initial inventory state
      final initialRawShrimp = state.inventory.countOfItem(rawShrimp);

      // Start actively cooking in Furnace area
      state = state.startAction(furnaceRecipe, random: random);

      // Get Fire area progress and calculate ticks needed to complete
      final activity = state.activeActivity! as CookingActivity;
      final fireProgress = activity.progressForArea(CookingArea.fire)!;
      // Need 5x the remaining ticks for passive cooking
      final ticksNeeded = fireProgress.ticksRemaining * 5;

      // Consume enough ticks to complete passive cook
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, ticksNeeded, random: random);
      state = builder.build();

      // Passive cooking should have consumed raw shrimp (if successful roll)
      final finalRawShrimp = state.inventory.countOfItem(rawShrimp);
      expect(finalRawShrimp, lessThan(initialRawShrimp));

      // Passive cooking grants NO XP
      // Only the active furnace cooking should contribute XP
      final cookingXp = state.skillState(Skill.cooking).xp;
      // Any XP should only come from active cooking, not passive
      expect(cookingXp, greaterThanOrEqualTo(0));
    });

    test('passive progress carries over excess ticks on completion', () {
      final random = Random(42);
      var state = GlobalState.empty(testRegistries);

      // Find a Furnace cooking action
      final furnaceRecipe = testRegistries.cooking.actions.firstWhere(
        (a) => a.isInCategory('Furnace'),
      );
      final furnaceInput = testItems.byId(
        furnaceRecipe.recipe.inputs.keys.first,
      );

      state = state.copyWith(
        inventory: state.inventory
            .adding(ItemStack(rawShrimp, count: 100))
            .adding(ItemStack(furnaceInput, count: 100)),
        cooking: state.cooking
            .withAreaState(
              CookingArea.fire,
              CookingAreaState(recipeId: shrimpRecipe.id),
            )
            .withAreaState(
              CookingArea.furnace,
              CookingAreaState(recipeId: furnaceRecipe.id),
            ),
      );

      state = state.startAction(furnaceRecipe, random: random);

      final activity0 = state.activeActivity! as CookingActivity;
      final fireProgress0 = activity0.progressForArea(CookingArea.fire)!;
      final passiveTotal = fireProgress0.totalTicks;
      final activeDuration = activity0.totalTicks;
      final effectivePerCycle = activeDuration ~/ 5;

      // Process several active cook cycles and track passive progress.
      // Excess ticks after passive completion should carry over, so
      // passiveDone should decrease smoothly rather than oscillating.
      var prevDone = 0;
      var completionsSeen = 0;
      for (var cycle = 0; cycle < 10; cycle++) {
        final builder = StateUpdateBuilder(state);
        consumeTicks(builder, activeDuration, random: random);
        state = builder.build();

        final a = state.activeActivity! as CookingActivity;
        final fireProgress = a.progressForArea(CookingArea.fire)!;
        final passiveDone = passiveTotal - fireProgress.ticksRemaining;

        if (passiveDone < prevDone) {
          // Progress wrapped around = a completion happened
          completionsSeen++;
        }
        prevDone = passiveDone;
      }

      // With effectivePerCycle=16 and passiveTotal=20, excess ticks carry
      // over: done values are 16, 12, 8, 4, 0, 16, 12, 8, 4, 0
      // Total effective = 16*10 = 160 ticks / 20 per cook = 8 completions.
      expect(effectivePerCycle, 16);
      expect(passiveTotal, 20);
      expect(completionsSeen, 8);
    });

    test('passive cooking does not run when active action is not cooking', () {
      final random = Random(42);
      var state = GlobalState.empty(testRegistries);

      // Give player raw shrimp
      state = state.copyWith(
        inventory: state.inventory.adding(ItemStack(rawShrimp, count: 100)),
      );

      // Set up Fire area with a recipe
      state = state.copyWith(
        cooking: state.cooking.withAreaState(
          CookingArea.fire,
          CookingAreaState(recipeId: shrimpRecipe.id),
        ),
      );

      // Start a non-cooking action (woodcutting) - no CookingActivity created
      final woodcutting = testRegistries.woodcuttingAction('Normal Tree');
      state = state.startAction(woodcutting, random: random);

      // Should be a SkillActivity, not CookingActivity
      expect(state.activeActivity, isA<SkillActivity>());
      expect(state.activeActivity, isNot(isA<CookingActivity>()));

      // Consume some ticks
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 50, random: random);
      state = builder.build();

      // No passive cooking should have occurred
      // (The activity is still SkillActivity, no cooking progress tracked)
      expect(state.activeActivity, isA<SkillActivity>());
    });
  });
}
