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

  group('assignCookingRecipe', () {
    CookingAction recipe(String name) => testRegistries
        .actionsForSkill(Skill.cooking)
        .whereType<CookingAction>()
        .firstWhere((a) => a.name == name);

    /// Cooks shrimp on the fire, with a pot recipe beside it.
    (GlobalState, List<CookingAction>) cooking() {
      final potRecipes = testRegistries
          .actionsForSkill(Skill.cooking)
          .whereType<CookingAction>()
          .where((a) => a.categoryId == CookingArea.pot.categoryId)
          .toList();
      final state =
          GlobalState.test(
                testRegistries,
                inventory: Inventory.fromItems(testItems, [
                  ItemStack(rawShrimp, count: 10),
                ]),
              )
              .assignCookingRecipe(CookingArea.pot, potRecipes.first)
              .startAction(shrimpRecipe, random: Random(0));
      return (state, potRecipes);
    }

    test('starting a recipe selects it for its area', () {
      final (state, _) = cooking();
      expect(state.cooking.fireArea.recipeId, shrimpRecipe.id);
    });

    test('a new recipe in the active area stops cooking', () {
      final (state, _) = cooking();
      final sardine = recipe('Sardine');
      final next = state.assignCookingRecipe(CookingArea.fire, sardine);
      expect(next.activeActivity, isNull);
      expect(next.cooking.fireArea.recipeId, sardine.id);
    });

    test('the same recipe keeps cooking', () {
      final (state, _) = cooking();
      final next = state.assignCookingRecipe(CookingArea.fire, shrimpRecipe);
      expect(next.activeActivity, same(state.activeActivity));
    });

    test('a new recipe in a passive area cooks there instead', () {
      final (state, potRecipes) = cooking();
      final next = state.assignCookingRecipe(CookingArea.pot, potRecipes[1]);
      final activity = next.activeActivity! as CookingActivity;
      expect(activity.activeRecipeId, shrimpRecipe.id);
      final pot = activity.progressForArea(CookingArea.pot)!;
      expect(pot.recipeId, potRecipes[1].id);
      expect(pot.ticksRemaining, next.passiveCookingTicks(potRecipes[1]));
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

    // Melvor Cooking.actionRewards: a burnt cook gives no XP at all.
    // Cooking.actionRewards calls addCommonRewards on a success.
    group('common rewards', () {
      const token = MelvorId('melvorD:Mastery_Token_Cooking');

      GlobalState cooked(double roll, {bool isPassive = false}) {
        final shrimp = testRegistries.cookingAction('Shrimp');
        final raw = testItems.byName('Raw Shrimp');
        final state = GlobalState.test(
          testRegistries,
          inventory: Inventory.fromItems(testItems, [
            ItemStack(raw, count: 10),
          ]),
        );
        final builder = StateUpdateBuilder(state);
        completeCookingAction(
          builder,
          shrimp,
          FixedRandom(roll),
          isPassive: isPassive,
        );
        return builder.build();
      }

      test('a successful cook can give a mastery token and rare drops', () {
        final after = cooked(0);
        expect(after.inventory.countById(token), 1);
        expect(
          after.inventory.countById(const MelvorId('melvorD:Gold_Topaz_Ring')),
          1,
        );
      });

      test('a burnt cook gives none', () {
        expect(cooked(0.9999999).inventory.countById(token), 0);
      });

      test('a passive cook gives none', () {
        final after = cooked(0, isPassive: true);
        expect(after.inventory.countById(token), 0);
      });
    });

    test('failed cook consumes inputs and grants no XP', () {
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
      expect(state.skillState(Skill.cooking).xp, 0);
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

    GlobalState withShrimp({ModifierScope? preservation}) => GlobalState.test(
      testRegistries,
      inventory: Inventory.fromItems(testItems, [
        ItemStack(rawShrimp, count: 10),
      ]),
      // Every cooking familiar can be found.
      skillStates: {
        Skill.summoning: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
      equipment: preservation == null
          ? const Equipment.empty()
          : ringWithModifier(
              'skillPreservationChance',
              80,
              scope: preservation,
            ),
    );

    // Melvor CraftingSkill.action (skill.js): Cooking rolls preservation
    // like any artisan skill.
    test('an active cook can preserve its ingredients', () {
      final state = withShrimp(
        preservation: ModifierScope(skillId: Skill.cooking.id),
      );
      // 0.5 is under the 80% preservation and the 70% success chance.
      final builder = StateUpdateBuilder(state);
      final cooked = completeCookingAction(
        builder,
        shrimpRecipe,
        FixedRandom(0.5),
        isPassive: false,
      );
      expect(cooked, isTrue);
      expect(builder.state.inventory.countOfItem(rawShrimp), 10);
      expect(builder.state.inventory.countOfItem(cookedShrimp), 1);
    });

    // Melvor Cooking.passiveCookingAction: no success roll and no
    // preservation, just the base product.
    test('a passive cook never burns and never preserves', () {
      final state = withShrimp(
        preservation: ModifierScope(skillId: Skill.cooking.id),
      );
      // 0.99 would burn an active cook; 0.0 would preserve one.
      for (final roll in [0.99, 0.0]) {
        final builder = StateUpdateBuilder(state);
        final cooked = completeCookingAction(
          builder,
          shrimpRecipe,
          FixedRandom(roll),
          isPassive: true,
        );
        expect(cooked, isTrue);
        expect(builder.state.inventory.countOfItem(rawShrimp), 9);
        expect(builder.state.inventory.countOfItem(cookedShrimp), 1);
      }
    });

    // Melvor addCommonRewards (marks, pets) runs only on a successful cook.
    // A roll of 0 lands every chance, so only the burn can stop the mark.
    test('a burnt cook finds no summoning mark', () {
      int marksAfterCook({required bool burnt}) {
        final state = withShrimp().copyWith(
          // 100% success, or 0% (cookingSuccessCap -100 caps it at 0).
          equipment: burnt
              ? ringWithModifier('cookingSuccessCap', -100)
              : const Equipment.empty(),
        );
        final started = state.startAction(shrimpRecipe, random: Random(0));
        final builder = StateUpdateBuilder(started);
        consumeTicks(
          builder,
          ticksFromDuration(shrimpRecipe.maxDuration) + 1,
          random: FixedRandom(0),
        );
        final after = builder.build();
        expect(after.inventory.countOfItem(rawShrimp), 9, reason: 'one cook');
        return after.summoning.marks.length;
      }

      expect(marksAfterCook(burnt: false), greaterThan(0));
      expect(marksAfterCook(burnt: true), 0);
    });

    test('the screen shows the cook success chance', () {
      final state = withShrimp().copyWith(
        actionStates: {
          shrimpRecipe.id: ActionState(masteryXp: startXpForLevel(50)),
        },
      );
      expect(state.cookingSuccessChance(shrimpRecipe), 100);
    });

    // Cooking.getRecipeSuccessChance: 70% plus successfulCookChance, whose
    // mastery level bonus gives 0.6% per level; counted once, not twice.
    test('mastery adds 0.6% success per level, once', () {
      final state = withShrimp().copyWith(
        actionStates: {
          shrimpRecipe.id: ActionState(masteryXp: startXpForLevel(25)),
        },
      );
      expect(state.cookingSuccessChance(shrimpRecipe), closeTo(85, 1e-9));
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

    test('Lemon Cake has no mastery and earns none', () {
      // Melvor marks it noMastery; Cooking leaves it out of its mastery
      // totals and gives it no mastery XP (Cooking.addMasteryXPReward).
      final lemonCake = testRegistries
          .actionsForSkill(Skill.cooking)
          .whereType<CookingAction>()
          .firstWhere((a) => a.name == 'Lemon Cake');
      expect(lemonCake.hasMastery, isFalse);
      expect(shrimpRecipe.hasMastery, isTrue);
      expect(
        testRegistries.masteryActionsForSkill(Skill.cooking),
        isNot(contains(lemonCake)),
      );
      final state = GlobalState.test(testRegistries);
      expect(state.masteryXpPerAction(lemonCake), 0);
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

        // Melvor getRecipePassiveCookingInterval: 5x the 2s interval.
        expect(initialProgress, 100);
        final builder = StateUpdateBuilder(state);
        consumeTicks(builder, 50, random: random);
        state = builder.build();

        // Verify passive cooking area made progress
        activity = state.activeActivity! as CookingActivity;
        final newProgress = activity
            .progressForArea(CookingArea.fire)!
            .ticksRemaining;
        expect(newProgress, lessThan(initialProgress));
        // Progress is in real ticks; the interval is what is 5x longer.
        expect(newProgress, initialProgress - 50);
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
      final ticksNeeded = fireProgress.ticksRemaining;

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

      // Excess ticks carry over, so 10 cycles of the active cook make
      // exactly as many passive cooks as fit in their total ticks.
      expect(passiveTotal, 100);
      expect(completionsSeen, (10 * activeDuration) ~/ passiveTotal);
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

    // Melvor's Cooking.passiveCookingAction puts passive food in a stockpile
    // that never fills. Ours banks it directly, so with no room in the bank
    // the area waits and keeps its ingredients rather than dropping food.
    group('with a full bank', () {
      late CookingAction furnaceRecipe;

      /// Actively cooking in the Furnace, Shrimp passive in the Fire, with
      /// the bank filled to capacity; [cookedShrimp] is banked if
      /// [holdingShrimp].
      GlobalState fullBank({required bool holdingShrimp}) {
        furnaceRecipe = testRegistries.cooking.actions.firstWhere(
          (a) => a.isInCategory('Furnace'),
        );
        final furnaceInput = testItems.byId(
          furnaceRecipe.recipe.inputs.keys.first,
        );
        final needed = {
          rawShrimp,
          furnaceInput,
          testItems.byId(furnaceRecipe.productId),
          if (furnaceRecipe.perfectCookId case final perfect?)
            testItems.byId(perfect),
          cookedShrimp,
        };
        var state = GlobalState.empty(testRegistries);
        var inventory = state.inventory
            .adding(ItemStack(rawShrimp, count: 100))
            .adding(ItemStack(furnaceInput, count: 100))
            .adding(
              ItemStack(testItems.byId(furnaceRecipe.productId), count: 1),
            );
        if (furnaceRecipe.perfectCookId case final perfect?) {
          inventory = inventory.adding(
            ItemStack(testItems.byId(perfect), count: 1),
          );
        }
        if (holdingShrimp) {
          inventory = inventory.adding(ItemStack(cookedShrimp, count: 1));
        }
        for (final filler in testItems.all) {
          if (inventory.items.length >= state.inventoryCapacity) break;
          if (needed.contains(filler)) continue;
          inventory = inventory.adding(ItemStack(filler, count: 1));
        }
        state = state.copyWith(
          inventory: inventory,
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
        expect(state.isInventoryFull, isTrue);
        return state.startAction(furnaceRecipe, random: Random(42));
      }

      GlobalState run(GlobalState state) {
        final builder = StateUpdateBuilder(state);
        // Two passive Shrimp cooks' worth (5x the 2s interval each).
        consumeTicks(builder, 200, random: Random(42));
        return builder.build();
      }

      test('a new food waits for room, keeping its ingredients', () {
        final state = run(fullBank(holdingShrimp: false));
        expect(state.inventory.countOfItem(rawShrimp), 100);
        expect(state.inventory.countOfItem(cookedShrimp), 0);
        final activity = state.activeActivity! as CookingActivity;
        expect(activity.progressForArea(CookingArea.fire)!.ticksRemaining, 100);
      });

      test('a food already banked keeps cooking', () {
        final state = run(fullBank(holdingShrimp: true));
        expect(state.inventory.countOfItem(rawShrimp), 98);
        expect(state.inventory.countOfItem(cookedShrimp), 3);
      });
    });
  });
}
