import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A Random whose nextDouble always returns [_value].
class _FixedRandom implements Random {
  _FixedRandom(this._value);

  final double _value;

  @override
  double nextDouble() => _value;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

void main() {
  late SmithingAction steelBar;
  late CookingAction shrimp;

  setUpAll(() async {
    await loadTestRegistries();
    steelBar = testRegistries.smithing.actions.firstWhere(
      (a) => a.name == 'Steel Bar',
    );
    shrimp = testRegistries
        .actionsForSkill(Skill.cooking)
        .whereType<CookingAction>()
        .firstWhere((a) => a.name == 'Shrimp');
  });

  const coal = smithingCoalId;

  // Melvor (smithing.js): coal cost is reduced by -smithingCoalCost percent
  // (rounding up), then by -flatSmithingCoalCost, and never below 1.
  group('smithing coal cost', () {
    final baseCoal = {coal: 20, const MelvorId('melvorD:Iron_Ore'): 5};

    Map<MelvorId, int> reduced({int percent = 0, int flat = 0}) =>
        applySmithingCoalCost(
          baseCoal,
          percentModifier: percent,
          flatModifier: flat,
        );

    test('smithingCoalCost cuts only the coal', () {
      final inputs = reduced(percent: -50);
      expect(inputs[coal], 10);
      expect(inputs[const MelvorId('melvorD:Iron_Ore')], 5);
    });

    test('rounds up and caps the reduction at 80%', () {
      expect(
        applySmithingCoalCost({coal: 3}, percentModifier: -50, flatModifier: 0),
        {coal: 2},
      );
      expect(reduced(percent: -100)[coal], 4);
    });

    test('flatSmithingCoalCost lowers the cost after the percentage', () {
      expect(reduced(flat: -3)[coal], 17);
      expect(reduced(percent: -50, flat: -3)[coal], 7);
    });

    test('never costs less than 1 coal', () {
      expect(reduced(flat: -100)[coal], 1);
    });

    test('a positive smithingCoalCost raises the cost', () {
      expect(reduced(percent: 50)[coal], 30);
    });

    test('removeSmithingCoalCosts drops the coal and nothing else', () {
      final inputs = applySmithingCoalCost(
        baseCoal,
        percentModifier: 0,
        flatModifier: 0,
        removeCoalCost: true,
      );
      expect(inputs, {const MelvorId('melvorD:Iron_Ore'): 5});
    });

    test('removeSmithingCoalCosts frees the recipe of coal', () {
      final state = GlobalState.test(
        testRegistries,
        equipment: ringWithModifier('removeSmithingCoalCosts', 1),
      );
      expect(state.effectiveInputs(steelBar), isNot(contains(coal)));
    });

    test('recipes without coal are unchanged', () {
      final inputs = {const MelvorId('melvorD:Copper_Ore'): 1};
      expect(
        applySmithingCoalCost(inputs, percentModifier: -50, flatModifier: -2),
        inputs,
      );
    });

    test('effectiveInputs applies the equipped modifiers', () {
      final plain = GlobalState.test(testRegistries).effectiveInputs(steelBar);
      expect(plain[coal], greaterThan(1));

      final halved = GlobalState.test(
        testRegistries,
        equipment: ringWithModifier('smithingCoalCost', -50),
      ).effectiveInputs(steelBar);
      expect(halved[coal], (plain[coal]! / 2).ceil());

      final flat = GlobalState.test(
        testRegistries,
        equipment: ringWithModifier('flatSmithingCoalCost', -1),
      ).effectiveInputs(steelBar);
      expect(flat[coal], plain[coal]! - 1);
    });
  });

  // Melvor (cooking.js): the success chance is 70% + successfulCookChance
  // points; a failed cook gives flatCoalGainedOnCookingFailure coal.
  group('cooking', () {
    GlobalState cookState({Equipment? equipment}) {
      final raw = testItems.byName('Raw Shrimp');
      return GlobalState.test(
        testRegistries,
        equipment: equipment ?? const Equipment.empty(),
        inventory: Inventory.fromItems(testItems, [ItemStack(raw, count: 10)]),
      );
    }

    StateUpdateBuilder cook(GlobalState state, double roll) {
      final builder = StateUpdateBuilder(state);
      completeCookingAction(
        builder,
        shrimp,
        _FixedRandom(roll),
        isPassive: false,
      );
      return builder;
    }

    final cooked = () => testItems.byName('Shrimp');

    test('a roll of 0.8 fails at the base 70%', () {
      final builder = cook(cookState(), 0.8);
      expect(builder.state.inventory.countOfItem(cooked()), 0);
    });

    test('successfulCookChance turns that roll into a success', () {
      final state = cookState(
        equipment: ringWithModifier('successfulCookChance', 20),
      );
      expect(cook(state, 0.8).state.inventory.countOfItem(cooked()), 1);
    });

    test('flatCoalGainedOnCookingFailure pays out only on failure', () {
      final equipment = ringWithModifier('flatCoalGainedOnCookingFailure', 10);
      expect(
        cook(
          cookState(equipment: equipment),
          0.99,
        ).state.inventory.countById(coal),
        10,
      );
      expect(
        cook(
          cookState(equipment: equipment),
          0,
        ).state.inventory.countById(coal),
        0,
      );
      expect(cook(cookState(), 0.99).state.inventory.countById(coal), 0);
    });
  });

  group('cooking products', () {
    Equipment wearing(Map<String, num> modifiers) => Equipment(
      foodSlots: const [null, null, null],
      selectedFoodSlot: 0,
      gearSlots: {
        EquipmentSlot.ring: Item.test(
          'Cook Ring',
          gp: 0,
          modifiers: ModifierDataSet([
            for (final entry in modifiers.entries)
              ModifierData(
                name: entry.key,
                entries: [ModifierEntry(value: entry.value)],
              ),
          ]),
        ),
      },
    );

    StateUpdateBuilder cook(
      Equipment equipment, {
      double roll = 0,
      GameplaySettings settings = const GameplaySettings(),
    }) {
      final raw = testItems.byName('Raw Shrimp');
      final builder = StateUpdateBuilder(
        GlobalState.test(
          testRegistries,
          equipment: equipment,
          settings: settings,
          inventory: Inventory.fromItems(testItems, [
            ItemStack(raw, count: 10),
          ]),
        ),
      );
      completeCookingAction(
        builder,
        shrimp,
        _FixedRandom(roll),
        isPassive: false,
      );
      return builder;
    }

    Item perfect() => testItems.byId(shrimp.perfectCookId!);

    // Cooking.getRandomFlatAdditionalPrimaryProductQuantity: a perfect cook
    // adds one more on additionalPerfectItemChance.
    test('additionalPerfectItemChance adds one to a perfect cook', () {
      final plain = cook(wearing({'perfectCookChance': 100}));
      expect(plain.state.inventory.countOfItem(perfect()), 1);
      final more = cook(
        wearing({'perfectCookChance': 100, 'additionalPerfectItemChance': 100}),
      );
      expect(more.state.inventory.countOfItem(perfect()), 2);
    });

    test('additionalPerfectItemChance does not touch an ordinary cook', () {
      final builder = cook(wearing({'additionalPerfectItemChance': 100}));
      expect(
        builder.state.inventory.countOfItem(testItems.byName('Shrimp')),
        1,
      );
    });

    // Cooking.actionRewards: autoEquipFoodUnlocked sends food to the slots.
    test('autoEquipFoodUnlocked equips the food instead of banking it', () {
      final shrimpItem = testItems.byName('Shrimp');
      final builder = cook(wearing({'autoEquipFoodUnlocked': 1}));
      expect(builder.state.inventory.countOfItem(shrimpItem), 0);
      expect(builder.state.equipment.foodSlots.first?.item, shrimpItem);
      expect(builder.state.equipment.foodSlots.first?.count, 1);
    });

    // Cooking.actionRewards also needs settings.enableAutoEquipFood.
    test('with the setting off, cooked food is banked', () {
      final shrimpItem = testItems.byName('Shrimp');
      final builder = cook(
        wearing({'autoEquipFoodUnlocked': 1}),
        settings: const GameplaySettings().withValue(
          GameplaySetting.autoEquipFood,
          value: false,
        ),
      );
      expect(builder.state.inventory.countOfItem(shrimpItem), 1);
      expect(builder.state.equipment.foodSlots.every((s) => s == null), isTrue);
    });

    test('auto-equipped food joins the stack already equipped', () {
      final shrimpItem = testItems.byName('Shrimp');
      final equipment = wearing({
        'autoEquipFoodUnlocked': 1,
      }).copyWith(foodSlots: [ItemStack(shrimpItem, count: 4), null, null]);
      final builder = cook(equipment);
      expect(builder.state.equipment.foodSlots.first?.count, 5);
    });

    test('food is banked when every food slot holds something else', () {
      final other = testItems.byName('Raw Shrimp');
      final equipment = wearing({'autoEquipFoodUnlocked': 1}).copyWith(
        foodSlots: [
          ItemStack(other, count: 1),
          ItemStack(other, count: 1),
          ItemStack(other, count: 1),
        ],
      );
      final builder = cook(equipment);
      expect(
        builder.state.inventory.countOfItem(testItems.byName('Shrimp')),
        1,
      );
    });

    test('without the unlock, cooked food is banked', () {
      final builder = cook(wearing({}));
      expect(
        builder.state.inventory.countOfItem(testItems.byName('Shrimp')),
        1,
      );
      expect(builder.state.equipment.foodSlots.every((s) => s == null), isTrue);
    });
  });
}
