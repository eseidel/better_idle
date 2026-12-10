import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/count_badge_cell.dart';
import 'package:ui/src/widgets/mastery_pool_xp_badge_cell.dart';
import 'package:ui/src/widgets/mastery_xp_badge_cell.dart';
import 'package:ui/src/widgets/xp_badge_cell.dart';

/// The XP one completion grants, as a line of text: its abyssal XP for an
/// abyssal action, its skill XP otherwise, to two decimals.
String xpPerActionLabel(XpPerAction perAction) => perAction.abyssalXp > 0
    ? '${fractionalNumberString(perAction.abyssalXp)} Abyssal XP'
    : '${fractionalNumberString(perAction.xp)} Skill XP';

/// A row of XP badge cells showing skill XP, mastery XP, and mastery pool XP.
///
/// Computes XP values from the current state and action.
class XpBadgesRow extends StatelessWidget {
  const XpBadgesRow({
    required this.action,
    this.inradius = TextBadgeCell.defaultInradius,
    this.trailing,
    super.key,
  });

  final SkillAction action;

  /// The size of each badge cell (width and height). Defaults to 48.
  final double inradius;

  /// Optional widget to append after the mastery pool XP badge.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final perAction = xpPerAction(
      context.state,
      action,
      context.state.createActionModifierProvider(
        action,
        conditionContext: ConditionContext.empty, // UI display only.
        consumesOnType: null,
      ),
    );
    final spacing = inradius * 8 / TextBadgeCell.defaultInradius;
    final abyssal = action.placement.realm != Realm.melvor;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        // An action outside Melvor grants abyssal XP instead of skill XP.
        XpBadgeCell(
          xp: abyssal ? perAction.abyssalXp : perAction.xp,
          abyssal: abyssal,
          inradius: inradius,
        ),
        SizedBox(width: spacing),
        MasteryXpBadgeCell(masteryXp: perAction.masteryXp, inradius: inradius),
        SizedBox(width: spacing),
        MasteryPoolXpBadgeCell(
          masteryPoolXp: perAction.masteryPoolXp,
          inradius: inradius,
        ),
        if (trailing != null) ...[SizedBox(width: spacing), trailing!],
      ],
    );
  }
}
