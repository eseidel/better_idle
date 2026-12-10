import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Bank.getItemSalePrice (bank2.js): the price is raised by
// itemSaleCurrencyGain, plus currencyGainFromLogSales for items of type Logs
// and currencyGainFromRawFishSales for Raw Fish and Raw Magic Fish, each
// asked for the item's sale currency (currency.modQuery); then floored.
void main() {
  // Into the Abyss, for raw fish that sell for Abyssal Pieces.
  late Registries abyss;

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  ModifierScope inCurrency(Currency currency) =>
      ModifierScope(currencyId: currency.id);

  int price(Item item, Equipment equipment, {int count = 10}) =>
      GlobalState.test(
        abyss,
        equipment: equipment,
      ).salePrice(ItemStack(item, count: count));

  group('salePrice', () {
    test('without modifiers is the base price', () {
      final sword = abyss.items.byName('Bronze Sword');
      expect(
        price(sword, const Equipment.empty()),
        ItemStack(sword, count: 10).sellsFor,
      );
    });

    test('itemSaleCurrencyGain raises every item in its currency', () {
      final sword = abyss.items.byName('Bronze Sword');
      final base = sword.sellsFor * 10;
      final gp = ringWithModifier(
        'itemSaleCurrencyGain',
        20,
        scope: inCurrency(Currency.gp),
      );
      expect(price(sword, gp), (base * 1.2).floor());
      // Scoped to Abyssal Pieces, it leaves a GP item alone.
      final ap = ringWithModifier(
        'itemSaleCurrencyGain',
        20,
        scope: inCurrency(Currency.abyssalPieces),
      );
      expect(price(sword, ap), base);
    });

    test('currencyGainFromLogSales applies to items of type Logs', () {
      final logs = abyss.items.byName('Normal Logs');
      expect(logs.type, 'Logs');
      final ring = ringWithModifier(
        'currencyGainFromLogSales',
        50,
        scope: inCurrency(Currency.gp),
      );
      expect(price(logs, ring), (logs.sellsFor * 10 * 1.5).floor());
      final sword = abyss.items.byName('Bronze Sword');
      expect(price(sword, ring), sword.sellsFor * 10);
    });

    test('currencyGainFromRawFishSales applies to raw fish in their '
        'currency', () {
      final biter = abyss.items.byId(
        const MelvorId('melvorItA:Raw_Crimson_Biter'),
      );
      expect(biter.sellsForCurrency, Currency.abyssalPieces);
      final base = biter.sellsFor * 10;
      final ap = ringWithModifier(
        'currencyGainFromRawFishSales',
        10,
        scope: inCurrency(Currency.abyssalPieces),
      );
      expect(price(biter, ap), (base * 1.1).floor());
      final gp = ringWithModifier(
        'currencyGainFromRawFishSales',
        10,
        scope: inCurrency(Currency.gp),
      );
      expect(price(biter, gp), base);
    });

    test('Raw Magic Fish counts as raw fish', () {
      final magicFish = abyss.items.byId(rawMagicFishId);
      final ring = ringWithModifier('currencyGainFromRawFishSales', 100);
      expect(price(magicFish, ring), magicFish.sellsFor * 10 * 2);
    });

    test('never below 0', () {
      final sword = abyss.items.byName('Bronze Sword');
      final ring = ringWithModifier('itemSaleCurrencyGain', -200);
      expect(price(sword, ring), 0);
    });
  });

  test('sellItem pays salePrice in the item currency', () {
    final biter = abyss.items.byId(
      const MelvorId('melvorItA:Raw_Crimson_Biter'),
    );
    final stack = ItemStack(biter, count: 10);
    final state = GlobalState.test(
      abyss,
      inventory: Inventory.fromItems(abyss.items, [stack]),
      equipment: ringWithModifier('currencyGainFromRawFishSales', 10),
    );
    final sold = state.sellItem(stack);
    expect(sold.currency(Currency.abyssalPieces), state.salePrice(stack));
    expect(sold.currency(Currency.gp), 0);
  });
}
