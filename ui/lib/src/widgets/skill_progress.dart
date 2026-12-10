import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/display_settings.dart';

/// A skill's level and XP toward the next one.
///
/// In a realm other than Melvor it shows the abyssal level instead, which is
/// what gates that realm's actions.
class SkillProgress extends StatelessWidget {
  const SkillProgress({
    required this.skillState,
    this.realm = Realm.melvor,
    super.key,
  });
  final SkillState skillState;
  final Realm realm;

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
          if (nextLevelXpNeeded != null)
            Row(
              children: [
                Text(levelLabel, style: labelStyle),
                const SizedBox(width: 8),
                Text('${xpProgress.level} / $levelCap', style: valueStyle),
                const SizedBox(width: 8),
                Text(xpLabel, style: labelStyle),
                const SizedBox(width: 8),
                Text(
                  '${preciseNumberString(currentXp)} / ${preciseNumberString(nextLevelXpNeeded)}',
                  style: valueStyle,
                ),
              ],
            )
          else
            Text(
              '${abyssal ? 'Abyssal ' : ''}Level ${xpProgress.level} (Max)'
              '${_virtualSuffix(abyssal: abyssal)}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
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
