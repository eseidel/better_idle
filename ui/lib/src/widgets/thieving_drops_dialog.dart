import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/labeled_section.dart';
import 'package:ui/src/widgets/style.dart';

/// A dialog that displays the drops for a thieving NPC.
class ThievingDropsDialog extends StatelessWidget {
  const ThievingDropsDialog({required this.action, super.key});

  final ThievingAction action;

  @override
  Widget build(BuildContext context) {
    final items = context.state.registries.items;
    final inventory = context.state.inventory;

    return AlertDialog(
      title: Row(
        children: [
          if (action.media != null) ...[
            CachedImage(assetPath: action.media),
            const SizedBox(width: 8),
          ],
          Expanded(child: Text(action.name)),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LabeledSection(
              label: 'Currency',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final drop in action.currencyDrops)
                    DropRow(
                      prefix: '1 - ${drop.amount}',
                      icon: CachedImage(
                        assetPath: drop.currency.assetPath,
                        size: 20,
                      ),
                      name: drop.currency.abbreviation,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            LabeledSection(
              label: 'Common Drops',
              child: action.dropTable != null
                  ? _buildDropTable(items, action.dropTable!)
                  : _none,
            ),
            const SizedBox(height: 16),
            LabeledSection(
              label: 'Rare Drops',
              child: switch (action.uniqueDrop) {
                final drop? => _uniqueDrop(
                  items,
                  inventory,
                  drop.itemId,
                  drop.count,
                ),
                null => _none,
              },
            ),
            const SizedBox(height: 16),
            LabeledSection(
              label: 'Area Unique Drops',
              child: action.area.uniqueDrops.isEmpty
                  ? _none
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final drop in action.area.uniqueDrops)
                          _uniqueDrop(
                            items,
                            inventory,
                            drop.itemId,
                            drop.count,
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  static const _none = Text(
    'None',
    style: TextStyle(color: Style.textColorSecondary),
  );

  /// [count] of a unique drop, hidden as "???" until the player has found one.
  Widget _uniqueDrop(
    ItemRegistry items,
    Inventory inventory,
    MelvorId itemId,
    int count,
  ) {
    if (!inventory.hasEverAcquired(itemId)) {
      return DropRow(
        prefix: '$count x',
        icon: const Icon(Icons.question_mark, size: 20),
        name: '???',
      );
    }
    final item = items.byId(itemId);
    return DropRow(
      prefix: '$count x',
      icon: ItemImage(item: item, size: 20),
      name: item.name,
    );
  }

  Widget _buildDropTable(ItemRegistry items, Droppable dropTable) {
    if (dropTable is! DropChance) {
      return const Text(
        'Unknown loot format',
        style: TextStyle(color: Style.textColorSecondary),
      );
    }

    final innerTable = dropTable.child;
    if (innerTable is! DropTable) {
      return const Text(
        'Unknown loot format',
        style: TextStyle(color: Style.textColorSecondary),
      );
    }

    // Sort entries by weight descending (most common first)
    final sortedEntries = List<DropTableEntry>.from(innerTable.entries)
      ..sort((a, b) => b.weight.compareTo(a.weight));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: sortedEntries.map((entry) {
        final item = items.byId(entry.itemID);
        return DropRow(
          prefix: _formatQuantity(entry.minQuantity, entry.maxQuantity),
          icon: ItemImage(item: item, size: 20),
          name: item.name,
        );
      }).toList(),
    );
  }

  String _formatQuantity(int min, int max) {
    if (min == max) {
      return '$min x';
    }
    return '$min - $max x';
  }
}
