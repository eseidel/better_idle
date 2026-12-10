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
    int paid(Map<String, num> modifiers, {double roll = 0}) =>
        rollProductCurrency(
          StubModifierProvider(modifiers),
          shrimp,
          product(shrimp),
          _FixedRandom(roll),
        )?.amount ??
        0;

    test('pays the fish sale price on a successful roll', () {
      expect(
        paid({'fishingCurrencyGainChance': 100}),
        product(shrimp).sellsFor,
      );
    });

    test('pays nothing on a failed roll or without the modifier', () {
      expect(paid({'fishingCurrencyGainChance': 50}, roll: 0.6), 0);
      expect(paid({}), 0);
    });

    test('the skill currency modifiers apply', () {
      expect(
        paid({
          'fishingCurrencyGainChance': 100,
          'currencyGain': 100,
          'flatCurrencyGain': 3,
        }),
        product(shrimp).sellsFor * 2 + 3,
      );
    });

    test('a completion pays it once', () {
      // rollModifierRewards pays no currency: the engine pays it once per
      // primary product (rollProductCurrency), not again here.
      expect(fish({'fishingCurrencyGainChance': 100}).state.gp, 0);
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

  // Fishing.actionRewards: a Barbarian fish (strengthXP > 0) also gives
  // that much Strength XP, after Strength's XP modifiers.
  test('Barbarian Fishing trains Strength', () {
    final trout =
        testRegistries.fishingAction('Leaping Trout') as FishingAction;
    expect(trout.strengthXP, 10);
    final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
    completeAction(builder, trout, random: _FixedRandom(0.99));
    expect(builder.state.skillState(Skill.strength).xp, 10);
    expect(
      builder.state.skillState(Skill.fishing).xp,
      greaterThanOrEqualTo(trout.xp),
    );

    final shrimpBuilder = StateUpdateBuilder(GlobalState.test(testRegistries));
    completeAction(shrimpBuilder, shrimp, random: _FixedRandom(0.99));
    expect(shrimpBuilder.state.skillState(Skill.strength).xp, 0);
  });
}
