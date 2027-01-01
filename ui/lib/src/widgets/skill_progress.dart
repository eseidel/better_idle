import 'dart:math';

import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/equipment_slots.dart';

/// A skill's level and XP toward the next one.
///
/// In a realm other than Melvor it shows the abyssal level instead, which is
/// what gates that realm's actions, and, given the [skill], a way to raise
/// its cap in a mode that sells cap increases.
class SkillProgress extends StatelessWidget {
  const SkillProgress({
    required this.skillState,
    this.realm = Realm.melvor,
    this.skill,
    super.key,
  });
  final SkillState skillState;
  final Realm realm;

  /// The skill shown, for raising its abyssal level cap and showing the
  /// charges left on gear it uses up.
  final Skill? skill;

  @override
  Widget build(BuildContext context) {
    final abyssal = realm != Realm.melvor;
    final xpProgress = abyssal
        ? skillState.abyssalProgress
        : skillState.progress;
    final xp = abyssal ? skillState.abyssalXp : skillState.xp;
    final levelCap = abyssal ? skillState.abyssalLevelCap : skillState.levelCap;
    final levelLabel = abyssal ? 'Abyssal Level' : 'Skill Level';
    final xpLabel = abyssal ? 'Abyssal XP' : 'Skill XP';

    final currentXp = xp - xpProgress.lastLevelXp;
    final nextLevelXpNeeded = xpProgress.nextLevelXp != null
        ? xpProgress.nextLevelXp! - xpProgress.lastLevelXp
        : null;
    final labelStyle = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold);
    final valueStyle = Theme.of(context).textTheme.bodyMedium;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          LinearProgressIndicator(value: xpProgress.progress),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: nextLevelXpNeeded != null
                    ? Wrap(
                        spacing: 8,
                        children: [
                          Text(levelLabel, style: labelStyle),
                          Text(
                            '${xpProgress.level} / $levelCap',
                            style: valueStyle,
                          ),
                          Text(xpLabel, style: labelStyle),
                          Text(
                            '${preciseNumberString(currentXp.floor())} / ${preciseNumberString(nextLevelXpNeeded)}',
                            style: valueStyle,
                          ),
                        ],
                      )
                    : Text(
                        '${abyssal ? 'Abyssal ' : ''}'
                        'Level ${xpProgress.level} (Max)'
                        '${_virtualSuffix(abyssal: abyssal)}',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
              ),
              if (skill case final skill?) SkillGearCharges(skill: skill),
            ],
          ),
          if (abyssal && skill != null) _AbyssalCapPurchase(skill: skill!),
        ],
      ),
    );
  }

  /// The level the XP has earned past the cap, when the player shows
  /// virtual levels and it differs from the capped one.
  String _virtualSuffix({required bool abyssal}) {
    if (!DisplaySetting.virtualLevels.isOn) return '';
    final (level, virtual) = abyssal
        ? (skillState.abyssalLevel, skillState.virtualAbyssalLevel)
        : (skillState.skillLevel, skillState.virtualLevel);
    return virtual > level ? ', virtual level $virtual' : '';
  }
}

/// Raises [skill]'s abyssal level cap, in a mode that sells increases
/// (Melvor's level cap purchase button). Shows nothing elsewhere, for the
/// skills whose levels gate purchases, or once the cap is at its most.
class _AbyssalCapPurchase extends StatelessWidget {
  const _AbyssalCapPurchase({required this.skill});

  final Skill skill;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final capCost = state.gameMode.abyssalLevelCapCost;
    final cap = state.abyssalLevelCapFor(skill);
    if (capCost == null ||
        capCost.skillLevelGates.contains(skill) ||
        cap >= state.registries.abyssalLevelCap) {
      return const SizedBox.shrink();
    }
    final nextCap = min(
      cap + capCost.increase,
      state.registries.abyssalLevelCap,
    );
    final available = state.abyssalLevelCapIncreasesAvailable(skill) > 0;
    final cost = state.abyssalLevelCapIncreaseCost();
    final price = [
      for (final c in cost.currencies.costs)
        '${preciseNumberString(c.amount)} ${c.currency.abbreviation}',
    ].join(', ');
    final affordable = state.cannotAffordReason(cost) == null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilledButton.tonal(
            onPressed: available && affordable
                ? () => context.dispatch(PurchaseAbyssalLevelCapAction(skill))
                : null,
            child: Text('Raise cap to $nextCap ($price)'),
          ),
          if (!available)
            Text(
              'Needs combat skills at abyssal level '
              '${nextCap - capCost.baseGateLevel}',
            ),
        ],
      ),
    );
  }
}
