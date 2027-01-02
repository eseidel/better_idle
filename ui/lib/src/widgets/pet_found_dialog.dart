import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/flourishes.dart';
import 'package:ui/src/widgets/style.dart';

/// A celebratory dialog shown when the player finds a pet.
class PetFoundDialog extends StatelessWidget {
  const PetFoundDialog({
    required this.pet,
    required this.modifierMetadata,
    required this.numberMultiplier,
    super.key,
  });

  final Pet pet;
  final ModifierMetadataRegistry modifierMetadata;

  /// The save's `GlobalState.numberMultiplier`, for hit point values.
  final int numberMultiplier;

  @override
  Widget build(BuildContext context) {
    final descriptions = modifierMetadata.describeModifiers(
      pet.modifiers,
      numberMultiplier: numberMultiplier,
    );

    return Confetti(
      child: AlertDialog(
        title: Column(
          children: [
            CachedImage(assetPath: pet.media, size: 80),
            const SizedBox(height: 12),
            const Text('Pet Found!'),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                pet.name,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (descriptions.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final desc in descriptions)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      desc,
                      style: TextStyle(
                        fontSize: 14,
                        color: Style.textColorSuccess,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}
