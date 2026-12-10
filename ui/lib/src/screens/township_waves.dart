import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/style.dart';

/// The next abyssal wave: what it takes, what the town has to meet it and
/// what winning pays, with a one-tap Fight button (Melvor's "Fight Wave
/// Now"). Shown once the Abyssal Gateway stands.
class AbyssalWaveCard extends StatelessWidget {
  const AbyssalWaveCard({required this.state, super.key});

  final GlobalState state;

  @override
  Widget build(BuildContext context) {
    final blocker = state.abyssalWaveBlocker;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.all(8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Abyssal Wave', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              'Takes ${preciseNumberString(state.abyssalWaveSize)} '
              'Armour & Weaponry; the town can field '
              '${preciseNumberString(state.abyssalWaveDefence)}.',
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                _Reward(
                  assetPath: Skill.town.assetPath,
                  label: '${approximateCountString(state.abyssalWaveXp)} AXP',
                ),
                if (state.abyssalWaveAbyssalPieces > 0)
                  _Reward(
                    assetPath: Currency.abyssalPieces.assetPath,
                    label: approximateCountString(
                      state.abyssalWaveAbyssalPieces,
                    ),
                  ),
                if (state.abyssalWaveAbyssalSlayerCoins > 0)
                  _Reward(
                    assetPath: Currency.abyssalSlayerCoins.assetPath,
                    label: approximateCountString(
                      state.abyssalWaveAbyssalSlayerCoins,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                ElevatedButton(
                  onPressed: blocker == null
                      ? () => context.dispatch(FightAbyssalWaveAction())
                      : null,
                  child: const Text('Fight Wave'),
                ),
                if (blocker != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      blocker,
                      style: TextStyle(
                        color: Style.unmetRequirementColor,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Reward extends StatelessWidget {
  const _Reward({required this.assetPath, required this.label});

  final String assetPath;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CachedImage(assetPath: assetPath, size: 20),
        const SizedBox(width: 4),
        Text(label),
      ],
    );
  }
}
