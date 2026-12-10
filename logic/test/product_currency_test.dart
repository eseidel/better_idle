import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/modifier_rewards.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A Random whose nextDouble always returns 0.99, so no chance-based roll
/// succeeds.
class _NoLuck implements Random {
  @override
  double nextDouble() => 0.99;

  @override
  int nextInt(int max) => max - 1;

  @override
  bool nextBool() => false;
}

void main() {
  setUpAll(loadTestRegistries);

  // Melvor (skill.js, Skill.addCurrencyFromPrimaryProductGain):
  // currencyGainBasedOnProduct pays that percent of one product's sale
  // price, rounded down, in the product's currency, then
  // Skill.modifyCurrencyReward; the quantity made doesn't change it.
  group('currencyGainBasedOnProduct', () {
    late SkillAction oak;
    late Item oakLogs;

    setUpAll(() {
      oak = testRegistries.woodcuttingAction('Oak Tree');
      oakLogs = testItems.byName('Oak Logs');
    });

    test('pays that percent of the sale price, rounded down', () {
      final paid = productBasedCurrency(
        StubModifierProvider({'currencyGainBasedOnProduct': 50}),
        oak,
        oakLogs,
      );
      expect(paid?.currency, Currency.gp);
      expect(paid?.amount, (oakLogs.sellsFor * 50 / 100).floor());
    });

    test("then the skill's currency modifiers", () {
      final paid = productBasedCurrency(
        StubModifierProvider({
          'currencyGainBasedOnProduct': 100,
          'currencyGain': 100,
          'flatCurrencyGain': 3,
        }),
        oak,
        oakLogs,
      );
      expect(paid?.amount, oakLogs.sellsFor * 2 + 3);
    });

    test('pays nothing without the modifier', () {
      expect(productBasedCurrency(StubModifierProvider(), oak, oakLogs), null);
    });

    test('is asked for the product currency', () {
      GlobalState wearing(MelvorId currency) => GlobalState.test(
        testRegistries,
        equipment: ringWithModifier(
          'currencyGainBasedOnProduct',
          100,
          scope: ModifierScope(
            skillId: Skill.woodcutting.id,
            currencyId: currency,
          ),
        ),
      );
      ModifierAccessors modifiers(GlobalState state) =>
          state.createActionModifierProvider(
            oak,
            conditionContext: ConditionContext.empty,
            consumesOnType: null,
          );
      final gpState = wearing(Currency.gp.id);
      expect(
        productBasedCurrency(modifiers(gpState), oak, oakLogs)?.amount,
        oakLogs.sellsFor,
      );
      final slayerState = wearing(Currency.slayerCoins.id);
      expect(
        productBasedCurrency(modifiers(slayerState), oak, oakLogs),
        isNull,
      );
    });

    test('a completion pays it once per product', () {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
      rollAndCollectDrops(
        builder,
        oak,
        StubModifierProvider({'currencyGainBasedOnProduct': 50}),
        _NoLuck(),
        const NoSelectedRecipe(),
      );
      expect(
        builder.state.currency(Currency.gp),
        (oakLogs.sellsFor * 50 / 100).floor(),
      );
    });
  });

  // Melvor (archaeology.js, Archaeology.applyPrimaryProductMultipliers):
  // doubleConsumablesArchaeology doubles a found consumable that many times.
  group('doubleConsumablesArchaeology', () {
    late Registries aod;
    setUpAll(() async {
      aod = await loadCachedRegistries(
        expansions: {Expansion.atlasOfDiscovery},
      );
    });

    test('doubles a consumable find per point', () {
      final dividers = aod.items.byId(const MelvorId('melvorAoD:Dividers'));
      final found = ItemStack(dividers, count: 3);
      expect(withConsumablesDoubled(found, StubModifierProvider()).count, 3);
      expect(
        withConsumablesDoubled(
          found,
          StubModifierProvider({'doubleConsumablesArchaeology': 1}),
        ).count,
        6,
      );
      expect(
        withConsumablesDoubled(
          found,
          StubModifierProvider({'doubleConsumablesArchaeology': 2}),
        ).count,
        12,
      );
    });

    test('leaves other finds alone', () {
      final seeds = aod.items.byId(
        const MelvorId('melvorAoD:Ancient_Wildberry_Seeds'),
      );
      final found = ItemStack(seeds, count: 1);
      expect(
        withConsumablesDoubled(
          found,
          StubModifierProvider({'doubleConsumablesArchaeology': 1}),
        ).count,
        1,
      );
    });
  });
}
