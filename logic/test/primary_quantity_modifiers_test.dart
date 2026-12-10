import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/modifier_rewards.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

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
  late SkillAction tree;
  late SkillAction magicTree;

  setUpAll(() async {
    await loadTestRegistries();
    tree = testRegistries.woodcuttingAction('Normal Tree');
    magicTree = testRegistries.woodcuttingAction('Magic Tree');
  });

  const woodcutting = MelvorId('melvorD:Woodcutting');
  const logs = MelvorId('melvorD:Normal_Logs');
  const birdNest = MelvorId('melvorD:Bird_Nest');
  const stardust = MelvorId('melvorF:Stardust');

  ModifierScope woodcuttingScope({
    MelvorId? categoryId,
    MelvorId? itemId,
    SkillAction? action,
  }) => ModifierScope(
    skillId: woodcutting,
    actionId: action?.id.localId,
    categoryId: categoryId,
    itemId: itemId,
  );

  /// The inventory after one completion of [action] wearing [equipment], with
  /// every random roll coming up as [roll].
  Inventory chop(SkillAction action, Equipment equipment, {double roll = 0}) {
    final state = GlobalState.test(testRegistries, equipment: equipment);
    final builder = StateUpdateBuilder(state);
    rollAndCollectDrops(
      builder,
      action,
      state.createActionModifierProvider(
        action,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      ),
      _FixedRandom(roll),
      const NoSelectedRecipe(),
    );
    return builder.state.inventory;
  }

  int logsFrom(Equipment equipment, {double roll = 0.99}) =>
      chop(tree, equipment, roll: roll).countById(logs);

  // Melvor (Skill.modifyPrimaryProductQuantity): flat and random additions to
  // the base quantity, then the percentage, then doubling, then the
  // additions doubling does not touch.
  group('primary product quantity', () {
    test('is 1 without modifiers', () {
      expect(logsFrom(const Equipment.empty()), 1);
    });

    test('basePrimaryProductQuantity scales the base quantity', () {
      expect(
        logsFrom(
          ringWithModifier(
            'basePrimaryProductQuantity',
            100,
            scope: woodcuttingScope(),
          ),
        ),
        2,
      );
    });

    test(
      'flatBasePrimaryProductQuantityChance adds one on a successful roll',
      () {
        final ring = ringWithModifier(
          'flatBasePrimaryProductQuantityChance',
          50,
          scope: woodcuttingScope(),
        );
        expect(logsFrom(ring, roll: 0.4), 2);
        expect(logsFrom(ring), 1);
      },
    );

    test('flatAdditionalPrimaryProductQuantity adds to the quantity', () {
      final equipment = ringWithModifier(
        'flatAdditionalPrimaryProductQuantity',
        3,
        scope: woodcuttingScope(),
      );
      expect(logsFrom(equipment), 4);
    });

    test('additions come after the percentage and after doubling', () {
      final quantity = PrimaryQuantityModifiers(
        StubModifierProvider({
          'basePrimaryProductQuantity': 100,
          'flatAdditionalPrimaryProductQuantity': 3,
        }),
        tree,
      );
      final base = quantity.beforeDoubling(1, _FixedRandom(0.99));
      expect(base, 2);
      expect(quantity.afterDoubling(base * 2, _FixedRandom(0.99)), 7);
    });

    test('additional product chances add 1, 2, 3, 5 and 8 on success', () {
      final rings = {
        'additionalPrimaryProductChance': 1,
        'additional2PrimaryProductChance': 2,
        'additional3PrimaryProductChance': 3,
        'additional5PrimaryProductChance': 5,
        'additional8PrimaryProductChance': 8,
      };
      for (final MapEntry(:key, :value) in rings.entries) {
        final equipment = ringWithModifier(key, 50, scope: woodcuttingScope());
        expect(logsFrom(equipment, roll: 0.4), 1 + value, reason: key);
        expect(logsFrom(equipment), 1, reason: '$key fails');
      }
    });

    test('a category-scoped modifier applies only to that category', () {
      final inCategory = ringWithModifier(
        'flatAdditionalPrimaryProductQuantity',
        2,
        scope: woodcuttingScope(categoryId: tree.categoryId),
      );
      expect(logsFrom(inCategory), 3);
      final elsewhere = ringWithModifier(
        'flatAdditionalPrimaryProductQuantity',
        2,
        scope: woodcuttingScope(categoryId: const MelvorId('test:Other')),
      );
      expect(logsFrom(elsewhere), 1);
    });
  });

  // Melvor (Woodcutting.getRandomProductInfo): flatBaseRandomProductQuantity
  // adds to a random product's quantity.
  group('flatBaseRandomProductQuantity', () {
    test('adds to the named random product', () {
      final ring = ringWithModifier(
        'flatBaseRandomProductQuantity',
        2,
        scope: woodcuttingScope(itemId: birdNest),
      );
      expect(chop(tree, ring).countById(birdNest), 3);
      expect(chop(tree, const Equipment.empty()).countById(birdNest), 1);
    });
  });

  // Melvor (Woodcutting.actionRewards): a chance for as many of the named
  // item as logs cut.
  group('additionalItemBasedOnPrimaryQuantityChance', () {
    test('gives the item in the quantity of the primary product', () {
      final ring = ringWithModifier(
        'additionalItemBasedOnPrimaryQuantityChance',
        50,
        scope: woodcuttingScope(action: magicTree, itemId: stardust),
      );
      expect(chop(magicTree, ring, roll: 0.4).countById(stardust), 1);
      expect(chop(magicTree, ring, roll: 0.6).countById(stardust), 0);
    });

    test('gives as many as the primary quantity', () {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
      rollItemsBasedOnPrimaryQuantity(
        builder,
        magicTree,
        StubModifierProvider({
          'additionalItemBasedOnPrimaryQuantityChance': 100,
        }),
        _FixedRandom(0),
        5,
      );
      expect(builder.state.inventory.countById(stardust), 5);
    });

    test('does nothing on other trees', () {
      final ring = ringWithModifier(
        'additionalItemBasedOnPrimaryQuantityChance',
        100,
        scope: woodcuttingScope(action: magicTree, itemId: stardust),
      );
      expect(chop(tree, ring, roll: 0).countById(stardust), 0);
    });
  });
}
