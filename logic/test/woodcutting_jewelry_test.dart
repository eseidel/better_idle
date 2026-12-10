import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/modifier_rewards.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'synergy_test_helper.dart';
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
  late SkillAction oak;
  late Item birdNest;
  late Set<MelvorId> jewelryIds;

  setUpAll(() async {
    await loadTestRegistries();
    oak = testRegistries.woodcuttingAction('Oak Tree');
    birdNest = testItems.byName('Bird Nest');
    jewelryIds = {
      for (final entry in testDrops.randomJewelry!.entries) entry.itemID,
    };
  });

  StateUpdateBuilder chop(Map<String, num> modifiers) {
    final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
    // A roll of 0 succeeds every chance, so the bird nest drops.
    rollAndCollectDrops(
      builder,
      oak,
      StubModifierProvider(modifiers),
      _FixedRandom(0),
      const NoSelectedRecipe(),
    );
    return builder;
  }

  int jewelryIn(StateUpdateBuilder builder) => jewelryIds.fold(
    0,
    (sum, id) => sum + builder.state.inventory.countById(id),
  );

  group('random jewelry table', () {
    test('holds the crafted rings and necklaces', () {
      final crafting = testRegistries.crafting.actions;
      final products = crafting
          .where(
            (a) =>
                a.categoryId?.name == 'Rings' ||
                a.categoryId?.name == 'Necklaces',
          )
          .map((a) => a.productId)
          .toSet();
      expect(jewelryIds, isNotEmpty);
      expect(products.containsAll(jewelryIds), isTrue);
    });

    test('leaves out the banned rings', () {
      expect(
        jewelryIds,
        isNot(contains(testItems.byName('Ring of Barrage').id)),
      );
    });
  });

  // Melvor (woodcutting.js, actionRewards): when a bird nest drops,
  // woodcuttingJewelryChance replaces it with random jewelry.
  group('woodcuttingJewelryChance', () {
    test('without the modifier the nest stays a nest', () {
      final builder = chop({});
      expect(builder.state.inventory.countOfItem(birdNest), greaterThan(0));
    });

    test('a successful roll turns the nest into jewelry', () {
      final plain = chop({});
      final builder = chop({'woodcuttingJewelryChance': 100});
      expect(builder.state.inventory.countOfItem(birdNest), 0);
      // Every nest became one piece of jewelry (rare drops may add others).
      expect(
        jewelryIn(builder) - jewelryIn(plain),
        plain.state.inventory.countOfItem(birdNest),
      );
    });

    test('the Ent + Monkey synergy provides the chance while chopping', () {
      final state = withSynergyActive(
        GlobalState.test(testRegistries),
        synergyWithModifier('woodcuttingJewelryChance'),
      );
      final modifiers = state.createActionModifierProvider(
        oak,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      );
      expect(modifiers.woodcuttingJewelryChance, 35);
    });

    test('a failed roll keeps the nest', () {
      final builder = chop({'woodcuttingJewelryChance': 0});
      expect(builder.state.inventory.countOfItem(birdNest), greaterThan(0));
    });
  });

  // Woodcutting.actionRewards: a Shadow Drake Nest becomes jewelry with
  // woodcuttingDrakeNestJewelryChance, which bird nests do not use.
  group('woodcuttingDrakeNestJewelryChance', () {
    late Registries abyss;
    late ItemStack drakeNest;
    setUpAll(() async {
      abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
      drakeNest = ItemStack(
        abyss.items.byId(const MelvorId('melvorItA:Shadow_Drake_Nest')),
        count: 2,
      );
    });

    ItemStack apply(ItemStack stack, Map<String, num> modifiers) =>
        applyNestJewelry(
          StateUpdateBuilder(GlobalState.test(abyss)),
          stack,
          StubModifierProvider(modifiers),
          _FixedRandom(0),
        );

    test('turns the nest into jewelry in the same quantity', () {
      final result = apply(drakeNest, {
        'woodcuttingDrakeNestJewelryChance': 100,
      });
      expect(
        abyss.drops.randomJewelry!.entries.map((e) => e.itemID),
        contains(result.item.id),
      );
      expect(result.count, 2);
    });

    test('without the modifier the nest stays a nest', () {
      expect(apply(drakeNest, {}).item, drakeNest.item);
      expect(
        apply(drakeNest, {'woodcuttingJewelryChance': 100}).item,
        drakeNest.item,
      );
    });

    test('a bird nest ignores it', () {
      final bird = ItemStack(birdNest, count: 1);
      expect(
        apply(bird, {'woodcuttingDrakeNestJewelryChance': 100}).item,
        birdNest,
      );
    });
  });
}
