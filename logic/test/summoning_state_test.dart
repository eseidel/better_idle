// cspell:words succesful
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Items for the fromJson tests: logs sell under the 20 GP floor.
Item _itemById(MelvorId itemId) => Item.test(
  itemId.name,
  gp:
      const {
        'melvorD:Normal_Logs': 1,
        'melvorD:Oak_Logs': 1,
        'melvorD:Mithril_Bar': 30,
        'melvorD:Dragon_Bar': 2000,
      }[itemId.fullId] ??
      20,
  itemType: itemId.fullId.contains('Summoning_Shard') ? 'Shard' : null,
);

void main() {
  group('SummoningAction.fromJson', () {
    // Melvor summoning.js addNonShardCosts: 1000 GP worth of the item,
    // valuing it at no less than 20 GP, rounded up.
    test('non-shard quantity is 1000 / max(20, sellsFor): cheap logs', () {
      final json = {
        'id': 'TestFamiliar',
        'level': 1,
        'productID': 'melvorF:Test_Familiar',
        'baseQuantity': 25,
        'baseExperience': 5,
        'itemCosts': [
          {'id': 'melvorF:Summoning_Shard_Green', 'quantity': 6},
        ],
        'nonShardItemCosts': ['melvorD:Normal_Logs', 'melvorD:Oak_Logs'],
        'tier': 1,
        'skillIDs': ['melvorD:Woodcutting'],
      };

      final action = SummoningAction.fromJson(
        json,
        namespace: 'melvorF',
        itemById: _itemById,
      );

      expect(action.recipe.alternatives, isNotNull);
      expect(action.recipe.alternatives!.length, 2);

      // Logs sell for 1 GP, floored at 20: 1000 / 20 = 50.
      final firstRecipe = action.recipe.alternatives!.first;
      const logsId = MelvorId('melvorD:Normal_Logs');
      expect(firstRecipe.inputs[logsId], 50);
    });

    test('non-shard quantity rounds up: 1000 / 30', () {
      final json = {
        'id': 'TestFamiliar2',
        'level': 45,
        'productID': 'melvorF:Test_Familiar_2',
        'baseQuantity': 25,
        'baseExperience': 25,
        'itemCosts': [
          {'id': 'melvorF:Summoning_Shard_Blue', 'quantity': 10},
        ],
        'nonShardItemCosts': ['melvorD:Mithril_Bar'],
        'tier': 2,
        'skillIDs': ['melvorD:Smithing'],
      };

      final action = SummoningAction.fromJson(
        json,
        namespace: 'melvorF',
        itemById: _itemById,
      );

      expect(action.recipe.alternatives, isNotNull);
      final recipe = action.recipe.alternatives!.first;
      const barId = MelvorId('melvorD:Mithril_Bar');
      expect(recipe.inputs[barId], 34);
    });

    test('a valuable non-shard item costs at least 1', () {
      final json = {
        'id': 'TestFamiliar3',
        'level': 85,
        'productID': 'melvorF:Test_Familiar_3',
        'baseQuantity': 25,
        'baseExperience': 50,
        'itemCosts': [
          {'id': 'melvorF:Summoning_Shard_Red', 'quantity': 14},
        ],
        'nonShardItemCosts': ['melvorD:Dragon_Bar'],
        'tier': 3,
        'skillIDs': ['melvorD:Smithing'],
      };

      final action = SummoningAction.fromJson(
        json,
        namespace: 'melvorF',
        itemById: _itemById,
      );

      expect(action.recipe.alternatives, isNotNull);
      final recipe = action.recipe.alternatives!.first;
      const barId = MelvorId('melvorD:Dragon_Bar');
      expect(recipe.inputs[barId], 1);
    });

    test('default tier is 1 when not specified', () {
      final json = {
        'id': 'TestFamiliar',
        'level': 1,
        'productID': 'melvorF:Test_Familiar',
        'baseQuantity': 25,
        'baseExperience': 5,
        'itemCosts': [
          {'id': 'melvorF:Summoning_Shard_Green', 'quantity': 6},
        ],
        'nonShardItemCosts': ['melvorD:Normal_Logs'],
        // No tier specified
        'skillIDs': ['melvorD:Woodcutting'],
      };

      final action = SummoningAction.fromJson(
        json,
        namespace: 'melvorF',
        itemById: _itemById,
      );

      expect(action.tier, 1);
    });

    test('parses currencyCosts (e.g. Leprechaun GP cost)', () {
      final json = {
        'id': 'Leprechaun',
        'level': 45,
        'productID': 'melvorF:Summoning_Familiar_Leprechaun',
        'baseQuantity': 25,
        'baseExperience': 23,
        'itemCosts': [
          {'id': 'melvorF:Summoning_Shard_Green', 'quantity': 8},
        ],
        'nonShardItemCosts': <String>[],
        'tier': 2,
        'skillIDs': ['melvorD:Thieving'],
        'currencyCosts': [
          {'id': 'melvorD:GP', 'quantity': 1000},
        ],
      };

      final action = SummoningAction.fromJson(
        json,
        namespace: 'melvorF',
        itemById: _itemById,
      );

      expect(action.recipe.currencyCosts.gpCost, 1000);
      expect(action.recipe.currencyCosts.costs, hasLength(1));
      expect(action.recipe.currencyCosts.costs.first.currency, Currency.gp);
    });

    test('currencyCosts defaults to empty when absent', () {
      final json = {
        'id': 'TestFamiliar',
        'level': 1,
        'productID': 'melvorF:Test_Familiar',
        'baseQuantity': 25,
        'baseExperience': 5,
        'itemCosts': [
          {'id': 'melvorF:Summoning_Shard_Green', 'quantity': 6},
        ],
        'nonShardItemCosts': ['melvorD:Normal_Logs'],
        'tier': 1,
        'skillIDs': ['melvorD:Woodcutting'],
      };

      final action = SummoningAction.fromJson(
        json,
        namespace: 'melvorF',
        itemById: _itemById,
      );

      expect(action.recipe.currencyCosts.isEmpty, isTrue);
    });
  });

  group('markLevelForCount', () {
    test('returns 0 for no marks', () {
      expect(markLevelForCount(0), 0);
    });

    test('returns 1 for 1 mark', () {
      expect(markLevelForCount(1), 1);
    });

    test('returns 1 for 5 marks', () {
      expect(markLevelForCount(5), 1);
    });

    test('returns 2 for 6 marks', () {
      expect(markLevelForCount(6), 2);
    });

    test('returns 2 for 15 marks', () {
      expect(markLevelForCount(15), 2);
    });

    test('returns 3 for 16 marks', () {
      expect(markLevelForCount(16), 3);
    });

    test('returns 4 for 31 marks', () {
      expect(markLevelForCount(31), 4);
    });

    test('returns 5 for 46 marks', () {
      expect(markLevelForCount(46), 5);
    });

    test('returns 6 for 61 marks', () {
      expect(markLevelForCount(61), 6);
    });

    test('returns 6 for marks above 61', () {
      expect(markLevelForCount(100), 6);
    });
  });

  group('SummoningState', () {
    const familiarId1 = MelvorId('melvorF:Summoning_Familiar_Ent');
    const familiarId2 = MelvorId('melvorF:Summoning_Familiar_Golbin_Thief');

    test('empty state has no marks', () {
      const state = SummoningState.empty();
      expect(state.isEmpty, true);
      expect(state.marksFor(familiarId1), 0);
      expect(state.markLevel(familiarId1), 0);
      expect(state.canCraftTablet(familiarId1), false);
    });

    test('withMarks adds marks to familiar', () {
      const state = SummoningState.empty();
      final newState = state.withMarks(familiarId1, 5);

      expect(newState.marksFor(familiarId1), 5);
      expect(newState.markLevel(familiarId1), 1);
      expect(newState.canCraftTablet(familiarId1), true);
    });

    test('withMarks accumulates marks', () {
      const state = SummoningState.empty();
      final state1 = state.withMarks(familiarId1, 5);
      final state2 = state1.withMarks(familiarId1, 10);

      expect(state2.marksFor(familiarId1), 15);
      expect(state2.markLevel(familiarId1), 2);
    });

    test('marks are tracked per familiar', () {
      const state = SummoningState.empty();
      final newState = state
          .withMarks(familiarId1, 10)
          .withMarks(familiarId2, 20);

      expect(newState.marksFor(familiarId1), 10);
      expect(newState.marksFor(familiarId2), 20);
      expect(newState.markLevel(familiarId1), 2);
      expect(newState.markLevel(familiarId2), 3);
    });

    test('withTabletCrafted marks familiar as crafted', () {
      const state = SummoningState.empty();
      final newState = state
          .withMarks(familiarId1, 1)
          .withTabletCrafted(familiarId1);

      expect(newState.hasCrafted(familiarId1), true);
      expect(newState.hasCrafted(familiarId2), false);
    });

    test('isMarkDiscoveryBlocked returns true when 1+ marks but no tablet', () {
      const state = SummoningState.empty();
      final stateWithMark = state.withMarks(familiarId1, 1);

      // Has a mark but no tablet crafted -> blocked
      expect(stateWithMark.isMarkDiscoveryBlocked(familiarId1), true);
    });

    test('isMarkDiscoveryBlocked returns false when no marks', () {
      const state = SummoningState.empty();
      expect(state.isMarkDiscoveryBlocked(familiarId1), false);
    });

    test('isMarkDiscoveryBlocked returns false after crafting tablet', () {
      const state = SummoningState.empty();
      final newState = state
          .withMarks(familiarId1, 1)
          .withTabletCrafted(familiarId1);

      expect(newState.isMarkDiscoveryBlocked(familiarId1), false);
    });

    group('JSON serialization', () {
      test('empty state round-trips correctly', () {
        const original = SummoningState.empty();
        final json = original.toJson();
        final loaded = SummoningState.fromJson(json);

        expect(loaded.isEmpty, true);
        expect(loaded.marks, isEmpty);
        expect(loaded.hasCraftedTablet, isEmpty);
      });

      test('state with marks round-trips correctly', () {
        const original = SummoningState.empty();
        final withMarks = original
            .withMarks(familiarId1, 15)
            .withMarks(familiarId2, 6);

        final json = withMarks.toJson();
        final loaded = SummoningState.fromJson(json);

        expect(loaded.marksFor(familiarId1), 15);
        expect(loaded.marksFor(familiarId2), 6);
        expect(loaded.markLevel(familiarId1), 2);
        expect(loaded.markLevel(familiarId2), 2);
      });

      test('state with crafted tablets round-trips correctly', () {
        const original = SummoningState.empty();
        final withCrafted = original
            .withMarks(familiarId1, 1)
            .withTabletCrafted(familiarId1);

        final json = withCrafted.toJson();
        final loaded = SummoningState.fromJson(json);

        expect(loaded.hasCrafted(familiarId1), true);
        expect(loaded.hasCrafted(familiarId2), false);
      });

      test('maybeFromJson returns null for null input', () {
        expect(SummoningState.maybeFromJson(null), isNull);
      });

      test('maybeFromJson parses valid input', () {
        const original = SummoningState.empty();
        final withMarks = original.withMarks(familiarId1, 10);
        final json = withMarks.toJson();

        final loaded = SummoningState.maybeFromJson(json);
        expect(loaded, isNotNull);
        expect(loaded!.marksFor(familiarId1), 10);
      });
    });

    group('copyWith', () {
      test('creates a copy with new marks', () {
        const state = SummoningState.empty();
        final stateWithMarks = state.withMarks(familiarId1, 5);

        final copied = stateWithMarks.copyWith(marks: {familiarId2: 10});

        expect(copied.marksFor(familiarId1), 0);
        expect(copied.marksFor(familiarId2), 10);
      });

      test('preserves values when not overridden', () {
        const state = SummoningState.empty();
        final stateWithData = state
            .withMarks(familiarId1, 5)
            .withTabletCrafted(familiarId1);

        final copied = stateWithData.copyWith();

        expect(copied.marksFor(familiarId1), 5);
        expect(copied.hasCrafted(familiarId1), true);
      });
    });
  });

  group('markDiscoveryChance', () {
    test('tier 1 familiar with 3 second action has expected chance', () {
      // Formula: actionTime / ((tier + 1)² × 200)
      // 3 / ((1 + 1)² × 200) = 3 / (4 × 200) = 3 / 800 = 0.00375
      final chance = markDiscoveryChance(
        actionTimeSeconds: 3,
        tier: 1,
        equipmentModifier: 1,
      );
      expect(chance, closeTo(0.00375, 0.0001));
    });

    test('tier 2 familiar has lower chance than tier 1', () {
      final chanceTier1 = markDiscoveryChance(
        actionTimeSeconds: 3,
        tier: 1,
        equipmentModifier: 1,
      );
      final chanceTier2 = markDiscoveryChance(
        actionTimeSeconds: 3,
        tier: 2,
        equipmentModifier: 1,
      );
      expect(chanceTier2, lessThan(chanceTier1));
    });

    test('tier 3 familiar has lowest chance', () {
      final chanceTier1 = markDiscoveryChance(
        actionTimeSeconds: 3,
        tier: 1,
        equipmentModifier: 1,
      );
      final chanceTier3 = markDiscoveryChance(
        actionTimeSeconds: 3,
        tier: 3,
        equipmentModifier: 1,
      );
      // Tier 3: 3 / ((3 + 1)² × 200) = 3 / (16 × 200) = 3 / 3200 = 0.0009375
      expect(chanceTier3, closeTo(0.0009375, 0.0001));
      expect(chanceTier3, lessThan(chanceTier1));
    });

    test('longer actions have higher discovery chance', () {
      final chance3s = markDiscoveryChance(
        actionTimeSeconds: 3,
        tier: 1,
        equipmentModifier: 1,
      );
      final chance6s = markDiscoveryChance(
        actionTimeSeconds: 6,
        tier: 1,
        equipmentModifier: 1,
      );
      expect(chance6s, closeTo(chance3s * 2, 0.0001));
    });

    test('equipment modifier increases chance', () {
      final baseChance = markDiscoveryChance(
        actionTimeSeconds: 3,
        tier: 1,
        equipmentModifier: 1,
      );
      final boostedChance = markDiscoveryChance(
        actionTimeSeconds: 3,
        tier: 1,
        equipmentModifier: 2.5,
      );
      expect(boostedChance, closeTo(baseChance * 2.5, 0.0001));
    });
  });

  group('Gated tablet creation', () {
    late SummoningAction summoningAction;

    /// Summoning high enough for any familiar, so marks and costs gate.
    const summoning99 = {
      Skill.summoning: SkillState(xp: 13034431, masteryPoolXp: 0),
    };

    setUpAll(() async {
      await loadTestRegistries();
      // Get a summoning action from the registry
      summoningAction = testRegistries.summoning.actions.first;
    });

    test('canStartAction returns false without marks', () {
      final state = GlobalState.test(testRegistries);
      expect(state.canStartAction(summoningAction), isFalse);
    });

    test('canStartAction returns true with at least 1 mark', () {
      final summoningState = const SummoningState.empty().withMarks(
        summoningAction.productId,
        1,
      );
      // Give the player enough ingredients to craft
      final inventory = Inventory.empty(testItems);
      var inventoryWithItems = inventory;
      for (final input in summoningAction.recipe.inputs.entries) {
        final item = testItems.byId(input.key);
        inventoryWithItems = inventoryWithItems.adding(
          ItemStack(item, count: input.value * 10),
        );
      }

      final state = GlobalState.test(
        testRegistries,
        summoning: summoningState,
        inventory: inventoryWithItems,
      );
      expect(state.canStartAction(summoningAction), isTrue);
    });

    test(
      'canStartAction returns false without ingredients even with marks',
      () {
        final summoningState = const SummoningState.empty().withMarks(
          summoningAction.productId,
          1,
        );
        final state = GlobalState.test(
          testRegistries,
          summoning: summoningState,
          // Empty inventory - no ingredients
        );
        expect(state.canStartAction(summoningAction), isFalse);
      },
    );

    test('canStartAction returns false when missing required currency', () {
      // Find a familiar with a currency cost (e.g. Leprechaun costs 1000 GP).
      final pricedAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.recipe.currencyCosts.gpCost > 0,
      );

      final summoningState = const SummoningState.empty().withMarks(
        pricedAction.productId,
        1,
      );

      // Stock all required input items but provide no GP.
      var inventory = Inventory.empty(testItems);
      for (final input in pricedAction.recipe.inputs.entries) {
        final item = testItems.byId(input.key);
        inventory = inventory.adding(ItemStack(item, count: input.value * 10));
      }

      final broke = GlobalState.test(
        testRegistries,
        skillStates: summoning99,
        summoning: summoningState,
        inventory: inventory,
      );
      expect(broke.canStartAction(pricedAction), isFalse);

      final flush = GlobalState.test(
        testRegistries,
        skillStates: summoning99,
        summoning: summoningState,
        inventory: inventory,
        gp: pricedAction.recipe.currencyCosts.gpCost,
      );
      expect(flush.canStartAction(pricedAction), isTrue);
    });

    test('crafting deducts the currency cost', () {
      final pricedAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.recipe.currencyCosts.gpCost > 0,
      );
      final cost = pricedAction.recipe.currencyCosts.gpCost;

      final summoningState = const SummoningState.empty().withMarks(
        pricedAction.productId,
        1,
      );

      // Stock plenty of inputs and enough GP for several crafts.
      var inventory = Inventory.empty(testItems);
      for (final input in pricedAction.recipe.inputs.entries) {
        final item = testItems.byId(input.key);
        inventory = inventory.adding(ItemStack(item, count: input.value * 100));
      }

      final state = GlobalState.test(
        testRegistries,
        skillStates: summoning99,
        summoning: summoningState,
        inventory: inventory,
        gp: cost * 10,
      ).startAction(pricedAction, random: Random(42));

      final builder = StateUpdateBuilder(state);
      // Each tablet takes 5s; consume ~10s worth of ticks => >=1 craft.
      consumeTicks(builder, 100, random: Random(42));
      final after = builder.build();

      final crafts = (cost * 10 - after.gp) ~/ cost;
      expect(crafts, greaterThan(0));
      // GP should drop by exactly cost * crafts (no partial deductions).
      expect(after.gp, cost * 10 - cost * crafts);
    });
  });

  group('Tablet Equipment', () {
    late Item tablet;
    late SummoningAction summoningAction;

    setUpAll(() async {
      await loadTestRegistries();
      // Get a summoning action and its product (tablet)
      summoningAction = testRegistries.summoning.actions.first;
      tablet = testItems.byId(summoningAction.productId);
    });

    test('isSummonTablet returns true for tablet items', () {
      expect(tablet.isSummonTablet, isTrue);
    });

    test('isSummonTablet returns false for non-tablet items', () {
      final logs = testItems.byName('Normal Logs');
      expect(logs.isSummonTablet, isFalse);
    });

    test('equipSummonTablet equips tablet with count', () {
      const equipment = Equipment.empty();

      final (newEquipment, previousStack) = equipment.equipSummonTablet(
        tablet,
        EquipmentSlot.summon1,
        25,
      );

      expect(newEquipment.gearInSlot(EquipmentSlot.summon1), tablet);
      expect(newEquipment.summonCountInSlot(EquipmentSlot.summon1), 25);
      expect(previousStack, isNull);
    });

    test('equipSummonTablet returns previous tablet stack', () {
      const equipment = Equipment.empty();

      // Equip first tablet
      final (equippedOnce, _) = equipment.equipSummonTablet(
        tablet,
        EquipmentSlot.summon1,
        25,
      );

      // Equip different tablet (using same for simplicity, but with diff count)
      final (equippedTwice, previousStack) = equippedOnce.equipSummonTablet(
        tablet,
        EquipmentSlot.summon1,
        50,
      );

      expect(previousStack, isNotNull);
      expect(previousStack!.item, tablet);
      expect(previousStack.count, 25);
      expect(equippedTwice.summonCountInSlot(EquipmentSlot.summon1), 50);
    });

    test('unequipSummonTablet returns tablet stack', () {
      const equipment = Equipment.empty();

      final (equipped, _) = equipment.equipSummonTablet(
        tablet,
        EquipmentSlot.summon1,
        25,
      );

      final result = equipped.unequipSummonTablet(EquipmentSlot.summon1);

      expect(result, isNotNull);
      final (stack, newEquipment) = result!;
      expect(stack.item, tablet);
      expect(stack.count, 25);
      expect(newEquipment.gearInSlot(EquipmentSlot.summon1), isNull);
      expect(newEquipment.summonCountInSlot(EquipmentSlot.summon1), 0);
    });

    test('unequipSummonTablet returns null for empty slot', () {
      const equipment = Equipment.empty();

      final result = equipment.unequipSummonTablet(EquipmentSlot.summon1);

      expect(result, isNull);
    });

    test('consumeSummonCharges decrements count', () {
      const equipment = Equipment.empty();

      final (equipped, _) = equipment.equipSummonTablet(
        tablet,
        EquipmentSlot.summon1,
        25,
      );

      final afterConsume = equipped.consumeSummonCharges(
        EquipmentSlot.summon1,
        5,
      );

      expect(afterConsume.summonCountInSlot(EquipmentSlot.summon1), 20);
      expect(afterConsume.gearInSlot(EquipmentSlot.summon1), tablet);
    });

    test('consumeSummonCharges unequips when depleted', () {
      const equipment = Equipment.empty();

      final (equipped, _) = equipment.equipSummonTablet(
        tablet,
        EquipmentSlot.summon1,
        5,
      );

      final afterConsume = equipped.consumeSummonCharges(
        EquipmentSlot.summon1,
        5,
      );

      expect(afterConsume.gearInSlot(EquipmentSlot.summon1), isNull);
      expect(afterConsume.summonCountInSlot(EquipmentSlot.summon1), 0);
    });

    test('consumeSummonCharges unequips when over-consuming', () {
      const equipment = Equipment.empty();

      final (equipped, _) = equipment.equipSummonTablet(
        tablet,
        EquipmentSlot.summon1,
        3,
      );

      final afterConsume = equipped.consumeSummonCharges(
        EquipmentSlot.summon1,
        10,
      );

      expect(afterConsume.gearInSlot(EquipmentSlot.summon1), isNull);
      expect(afterConsume.summonCountInSlot(EquipmentSlot.summon1), 0);
    });

    test('summon slots can have different tablets', () {
      const equipment = Equipment.empty();

      final (equipped1, _) = equipment.equipSummonTablet(
        tablet,
        EquipmentSlot.summon1,
        25,
      );

      final (equipped2, _) = equipped1.equipSummonTablet(
        tablet,
        EquipmentSlot.summon2,
        50,
      );

      expect(equipped2.gearInSlot(EquipmentSlot.summon1), tablet);
      expect(equipped2.summonCountInSlot(EquipmentSlot.summon1), 25);
      expect(equipped2.gearInSlot(EquipmentSlot.summon2), tablet);
      expect(equipped2.summonCountInSlot(EquipmentSlot.summon2), 50);
    });

    test('equipment toJson/fromJson preserves summon counts', () {
      const equipment = Equipment.empty();

      final (equipped, _) = equipment.equipSummonTablet(
        tablet,
        EquipmentSlot.summon1,
        42,
      );

      final json = equipped.toJson();
      final loaded = Equipment.fromJson(testItems, json);

      expect(loaded.gearInSlot(EquipmentSlot.summon1), tablet);
      expect(loaded.summonCountInSlot(EquipmentSlot.summon1), 42);
    });

    test('equipSummonTablet throws for non-summon slot', () {
      const equipment = Equipment.empty();

      expect(
        () => equipment.equipSummonTablet(tablet, EquipmentSlot.weapon, 25),
        throwsArgumentError,
      );
    });

    test('isSummonSlot returns true only for summon slots', () {
      expect(EquipmentSlot.summon1.isSummonSlot, isTrue);
      expect(EquipmentSlot.summon2.isSummonSlot, isTrue);
      expect(EquipmentSlot.weapon.isSummonSlot, isFalse);
      expect(EquipmentSlot.helmet.isSummonSlot, isFalse);
    });
  });

  group('Charge Consumption', () {
    late Item entTablet; // Ent is relevant to Woodcutting
    late SkillAction woodcuttingAction;

    setUpAll(() async {
      await loadTestRegistries();
      // Get the Ent summoning tablet (relevant to Woodcutting)
      final entAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.markSkillIds.contains(Skill.woodcutting.id),
      );
      entTablet = testItems.byId(entAction.productId);

      // Get a woodcutting action for testing
      woodcuttingAction = testRegistries.woodcutting.actions.first;
    });

    test('skill action consumes 1 charge from equipped tablets', () {
      // Set up state with equipped tablet
      const equipment = Equipment.empty();
      final (equippedEquipment, _) = equipment.equipSummonTablet(
        entTablet,
        EquipmentSlot.summon1,
        10,
      );

      // Give player enough inputs for the action
      var inventory = Inventory.empty(testItems);
      for (final input in woodcuttingAction.recipe.inputs.entries) {
        final item = testItems.byId(input.key);
        inventory = inventory.adding(ItemStack(item, count: input.value * 100));
      }

      final state = GlobalState.test(
        testRegistries,
        equipment: equippedEquipment,
        inventory: inventory,
      ).startAction(woodcuttingAction, random: Random(42));

      // Run enough ticks to complete one action
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 1000, random: Random(42));
      final newState = builder.build();

      // Should have consumed at least 1 charge (could be more if multiple
      // actions completed)
      expect(
        newState.equipment.summonCountInSlot(EquipmentSlot.summon1),
        lessThan(10),
      );
    });

    test('charges deplete and tablet unequips', () {
      // Set up state with equipped tablet with only 2 charges
      const equipment = Equipment.empty();
      final (equippedEquipment, _) = equipment.equipSummonTablet(
        entTablet,
        EquipmentSlot.summon1,
        2,
      );

      // Give player enough inputs for the action
      var inventory = Inventory.empty(testItems);
      for (final input in woodcuttingAction.recipe.inputs.entries) {
        final item = testItems.byId(input.key);
        inventory = inventory.adding(ItemStack(item, count: input.value * 100));
      }

      final state = GlobalState.test(
        testRegistries,
        equipment: equippedEquipment,
        inventory: inventory,
      ).startAction(woodcuttingAction, random: Random(42));

      // Run enough ticks for several actions to deplete the tablet
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 5000, random: Random(42));
      final newState = builder.build();

      // Tablet should be unequipped (0 charges)
      expect(newState.equipment.summonCountInSlot(EquipmentSlot.summon1), 0);
      expect(newState.equipment.gearInSlot(EquipmentSlot.summon1), isNull);
    });

    test('both summon slots consume charges', () {
      // Set up state with tablets in both slots
      const equipment = Equipment.empty();
      final (equipped1, _) = equipment.equipSummonTablet(
        entTablet,
        EquipmentSlot.summon1,
        10,
      );
      final (equipped2, _) = equipped1.equipSummonTablet(
        entTablet,
        EquipmentSlot.summon2,
        10,
      );

      // Give player enough inputs for the action
      var inventory = Inventory.empty(testItems);
      for (final input in woodcuttingAction.recipe.inputs.entries) {
        final item = testItems.byId(input.key);
        inventory = inventory.adding(ItemStack(item, count: input.value * 100));
      }

      final state = GlobalState.test(
        testRegistries,
        equipment: equipped2,
        inventory: inventory,
      ).startAction(woodcuttingAction, random: Random(42));

      // Run enough ticks to complete one action
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 1000, random: Random(42));
      final newState = builder.build();

      // Both slots should have consumed charges
      expect(
        newState.equipment.summonCountInSlot(EquipmentSlot.summon1),
        lessThan(10),
      );
      expect(
        newState.equipment.summonCountInSlot(EquipmentSlot.summon2),
        lessThan(10),
      );
    });

    test('combat action consumes charges from relevant familiar', () {
      // Get a combat familiar (Wolf - relevant to melee via Attack skill)
      final wolfAction = testRegistries.summoning.actions.firstWhere(
        (a) =>
            a.name.contains('Wolf') && a.markSkillIds.contains(Skill.attack.id),
      );
      final wolfTablet = testItems.byId(wolfAction.productId);

      // Set up state with Wolf tablet equipped
      const equipment = Equipment.empty();
      final (equippedEquipment, _) = equipment.equipSummonTablet(
        wolfTablet,
        EquipmentSlot.summon1,
        10,
      );

      // Get a weak monster for combat
      final combatAction = testRegistries.combatAction('Plant');

      // Give player enough health to survive combat
      final state = GlobalState.test(
        testRegistries,
        equipment: equippedEquipment,
      ).startAction(combatAction, random: Random(42));

      // Run enough ticks for player to attack (default attack speed is ~2.4s)
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 100, random: Random(42));
      final newState = builder.build();

      // Wolf tablet should have consumed charges during combat
      // (charges consumed on each player attack)
      expect(
        newState.equipment.summonCountInSlot(EquipmentSlot.summon1),
        lessThan(10),
      );
    });

    test('combat action does not consume charges from irrelevant familiar', () {
      // Ent is a woodcutting familiar - not relevant to combat
      final entAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.markSkillIds.contains(Skill.woodcutting.id),
      );
      final entTablet = testItems.byId(entAction.productId);

      // Set up state with Ent tablet equipped
      const equipment = Equipment.empty();
      final (equippedEquipment, _) = equipment.equipSummonTablet(
        entTablet,
        EquipmentSlot.summon1,
        10,
      );

      // Get a weak monster for combat
      final combatAction = testRegistries.combatAction('Plant');

      final state = GlobalState.test(
        testRegistries,
        equipment: equippedEquipment,
      ).startAction(combatAction, random: Random(42));

      // Run enough ticks for player to attack multiple times
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 100, random: Random(42));
      final newState = builder.build();

      // Ent tablet should NOT have consumed charges during combat
      expect(newState.equipment.summonCountInSlot(EquipmentSlot.summon1), 10);
    });

    test('irrelevant familiar does not consume charges', () {
      // Get a combat familiar (Golbin Thief - relevant to Attack/Strength/Defence)
      final combatAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.markSkillIds.contains(Skill.attack.id),
      );
      final combatTablet = testItems.byId(combatAction.productId);

      // Set up state with combat tablet equipped
      const equipment = Equipment.empty();
      final (equippedEquipment, _) = equipment.equipSummonTablet(
        combatTablet,
        EquipmentSlot.summon1,
        10,
      );

      // Give player enough inputs for woodcutting
      var inventory = Inventory.empty(testItems);
      for (final input in woodcuttingAction.recipe.inputs.entries) {
        final item = testItems.byId(input.key);
        inventory = inventory.adding(ItemStack(item, count: input.value * 100));
      }

      final state = GlobalState.test(
        testRegistries,
        equipment: equippedEquipment,
        inventory: inventory,
      ).startAction(woodcuttingAction, random: Random(42));

      // Run enough ticks to complete several actions
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 5000, random: Random(42));
      final newState = builder.build();

      // Combat tablet should NOT have consumed charges while woodcutting.
      expect(newState.equipment.summonCountInSlot(EquipmentSlot.summon1), 10);
    });
  });

  group('Familiar Modifier Bonuses', () {
    late Item
    entTablet; // Ent has additionalPrimaryProductChance for Woodcutting
    late SkillAction woodcuttingAction;

    setUpAll(() async {
      await loadTestRegistries();
      // Get the Ent summoning tablet (relevant to Woodcutting)
      final entAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.markSkillIds.contains(Skill.woodcutting.id),
      );
      entTablet = testItems.byId(entAction.productId);

      // Get a woodcutting action for testing
      woodcuttingAction = testRegistries.woodcutting.actions.first;
    });

    test('relevant familiar modifiers are included in skill modifiers', () {
      // Set up state with Ent tablet equipped
      const equipment = Equipment.empty();
      final (equippedEquipment, _) = equipment.equipSummonTablet(
        entTablet,
        EquipmentSlot.summon1,
        10,
      );

      final state = GlobalState.test(
        testRegistries,
        equipment: equippedEquipment,
      );

      // Resolve modifiers for woodcutting action
      final modifiers = state.testModifiersFor(woodcuttingAction);

      // Ent provides additionalPrimaryProductChance of 10
      expect(
        modifiers.additionalPrimaryProductChance(
          skillId: woodcuttingAction.skill.id,
        ),
        10,
      );
    });

    test('irrelevant familiar modifiers are NOT included', () {
      // Get a combat familiar (Golbin Thief - relevant to Attack/Strength/Defence)
      final combatAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.markSkillIds.contains(Skill.attack.id),
      );
      final combatTablet = testItems.byId(combatAction.productId);

      // Set up state with combat tablet equipped
      const equipment = Equipment.empty();
      final (equippedEquipment, _) = equipment.equipSummonTablet(
        combatTablet,
        EquipmentSlot.summon1,
        10,
      );

      final state = GlobalState.test(
        testRegistries,
        equipment: equippedEquipment,
      );

      // Resolve modifiers for woodcutting action
      final modifiers = state.testModifiersFor(woodcuttingAction);

      // Combat familiar should NOT contribute to woodcutting
      // (Golbin Thief has flatCurrencyGainOnEnemyHit, not relevant here)
      expect(
        modifiers.additionalPrimaryProductChance(
          skillId: woodcuttingAction.skill.id,
        ),
        0,
      );
    });

    test('combat familiar modifiers are included in combat modifiers', () {
      // Get a combat familiar with combat modifiers (e.g., Wolf with lifesteal)
      final wolfAction = testRegistries.summoning.actions.firstWhere(
        (a) =>
            a.name.contains('Wolf') && a.markSkillIds.contains(Skill.attack.id),
      );
      final wolfTablet = testItems.byId(wolfAction.productId);

      // Set up state with Wolf tablet equipped
      const equipment = Equipment.empty();
      final (equippedEquipment, _) = equipment.equipSummonTablet(
        wolfTablet,
        EquipmentSlot.summon1,
        10,
      );

      final state = GlobalState.test(
        testRegistries,
        equipment: equippedEquipment,
      );

      // Resolve combat modifiers
      final modifiers = state.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );

      // Wolf provides lifesteal of 2
      expect(modifiers.lifesteal, 2);
    });

    test('a skilling familiar keeps its modifiers in combat, scoped to its '
        'skill (Player.addEquippedItemModifiers)', () {
      // Set up state with Ent tablet equipped (woodcutting familiar)
      const equipment = Equipment.empty();
      final (equippedEquipment, _) = equipment.equipSummonTablet(
        entTablet,
        EquipmentSlot.summon1,
        10,
      );

      final state = GlobalState.test(
        testRegistries,
        equipment: equippedEquipment,
      );

      // Resolve combat modifiers
      final modifiers = state.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );

      // Melvor's one player modifier table holds every equipped
      // familiar's modifiers; Ent's are scoped to Woodcutting, so only
      // Woodcutting reads them.
      expect(
        modifiers.additionalPrimaryProductChance(skillId: Skill.woodcutting.id),
        10,
      );
      expect(
        modifiers.additionalPrimaryProductChance(skillId: Skill.mining.id),
        0,
      );
    });

    test('melee familiar applies when using melee attack style', () {
      // Minotaur is a melee familiar (Strength skill)
      final minotaurAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.name.contains('Minotaur'),
      );
      final minotaurTablet = testItems.byId(minotaurAction.productId);

      const equipment = Equipment.empty();
      final (equippedEquipment, _) = equipment.equipSummonTablet(
        minotaurTablet,
        EquipmentSlot.summon1,
        10,
      );

      // Default attack style is melee (stab)
      final state = GlobalState.test(
        testRegistries,
        equipment: equippedEquipment,
      );

      final modifiers = state.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );

      // Minotaur provides meleeMaxHit and meleeAccuracyRating
      expect(modifiers.meleeMaxHit, 3);
      expect(modifiers.meleeAccuracyRating, 3);
    });

    test('a melee familiar keeps its melee-only modifiers with a ranged '
        'attack style', () {
      // Minotaur is a melee familiar (Strength skill)
      final minotaurAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.name.contains('Minotaur'),
      );
      final minotaurTablet = testItems.byId(minotaurAction.productId);

      const equipment = Equipment.empty();
      final (equippedEquipment, _) = equipment.equipSummonTablet(
        minotaurTablet,
        EquipmentSlot.summon1,
        10,
      );

      // Use ranged attack style
      final state = GlobalState.test(
        testRegistries,
        equipment: equippedEquipment,
        attackStyle: AttackStyle.accurate, // Ranged style
      );

      final modifiers = state.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );

      // Melvor applies every equipped familiar's modifiers; Minotaur's are
      // melee max hit and accuracy, which a ranged attack does not read.
      expect(modifiers.meleeMaxHit, 3);
      expect(modifiers.meleeAccuracyRating, 3);
      expect(modifiers.rangedMaxHit, 0);
    });

    test('ranged familiar applies when using ranged attack style', () {
      // Centaur is a ranged familiar
      final centaurAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.name.contains('Centaur'),
      );
      final centaurTablet = testItems.byId(centaurAction.productId);

      const equipment = Equipment.empty();
      final (equippedEquipment, _) = equipment.equipSummonTablet(
        centaurTablet,
        EquipmentSlot.summon1,
        10,
      );

      final state = GlobalState.test(
        testRegistries,
        equipment: equippedEquipment,
        attackStyle: AttackStyle.accurate, // Ranged style
      );

      final modifiers = state.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );

      // Centaur provides rangedMaxHit and rangedAccuracyRating
      expect(modifiers.rangedMaxHit, 3);
      expect(modifiers.rangedAccuracyRating, 3);
    });

    test('defence familiar applies to all combat types', () {
      // Yak is a Defence familiar - applies to all combat
      final yakAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.name.contains('Yak'),
      );
      final yakTablet = testItems.byId(yakAction.productId);

      const equipment = Equipment.empty();
      final (equippedEquipment, _) = equipment.equipSummonTablet(
        yakTablet,
        EquipmentSlot.summon1,
        10,
      );

      // Test with melee
      final meleeState = GlobalState.test(
        testRegistries,
        equipment: equippedEquipment,
      );
      expect(
        meleeState
            .createCombatModifierProvider(
              conditionContext: ConditionContext.empty,
            )
            .flatResistance,
        1,
      );

      // Test with ranged
      final rangedState = GlobalState.test(
        testRegistries,
        equipment: equippedEquipment,
        attackStyle: AttackStyle.accurate,
      );
      expect(
        rangedState
            .createCombatModifierProvider(
              conditionContext: ConditionContext.empty,
            )
            .flatResistance,
        1,
      );

      // Test with magic
      final magicState = GlobalState.test(
        testRegistries,
        equipment: equippedEquipment,
        attackStyle: AttackStyle.standard,
      );
      expect(
        magicState
            .createCombatModifierProvider(
              conditionContext: ConditionContext.empty,
            )
            .flatResistance,
        1,
      );
    });
  });

  group('Summoning Synergies', () {
    late Item golbinThiefTablet;
    late Item occultistTablet;
    late SummoningAction golbinThiefAction;
    late SummoningAction occultistAction;

    setUpAll(() async {
      await loadTestRegistries();
      // Get Golbin Thief and Occultist familiars (they have a synergy)
      golbinThiefAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.name.contains('Golbin Thief'),
      );
      occultistAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.name.contains('Occultist'),
      );

      golbinThiefTablet = testItems.byId(golbinThiefAction.productId);
      occultistTablet = testItems.byId(occultistAction.productId);
    });

    test('no synergy when only one tablet equipped', () {
      const equipment = Equipment.empty();
      final (equipped, _) = equipment.equipSummonTablet(
        golbinThiefTablet,
        EquipmentSlot.summon1,
        10,
      );

      // Even with high mark levels, no synergy with only one tablet
      final summoningState = const SummoningState.empty().withMarks(
        golbinThiefAction.productId,
        61,
      ); // Mark level 6

      final state = GlobalState.test(
        testRegistries,
        equipment: equipped,
        summoning: summoningState,
      );

      expect(state.getActiveSynergy(), isNull);
    });

    test('no synergy when mark levels too low', () {
      const equipment = Equipment.empty();
      final (equipped1, _) = equipment.equipSummonTablet(
        golbinThiefTablet,
        EquipmentSlot.summon1,
        10,
      );
      final (equipped2, _) = equipped1.equipSummonTablet(
        occultistTablet,
        EquipmentSlot.summon2,
        10,
      );

      // Tier 1 familiars need mark level 2 (6 marks); 5 is level 1.
      final summoningState = const SummoningState.empty()
          .withMarks(golbinThiefAction.productId, 5)
          .withMarks(occultistAction.productId, 6);

      final state = GlobalState.test(
        testRegistries,
        equipment: equipped2,
        summoning: summoningState,
      );

      expect(state.getActiveSynergy(), isNull);
    });

    test('tier 1 pair activates at mark level 2 for both familiars', () {
      const equipment = Equipment.empty();
      final (equipped1, _) = equipment.equipSummonTablet(
        golbinThiefTablet,
        EquipmentSlot.summon1,
        10,
      );
      final (equipped2, _) = equipped1.equipSummonTablet(
        occultistTablet,
        EquipmentSlot.summon2,
        10,
      );

      // Mark level 2 for both (6 marks = level 2).
      final summoningState = const SummoningState.empty()
          .withMarks(golbinThiefAction.productId, 6)
          .withMarks(occultistAction.productId, 6);

      final state = GlobalState.test(
        testRegistries,
        equipment: equipped2,
        summoning: summoningState,
      );

      final synergy = state.getActiveSynergy();
      expect(synergy, isNotNull);
      // Golbin Thief + Occultist has currencyGainOnMonsterKillBasedOnEvasion
      expect(synergy!.modifiers.modifiers, isNotEmpty);
    });

    // Melvor summoning.js isSynergyUnlocked: mark1.tier < markLevel(mark2)
    // && mark2.tier < markLevel(mark1).
    group('isSynergyUnlocked', () {
      SummoningAction familiar(String id) =>
          testRegistries.summoning.byId(MelvorId('melvorF:$id'))!;

      GlobalState withMarks(Map<SummoningAction, int> marks) {
        var summoning = const SummoningState.empty();
        for (final entry in marks.entries) {
          summoning = summoning.withMarks(entry.key.productId, entry.value);
        }
        return GlobalState.test(testRegistries, summoning: summoning);
      }

      test('a tier 3 partner needs mark level 4 on the other familiar', () {
        final ent = familiar('Ent'); // tier 1
        final bear = familiar('Bear'); // tier 3
        expect(ent.tier, 1);
        expect(bear.tier, 3);
        // Ent level 3 (16 marks) is not above Bear's tier 3.
        expect(
          withMarks({ent: 16, bear: 6}).isSynergyUnlocked(ent, bear),
          isFalse,
        );
        // Ent level 4 (31 marks), Bear level 2 (above Ent's tier 1).
        final state = withMarks({ent: 31, bear: 6});
        expect(state.isSynergyUnlocked(ent, bear), isTrue);
        expect(state.isSynergyUnlocked(bear, ent), isTrue);
        // Bear level 1 is not above Ent's tier 1.
        expect(
          withMarks({ent: 31, bear: 5}).isSynergyUnlocked(ent, bear),
          isFalse,
        );
      });

      test('synergyMarksNeeded counts marks to pass the partner tier', () {
        final ent = familiar('Ent'); // tier 1
        final bear = familiar('Bear'); // tier 3
        // Ent needs mark level 4 (31 marks); Bear needs level 2 (6 marks).
        final none = withMarks({});
        expect(none.synergyMarksNeeded(ent, bear), 31);
        expect(none.synergyMarksNeeded(bear, ent), 6);
        final some = withMarks({ent: 20, bear: 9});
        expect(some.synergyMarksNeeded(ent, bear), 11);
        expect(some.synergyMarksNeeded(bear, ent), 0);
      });
    });

    test('a synergy trigger reads as words', () {
      expect(ConsumesOnType.farmingPlantAction.label, 'Farming plant action');
      expect(ConsumesOnType.playerAttack.label, 'Player attack');
    });

    test('synergy modifiers are included in resolved modifiers', () {
      const equipment = Equipment.empty();
      final (equipped1, _) = equipment.equipSummonTablet(
        golbinThiefTablet,
        EquipmentSlot.summon1,
        10,
      );
      final (equipped2, _) = equipped1.equipSummonTablet(
        occultistTablet,
        EquipmentSlot.summon2,
        10,
      );

      // Mark level 3 for both
      final summoningState = const SummoningState.empty()
          .withMarks(golbinThiefAction.productId, 16)
          .withMarks(occultistAction.productId, 16);

      final state = GlobalState.test(
        testRegistries,
        equipment: equipped2,
        summoning: summoningState,
      );

      // Verify synergy is active
      expect(state.getActiveSynergy(), isNotNull);

      // Resolve combat modifiers - synergy modifiers should be included
      final modifiers = state.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );

      // The Golbin Thief + Occultist synergy provides
      // currencyGainOnMonsterKillBasedOnEvasion which should be in modifiers
      expect(
        modifiers.currencyGainOnMonsterKillBasedOnEvasion(
          currency: Currency.gp,
        ),
        greaterThan(0),
      );
    });

    test('synergy registry finds synergies correctly', () {
      // Test the synergy lookup directly
      final synergy = testRegistries.summoningSynergies.findSynergy(
        golbinThiefAction.summonId,
        occultistAction.summonId,
      );
      expect(synergy, isNotNull);

      // Test reverse order
      final synergyReverse = testRegistries.summoningSynergies.findSynergy(
        occultistAction.summonId,
        golbinThiefAction.summonId,
      );
      expect(synergyReverse, isNotNull);

      // Both should be the same synergy
      expect(synergy, equals(synergyReverse));
    });

    test('real Ent+Bear synergy has Bird Nest Potion conditional', () {
      // Ent + Bear synergy in the real Melvor data has a PotionUsedCondition
      // for Bird Nest Potion that grants flatBaseRandomProductQuantity.
      const entId = MelvorId('melvorF:Ent');
      const bearId = MelvorId('melvorF:Bear');
      final synergy = testRegistries.summoningSynergies.findSynergy(
        entId,
        bearId,
      );
      expect(synergy, isNotNull, reason: 'Ent+Bear synergy should exist');
      expect(
        synergy!.conditionalModifiers,
        isNotEmpty,
        reason: 'Should have conditional modifiers',
      );

      final potionCond = synergy.conditionalModifiers.firstWhere(
        (c) => c.condition is PotionUsedCondition,
      );
      final condition = potionCond.condition as PotionUsedCondition;
      expect(condition.recipeId, const MelvorId('melvorF:Bird_Nest_Potion'));
      expect(potionCond.modifiers.modifiers, isNotEmpty);
    });

    test('fromJson parses consumesOn entries', () {
      final json = {
        'summonIDs': ['melvorF:Ent', 'melvorF:Bear'],
        'modifiers': <String, dynamic>{},
        'consumesOn': [
          {'type': 'WoodcuttingAction'},
          {'type': 'PlayerSummonAttack'},
          {
            'type': 'ThievingAction',
            'succesful': true,
            'npcIDs': ['melvorF:LUMBERJACK'],
          },
        ],
      };
      final synergy = SummoningSynergy.fromJson(json, namespace: 'melvorF');

      expect(synergy.consumesOn, hasLength(3));
      expect(synergy.appliesTo(ConsumesOnType.woodcuttingAction), true);
      expect(synergy.appliesTo(ConsumesOnType.thievingAction), true);
      expect(synergy.appliesTo(ConsumesOnType.miningAction), false);
      expect(synergy.appliesTo(ConsumesOnType.playerSummonAttack), true);

      // Verify detailed fields on thieving entry.
      final thieving = synergy.consumesOn.firstWhere(
        (e) => e.type == ConsumesOnType.thievingAction,
      );
      expect(thieving.successful, true);
      expect(thieving.npcIds, [const MelvorId('melvorF:LUMBERJACK')]);
    });

    test('real Ent+Bear synergy consumesOn parsed from data', () {
      const entId = MelvorId('melvorF:Ent');
      const bearId = MelvorId('melvorF:Bear');
      final synergy = testRegistries.summoningSynergies.findSynergy(
        entId,
        bearId,
      );
      expect(synergy, isNotNull);
      // Ent+Bear consumesOn includes WoodcuttingAction.
      expect(synergy!.appliesTo(ConsumesOnType.woodcuttingAction), true);
      expect(synergy.appliesTo(ConsumesOnType.miningAction), false);
    });

    test('fromJson parses conditionalModifiers', () {
      final json = {
        'summonIDs': ['melvorF:GolbinThief', 'melvorF:Occultist'],
        'modifiers': <String, dynamic>{},
        'conditionalModifiers': [
          {
            'condition': {
              'type': 'PotionUsed',
              'recipeID': 'melvorF:Bird_Nest_Potion',
            },
            'modifiers': {
              'increasedChanceToPreserveNest': [
                {'value': 50},
              ],
            },
          },
        ],
      };

      final synergy = SummoningSynergy.fromJson(json, namespace: 'melvorF');

      expect(synergy.conditionalModifiers, hasLength(1));
      final condMod = synergy.conditionalModifiers.first;
      expect(condMod.condition, isA<PotionUsedCondition>());
      final condition = condMod.condition as PotionUsedCondition;
      expect(condition.recipeId, const MelvorId('melvorF:Bird_Nest_Potion'));
      expect(condMod.modifiers.modifiers, isNotEmpty);
    });

    test('synergy conditional modifiers apply when condition met', () {
      const potionRecipeId = MelvorId('melvorF:TestPotion');

      // Create a synergy with a PotionUsed conditional modifier
      const synergy = SummoningSynergy(
        summonIds: [
          MelvorId('melvorF:GolbinThief'),
          MelvorId('melvorF:Occultist'),
        ],
        modifiers: ModifierDataSet([]),
        conditionalModifiers: [
          ConditionalModifier(
            condition: PotionUsedCondition(recipeId: potionRecipeId),
            modifiers: ModifierDataSet([
              ModifierData(
                name: 'increasedGPFromMonsters',
                entries: [ModifierEntry(value: 25)],
              ),
            ]),
          ),
        ],
      );

      // Without matching condition — conditional modifier should not apply
      final modsNoMatch = synergy.conditionalModifiers
          .where((c) => ConditionContext.empty.evaluate(c.condition))
          .toList();
      expect(modsNoMatch, isEmpty);

      // With matching potion condition
      final context = ConditionContext(activePotionRecipes: {potionRecipeId});
      final modsMatch = synergy.conditionalModifiers
          .where((c) => context.evaluate(c.condition))
          .toList();
      expect(modsMatch, hasLength(1));
      expect(
        modsMatch.first.modifiers.modifiers.first.name,
        'increasedGPFromMonsters',
      );
      expect(modsMatch.first.modifiers.modifiers.first.entries.first.value, 25);
    });

    test('combat synergy not active during woodcutting, tablets apply', () {
      // Golbin Thief + Occultist is a combat synergy. During woodcutting
      // neither familiar is relevant and the synergy should not activate.
      // Equip an Ent (relevant to woodcutting) in slot 1 and verify its
      // individual modifiers still apply when slot 2 has a combat familiar
      // with no synergy to Ent.
      final entAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.markSkillIds.contains(Skill.woodcutting.id),
      );
      final entTablet = testItems.byId(entAction.productId);

      const equipment = Equipment.empty();
      final (equipped1, _) = equipment.equipSummonTablet(
        entTablet,
        EquipmentSlot.summon1,
        10,
      );
      final (equipped2, _) = equipped1.equipSummonTablet(
        golbinThiefTablet,
        EquipmentSlot.summon2,
        10,
      );

      final summoningState = const SummoningState.empty()
          .withMarks(entAction.productId, 31)
          .withMarks(golbinThiefAction.productId, 16);

      final state = GlobalState.test(
        testRegistries,
        equipment: equipped2,
        summoning: summoningState,
      );

      // No synergy between Ent and Golbin Thief.
      expect(state.getActiveSynergy(), isNull);

      final wcAction = testRegistries.woodcutting.actions.first;
      final modifiers = state.testModifiersFor(wcAction);

      // Ent's individual modifier applies since no synergy is active.
      expect(
        modifiers.additionalPrimaryProductChance(skillId: wcAction.skill.id),
        10,
      );
    });

    test("a synergy adds to the familiars' own modifiers", () {
      // Melvor adds every equipped familiar's modifiers
      // (Player.addEquippedItemModifiers) and the synergy's on top
      // (addSummonSynergyModifiers).
      final entAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.markSkillIds.contains(Skill.woodcutting.id),
      );
      final entTablet = testItems.byId(entAction.productId);

      // Find a familiar that forms a woodcutting synergy with Ent.
      SummoningSynergy? wcSynergy;
      SummoningAction? partnerAction;
      for (final syn in testRegistries.summoningSynergies.all) {
        if (!syn.appliesTo(ConsumesOnType.woodcuttingAction)) continue;
        if (!syn.summonIds.contains(entAction.summonId)) continue;
        wcSynergy = syn;
        final partnerId = syn.summonIds.firstWhere(
          (id) => id != entAction.summonId,
        );
        partnerAction = testRegistries.summoning.actions.firstWhere(
          (a) => a.summonId == partnerId,
        );
        break;
      }
      // Skip if no woodcutting synergy exists for Ent in test data.
      if (wcSynergy == null || partnerAction == null) return;

      final partnerTablet = testItems.byId(partnerAction.productId);

      const equipment = Equipment.empty();
      final (equipped1, _) = equipment.equipSummonTablet(
        entTablet,
        EquipmentSlot.summon1,
        10,
      );
      final (equipped2, _) = equipped1.equipSummonTablet(
        partnerTablet,
        EquipmentSlot.summon2,
        10,
      );

      final summoningState = const SummoningState.empty()
          .withMarks(entAction.productId, 31)
          .withMarks(partnerAction.productId, 16);

      final state = GlobalState.test(
        testRegistries,
        equipment: equipped2,
        summoning: summoningState,
      );

      final wcAction = testRegistries.woodcutting.actions.first;
      final modifiers = state.createActionModifierProvider(
        wcAction,
        conditionContext: ConditionContext.empty,
        consumesOnType: ConsumesOnType.woodcuttingAction,
      );

      // Ent's own additionalPrimaryProductChance still applies.
      expect(
        modifiers.additionalPrimaryProductChance(skillId: wcAction.skill.id),
        10,
      );
    });
  });

  group('Synergy Charge Consumption', () {
    late Item entTablet;
    late Item bearTablet;
    late SummoningAction entAction;
    late SummoningAction bearAction;
    late SkillAction woodcuttingAction;

    setUpAll(() async {
      await loadTestRegistries();
      entAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.markSkillIds.contains(Skill.woodcutting.id),
      );
      entTablet = testItems.byId(entAction.productId);

      // Bear is a combat familiar (relevant to Strength).
      bearAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.name.contains('Bear'),
      );
      bearTablet = testItems.byId(bearAction.productId);

      woodcuttingAction = testRegistries.woodcutting.actions.first;
    });

    test('synergy consumes charges from both tablets on matching action', () {
      // Equip Ent (slot1, woodcutting) + Bear (slot2, combat).
      const equipment = Equipment.empty();
      final (eq1, _) = equipment.equipSummonTablet(
        entTablet,
        EquipmentSlot.summon1,
        20,
      );
      final (eq2, _) = eq1.equipSummonTablet(
        bearTablet,
        EquipmentSlot.summon2,
        20,
      );

      // Activate synergy: mark level >= 3 for both.
      final summoningState = const SummoningState.empty()
          .withMarks(entAction.productId, 31)
          .withMarks(bearAction.productId, 31);

      var inventory = Inventory.empty(testItems);
      for (final input in woodcuttingAction.recipe.inputs.entries) {
        final item = testItems.byId(input.key);
        inventory = inventory.adding(ItemStack(item, count: input.value * 100));
      }

      final state = GlobalState.test(
        testRegistries,
        equipment: eq2,
        summoning: summoningState,
        inventory: inventory,
      ).startAction(woodcuttingAction, random: Random(42));

      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 1000, random: Random(42));
      final newState = builder.build();

      final entRemaining = newState.equipment.summonCountInSlot(
        EquipmentSlot.summon1,
      );
      final bearRemaining = newState.equipment.summonCountInSlot(
        EquipmentSlot.summon2,
      );

      // Both tablets should have consumed charges.
      expect(entRemaining, lessThan(20));
      expect(bearRemaining, lessThan(20));

      // Ent is relevant to woodcutting (base + synergy = 2 per action),
      // Bear is only consumed for the synergy (1 per action).
      // So Ent should have consumed more charges than Bear.
      expect(entRemaining, lessThan(bearRemaining));
    });

    test('without synergy, irrelevant tablet does not consume charges', () {
      // Equip Ent (slot1) + Bear (slot2) but without mark levels for synergy.
      const equipment = Equipment.empty();
      final (eq1, _) = equipment.equipSummonTablet(
        entTablet,
        EquipmentSlot.summon1,
        10,
      );
      final (eq2, _) = eq1.equipSummonTablet(
        bearTablet,
        EquipmentSlot.summon2,
        10,
      );

      // Mark levels too low for synergy (need 16 for level 3).
      final summoningState = const SummoningState.empty()
          .withMarks(entAction.productId, 5)
          .withMarks(bearAction.productId, 5);

      var inventory = Inventory.empty(testItems);
      for (final input in woodcuttingAction.recipe.inputs.entries) {
        final item = testItems.byId(input.key);
        inventory = inventory.adding(ItemStack(item, count: input.value * 100));
      }

      final state = GlobalState.test(
        testRegistries,
        equipment: eq2,
        summoning: summoningState,
        inventory: inventory,
      ).startAction(woodcuttingAction, random: Random(42));

      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 1000, random: Random(42));
      final newState = builder.build();

      // Ent is relevant to woodcutting, should consume charges.
      expect(
        newState.equipment.summonCountInSlot(EquipmentSlot.summon1),
        lessThan(10),
      );
      // Bear is NOT relevant to woodcutting, should NOT consume charges.
      expect(newState.equipment.summonCountInSlot(EquipmentSlot.summon2), 10);
    });
  });

  // Melvor summoning.js addNonShardCosts and modifyCurrencyCost, on the real
  // data.
  group('summoning costs in game data', () {
    setUpAll(loadTestRegistries);

    SummoningAction familiar(String id) =>
        testRegistries.summoning.byId(MelvorId('melvorF:$id'))!;

    test('Golbin Thief costs 50 Bronze Daggers', () {
      final inputs = familiar('GolbinThief').recipe.alternatives!.first.inputs;
      expect(inputs[const MelvorId('melvorD:Bronze_Dagger')], 50);
    });

    test('the non-shard reduction lowers GP costs too, capped at 80%', () {
      final leprechaun = familiar('Leprechaun');
      expect(leprechaun.recipe.currencyCosts.gpCost, 1000);
      GlobalState withReduction(int percent) => GlobalState.test(
        testRegistries,
        equipment: ringWithModifier('nonShardSummoningCostReduction', percent),
      );
      expect(withReduction(10).effectiveCurrencyCosts(leprechaun).gpCost, 900);
      expect(withReduction(95).effectiveCurrencyCosts(leprechaun).gpCost, 200);
    });

    // Summoning.getNonShardCostReduction adds skillCostReduction to
    // nonShardSummoningCostReduction for the non-shard item and the GP.
    GlobalState withBothReductions() => GlobalState.test(
      testRegistries,
      equipment: ringWithModifier('skillCostReduction', 20)
          .equipGear(
            const Item(
              id: MelvorId('test:non_shard_amulet'),
              name: 'non-shard amulet',
              itemType: 'Equipment',
              sellsFor: 1,
              validSlots: [EquipmentSlot.amulet],
              modifiers: ModifierDataSet([
                ModifierData(
                  name: 'nonShardSummoningCostReduction',
                  entries: [ModifierEntry(value: 10)],
                ),
              ]),
            ),
            EquipmentSlot.amulet,
          )
          .$1,
    );

    test('the skill cost reduction cuts the shards, and with the '
        'non-shard reduction the non-shard item and GP', () {
      final state = withBothReductions();
      // 6 Red Shards at 20% off: 4.8, rounded up. 50 Bronze Daggers at 30%
      // off: 35.
      expect(state.effectiveInputs(familiar('GolbinThief')), {
        const MelvorId('melvorF:Summoning_Shard_Red'): 5,
        const MelvorId('melvorD:Bronze_Dagger'): 35,
      });
      expect(state.effectiveCurrencyCosts(familiar('Leprechaun')).gpCost, 700);
    });

    test(
      'a shard picked as the non-shard item adds to the same shard',
      () async {
        final herald = await loadCachedRegistries(
          expansions: {Expansion.throneOfTheHerald},
        );
        // Fox: 14 Green Shards, and Green Shards (sell for 50) as its second
        // non-shard choice: 1000 / 50 = 20 more.
        final fox = herald.summoning.byId(const MelvorId('melvorTotH:Fox'))!;
        final state = GlobalState.test(herald).copyWith(
          actionStates: {
            fox.id: ActionState(masteryXp: 0).copyWith(selectedRecipeIndex: 1),
          },
        );
        expect(
          state.effectiveInputs(fox)[const MelvorId(
            'melvorF:Summoning_Shard_Green',
          )],
          34,
        );
      },
    );
  });

  // Melvor summoning.js getAltRecipeCosts: the shards through
  // Skill.modifyItemCost, plus the non-shard item through
  // modifyNonShardItemCost; the flat shard costs move every shard.
  group('SummoningAction.costs', () {
    const greenId = MelvorId('melvorF:Summoning_Shard_Green');
    const blueId = MelvorId('melvorF:Summoning_Shard_Blue');
    const logsId = MelvorId('melvorD:Normal_Logs');
    const barId = MelvorId('melvorD:Mithril_Bar');
    late SummoningAction action;

    setUpAll(() {
      action = SummoningAction.fromJson(
        const {
          'id': 'TestFamiliar',
          'level': 1,
          'productID': 'melvorF:Test_Familiar',
          'baseExperience': 5,
          'itemCosts': [
            {'id': 'melvorF:Summoning_Shard_Green', 'quantity': 6},
          ],
          'nonShardItemCosts': [
            'melvorD:Normal_Logs',
            'melvorD:Mithril_Bar',
            'melvorF:Summoning_Shard_Green',
            'melvorF:Summoning_Shard_Blue',
          ],
          'skillIDs': ['melvorD:Woodcutting'],
        },
        namespace: 'melvorF',
        itemById: _itemById,
      );
    });

    Map<MelvorId, int> costs(
      int nonShardIndex, {
      num costReduction = 0,
      num nonShardReduction = 0,
      int flatShardCost = 0,
    }) => action.costs(
      nonShardIndex: nonShardIndex,
      costReduction: costReduction,
      nonShardReduction: nonShardReduction,
      flatShardCost: flatShardCost,
    );

    test('with no reductions, the shards and the chosen item', () {
      // Logs: 1000 / 20 = 50. Mithril: 1000 / 30 = 33.3, rounded up.
      expect(costs(0), {greenId: 6, logsId: 50});
      expect(costs(1), {greenId: 6, barId: 34});
    });

    test('the non-shard reduction cuts the unrounded base, then rounds up', () {
      // Mithril: 33.3 at 25% off is exactly 25; the shards keep the skill
      // cost reduction alone.
      expect(costs(1, nonShardReduction: 25), {greenId: 6, barId: 25});
      expect(costs(0, nonShardReduction: 50)[logsId], 25);
    });

    test('the skill cost reduction cuts the shards', () {
      // 6 at 50% off is 3; the non-shard reduction (the caller's sum of
      // both) cuts the logs.
      expect(costs(0, costReduction: 50, nonShardReduction: 50), {
        greenId: 3,
        logsId: 25,
      });
    });

    test('a non-shard shard adds to the same shard, each part reduced '
        'on its own', () {
      // Green as the non-shard item: 1000 / 20 = 50 more. With 50% off
      // the shards and 60% off the non-shard part: 3 + 20.
      expect(costs(2), {greenId: 56});
      expect(costs(2, costReduction: 50, nonShardReduction: 60), {greenId: 23});
    });

    test('the flat shard cost moves every shard, never below 1', () {
      expect(costs(0, flatShardCost: -2), {greenId: 4, logsId: 50});
      // Blue is a shard too, though not among the item costs.
      expect(costs(3, flatShardCost: -2), {greenId: 4, blueId: 48});
      expect(costs(0, flatShardCost: -10)[greenId], 1);
    });

    test('never goes below 1', () {
      expect(reducedSummoningCost(1, 80), 1);
    });
  });
  group('SummoningAction.shardItemIds', () {
    test('tracks shard item IDs from itemCosts', () {
      final action = SummoningAction.fromJson(
        const {
          'id': 'TestFamiliar',
          'level': 1,
          'productID': 'melvorF:Test_Familiar',
          'baseQuantity': 25,
          'baseExperience': 5,
          'itemCosts': [
            {'id': 'melvorF:Summoning_Shard_Green', 'quantity': 6},
            {'id': 'melvorF:Summoning_Shard_Blue', 'quantity': 3},
          ],
          'nonShardItemCosts': ['melvorD:Normal_Logs'],
          'tier': 1,
          'skillIDs': ['melvorD:Woodcutting'],
        },
        namespace: 'melvorF',
        itemById: _itemById,
      );
      expect(action.shardItemIds, {
        const MelvorId('melvorF:Summoning_Shard_Green'),
        const MelvorId('melvorF:Summoning_Shard_Blue'),
      });
    });
  });
  group('summoningChargePreservationChance', () {
    late Item entTabletItem;
    late SkillAction wcAction;
    setUp(() {
      final entAction = testRegistries.summoning.actions.firstWhere(
        (a) => a.markSkillIds.contains(Skill.woodcutting.id),
      );
      entTabletItem = testItems.byId(entAction.productId);
      wcAction = testRegistries.woodcuttingAction('Normal Tree');
    });
    test('charges consumed without preservation modifier', () {
      const equipment = Equipment.empty();
      final (equipped, _) = equipment.equipSummonTablet(
        entTabletItem,
        EquipmentSlot.summon1,
        10,
      );
      var inventory = Inventory.empty(testItems);
      for (final input in wcAction.recipe.inputs.entries) {
        final item = testItems.byId(input.key);
        inventory = inventory.adding(ItemStack(item, count: input.value * 100));
      }
      final state = GlobalState.test(
        testRegistries,
        equipment: equipped,
        inventory: inventory,
      ).startAction(wcAction, random: Random(42));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 1000, random: Random(42));
      final newState = builder.build();
      expect(
        newState.equipment.summonCountInSlot(EquipmentSlot.summon1),
        lessThan(10),
      );
    });
  });

  group('familiarsForSkill', () {
    setUpAll(() async {
      await loadTestRegistries();
    });

    test('alt magic uses magic familiars for mark discovery', () {
      final magicFamiliars = testRegistries.summoning
          .familiarsForSkill(Skill.magic)
          .toList();
      final altMagicFamiliars = testRegistries.summoning
          .familiarsForSkill(Skill.altMagic)
          .toList();

      expect(magicFamiliars, isNotEmpty, reason: 'Magic should have familiars');
      expect(
        altMagicFamiliars,
        magicFamiliars,
        reason: 'Alt Magic should use the same familiars as Magic',
      );
    });
  });

  group('effectiveInputs applies shard cost reduction', () {
    test('flatSummoningShardCost reduces shard cost in effectiveInputs', () {
      final action = testRegistries.summoning.actions.first;
      final modifierRing = Item(
        id: const MelvorId('test:shard_saver_ring'),
        name: 'Shard Saver Ring',
        itemType: 'Equipment',
        sellsFor: 100,
        validSlots: const [EquipmentSlot.ring],
        modifiers: ModifierDataSet([
          ModifierData(
            name: 'flatSummoningShardCost',
            entries: [
              ModifierEntry(
                value: -3,
                scope: ModifierScope(actionId: action.id.localId),
              ),
            ],
          ),
        ]),
      );

      var inventory = Inventory.empty(testItems);
      for (final input in action.recipe.inputs.entries) {
        final item = testItems.byId(input.key);
        inventory = inventory.adding(ItemStack(item, count: input.value * 10));
      }

      final state = GlobalState.test(
        testRegistries,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {EquipmentSlot.ring: modifierRing},
        ),
        inventory: inventory,
        summoning: SummoningState(marks: {action.productId: 1}),
      );

      final inputs = state.effectiveInputs(action);
      for (final shardId in action.shardItemIds) {
        final original = action.recipe.inputs[shardId]!;
        final expected = (original - 3).clamp(1, original);
        expect(
          inputs[shardId],
          expected,
          reason:
              'Shard $shardId should be reduced from $original to $expected',
        );
      }
    });
  });
}
