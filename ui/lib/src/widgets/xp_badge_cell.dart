import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/count_badge_cell.dart';
import 'package:ui/src/widgets/style.dart';

/// A small square widget displaying an XP icon with an xp count badge.
///
/// Shows an XP icon centered on a light-grey background with a dark-grey
/// border. The xp amount is displayed in a pill-shaped badge overlapping
/// the bottom border.
class XpBadgeCell extends StatelessWidget {
  const XpBadgeCell({
    required this.xp,
    this.abyssal = false,
    this.inradius = TextBadgeCell.defaultInradius,
    super.key,
  });

  /// The XP one action grants; skill XP is fractional, like the game's.
  final num xp;

  /// Whether [xp] is abyssal XP, which an abyssal action grants instead of
  /// skill XP; the badge is tinted and labelled so.
  final bool abyssal;

  /// The size of the cell (width and height). Defaults to 48.
  final double inradius;

  @override
  Widget build(BuildContext context) {
    final iconSize = inradius * 28 / TextBadgeCell.defaultInradius;
    return Tooltip(
      message: abyssal ? 'Abyssal XP' : 'Skill XP',
      child: TextBadgeCell(
        backgroundColor: abyssal
            ? Style.abyssalXpBadgeBackgroundColor
            : Style.xpBadgeBackgroundColor,
        text: fractionalNumberString(xp.toDouble()),
        inradius: inradius,
        child: Center(
          child: CachedImage(
            assetPath: 'assets/media/main/xp.png',
            size: iconSize,
          ),
        ),
      ),
    );
  }
}
