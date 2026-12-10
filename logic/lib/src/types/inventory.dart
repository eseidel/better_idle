import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/items.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

class ItemStack {
  const ItemStack(this.item, {required this.count});
  final Item item;
  final int count;

  ItemStack copyWith({int? count}) {
    return ItemStack(item, count: count ?? this.count);
  }

  /// What this stack sells for, in [Item.sellsForCurrency].
  int get sellsFor => item.sellsFor * count;
}

/// What [stacks] sell for, one total per sale currency in [Currency] order
/// (Melvor: `Bank.getBankValue`). Each stack sells for [price], by default
/// its base price before sale modifiers (`GlobalState.saleValueOf` applies
/// them). Nothing sells for 0 GP.
List<CurrencyStack> saleValue(
  Iterable<ItemStack> stacks, {
  int Function(ItemStack stack) price = _basePrice,
}) {
  final totals = <Currency, int>{};
  for (final stack in stacks) {
    final currency = stack.item.sellsForCurrency;
    totals[currency] = (totals[currency] ?? 0) + price(stack);
  }
  if (totals.isEmpty) return const [CurrencyStack(Currency.gp, 0)];
  return [
    for (final currency in Currency.values)
      if (totals[currency] case final amount?) CurrencyStack(currency, amount),
  ];
}

int _basePrice(ItemStack stack) => stack.sellsFor;

class Inventory {
  Inventory.fromJson(ItemRegistry items, Map<String, dynamic> json)
    : _items = items,
      _counts = <Item, int>{},
      _orderedItems = [],
      _totalAcquired = <MelvorId, int>{} {
    final countsJson = json['counts'] as Map<String, dynamic>;
    final orderedItemsJson = json['orderedItems'] as List<dynamic>;

    for (final idString in orderedItemsJson) {
      // If the item id is not in the registry this will throw a StateError.
      // Consider a mode that gracefully ignores unknown items.
      final id = MelvorId.fromJson(idString as String);
      final item = items.byId(id);
      _counts[item] = countsJson[idString] as int;
      _orderedItems.add(item);
    }

    // Parse totalAcquired (optional for backwards compatibility)
    final totalAcquiredJson =
        json['totalAcquired'] as Map<String, dynamic>? ?? {};
    for (final entry in totalAcquiredJson.entries) {
      _totalAcquired[MelvorId.fromJson(entry.key)] = entry.value as int;
    }
  }

  const Inventory.empty(ItemRegistry items)
    : _items = items,
      _counts = const <Item, int>{},
      _orderedItems = const [],
      _totalAcquired = const <MelvorId, int>{};

  @visibleForTesting
  Inventory.fromItems(ItemRegistry items, List<ItemStack> stacks)
    : _items = items,
      _counts = <Item, int>{},
      _orderedItems = [],
      _totalAcquired = <MelvorId, int>{} {
    for (final stack in stacks) {
      _counts[stack.item] = stack.count;
      _orderedItems.add(stack.item);
    }
  }

  Inventory._({
    required ItemRegistry items,
    required Map<Item, int> counts,
    required List<Item> orderedItems,
    required Map<MelvorId, int> totalAcquired,
  }) : _items = items,
       _counts = counts,
       _orderedItems = orderedItems,
       _totalAcquired = totalAcquired;

  final ItemRegistry _items;
  final Map<Item, int> _counts;
  final List<Item> _orderedItems;
  final Map<MelvorId, int> _totalAcquired;

  Map<String, dynamic> toJson() {
    return {
      'counts': _counts.map((key, value) => MapEntry(key.id.toJson(), value)),
      'orderedItems': _orderedItems.map((item) => item.id.toJson()).toList(),
      'totalAcquired': _totalAcquired.map(
        (key, value) => MapEntry(key.toJson(), value),
      ),
    };
  }

  /// Returns true if this item has ever been acquired.
  bool hasEverAcquired(MelvorId itemId) => _totalAcquired.containsKey(itemId);

  /// How many distinct items have ever been acquired (the item log's
  /// found count).
  int get foundItemCount => _totalAcquired.length;

  /// Returns total count of this item ever acquired.
  int totalAcquiredCount(MelvorId itemId) => _totalAcquired[itemId] ?? 0;

  List<ItemStack> get items => _orderedItems
      .map((item) => ItemStack(item, count: _counts[item]!))
      .toList();

  int countOfItem(Item item) => _counts[item] ?? 0;

  int countById(MelvorId id) {
    final item = _items.byId(id);
    return countOfItem(item);
  }

