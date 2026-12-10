import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';
import 'test_modifiers.dart';

/// A [Random] whose doubles come from [values] in turn, counting draws.
class _SequenceRandom implements Random {
  _SequenceRandom(this.values);

  final List<double> values;
  int draws = 0;

  @override
  double nextDouble() => values[draws++ % values.length];

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

/// Player.autoEat (player.js) eats every bite it needs from the selected
/// slot with one Player.eatFood(quantity) call, which makes a single
/// rollPercentage(getFoodPreservationChance()) for the whole quantity: an
/// auto-eat keeps all of its food or none of it.
void main() {
  setUpAll(loadTestRegistries);

  late Item shrimp;
  setUpAll(() => shrimp = testRegistries.items.byName('Shrimp'));

  // Shrimp heals 30 at full efficiency, 3 at 10%. From 1 of 10 HP to the
  // full-HP limit takes ceil(9 / 3) = 3 bites.
  const modifiers = TestModifiers({
    'autoEatThreshold': 20,
    'autoEatEfficiency': 10,
    'autoEatHPLimit': 100,
    'foodPreservationChance': 50,
  });

  StateUpdateBuilder lowHp() => StateUpdateBuilder(
    GlobalState.test(
      testRegistries,
      equipment: Equipment(
        foodSlots: [ItemStack(shrimp, count: 10), null, null],
        selectedFoodSlot: 0,
      ),
      health: const HealthState(lostHp: 9),
    ),
  );

  test('one failed preservation roll eats every bite', () {
    final builder = lowHp();
    // Not preserved, then preserved: only the first roll counts.
    final random = _SequenceRandom([0.9, 0]);
    expect(builder.tryAutoEat(modifiers, random: random), 3);
    expect(random.draws, 1);
    expect(builder.state.equipment.selectedFood?.count, 7);
    expect(builder.state.playerHp, 10);
  });

  test('one successful preservation roll keeps every bite', () {
    final builder = lowHp();
    final random = _SequenceRandom([0, 0.9]);
    builder.tryAutoEat(modifiers, random: random);
    expect(random.draws, 1);
    expect(builder.state.equipment.selectedFood?.count, 10);
    expect(builder.state.playerHp, 10);
  });

  test('eats no more than the slot holds, then swaps', () {
    final builder = StateUpdateBuilder(
      GlobalState.test(
        testRegistries,
        equipment: Equipment(
          foodSlots: [ItemStack(shrimp, count: 2), ItemStack(shrimp, count: 5)],
          selectedFoodSlot: 0,
        ),
        health: const HealthState(lostHp: 9),
      ),
    );
    final random = _SequenceRandom([0.9]);
    expect(
      builder.tryAutoEat(
        const TestModifiers({
          'autoEatThreshold': 20,
          'autoEatEfficiency': 10,
          'autoEatHPLimit': 100,
          'foodPreservationChance': 50,
          'autoSwapFoodUnlocked': 1,
        }),
        random: random,
      ),
      3,
    );
    // Two from the first slot and one from the second, a roll for each.
    expect(random.draws, 2);
    expect(builder.state.equipment.foodSlots[0], isNull);
    expect(builder.state.equipment.selectedFood?.count, 4);
  });

  // Player.autoEatThreshold and autoEatHPLimit: percents of max HP, each
  // capped at 100; Player.autoEat eats at or below the threshold.
  group('thresholds', () {
    StateUpdateBuilder atHp(int lostHp) => StateUpdateBuilder(
      GlobalState.test(
        testRegistries,
        equipment: Equipment(
          foodSlots: [ItemStack(shrimp, count: 10), null, null],
          selectedFoodSlot: 0,
        ),
        health: HealthState(lostHp: lostHp),
      ),
    );

    test('eats at exactly the threshold', () {
      // 20% of 10 HP is 2.
      final builder = atHp(8);
      expect(builder.state.playerHp, 2);
      expect(
        builder.tryAutoEat(
          const TestModifiers({
            'autoEatThreshold': 20,
            'autoEatEfficiency': 100,
            'autoEatHPLimit': 50,
          }),
        ),
        1,
      );
    });

    test('eats no further than full health', () {
      final builder = atHp(9);
      // 3 HP a bite: three bites fill 9 lost HP; a limit over 100% must
      // not keep eating past full.
      expect(
        builder.tryAutoEat(
          const TestModifiers({
            'autoEatThreshold': 20,
            'autoEatEfficiency': 10,
            'autoEatHPLimit': 150,
          }),
        ),
        3,
      );
      expect(builder.state.equipment.selectedFood?.count, 7);
    });
  });
}
