import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/style.dart';

/// Displays an image for an action, using its media path if available,
/// or falling back to the primary item image.
class ActionImage extends StatelessWidget {
  const ActionImage({required this.action, this.size = 24, super.key});

  final Masterable action;
  final double size;

  @override
  Widget build(BuildContext context) {
    // First try direct media path from action.
    final media = mediaForAction(action);
    if (media != null && media.isNotEmpty) {
      return CachedImage(assetPath: media, size: size);
    }

    // Fall back to looking up the primary item's image.
    final itemId = primaryItemIdForAction(action);
    if (itemId != null) {
      final items = context.state.registries.items;
      final item = items.all.where((i) => i.id == itemId).firstOrNull;
      if (item != null) {
        return ItemImage(item: item, size: size);
      }
    }

    // Last resort: show a generic icon.
    return SizedBox(
      width: size,
      height: size,
      child: Icon(
        Icons.circle,
        size: size * 0.67,
        color: Style.iconColorDefault,
      ),
    );
  }
}
