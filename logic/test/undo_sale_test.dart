import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  late Item normalLogs;
  late Item oakLogs;
  late Item birdNest;

  setUp(() {
    normalLogs = testItems.byName('Normal Logs');
    oakLogs = testItems.byName('Oak Logs');
    birdNest = testItems.byName('Bird Nest');
  });

  GlobalState bank({int gp = 100}) => GlobalState.test(
    testRegistries,
    inventory: Inventory.fromItems(testItems, [
      ItemStack(normalLogs, count: 10),
      ItemStack(oakLogs, count: 5),
      ItemStack(birdNest, count: 2),
    ]),
    gp: gp,
  );

  test('undoing a sale puts back the items, gold and statistics', () {
    final start = bank();
    final (sold, sale) = start.sellItemWithReceipt(
      ItemStack(oakLogs, count: 5),
    );
    expect(sold.inventory.countOfItem(oakLogs), 0);
    expect(sale!.amount, sold.gp - start.gp);

    final undone = sold.undoSale(sale);
    expect(undone.gp, start.gp);
    // Back in its old slot, not at the end of the bank.
    expect(undone.inventory.items.map((s) => s.item), [
      normalLogs,
      oakLogs,
      birdNest,
    ]);
    expect(undone.inventory.countOfItem(oakLogs), 5);
    expect(undone.statistics.generalStat(GeneralStat.itemsSold), 0);
    expect(undone.statistics.generalStat(GeneralStat.gpFromSales), 0);
    expect(undone.statistics.itemStat(oakLogs.id, ItemStat.timesSold), 0);
    expect(undone.statistics.itemStat(oakLogs.id, ItemStat.gpFromSale), 0);
    // Putting items back does not count as finding them again.
    expect(
      undone.inventory.totalAcquiredCount(oakLogs.id),
      start.inventory.totalAcquiredCount(oakLogs.id),
    );
  });

  test('undoing a partial sale tops the stack back up', () {
    final (sold, sale) = bank().sellItemWithReceipt(
      ItemStack(normalLogs, count: 3),
    );
    final undone = sold.undoSale(sale!);
    expect(undone.inventory.countOfItem(normalLogs), 10);
    expect(undone.inventory.items.first.item, normalLogs);
  });

  test('a sale cannot be undone once its gold is spent', () {
    final (sold, sale) = bank(
      gp: 0,
    ).sellItemWithReceipt(ItemStack(birdNest, count: 2));
    final spent = sold.addCurrency(Currency.gp, -1);
    expect(spent.undoSaleBlockedReason(sale!), isNotNull);
    expect(spent.undoSale(sale), same(spent));
  });

  test('a sale cannot be undone into a full bank', () {
    final (sold, sale) = bank().sellItemWithReceipt(
      ItemStack(oakLogs, count: 5),
    );
    // Fill every free slot with something else.
    var filled = sold;
    for (final item in testItems.all) {
      if (filled.inventoryUsed >= filled.inventoryCapacity) break;
      if (filled.inventory.countOfItem(item) > 0 || item == oakLogs) continue;
      filled = filled.copyWith(
        inventory: filled.inventory.adding(ItemStack(item, count: 1)),
      );
    }
    expect(filled.undoSaleBlockedReason(sale!), 'The bank is full');
    expect(filled.undoSale(sale), same(filled));
  });

  test('locked items are not sold, so there is nothing to undo', () {
    final start = bank();
    final locked = start.copyWith(
      bankTabs: start.bankTabs.setLocked([oakLogs.id], locked: true),
    );
    final (sold, sale) = locked.sellItemWithReceipt(
      ItemStack(oakLogs, count: 5),
    );
    expect(sale, isNull);
    expect(sold, same(locked));
  });

  test('undo restores charges scrapped by selling the last copy', () {
    const glovesId = MelvorId('melvorF:Thieving_Gloves');
    final gloves = testItems.byId(glovesId);
    final state = GlobalState.test(
      testRegistries,
      inventory: Inventory.empty(testItems).adding(ItemStack(gloves, count: 1)),
      itemCharges: {glovesId: 5},
    );
    final (sold, sale) = state.sellItemWithReceipt(ItemStack(gloves, count: 1));
    expect(sold.itemCharges, isNot(contains(glovesId)));
    expect(sold.undoSale(sale!).itemCharges[glovesId], 5);
  });
}
