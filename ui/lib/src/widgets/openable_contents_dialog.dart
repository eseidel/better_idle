import 'package:collection/collection.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/labeled_section.dart';

/// Shows a dialog displaying the possible contents of an openable item.
void showOpenableContentsDialog(BuildContext context, Item item) {
  showDialog<void>(
    context: context,
    builder: (context) => OpenableContentsDialog(item: item),
  );
}

/// A dialog that displays the possible contents of an openable item.
class OpenableContentsDialog extends StatelessWidget {
  const OpenableContentsDialog({required this.item, super.key});

  final Item item;

  @override
  Widget build(BuildContext context) {
    final items = context.state.registries.items;
    final dropTable = item.dropTable;

    return AlertDialog(
      title: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ItemImage(item: item, size: 48),
          const SizedBox(height: 8),
          Text(item.name),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LabeledSection(
              label: 'Possible contents',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (dropTable != null)
                    ...dropTable.entries
                        .sorted((a, b) => b.weight.compareTo(a.weight))
                        .map((entry) {
                          final entryItem = items.byId(entry.itemID);
                          return DropRow(
                            prefix: _formatQuantity(
                              entry.minQuantity,
                              entry.maxQuantity,
                            ),
                            icon: ItemImage(item: entryItem, size: 20),
                            name: entryItem.name,
                          );
                        }),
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

  String _formatQuantity(int min, int max) {
    if (min == max) {
      return '$min x';
    }
    return 'Up to $max x';
  }
}
