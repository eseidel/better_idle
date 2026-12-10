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
}
