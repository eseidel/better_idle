import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/count_badge_cell.dart';
import 'package:ui/src/widgets/style.dart';

/// A small square widget displaying a mastery pool icon with a mastery
/// pool xp count badge.
///
/// Shows a mastery pool icon centered on a light-grey background with a
/// dark-grey border. The mastery pool xp amount is displayed in a pill-shaped
/// badge overlapping the bottom border.
class MasteryPoolXpBadgeCell extends StatelessWidget {
  const MasteryPoolXpBadgeCell({
    required this.masteryPoolXp,
    this.inradius = TextBadgeCell.defaultInradius,
    super.key,
  });

  /// Fractional, like the game's mastery XP.
  final double masteryPoolXp;

  /// The size of the cell (width and height). Defaults to 48.
  final double inradius;

  @override
  Widget build(BuildContext context) {
    final iconSize = inradius * 28 / TextBadgeCell.defaultInradius;
    return TextBadgeCell(
      backgroundColor: Style.xpBadgeBackgroundColor,
      text: fractionalNumberString(masteryPoolXp),
      inradius: inradius,
      child: Center(
        child: CachedImage(
          assetPath: 'assets/media/main/mastery_pool.png',
          size: iconSize,
        ),
      ),
    );
  }
}
