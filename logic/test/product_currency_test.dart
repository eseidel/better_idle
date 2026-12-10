import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/modifier_rewards.dart';
import 'package:logic/src/thieving_modifiers.dart';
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

/// #678: rewards paid from an item's sale price are paid in, and asked for,
/// the item's own sale currency (Melvor: `item.sellsFor.currency.modQuery`).
void main() {
  late Registries abyss;

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  ModifierScope inCurrency(Currency currency) =>
      ModifierScope(currencyId: currency.id);

  ModifierAccessors providerFor(Equipment equipment, SkillAction action) =>
      GlobalState.test(
        abyss,
        equipment: equipment,
      ).createActionModifierProvider(
        action,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      );

  /// The first of [actions] whose product sells for Abyssal Pieces.
  T abyssalAction<T extends SkillAction>(
    Iterable<T> actions,
    MelvorId Function(T) product,
  ) => actions.firstWhere(
    (action) =>
        abyss.items.byId(product(action)).sellsForCurrency ==
        Currency.abyssalPieces,
  );

  // Fletching.actionRewards: fletchingItemToCurrencyChance with the
  // product's currency modQuery; pays 150% of its price in that currency.
  group('fletchingSaleCurrency', () {
    test('sells an Abyssal product for Abyssal Pieces', () {
      final action = abyssalAction(abyss.fletching.actions, (a) => a.productId);
      final product = ItemStack(abyss.items.byId(action.productId), count: 2);
      final ring = ringWithModifier(
        'fletchingItemToCurrencyChance',
        100,
        scope: inCurrency(Currency.abyssalPieces),
      );
      final sold = fletchingSaleCurrency(
        providerFor(ring, action),
        action,
        product,
        _FixedRandom(0),
      );
      expect(
        sold,
        CurrencyStack(
          Currency.abyssalPieces,
          (product.item.sellsFor * 2 * 1.5).floor(),
        ),
      );
    });

    test('a GP-scoped chance does not apply to an Abyssal product', () {
      final action = abyssalAction(abyss.fletching.actions, (a) => a.productId);
      final product = ItemStack(abyss.items.byId(action.productId), count: 1);
      final ring = ringWithModifier(
        'fletchingItemToCurrencyChance',
        100,
        scope: inCurrency(Currency.gp),
      );
      expect(
        fletchingSaleCurrency(
          providerFor(ring, action),
          action,
          product,
          _FixedRandom(0),
        ),
        isNull,
      );
    });
  });

  // Crafting.actionRewards: crafting30CurrencyGainChance pays 30% of the
  // crafted item's price; Fishing.actionRewards: fishingCurrencyGainChance
  // pays the fish's price. Both through Skill.modifyCurrencyReward.
  group('rollProductCurrency', () {
    test('Crafting pays 30% of the price', () {
      final action = abyss.crafting.actions.first;
      final item = abyss.items.byId(action.productId);
      final ring = ringWithModifier('crafting30CurrencyGainChance', 100);
      expect(
        rollProductCurrency(
          providerFor(ring, action),
          action,
          item,
          _FixedRandom(0),
        ),
        CurrencyStack(item.sellsForCurrency, (item.sellsFor * 0.3).floor()),
      );
    });

    test('Fishing pays an Abyssal fish in Abyssal Pieces', () {
      final action = abyssalAction(abyss.fishing.actions, (a) => a.productId);
      final fish = abyss.items.byId(action.productId);
      final ring = ringWithModifier(
        'fishingCurrencyGainChance',
        100,
        scope: inCurrency(Currency.abyssalPieces),
      );
      expect(
        rollProductCurrency(
          providerFor(ring, action),
          action,
          fish,
          _FixedRandom(0),
        ),
        CurrencyStack(Currency.abyssalPieces, fish.sellsFor),
      );
      final gpOnly = ringWithModifier(
        'fishingCurrencyGainChance',
        100,
        scope: inCurrency(Currency.gp),
      );
      expect(
        rollProductCurrency(
          providerFor(gpOnly, action),
          action,
          fish,
          _FixedRandom(0),
        ),
        isNull,
      );
    });

    test('nothing without the chance, and no roll', () {
      final action = abyss.crafting.actions.first;
      final item = abyss.items.byId(action.productId);
      final random = _ThrowingRandom();
      expect(
        rollProductCurrency(
          providerFor(const Equipment.empty(), action),
          action,
          item,
          random,
        ),
        isNull,
      );
    });

    test('a crafting completion adds the currency', () {
      final action = abyss.crafting.actions.first;
      final item = abyss.items.byId(action.productId);
      final ring = ringWithModifier('crafting30CurrencyGainChance', 100);
      final builder = StateUpdateBuilder(
        GlobalState.test(abyss, equipment: ring),
      );
      rollAndCollectDrops(
        builder,
        action,
        providerFor(ring, action),
        _FixedRandom(0.99),
        const NoSelectedRecipe(),
      );
      expect(
        builder.state.currency(item.sellsForCurrency),
        (item.sellsFor * 0.3).floor(),
      );
    });
  });

  // Thieving.actionRewards: thievingAutoSellPrice with the drop's currency
  // modQuery, paid through Skill.modifyCurrencyReward (currencyGain, not
  // the pickpocket's flatThievingCurrencyGain).
  group('thievingAutoSellPrice', () {
    test('sells a drop in its own currency', () {
      final npc = abyss.thieving.actions.first;
      // Any drop that sells for Abyssal Pieces.
      final loot = ItemStack(
        abyss.items.byId(const MelvorId('melvorItA:Raw_Crimson_Biter')),
        count: 1,
      );
      expect(loot.item.sellsForCurrency, Currency.abyssalPieces);
      final builder = StateUpdateBuilder(GlobalState.test(abyss));
      final result = applyThievingLoot(
        builder,
        npc,
        loot,
        StubModifierProvider({
          'thievingAutoSellPrice': 15,
          'flatThievingCurrencyGain': 1000,
        }),
        _FixedRandom(0.99),
      );
      expect(result.item, isNull);
      expect(
        builder.state.currency(Currency.abyssalPieces),
        loot.item.sellsFor * 15,
      );
      expect(builder.state.gp, 0);
    });
  });
}

class _ThrowingRandom implements Random {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('rolled without a chance');
}
