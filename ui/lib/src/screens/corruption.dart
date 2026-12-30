import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/skill_progress.dart';
import 'package:ui/src/widgets/style.dart';

/// Corruption (Into the Abyss): the abyssal level, trained by killing
/// corrupted monsters, and every corruption with whether it is unlocked.
///
/// Melvor hides a locked corruption's effect; here it shows, with the
/// monster level that can unlock it, so the player knows what to hunt.
class CorruptionPage extends StatelessWidget {
  const CorruptionPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final corruption = state.registries.corruption;
    final unlocked = state.unlockedCorruptions;
    return GameScaffold(
      title: const Text('Corruption'),
      body: RememberedScroll(
        preferenceKey: 'corruptionScroll',
        builder: (context, controller) => ListView(
          controller: controller,
          children: [
            SkillProgress(
              skillState: state.skillState(Skill.corruption),
              realm: Realm.abyssal,
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Monsters with a Corruption level grow corrupted as they hit '
                'you; you do as you hit them. Kill a corrupted monster to '
                'train Corruption, and to unlock any new corruption it '
                'carried.',
                style: TextStyle(color: Style.textColorSecondary),
              ),
            ),
            for (final row in corruption.rows)
              _CorruptionTile(
                row: row,
                isUnlocked: corruption.isUnlocked(row, unlocked),
              ),
          ],
        ),
      ),
    );
  }
}

class _CorruptionTile extends StatelessWidget {
  const _CorruptionTile({required this.row, required this.isUnlocked});

  final CorruptionRow row;
  final bool isUnlocked;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(
        isUnlocked ? Icons.lock_open : Icons.lock,
        color: isUnlocked ? null : Style.textColorSecondary,
      ),
      title: Text(
        row.description,
        style: isUnlocked
            ? null
            : const TextStyle(color: Style.textColorSecondary),
      ),
      subtitle: isUnlocked
          ? null
          : Text(
              'Unlocks from monsters of combat level '
              '${approximateCountString(row.minMonsterLevel)}+',
            ),
    );
  }
}
