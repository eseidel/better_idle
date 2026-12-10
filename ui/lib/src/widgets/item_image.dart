import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/cached_image.dart';

/// A widget that displays an item's icon image with loading and fallback.
///
/// While the image is loading, displays a hourglass icon.
/// If the image fails to load or the item has no media path, shows fallback.
class ItemImage extends StatelessWidget {
  const ItemImage({required this.item, this.size = 32, super.key});

  /// The item whose icon to display.
  final Item item;

  /// The size of the image (width and height).
  final double size;

  @override
  Widget build(BuildContext context) {
    return CachedImage(assetPath: item.media, size: size);
  }
}
