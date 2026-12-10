import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

/// How the bank is organized into tabs, and which items are locked.
///
/// Mirrors Melvor's `Bank.defaultItemTabs`, `Bank.lockedItems` and tab count
/// (bank2.js). Which tab an item sits in is remembered even after the item
/// leaves the bank, so a restocked item lands back in its tab
/// (`Bank.getItemDefaultTab`). Order within a tab is the inventory order, so
/// the default bank sort order keeps working inside each tab.
///
/// Tab index 0 is the first tab; items with no assignment live in tab 0.
@immutable
class BankTabs {
  const BankTabs({
    this.tabCount = 1,
    this.selectedTab = 0,
    this.itemTabs = const {},
    this.lockedItems = const {},
    this.customOrder = const [],
    this.tabNames = const {},
    this.tabIcons = const {},
  }) : assert(tabCount >= 1, 'A bank always has at least one tab');

  const BankTabs.empty() : this();

  factory BankTabs.fromJson(Map<String, dynamic> json) {
    final tabCount = json['tabCount'] as int;
    final itemTabsJson = json['itemTabs'] as Map<String, dynamic>? ?? {};
    final lockedJson = json['lockedItems'] as List<dynamic>? ?? [];
    final customJson = json['customOrder'] as List<dynamic>? ?? [];
    final namesJson = json['tabNames'] as Map<String, dynamic>? ?? {};
    final iconsJson = json['tabIcons'] as Map<String, dynamic>? ?? {};
    return BankTabs(
      tabCount: tabCount,
      selectedTab: (json['selectedTab'] as int? ?? 0).clamp(0, tabCount - 1),
      itemTabs: itemTabsJson.map(
        (key, value) => MapEntry(MelvorId.fromJson(key), value as int),
      ),
      lockedItems: lockedJson
          .map((id) => MelvorId.fromJson(id as String))
          .toSet(),
      customOrder: [
        for (final id in customJson) MelvorId.fromJson(id as String),
      ],
      tabNames: namesJson.map(
        (key, value) => MapEntry(int.parse(key), value as String),
      ),
      tabIcons: iconsJson.map(
        (key, value) =>
            MapEntry(int.parse(key), MelvorId.fromJson(value as String)),
      ),
    );
  }

  static BankTabs? maybeFromJson(dynamic json) {
    if (json == null) return null;
    return BankTabs.fromJson(json as Map<String, dynamic>);
  }

  /// Melvor's `Bank.MAXIMUM_TABS`.
  static const int maxTabs = 255;

  final int tabCount;

  /// The tab the player last viewed, so the bank reopens where they left it.
  final int selectedTab;

  /// Remembered tab for each item that was moved off tab 0.
  final Map<MelvorId, int> itemTabs;

  final Set<MelvorId> lockedItems;

  /// The order the player arranged the bank in by hand, which
  /// [BankSortOrder.custom] puts it back in (Melvor `Bank.customSortOrder`).
  /// Empty until the player first rearranges or picks Custom.
  final List<MelvorId> customOrder;

  /// Names the player gave tabs; unnamed tabs show their number. Melvor's
  /// tabs have no names, only icons.
  final Map<int, String> tabNames;

  /// The item each tab shows as its icon, when the player picked one
  /// (Melvor `Bank.tabIcons`). Other tabs show their first item
  /// (`Bank.getTabMedia`).
  final Map<int, MelvorId> tabIcons;

  /// Longest tab name, so a name fits on a tab chip.
  static const int maxNameLength = 20;

  bool get canAddTab => tabCount < maxTabs;

  /// The tab [item] belongs in.
  int tabOf(MelvorId item) {
    final tab = itemTabs[item] ?? 0;
    return tab < tabCount ? tab : 0;
  }

  bool isLocked(MelvorId item) => lockedItems.contains(item);

  /// The name the player gave [tab], or null if it has none.
  String? nameOf(int tab) => tabNames[tab];

  /// The item the player picked as [tab]'s icon, or null if none.
  MelvorId? iconOf(int tab) => tabIcons[tab];

  BankTabs _copy({
    int? tabCount,
    int? selectedTab,
    Map<MelvorId, int>? itemTabs,
    Set<MelvorId>? lockedItems,
    List<MelvorId>? customOrder,
    Map<int, String>? tabNames,
    Map<int, MelvorId>? tabIcons,
  }) => BankTabs(
    tabCount: tabCount ?? this.tabCount,
    selectedTab: selectedTab ?? this.selectedTab,
    itemTabs: itemTabs ?? this.itemTabs,
    lockedItems: lockedItems ?? this.lockedItems,
    customOrder: customOrder ?? this.customOrder,
    tabNames: tabNames ?? this.tabNames,
    tabIcons: tabIcons ?? this.tabIcons,
  );

  /// Rekeys [byTab] with [remap]; entries it maps to null are dropped.
  static Map<int, V> _remapKeys<V>(
    Map<int, V> byTab,
    int? Function(int) remap,
  ) {
    return {for (final entry in byTab.entries) ?remap(entry.key): entry.value};
  }

  /// Names [tab] [name], trimmed and cut to [maxNameLength]. A blank name
  /// clears it, so the tab shows its number again.
  BankTabs rename(int tab, String name) {
    if (tab < 0 || tab >= tabCount) return this;
    final trimmed = name.trim();
    final names = Map<int, String>.from(tabNames);
    if (trimmed.isEmpty) {
      names.remove(tab);
    } else {
      names[tab] = trimmed.length > maxNameLength
          ? trimmed.substring(0, maxNameLength)
          : trimmed;
    }
    return _copy(tabNames: names);
  }

