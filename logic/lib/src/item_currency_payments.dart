import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/item_costs.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/inventory.dart';

/// Paying and receiving Melvor's mixed item and currency amounts.
extension ItemCurrencyPayments on GlobalState {
  /// Why [costs] can't be paid, or null if they can.
  String? cannotAffordReason(ItemCurrencyCosts costs) {
    for (final MapEntry(key: id, value: count) in costs.items.entries) {
      final item = registries.items.byId(id);
      final have = inventory.countOfItem(item);
      if (have < count) return 'Need $count ${item.name} (have $have)';
    }
    for (final cost in costs.currencies.costs) {
      if (currency(cost.currency) < cost.amount) {
        return 'Need ${cost.amount} ${cost.currency.name}';
      }
    }
    return null;
  }

  /// Whether the player holds every item and currency in [costs].
  bool canAfford(ItemCurrencyCosts costs) => cannotAffordReason(costs) == null;

  /// This state having paid [costs]. Currencies go through
  /// [GlobalState.addCurrency], so GP paid counts as GP spent (Melvor's
  /// `Currency.remove` records every removal).
  GlobalState paying(ItemCurrencyCosts costs) {
    var newInventory = inventory;
    for (final MapEntry(key: id, value: count) in costs.items.entries) {
      newInventory = newInventory.removing(
        ItemStack(registries.items.byId(id), count: count),
      );
    }
    var state = copyWith(inventory: newInventory);
    for (final cost in costs.currencies.costs) {
      state = state.addCurrency(cost.currency, -cost.amount);
    }
    return state;
  }

  /// This state having been given [rewards]; like Melvor's rewards, items
  /// go to the bank even past its space.
  GlobalState receiving(ItemCurrencyCosts rewards) {
    if (rewards.isEmpty) return this;
    var newInventory = inventory;
    for (final MapEntry(key: id, value: count) in rewards.items.entries) {
      newInventory = newInventory.adding(
        ItemStack(registries.items.byId(id), count: count),
      );
    }
    final newCurrencies = Map<Currency, int>.from(currencies);
    for (final cost in rewards.currencies.costs) {
      newCurrencies[cost.currency] =
          (newCurrencies[cost.currency] ?? 0) + cost.amount;
    }
    return copyWith(inventory: newInventory, currencies: newCurrencies);
  }
}