  /// Returns true if the item can be added to this inventory.
  /// An item can be added if there's an existing stack of the same item,
  /// or if there's room for a new item type (slots < capacity).
  bool canAdd(Item item, {required int capacity}) {
    // If we already have this item type, we can always stack more
    if (_counts.containsKey(item)) {
      return true;
    }
    // Otherwise, we need an empty slot
    return _orderedItems.length < capacity;
  }

  /// Returns a copy with [stack] added.
  ///
  /// This is the one place items enter the bank, so it also keeps the item
  /// log: [found] items count toward [totalAcquiredCount] (Melvor's
  /// `ItemStats.TimesFound`). Pass `found: false` when an item merely
  /// returns to the bank, such as on unequip, as Melvor's `Bank.addItem`
  /// does.
  Inventory adding(ItemStack stack, {bool found = true}) {
    final copy = InventoryEditor(this)..add(stack, found: found);
    return copy.inventory;
  }

  Inventory removing(ItemStack stack) {
    if (!_counts.containsKey(stack.item)) return this;
    final copy = InventoryEditor(this)..remove(stack);
    return copy.inventory;
  }

  /// Where [item] sits in the bank order, or null if none are held.
  int? positionOf(Item item) {
    final index = _orderedItems.indexOf(item);
    return index < 0 ? null : index;
  }

  /// Returns a copy with [stack] put back, as when a sale is undone: a new
  /// slot goes back at [position] (clamped to the bank) rather than the end,
  /// and the item log is untouched.
  Inventory restoring(ItemStack stack, {required int position}) {
    final editor = InventoryEditor(this)..add(stack, found: false);
    final ordered = editor.inventory._orderedItems;
    if (!_counts.containsKey(stack.item)) {
      ordered
        ..removeLast()
        ..insert(position.clamp(0, ordered.length), stack.item);
    }
    return editor.inventory;
  }

  /// Returns a copy with [item] moved to [index] in the bank order, taking
  /// that slot: items between shift one place toward where [item] was.
  /// Unchanged if [item] isn't held.
  Inventory moving(Item item, int index) {
    final from = _orderedItems.indexOf(item);
    if (from < 0) return this;
    final orderedItems = List<Item>.from(_orderedItems)
      ..removeAt(from)
      ..insert(index.clamp(0, _orderedItems.length - 1), item);
    return Inventory._(
      items: _items,
      counts: Map<Item, int>.from(_counts),
      orderedItems: orderedItems,
      totalAcquired: _totalAcquired,
    );
  }

  int _itemRegistryOrder(Item a, Item b) {
    final indexA = _items.indexForItem(a);
    final indexB = _items.indexForItem(b);
    return indexA.compareTo(indexB);
  }

  /// Returns a new inventory with items sorted by their registry order.
  Inventory sorted([int Function(Item, Item)? compare]) {
    final orderedItems = List<Item>.from(_orderedItems)
      ..sort(compare ?? _itemRegistryOrder);
    return Inventory._(
      items: _items,
      counts: Map<Item, int>.from(_counts),
      orderedItems: orderedItems,
      totalAcquired: _totalAcquired, // Keep unchanged
    );
  }
}

/// Updates a copy of an [Inventory] in place.
///
/// [inventory] shares its collections with the editor, so it reflects every
/// change; whoever holds the editor must not let [inventory] be seen as a
/// finished value until it stops editing. The tick loop uses this to add
/// each completion's items without copying the whole bank.
class InventoryEditor {
  InventoryEditor(Inventory source)
    : inventory = Inventory._(
        items: source._items,
        counts: Map.of(source._counts),
        orderedItems: List.of(source._orderedItems),
        totalAcquired: Map.of(source._totalAcquired),
      );

  /// The inventory being edited.
  final Inventory inventory;

  /// Adds [stack]; when [found], it also counts towards the items ever
  /// acquired.
  void add(ItemStack stack, {bool found = true}) {
    final counts = inventory._counts;
    final existingCount = counts[stack.item];
    if (existingCount == null) {
      counts[stack.item] = stack.count;
      inventory._orderedItems.add(stack.item);
    } else {
      counts[stack.item] = existingCount + stack.count;
    }
    if (found) {
      final totalAcquired = inventory._totalAcquired;
      final itemId = stack.item.id;
      totalAcquired[itemId] = (totalAcquired[itemId] ?? 0) + stack.count;
    }
  }

  /// Removes [stack], dropping the item's slot when none are left. Items ever
  /// acquired are not reduced.
  void remove(ItemStack stack) {
    final counts = inventory._counts;
    final existingCount = counts[stack.item];
    if (existingCount == null) return;
    final newCount = existingCount - stack.count;
    if (newCount <= 0) {
      counts.remove(stack.item);
      inventory._orderedItems.remove(stack.item);
    } else {
      counts[stack.item] = newCount;
    }
  }
}
