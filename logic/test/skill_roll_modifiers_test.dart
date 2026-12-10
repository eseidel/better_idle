import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/modifier_rewards.dart';
import 'package:logic/testing.dart';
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
  setUpAll(loadTestRegistries);

  ModifierAccessors providerFor(GlobalState state, SkillAction action) =>
      state.createActionModifierProvider(
        action,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      );

  // Woodcutting.actionRewards: `rollPercentage(woodcuttingArrowShaftChance)`
  // then addArrowShaftReward gives the shafts one fletch of the log makes.
  group('woodcuttingArrowShaftChance', () {
    const shafts = MelvorId('melvorF:Arrow_Shafts');

    int shaftsFrom(SkillAction tree, Equipment equipment, double roll) {
      final state = GlobalState.test(testRegistries, equipment: equipment);
      final builder = StateUpdateBuilder(state);
      rollModifierRewards(
        builder,
        tree,
        providerFor(state, tree),
        _FixedRandom(roll),
      );
      return builder.state.inventory.countById(shafts);
    }

    final ring = ringWithModifier('woodcuttingArrowShaftChance', 30);

    test('gives the shafts a fletch of the tree logs makes', () {
      // Arrow Shafts: 15 per fletch, times 1 for Normal Logs, 2 for Oak.
      expect(
        shaftsFrom(testRegistries.woodcuttingAction('Normal Tree'), ring, 0.2),
        15,
      );
      expect(
        shaftsFrom(testRegistries.woodcuttingAction('Oak Tree'), ring, 0.2),
        30,
      );
    });

    test('fails above the chance', () {
      expect(
        shaftsFrom(testRegistries.woodcuttingAction('Normal Tree'), ring, 0.5),
        0,
      );
    });

    test('gives nothing without the modifier', () {
      expect(
        shaftsFrom(
          testRegistries.woodcuttingAction('Normal Tree'),
          const Equipment.empty(),
          0,
        ),
        0,
      );
    });
  });

  // Fletching.actionRewards: with fletchingItemToCurrencyChance the product is
  // sold for 150% of its sale price instead of being added.
  group('fletchingItemToCurrencyChance', () {
    late FletchingAction bow;

    setUpAll(() {
      bow = testRegistries.fletching.actions.firstWhere(
        (a) => a.productId.fullId == 'melvorF:Oak_Shortbow_U',
      );
    });

    ({int gold, int items}) fletch(Equipment equipment, double roll) {
      final state = GlobalState.test(testRegistries, equipment: equipment);
      final builder = StateUpdateBuilder(state);
      rollAndCollectDrops(
        builder,
        bow,
        providerFor(state, bow),
        _FixedRandom(roll),
        const NoSelectedRecipe(),
      );
      return (
        gold: builder.state.currency(Currency.gp),
        items: builder.state.inventory.countById(bow.productId),
      );
    }

    final ring = ringWithModifier('fletchingItemToCurrencyChance', 20);

    test('sells the product for 150% of its price', () {
      final sold = fletch(ring, 0.1);
      final price = testItems.byId(bow.productId).sellsFor;
      expect(sold.items, 0);
      expect(sold.gold, (price * bow.baseQuantity * 1.5).floor());
    });

    test('keeps the product above the chance', () {
      final kept = fletch(ring, 0.5);
      expect(kept.items, bow.baseQuantity);
      expect(kept.gold, 0);
    });

    test('keeps the product without the modifier', () {
      expect(fletch(const Equipment.empty(), 0).items, bow.baseQuantity);
    });
  });

  // Skill.rollForAdditionalItems adds `value * interval / 1000` to an item's
  // chance, with the interval in milliseconds.
  group('additionalRandomSkillItemChancePerInterval', () {
    const voidheart = MelvorId('melvorItA:Voidheart');
    late Registries abyss;
    late SkillAction burn;

    setUpAll(() async {
      abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
      burn = abyss.firemakingAction('Burn Normal Logs');
    });

    int countAfter(double perSecond, double roll) {
      final state = GlobalState.test(
        abyss,
        equipment: ringWithModifier(
          'additionalRandomSkillItemChancePerInterval',
          perSecond,
          scope: ModifierScope(skillId: Skill.firemaking.id, itemId: voidheart),
        ),
      );
      final builder = StateUpdateBuilder(state);
      rollModifierRewards(
        builder,
        burn,
        providerFor(state, burn),
        _FixedRandom(roll),
      );
      return builder.state.inventory.countById(voidheart);
    }

    test('the chance grows with the length of the action', () {
      final seconds = GlobalState.test(abyss).displayDurationSeconds(burn);
      final chance = 5 * seconds; // percent
      expect(chance, lessThan(90));
      expect(countAfter(5, chance / 100 - 0.01), 1);
      expect(countAfter(5, chance / 100 + 0.01), 0);
    });
  });
}
