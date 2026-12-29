import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/style.dart';

/// Says the player is stunned, in the app bar of every page: a ring that
/// runs down until they can act again. A stun lasts a few seconds and stops
/// every action alike, so the actions themselves don't change their looks.
class StunIndicator extends StatelessWidget {
  const StunIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    final stunned = context.state.stunned;
    if (!stunned.isStunned) return const SizedBox.shrink();
    return Tooltip(
      message: 'Stunned',
      child: SizedBox.square(
        dimension: 40,
        child: Stack(
          alignment: Alignment.center,
          children: [
            const CachedImage(
              assetPath: 'assets/media/status/stunned.png',
              size: 20,
            ),
            // The end never changes, so rebuilds don't restart the ring.
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 1, end: 0),
              duration: durationFromTicks(stunned.ticksRemaining),
              builder: (context, left, _) => CircularProgressIndicator(
                value: left,
                strokeWidth: 3,
                color: Style.warningColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
