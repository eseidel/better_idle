import 'dart:math';

import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

/// Parses Melvor's `[{id, quantity}]` item list (`itemCosts`,
/// `runesRequired`, `providedRunes` and the like) into quantities by item
/// id, ids defaulting to [namespace].
Map<MelvorId, int> parseItemQuantities(
  List<dynamic>? json, {
  required String namespace,
}) {
  if (json == null) return const {};
  return {
    for (final entry in json.cast<Map<String, dynamic>>())
      MelvorId.fromJsonWithNamespace(
        entry['id'] as String,
        defaultNamespace: namespace,
      ): entry['quantity'] as int,
  };
}

/// Items and currencies paid together, such as the cost of making a map.
@immutable
class ItemCurrencyCosts {
  const ItemCurrencyCosts({
    this.items = const {},
    this.currencies = CurrencyCosts.empty,
  });

  factory ItemCurrencyCosts.fromJson(
    Map<String, dynamic>? json, {
    required String namespace,
  }) {
    if (json == null) return empty;
    return ItemCurrencyCosts(
      items: parseItemQuantities(
        json['items'] as List<dynamic>?,
        namespace: namespace,
      ),
      currencies: CurrencyCosts.fromJson(json['currencies'] as List<dynamic>?),
    );
  }

  static const empty = ItemCurrencyCosts();

  final Map<MelvorId, int> items;
  final CurrencyCosts currencies;

  bool get isEmpty => items.isEmpty && currencies.isEmpty;

  /// These costs and [other] together.
  ItemCurrencyCosts operator +(ItemCurrencyCosts other) {
    if (other.isEmpty) return this;
    if (isEmpty) return other;
    final items = {...this.items};
    for (final MapEntry(:key, :value) in other.items.entries) {
      items[key] = (items[key] ?? 0) + value;
    }
    final amounts = <Currency, int>{
      for (final cost in currencies.costs) cost.currency: cost.amount,
    };
    for (final cost in other.currencies.costs) {
      amounts[cost.currency] = (amounts[cost.currency] ?? 0) + cost.amount;
    }
    return ItemCurrencyCosts(
      items: items,
      currencies: CurrencyCosts([
        for (final MapEntry(:key, :value) in amounts.entries)
          CurrencyStack(key, value),
      ]),
    );
  }

  /// These costs times [multiplier], rounded down, items to at least one
  /// (`Costs.addItemsAndCurrency`).
  ItemCurrencyCosts scaled(num multiplier) {
    if (multiplier == 1) return this;
    return ItemCurrencyCosts(
      items: {
        for (final MapEntry(:key, :value) in items.entries)
          key: max((value * multiplier).floor(), 1),
      },
      currencies: CurrencyCosts([
        for (final cost in currencies.costs)
          CurrencyStack(cost.currency, (cost.amount * multiplier).floor()),
      ]),
    );
  }
}
