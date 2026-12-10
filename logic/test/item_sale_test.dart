import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Items sell for their own currency (`Item.sellsFor`, a currency and a
/// quantity in Melvor): GP in the base game, Abyssal Pieces for most of Into
/// the Abyss's items. `Bank.getItemSalePrice` and `Bank.processItemSale` in
/// bank2.js.
void main() {
  late Registries abyss;
  late Item crimsonBiter;
  late Item normalLogs;
  late Item rawShrimp;

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    crimsonBiter = abyss.items.byId(
      const MelvorId('melvorItA:Raw_Crimson_Biter'),
    );
    normalLogs = testItems.byName('Normal Logs');
    rawShrimp = testItems.byName('Raw Shrimp');
  });

  group('sale price modifiers', () {
    GlobalState wearing(String name, Currency currency) => GlobalState.test(
      testRegistries,
      equipment: ringWithModifier(
        name,
        50,
        scope: ModifierScope(currencyId: currency.id),
      ),
    );

    test('currencyGainFromLogSales raises logs sold for its currency', () {
      final gp = wearing('currencyGainFromLogSales', Currency.gp);
      expect(gp.salePrice(normalLogs, count: 10), 15);
      expect(gp.salePrice(rawShrimp, count: 10), 10 * rawShrimp.sellsFor);
      final ap = wearing('currencyGainFromLogSales', Currency.abyssalPieces);
      expect(ap.salePrice(normalLogs, count: 10), 10);
    });

    test('currencyGainFromRawFishSales raises raw fish', () {
      final gp = wearing('currencyGainFromRawFishSales', Currency.gp);
      expect(
        gp.salePrice(rawShrimp, count: 10),
        (10 * rawShrimp.sellsFor * 1.5).floor(),
      );
      expect(gp.salePrice(normalLogs, count: 10), 10);
    });
  });

  test('Item Alchemy takes only items that sell for GP', () {
    // AltMagic.getSpellItemSelection filters by specialCost.currency.
    final alchemy = abyss.altMagic.byId(
      const MelvorId('melvorF:ItemAlchemyI'),
    )!;
    expect(alchemy.costCurrency, Currency.gp);
    final state = GlobalState.test(abyss);
    expect(state.altMagicPickProblem(alchemy, crimsonBiter.id), isNotNull);
    expect(
      state.altMagicPickProblem(alchemy, abyss.items.byName('Normal Logs').id),
      isNull,
    );
  });
}
