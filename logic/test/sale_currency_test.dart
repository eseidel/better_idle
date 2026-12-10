import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

/// #583: items sell for their own currency (Melvor `Item.sellsFor.currency`).
void main() {
  late Registries abyss;
  late Item biter;

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    biter = abyss.items.byId(const MelvorId('melvorItA:Crimson_Biter'));
  });

  test('Into the Abyss items sell for Abyssal Pieces', () {
    expect(biter.sellsForCurrency, Currency.abyssalPieces);
    expect(abyss.items.byName('Shrimp').sellsForCurrency, Currency.gp);
  });

  test('undoing a sale takes back the sale currency', () {
    final state = GlobalState.test(
      abyss,
      inventory: Inventory.fromItems(abyss.items, [ItemStack(biter, count: 3)]),
    );
    final (sold, sale) = state.sellItemWithReceipt(ItemStack(biter, count: 2));
    expect(sale!.currency, Currency.abyssalPieces);
    final undone = sold.undoSale(sale);
    expect(undone.currency(Currency.abyssalPieces), 0);
    expect(undone.inventory.countOfItem(biter), 3);
    expect(undone.statistics.generalStat(GeneralStat.itemsSold), 0);
  });

  // Bank.getItemSalePrice pays in item.sellsFor.currency.
  test('selling pays the sale currency', () {
    final state = GlobalState.test(
      abyss,
      inventory: Inventory.fromItems(abyss.items, [ItemStack(biter, count: 3)]),
    );
    final sold = state.sellItem(ItemStack(biter, count: 2));
    expect(sold.currency(Currency.abyssalPieces), biter.sellsFor * 2);
    expect(sold.gp, 0);
    expect(sold.statistics.generalStat(GeneralStat.gpFromSales), 0);
  });

  // Bank.getBankValue: one total per currency.
  test('saleValue totals each sale currency', () {
    final shrimp = abyss.items.byName('Shrimp');
    expect(saleValue([]), const [CurrencyStack(Currency.gp, 0)]);
    expect(
      saleValue([ItemStack(biter, count: 2), ItemStack(shrimp, count: 3)]),
      [
        CurrencyStack(Currency.gp, shrimp.sellsFor * 3),
        CurrencyStack(Currency.abyssalPieces, biter.sellsFor * 2),
      ],
    );
  });

  // Summoning.addNonShardCosts: an item that sells for Abyssal Pieces costs
  // recipeAPCost (5000) worth instead of recipeGPCost (1000). (Abyssal
  // recipes aren't loaded yet: resolveDataPackages drops them.)
  test('summoning non-shard costs use 5000 AP worth for an AP item', () {
    final apItem = Item.test(
      'Abyssal Thing',
      gp: 100,
      sellsForCurrency: Currency.abyssalPieces,
    );
    expect(nonShardBaseQuantity(apItem), 50);
    expect(nonShardBaseQuantity(Item.test('Thing', gp: 100)), 10);
  });
}
