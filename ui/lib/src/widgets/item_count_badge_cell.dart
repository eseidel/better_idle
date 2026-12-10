import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/count_badge_cell.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/style.dart';

/// A small square widget displaying an item icon with a count badge.
///
/// Shows an item icon centered on a background with a border. The count is
/// displayed in a pill-shaped badge overlapping the bottom border.
///
/// The border color indicates whether the player has enough of the item:
/// - Green border when [hasEnough] is true
/// - Red border when [hasEnough] is false
/// - Default grey border when [hasEnough] is null
class ItemCountBadgeCell extends StatelessWidget {
  const ItemCountBadgeCell({
    required this.item,
    required this.count,
    this.hasEnough,
    this.showShopBadge = false,
    this.inradius = TextBadgeCell.defaultInradius,
    super.key,
  });

  final Item item;
  final int count;
  final bool? hasEnough;
  final bool showShopBadge;
  final double inradius;

  @override
  Widget build(BuildContext context) {
    final borderColor = switch (hasEnough) {
      true => Style.successColor,
      false => Style.errorColor,
      null => null,
    };

    // Icon size is roughly 60% of the inradius
    final iconSize = inradius * 0.6;

    return Tooltip(
      message: item.name,
      preferBelow: false,
      child: Stack(
        children: [
          CountBadgeCell(
            inradius: inradius,
            backgroundColor: Style.xpBadgeBackgroundColor,
            borderColor: borderColor,
            count: count,
            child: Center(
              child: ItemImage(item: item, size: iconSize),
            ),
          ),
          if (showShopBadge)
            const Positioned(
              top: 1,
              left: 1,
              child: CachedImage(
                assetPath: 'assets/media/main/shop_header.png',
                size: 14,
              ),
            ),
        ],
      ),
    );
  }
}

/// A row of [ItemCountBadgeCell] widgets for displaying item requirements.
///
/// Use [ItemCountBadgesRow.required] to show required items without inventory
/// comparison, or [ItemCountBadgesRow.inventory] to show inventory counts with
/// color-coded borders indicating whether the player has enough.
class ItemCountBadgesRow extends StatelessWidget {
  const ItemCountBadgesRow._({
    required this.items,
    required this.showInventory,
    this.showShopBadge = false,
    this.onItemTap,
    super.key,
  });

  /// Creates a row showing required item counts (no inventory comparison).
  const ItemCountBadgesRow.required({
    required Map<MelvorId, int> items,
    bool showShopBadge = false,
    void Function(Item item)? onItemTap,
    Key? key,
  }) : this._(
         items: items,
         showInventory: false,
         showShopBadge: showShopBadge,
         onItemTap: onItemTap,
         key: key,
       );

  /// Creates a row showing inventory counts with color-coded borders.
  const ItemCountBadgesRow.inventory({
    required Map<MelvorId, int> items,
    bool showShopBadge = false,
    void Function(Item item)? onItemTap,
    Key? key,
  }) : this._(
         items: items,
         showInventory: true,
         showShopBadge: showShopBadge,
         onItemTap: onItemTap,
         key: key,
       );

  final Map<MelvorId, int> items;
  final bool showInventory;
  final bool showShopBadge;

  /// Optional callback when an item is tapped.
  final void Function(Item item)? onItemTap;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const Text(
        'None',
        style: TextStyle(color: Style.textColorSecondary),
      );
    }

    final state = context.state;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: items.entries.map((entry) {
        final item = state.registries.items.byId(entry.key);
        final requiredCount = entry.value;

        final itemHasShopBadge =
            showShopBadge &&
            state.registries.shop.purchasesContainingItem(item.id).isNotEmpty;

        Widget cell;
        if (showInventory) {
          final inventoryCount = state.inventory.countOfItem(item);
          final hasEnough = inventoryCount >= requiredCount;
          cell = ItemCountBadgeCell(
            item: item,
            count: inventoryCount,
            hasEnough: hasEnough,
            showShopBadge: itemHasShopBadge,
          );
        } else {
          cell = ItemCountBadgeCell(
            item: item,
            count: requiredCount,
            showShopBadge: itemHasShopBadge,
          );
        }

        if (onItemTap != null) {
          return GestureDetector(onTap: () => onItemTap!(item), child: cell);
        }
        return cell;
      }).toList(),
    );
  }
}
