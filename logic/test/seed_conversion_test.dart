import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/modifier_rewards.dart';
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
  late FarmingCrop herbCrop;
  late FarmingCrop treeCrop;

  setUpAll(() async {
    await loadTestRegistries();
    final crops = testRegistries.farming.crops;
    herbCrop = crops.firstWhere(
      (c) => c.categoryId == FarmingRegistry.herbCategory,
    );
    treeCrop = crops.firstWhere(
      (c) => c.categoryId != FarmingRegistry.herbCategory,
    );
  });

  ItemStack stackOf(MelvorId id, [int count = 1]) =>
      ItemStack(testItems.byId(id), count: count);

  ItemStack convert(ItemStack stack, num chance, double roll) =>
      applySeedConversion(
        testRegistries,
        stack,
        StubModifierProvider({'seedDropConversionChance': chance}),
        _FixedRandom(roll),
      );

  // Melvor (farming2.js postDataRegistration): herbSeedToProductMap holds the
  // seeds of the Herb category only.
  group('FarmingRegistry.herbForSeed', () {
    test('maps a herb seed to its herb', () {
      expect(
        testRegistries.farming.herbForSeed(herbCrop.seedId),
        herbCrop.productId,
      );
    });

    test('knows nothing about other seeds or items', () {
      expect(testRegistries.farming.herbForSeed(treeCrop.seedId), isNull);
      expect(testRegistries.farming.herbForSeed(herbCrop.productId), isNull);
    });
  });

  // Melvor (combatManager.js dropEnemyLoot): a herb seed becomes its herb, and
  // the quantity grows by 3.
  group('seedDropConversionChance', () {
    test('turns a herb seed into its herb with 3 extra', () {
      final result = convert(stackOf(herbCrop.seedId, 2), 100, 0.5);
      expect(result.item.id, herbCrop.productId);
      expect(result.count, 5);
    });

    test('a failed roll keeps the seed', () {
      final result = convert(stackOf(herbCrop.seedId), 40, 0.5);
      expect(result.item.id, herbCrop.seedId);
      expect(result.count, 1);
    });

    test('no modifier keeps the seed', () {
      final result = convert(stackOf(herbCrop.seedId), 0, 0);
      expect(result.item.id, herbCrop.seedId);
    });

    test('other drops are untouched', () {
      final result = convert(stackOf(treeCrop.seedId), 100, 0);
      expect(result.item.id, treeCrop.seedId);
      expect(result.count, 1);
    });
  });
}
