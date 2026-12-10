import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/modifier_rewards.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A Random whose nextDouble always returns [_value]; nextInt returns
/// [_int].
class _FixedRandom implements Random {
  _FixedRandom(this._value, [this._int = 0]);

  final double _value;
  final int _int;

  @override
  double nextDouble() => _value;

  @override
  int nextInt(int max) => min(_int, max - 1);

  @override
  bool nextBool() => false;
}

/// Fishing.actionRewards: fishingCurrencyGainChance pays the fish's sale
/// price (through Skill.modifyCurrencyReward), and
/// additionalSameAreaFishChance adds a random fish of the same area.
void main() {
  late FishingAction shrimp;

  setUpAll(() async {
    await loadTestRegistries();
    shrimp = testRegistries.fishingAction('Raw Shrimp') as FishingAction;
  });

  StateUpdateBuilder fish(
    Map<String, num> modifiers, {
    double roll = 0,
    int pick = 0,
  }) {
    final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
    rollModifierRewards(
      builder,
      shrimp,
      StubModifierProvider(modifiers),
      _FixedRandom(roll, pick),
    );
    return builder;
  }

  Item product(FishingAction action) => testItems.byId(action.productId);

  group('fishingCurrencyGainChance', () {
    test('pays the fish sale price on a successful roll', () {
      final paid = fish({'fishingCurrencyGainChance': 100});
      expect(paid.state.gp, product(shrimp).sellsFor);
    });

    test('pays nothing on a failed roll or without the modifier', () {
      expect(fish({'fishingCurrencyGainChance': 50}, roll: 0.6).state.gp, 0);
      expect(fish({}).state.gp, 0);
    });

    test('the skill currency modifiers apply', () {
      final paid = fish({
        'fishingCurrencyGainChance': 100,
        'currencyGain': 100,
        'flatCurrencyGain': 3,
      });
      expect(paid.state.gp, product(shrimp).sellsFor * 2 + 3);
    });
  });

  group('additionalSameAreaFishChance', () {
    test('adds one fish of the same area', () {
      final area = shrimp.area;
      expect(area.fishIDs.length, greaterThan(1));
      for (var i = 0; i < area.fishIDs.length; i++) {
        final other = testRegistries.fishing.byId(area.fishIDs[i])!;
        final builder = fish({'additionalSameAreaFishChance': 100}, pick: i);
        expect(
          builder.state.inventory.countOfItem(product(other)),
          1,
          reason: other.name,
        );
      }
    });

    test('adds nothing without the modifier', () {
      expect(fish({}).state.inventory.items, isEmpty);
    });
  });

  // Skill.modifyCurrencyReward: percent rounded down, then the flat gain,
  // never below 0.
  test('skillCurrencyReward', () {
    int reward(num base, Map<String, num> modifiers) => skillCurrencyReward(
      StubModifierProvider(modifiers),
      shrimp,
      base,
      currency: Currency.gp,
    );
    expect(reward(10, {}), 10);
    expect(reward(10, {'currencyGain': 15}), 11);
    expect(reward(10, {'flatCurrencyGain': -20}), 0);
  });
}
