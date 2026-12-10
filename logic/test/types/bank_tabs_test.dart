import 'dart:convert';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  late Item normalLogs;
  late Item oakLogs;
  late Item lobster;

  setUpAll(() async {
    await loadTestRegistries();
    normalLogs = testItems.byName('Normal Logs');
    oakLogs = testItems.byName('Oak Logs');
    lobster = testItems.byName('Lobster');
  });

  GlobalState stateWith(List<ItemStack> stacks) => GlobalState.test(
    testRegistries,
    inventory: Inventory.fromItems(testItems, stacks),
  );

  group('BankTabs', () {
    test('starts with one tab and everything in it', () {
      const tabs = BankTabs.empty();
      expect(tabs.tabCount, 1);
      expect(tabs.tabOf(normalLogs.id), 0);
    });

    test('addTab stops at maxTabs', () {
      var tabs = const BankTabs(tabCount: BankTabs.maxTabs - 1);
      tabs = tabs.addTab();
      expect(tabs.tabCount, BankTabs.maxTabs);
      expect(tabs.addTab().tabCount, BankTabs.maxTabs);
    });

    test('moveItems ignores out of range tabs and tab 0 clears entry', () {
      var tabs = const BankTabs(tabCount: 2).moveItems([normalLogs.id], 1);
      expect(tabs.tabOf(normalLogs.id), 1);
      expect(tabs.moveItems([normalLogs.id], 5).tabOf(normalLogs.id), 1);
      tabs = tabs.moveItems([normalLogs.id], 0);
      expect(tabs.itemTabs, isEmpty);
    });

    test('removeTab sends items home and shifts later tabs', () {
      final tabs = const BankTabs(
        tabCount: 3,
      ).moveItems([normalLogs.id], 1).moveItems([oakLogs.id], 2).removeTab(1);
      expect(tabs.tabCount, 2);
      expect(tabs.tabOf(normalLogs.id), 0);
      expect(tabs.tabOf(oakLogs.id), 1);
      expect(tabs.removeTab(0).tabCount, 2);
    });

    test('moveTab reorders tabs and their items but never tab 0', () {
      final tabs = const BankTabs(tabCount: 4)
          .moveItems([normalLogs.id], 1)
          .moveItems([oakLogs.id], 2)
          .moveItems([lobster.id], 3)
          .moveTab(1, 3);
      expect(tabs.tabOf(normalLogs.id), 3);
      expect(tabs.tabOf(oakLogs.id), 1);
      expect(tabs.tabOf(lobster.id), 2);
      expect(tabs.moveTab(0, 2), same(tabs));
      expect(tabs.moveTab(2, 0), same(tabs));
    });

    test('selected tab is remembered and follows tab changes', () {
      var tabs = const BankTabs(tabCount: 4).select(2);
      expect(tabs.selectedTab, 2);
      expect(tabs.select(9).selectedTab, 2);
      expect(tabs.moveTab(2, 3).selectedTab, 3);
      expect(tabs.removeTab(1).selectedTab, 1);
      tabs = tabs.removeTab(2);
      expect(tabs.selectedTab, 0);
      final json = const BankTabs(tabCount: 3).select(2).toJson();
      expect(BankTabs.fromJson(json).selectedTab, 2);
    });

    test('JSON round trip', () {
      final tabs = const BankTabs(
        tabCount: 3,
      ).moveItems([normalLogs.id], 2).setLocked([oakLogs.id], locked: true);
      final copy = BankTabs.fromJson(
        jsonDecode(jsonEncode(tabs.toJson())) as Map<String, dynamic>,
      );
      expect(copy.tabCount, 3);
      expect(copy.tabOf(normalLogs.id), 2);
      expect(copy.isLocked(oakLogs.id), isTrue);
      expect(BankTabs.maybeFromJson(null), isNull);
    });

    test('names are trimmed, capped, and cleared when blank', () {
      var tabs = const BankTabs(tabCount: 2).rename(1, '  Food  ');
      expect(tabs.nameOf(1), 'Food');
      expect(
        tabs.rename(1, 'x' * 40).nameOf(1),
        hasLength(BankTabs.maxNameLength),
      );
      expect(tabs.rename(5, 'Nope').tabNames, {1: 'Food'});
      tabs = tabs.rename(1, '   ');
      expect(tabs.nameOf(1), isNull);
    });

    test('names and icons follow their tab when tabs move or go', () {
      final tabs = const BankTabs(
        tabCount: 4,
      ).rename(1, 'One').rename(2, 'Two').setIcon(3, lobster.id).moveTab(3, 1);
      expect(tabs.iconOf(1), lobster.id);
      expect(tabs.nameOf(2), 'One');
      expect(tabs.nameOf(3), 'Two');
      final removed = tabs.removeTab(2);
      expect(removed.tabNames, {2: 'Two'});
      expect(removed.iconOf(1), lobster.id);
      expect(removed.removeTab(1).tabIcons, isEmpty);
    });

    test('names and icons survive JSON', () {
      final tabs = const BankTabs(
        tabCount: 2,
      ).rename(1, 'Food').setIcon(1, lobster.id);
      final copy = BankTabs.fromJson(
        jsonDecode(jsonEncode(tabs.toJson())) as Map<String, dynamic>,
      );
      expect(copy.nameOf(1), 'Food');
      expect(copy.iconOf(1), lobster.id);
      expect(copy.setIcon(1, null).iconOf(1), isNull);
    });
  });

  group('GlobalState bank tabs', () {
    // Melvor: new Bank(game, 12, 20) starts with 12 tabs; each Extra Bank
    // Tab purchase adds one (Bank.addTabs).
    test('12 tabs, plus one per Extra Bank Tab bought', () {
      var state = stateWith(const []);
      expect(state.maxBankTabs, 12);
      for (var i = 1; i < 12; i++) {
        state = state.addBankTab();
      }
      expect(state.bankTabs.tabCount, 12);
      expect(state.canAddBankTab, isFalse);
      expect(state.addBankTab().bankTabs.tabCount, 12);

      const extraTab = MelvorId('melvorF:ExtraBankTab');
      expect(testRegistries.shop.byId(extraTab)!.contains.bankTab, isTrue);
      state = state
          .addCurrency(Currency.gp, 100000000)
          .purchaseShopItem(extraTab);
      expect(state.maxBankTabs, 13);
      expect(state.addBankTab().bankTabs.tabCount, 13);
    });

    test('survive a GlobalState JSON round trip', () {
      var state = stateWith([ItemStack(normalLogs, count: 3)]);
      state = state
          .addBankTab()
          .moveItemsToBankTab([normalLogs], 1)
          .setItemsLocked([normalLogs], locked: true);
      final restored = GlobalState.fromJson(
        testRegistries,
        jsonDecode(jsonEncode(state.toJson())) as Map<String, dynamic>,
      );
      expect(restored.bankTabs.tabCount, 2);
      expect(restored.bankTabs.tabOf(normalLogs.id), 1);
      expect(restored.bankTabs.isLocked(normalLogs.id), isTrue);
    });

    test('new items land in their remembered tab', () {
      var state = stateWith([
        ItemStack(oakLogs, count: 1),
        ItemStack(normalLogs, count: 1),
      ]).addBankTab().moveItemsToBankTab([normalLogs], 1);
      expect(state.stacksInTab(0).map((s) => s.item), [oakLogs]);
      expect(state.stacksInTab(1).map((s) => s.item), [normalLogs]);

      // Sell out and restock: it returns to tab 1.
      state = state.sellItem(ItemStack(normalLogs, count: 1));
      expect(state.stacksInTab(1), isEmpty);
      state = state.copyWith(
        inventory: state.inventory.adding(ItemStack(normalLogs, count: 2)),
      );
      expect(state.stacksInTab(1).single.count, 2);
    });

    test('default sort order applies within a tab', () {
      var state = stateWith([
        ItemStack(oakLogs, count: 1),
        ItemStack(normalLogs, count: 1),
      ]).addBankTab().moveItemsToBankTab([oakLogs, normalLogs], 1);
      state = state.sortInventory();
      final names = state.stacksInTab(1).map((s) => s.item.name).toList();
      expect(names, ['Normal Logs', 'Oak Logs']);
    });

    // Melvor: Bank.sortButtonOnClick with each BankSortOrderSetting.
    group('sort orders', () {
      // Sale prices: Normal Logs 1, Oak Logs 5, Lobster 108.
      // Stack values: Normal Logs 1000, Oak Logs 50, Lobster 108.
      GlobalState banked() => stateWith([
        ItemStack(oakLogs, count: 10),
        ItemStack(lobster, count: 1),
        ItemStack(normalLogs, count: 1000),
      ]);
      List<String> sortedNames(BankSortOrder order) => banked()
          .sortInventory(order)
          .inventory
          .items
          .map((s) => s.item.name)
          .toList();

      test('item value', () {
        expect(sortedNames(BankSortOrder.itemValueDescending), [
          'Lobster',
          'Oak Logs',
          'Normal Logs',
        ]);
        expect(sortedNames(BankSortOrder.itemValueAscending), [
          'Normal Logs',
          'Oak Logs',
          'Lobster',
        ]);
      });

      test('stack value', () {
        expect(sortedNames(BankSortOrder.stackValueDescending), [
          'Normal Logs',
          'Lobster',
          'Oak Logs',
        ]);
        expect(sortedNames(BankSortOrder.stackValueAscending), [
          'Oak Logs',
          'Lobster',
          'Normal Logs',
        ]);
      });

      test('equal values keep the default order', () {
        final state = stateWith([
          ItemStack(oakLogs, count: 1),
          ItemStack(normalLogs, count: 5),
        ]).sortInventory(BankSortOrder.stackValueDescending);
        expect(state.inventory.items.map((s) => s.item.name), [
          'Normal Logs',
          'Oak Logs',
        ]);
      });
    });

    // Bank.moveItemInTab and storeCustomSortOrder (bank2.js): dragging an
    // item onto another takes its place, and the arrangement is what the
    // Custom sort order restores.
    group('custom order', () {
      List<String> names(GlobalState state) =>
          state.inventory.items.map((s) => s.item.name).toList();
      GlobalState banked() => stateWith([
        ItemStack(normalLogs, count: 1),
        ItemStack(oakLogs, count: 1),
        ItemStack(lobster, count: 1),
      ]);

      test('dragging takes the target slot, either way', () {
        final down = banked().moveBankItem(normalLogs, onto: lobster);
        expect(names(down), ['Oak Logs', 'Lobster', 'Normal Logs']);
        final up = banked().moveBankItem(lobster, onto: normalLogs);
        expect(names(up), ['Lobster', 'Normal Logs', 'Oak Logs']);
        final state = banked();
        expect(state.moveBankItem(normalLogs, onto: normalLogs), same(state));
        final outsider = testItems.byName('Willow Logs');
        expect(names(banked().moveBankItem(outsider, onto: lobster)), [
          'Normal Logs',
          'Oak Logs',
          'Lobster',
        ]);
      });

      test('Custom restores the arrangement after another sort', () {
        final arranged = banked().moveBankItem(lobster, onto: normalLogs);
        final byValue = arranged.sortInventory(
          BankSortOrder.itemValueAscending,
        );
        expect(names(byValue), ['Normal Logs', 'Oak Logs', 'Lobster']);
        expect(names(byValue.sortInventory(BankSortOrder.custom)), [
          'Lobster',
          'Normal Logs',
          'Oak Logs',
        ]);
      });

      test('Custom with no arrangement keeps and stores the order', () {
        final state = banked().sortInventory(BankSortOrder.custom);
        expect(names(state), ['Normal Logs', 'Oak Logs', 'Lobster']);
        expect(state.bankTabs.customOrder, [
          normalLogs.id,
          oakLogs.id,
          lobster.id,
        ]);
      });

      test('items sold and restocked return to their place', () {
        // Lobster, Normal Logs, Oak Logs.
        final arranged = banked().moveBankItem(lobster, onto: normalLogs);
        final sold = arranged.copyWith(
          inventory: arranged.inventory.removing(ItemStack(lobster, count: 1)),
        );
        // Lobster is out of the bank when Oak Logs moves, so it keeps its
        // place in the custom order after the held items.
        final moved = sold.moveBankItem(oakLogs, onto: normalLogs);
        expect(moved.bankTabs.customOrder, [
          oakLogs.id,
          normalLogs.id,
          lobster.id,
        ]);
        final restocked = moved.copyWith(
          inventory: moved.inventory.adding(ItemStack(lobster, count: 1)),
        );
        expect(names(restocked.sortInventory(BankSortOrder.custom)), [
          'Oak Logs',
          'Normal Logs',
          'Lobster',
        ]);
      });

      test('the custom order is saved', () {
        final state = banked().moveBankItem(lobster, onto: normalLogs);
        final json = jsonDecode(jsonEncode(state.bankTabs.toJson()));
        final loaded = BankTabs.fromJson(json as Map<String, dynamic>);
        expect(loaded.customOrder, state.bankTabs.customOrder);
        expect(const BankTabs.empty().toJson(), isNot(contains('customOrder')));
      });
    });

    test('moving an item that is not banked does nothing', () {
      final state = stateWith([]).addBankTab().moveItemsToBankTab([lobster], 1);
      expect(state.bankTabs.itemTabs, isEmpty);
    });

    test('locked items cannot be sold, singly or in bulk', () {
      var state = stateWith([
        ItemStack(normalLogs, count: 5),
        ItemStack(oakLogs, count: 5),
      ]).setItemsLocked([normalLogs], locked: true);

      final single = state.sellItem(ItemStack(normalLogs, count: 5));
      expect(single.inventory.countOfItem(normalLogs), 5);
      expect(single.gp, state.gp);

      final bulk = state.sellItems([
        ItemStack(normalLogs, count: 5),
        ItemStack(oakLogs, count: 5),
      ]);
      expect(bulk.inventory.countOfItem(normalLogs), 5);
      expect(bulk.inventory.countOfItem(oakLogs), 0);
      expect(bulk.gp, state.gp + oakLogs.sellsFor * 5);

      state = state.setItemsLocked([normalLogs], locked: false);
      final unlockedSale = state.sellItem(ItemStack(normalLogs, count: 5));
      expect(unlockedSale.inventory.countOfItem(normalLogs), 0);
    });

    test('sellUnlockedInTab only sells unlocked items of that tab', () {
      final state =
          stateWith([
            ItemStack(normalLogs, count: 2),
            ItemStack(oakLogs, count: 2),
            ItemStack(lobster, count: 2),
          ]).addBankTab().moveItemsToBankTab([lobster], 1).setItemsLocked([
            oakLogs,
          ], locked: true);
      expect(state.unlockedStacksInTab(0).map((s) => s.item), [normalLogs]);
      final sold = state.sellUnlockedInTab(0);
      expect(sold.inventory.countOfItem(normalLogs), 0);
      expect(sold.inventory.countOfItem(oakLogs), 2);
      expect(sold.inventory.countOfItem(lobster), 2);
    });

    test('sellUnlockedOfType sells unlocked items of that type in any tab', () {
      final willowLogs = testItems.byName('Willow Logs');
      final state =
          stateWith([
            ItemStack(normalLogs, count: 2),
            ItemStack(oakLogs, count: 2),
            ItemStack(willowLogs, count: 2),
            ItemStack(lobster, count: 2),
          ]).addBankTab().moveItemsToBankTab([oakLogs], 1).setItemsLocked([
            willowLogs,
          ], locked: true);
      expect(state.unlockedStacksOfType('Logs').map((s) => s.item), [
        normalLogs,
        oakLogs,
      ]);
      final sold = state.sellUnlockedOfType('Logs');
      expect(sold.inventory.countOfItem(normalLogs), 0);
      expect(sold.inventory.countOfItem(oakLogs), 0);
      expect(sold.inventory.countOfItem(willowLogs), 2);
      expect(sold.inventory.countOfItem(lobster), 2);
    });

    test('lock and unlock a whole tab or the whole bank', () {
      var state = stateWith([
        ItemStack(normalLogs, count: 1),
        ItemStack(lobster, count: 1),
      ]).addBankTab().moveItemsToBankTab([lobster], 1);
      state = state.setTabLocked(1, locked: true);
      expect(state.bankTabs.isLocked(lobster.id), isTrue);
      expect(state.bankTabs.isLocked(normalLogs.id), isFalse);
      state = state.setAllItemsLocked(locked: true);
      expect(state.bankTabs.isLocked(normalLogs.id), isTrue);
      state = state.setAllItemsLocked(locked: false);
      expect(state.bankTabs.lockedItems, isEmpty);
    });

    test('removeBankTab and moveBankTab go through state', () {
      var state = stateWith([ItemStack(lobster, count: 1)])
          .addBankTab()
          .addBankTab()
          .moveItemsToBankTab([lobster], 1)
          .moveBankTab(1, 2);
      expect(state.bankTabs.tabOf(lobster.id), 2);
      state = state.removeBankTab(2);
      expect(state.bankTabs.tabCount, 2);
      expect(state.stacksInTab(0).single.item, lobster);
    });

    // Melvor Bank.getTabMedia: the picked icon, else the tab's first item.
    test('a tab shows its picked icon, else its first item', () {
      var state = stateWith([
        ItemStack(normalLogs, count: 1),
        ItemStack(lobster, count: 1),
      ]).addBankTab().addBankTab().moveItemsToBankTab([lobster], 1);
      expect(state.bankTabIcon(0), normalLogs);
      expect(state.bankTabIcon(1), lobster);
      expect(state.bankTabIcon(2), isNull);
      state = state.setBankTabIcon(2, oakLogs).renameBankTab(2, 'Logs');
      expect(state.bankTabIcon(2), oakLogs);
      expect(state.bankTabs.nameOf(2), 'Logs');
      state = state.setBankTabIcon(2, null);
      expect(state.bankTabIcon(2), isNull);
    });
  });
}
