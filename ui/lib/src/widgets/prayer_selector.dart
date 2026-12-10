import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/style.dart';

/// The combat screen's prayer card for the main player.
class PrayerSelector extends StatelessWidget {
  const PrayerSelector({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final prayerSkill = state.skillState(Skill.prayer);
    return PrayerPanel(
      prayers: state.prayer,
      level: prayerSkill.skillLevel,
      abyssalLevel: prayerSkill.abyssalLevel,
      showUnholy: state.unholyPrayersAllowed,
      blocker: state.prayerBlocker,
      onToggle: (prayer) =>
          context.dispatch(TogglePrayerAction(prayer: prayer)),
      onAllOff: () => context.dispatch(DeactivatePrayersAction()),
      onRestore: () => context.dispatch(RestorePrayersAction()),
    );
  }
}

/// A prayer card: prayer (and soul) points, a grid of the unlocked prayers
/// to toggle with one tap, and one tap to bring back the last set. Shared
/// by the main player and the Golbin Raid player, which pray separately.
///
/// Abyssal prayers show once the abyssal Prayer level unlocks one, and
/// unholy prayers while [showUnholy] (enough unholy gear worn to use them)
/// or one is on.
///
/// Melvor forgets the selection once points run out; here the last set
/// stays one tap away.
class PrayerPanel extends StatelessWidget {
  const PrayerPanel({
    required this.prayers,
    required this.level,
    required this.blocker,
    required this.onToggle,
    required this.onAllOff,
    required this.onRestore,
    this.abyssalLevel = 0,
    this.showUnholy = false,
    super.key,
  });

  /// The praying character's points and prayers.
  final PrayerState prayers;

  /// The praying character's Prayer level.
  final int level;

  /// The praying character's abyssal Prayer level.
  final int abyssalLevel;

  /// Whether to list the unholy prayers the Prayer level unlocks.
  final bool showUnholy;

  /// Why a prayer can't be turned on, or null if it can.
  final PrayerBlocker? Function(Prayer prayer) blocker;

  final void Function(Prayer prayer) onToggle;
  final VoidCallback onAllOff;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final prayerState = prayers;
    final registry = context.state.registries.prayers;
    final book = registry.inBook(PrayerBook.standard);
    final abyssal = registry
        .inBook(PrayerBook.abyssal)
        .where((p) => p.level <= level && p.abyssalLevel <= abyssalLevel)
        .toList();
    final unholy = registry
        .inBook(PrayerBook.unholy)
        .where(
          (p) => (showUnholy && p.level <= level) || prayerState.isActive(p.id),
        );
    final unlocked = [
      ...book.where((p) => p.level <= level),
      ...unholy,
      ...abyssal,
    ];
    final nextLocked = book.where((p) => p.level > level).firstOrNull;
    final showSoulPoints = abyssal.isNotEmpty || prayerState.soulPoints > 0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SkillImage(skill: Skill.prayer, size: 20),
                const SizedBox(width: 8),
                const Text(
                  'Prayer',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(width: 8),
                Text(
                  showSoulPoints
                      ? '${prayerState.points} points, '
                            '${prayerState.soulPoints} soul points'
                      : '${prayerState.points} points',
                  style: const TextStyle(color: Style.textColorSecondary),
                ),
                const Spacer(),
                if (prayerState.hasActive)
                  TextButton(onPressed: onAllOff, child: const Text('All off'))
                else if (prayerState.canRestore)
                  TextButton.icon(
                    onPressed: onRestore,
                    icon: const Icon(Icons.replay, size: 18),
                    label: const Text('Restore'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (unlocked.isEmpty)
              const Text(
                'No prayers unlocked yet.',
                style: TextStyle(color: Style.textColorSecondary),
              )
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final prayer in unlocked)
                    _PrayerButton(
                      prayer: prayer,
                      isActive: prayerState.isActive(prayer.id),
                      blocker: blocker(prayer),
                      onToggle: () => onToggle(prayer),
                    ),
                ],
              ),
            if (nextLocked != null) ...[
              const SizedBox(height: 8),
              Text(
                'Next: ${nextLocked.name} at level ${nextLocked.level}',
                style: const TextStyle(
                  fontSize: 12,
                  color: Style.textColorSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PrayerButton extends StatelessWidget {
  const _PrayerButton({
    required this.prayer,
    required this.isActive,
    required this.blocker,
    required this.onToggle,
  });

  final Prayer prayer;
  final bool isActive;
  final PrayerBlocker? blocker;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final enabled = blocker == null;
    return Tooltip(
      message: _tooltip(context),
      child: Semantics(
        button: true,
        selected: isActive,
        label: prayer.name,
        child: InkWell(
          onTap: enabled ? onToggle : () => _explainBlocked(context),
          borderRadius: BorderRadius.circular(8),
          child: Opacity(
            opacity: enabled ? 1 : 0.4,
            child: Container(
              width: 48,
              height: 48,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: isActive ? Style.selectedColorLight : null,
                border: Border.all(
                  color: isActive ? Style.selectedColor : Style.cellBorderColor,
                  width: isActive ? 2 : 1,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: CachedImage(assetPath: prayer.media, size: 32),
            ),
          ),
        ),
      ),
    );
  }

  void _explainBlocked(BuildContext context) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${prayer.name}: ${blocker!.message}'),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  String _tooltip(BuildContext context) {
    final state = context.state;
    final descriptions = state.registries.modifierMetadata.describeModifiers(
      prayer.modifiers,
      numberMultiplier: state.numberMultiplier,
    );
    final costs = [
      if (prayer.pointsPerPlayer > 0) '${prayer.pointsPerPlayer} per attack',
      if (prayer.pointsPerEnemy > 0)
        '${prayer.pointsPerEnemy} per enemy attack',
      if (prayer.pointsPerRegen > 0) '${prayer.pointsPerRegen} per regen',
    ];
    final abyssal = prayer.book == PrayerBook.abyssal;
    return [
      prayer.name,
      ...descriptions,
      if (costs.isNotEmpty)
        'Costs ${costs.join(', ')}${abyssal ? ' (soul points)' : ''}',
      if (prayer.grantsXp && abyssal)
        'Gives abyssal Prayer XP with Abyssal damage'
      else if (prayer.grantsXp)
        'Gives Prayer XP',
    ].join('\n');
  }
}