  /// Shows [item] as [tab]'s icon, or its first item again when [item] is
  /// null (Melvor `setSelectedItemAsTabIcon`, `resetTabIcon`).
  BankTabs setIcon(int tab, MelvorId? item) {
    if (tab < 0 || tab >= tabCount) return this;
    final icons = Map<int, MelvorId>.from(tabIcons);
    if (item == null) {
      icons.remove(tab);
    } else {
      icons[tab] = item;
    }
    return _copy(tabIcons: icons);
  }

  /// Remembers [held], the bank's order now, as the custom order (Melvor
  /// `storeCustomSortOrder`). Items arranged before but no longer held keep
  /// their order after these, so they return to it when restocked.
  BankTabs storeCustomOrder(List<MelvorId> held) {
    final heldSet = held.toSet();
    return _copy(
      customOrder: [
        ...held,
        for (final id in customOrder)
          if (!heldSet.contains(id)) id,
      ],
    );
  }

  /// Remembers [tab] as the one being viewed.
  BankTabs select(int tab) =>
      tab < 0 || tab >= tabCount ? this : _copy(selectedTab: tab);

  /// Adds an empty tab at the end. No-op at [maxTabs].
  BankTabs addTab() => canAddTab ? _copy(tabCount: tabCount + 1) : this;

  /// Removes tab [index], moving its items to tab 0 and shifting later tabs
  /// down. The first tab cannot be removed.
  BankTabs removeTab(int index) {
    if (index <= 0 || index >= tabCount) return this;
    final tabs = <MelvorId, int>{};
    for (final entry in itemTabs.entries) {
      final tab = entry.value;
      if (tab == index) continue; // Falls back to tab 0.
      final shifted = tab > index ? tab - 1 : tab;
      if (shifted != 0) tabs[entry.key] = shifted;
    }
    var selected = selectedTab;
    if (selected == index) {
      selected = 0;
    } else if (selected > index) {
      selected--;
    }
    int? remap(int tab) => tab == index ? null : (tab > index ? tab - 1 : tab);
    return _copy(
      tabCount: tabCount - 1,
      selectedTab: selected,
      itemTabs: tabs,
      tabNames: _remapKeys(tabNames, remap),
      tabIcons: _remapKeys(tabIcons, remap),
    );
  }

  /// Moves tab [from] to position [to], carrying its items along. The first
  /// tab is where unassigned items live, so it stays put and nothing moves
  /// before it.
  BankTabs moveTab(int from, int to) {
    if (from < 1 || from >= tabCount || to < 1 || to >= tabCount) return this;
    if (from == to) return this;
    int remap(int tab) {
      if (tab == from) return to;
      if (from < to && tab > from && tab <= to) return tab - 1;
      if (from > to && tab >= to && tab < from) return tab + 1;
      return tab;
    }

    return _copy(
      selectedTab: remap(selectedTab),
      itemTabs: itemTabs.map((id, tab) => MapEntry(id, remap(tab))),
      tabNames: _remapKeys(tabNames, remap),
      tabIcons: _remapKeys(tabIcons, remap),
    );
  }

  /// Moves [items] to [tab]. They land after the tab's existing items.
  BankTabs moveItems(Iterable<MelvorId> items, int tab) {
    if (tab < 0 || tab >= tabCount) return this;
    final tabs = Map<MelvorId, int>.from(itemTabs);
    for (final id in items) {
      if (tab == 0) {
        tabs.remove(id);
      } else {
        tabs[id] = tab;
      }
    }
    return _copy(itemTabs: tabs);
  }

  /// Locks or unlocks [items] (Melvor `toggleItemLock`).
  BankTabs setLocked(Iterable<MelvorId> items, {required bool locked}) {
    final set = Set<MelvorId>.from(lockedItems);
    if (locked) {
      set.addAll(items);
    } else {
      set.removeAll(items);
    }
    return _copy(lockedItems: set);
  }

  Map<String, dynamic> toJson() => {
    'tabCount': tabCount,
    'selectedTab': selectedTab,
    'itemTabs': itemTabs.map((key, value) => MapEntry(key.toJson(), value)),
    'lockedItems': lockedItems.map((id) => id.toJson()).toList(),
    if (customOrder.isNotEmpty)
      'customOrder': [for (final id in customOrder) id.toJson()],
    if (tabNames.isNotEmpty)
      'tabNames': tabNames.map((tab, name) => MapEntry('$tab', name)),
    if (tabIcons.isNotEmpty)
      'tabIcons': tabIcons.map((tab, id) => MapEntry('$tab', id.toJson())),
  };
}

/// The orders the bank's sort button can put items in (Melvor's
/// `BankSortOrderSetting`).
///
/// Value orders compare sale prices in the item's own currency; items that
/// sell for different currencies group by currency first, as Melvor's
/// `sortByCurrencyValue` does. Equal values keep the default order.
enum BankSortOrder {
  /// The game's item order (Melvor's `Bank.defaultSortOrder`).
  standard('Default'),
  itemValueDescending('Item value: high to low'),
  itemValueAscending('Item value: low to high'),
  stackValueDescending('Stack value: high to low'),
  stackValueAscending('Stack value: low to high'),

  /// The order the player last arranged by hand ([BankTabs.customOrder]).
  custom('Custom');

  const BankSortOrder(this.label);

  final String label;

  /// Whether this order compares the whole stack's value, not one item's.
  bool get byStack =>
      this == stackValueDescending || this == stackValueAscending;

  /// Whether lower values come first.
  bool get ascending =>
      this == itemValueAscending || this == stackValueAscending;
}
