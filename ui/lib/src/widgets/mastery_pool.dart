import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/mastery_pool_checkpoints_dialog.dart';
import 'package:ui/src/widgets/spend_mastery_dialog.dart';

/// Shows progress toward filling a skill's mastery pool in [realm].
///
/// The mastery pool fills as you gain mastery XP on any action of the
/// skill in that realm. Progress is shown as a percentage of the total pool
/// capacity.
class MasteryPoolProgress extends StatelessWidget {
  const MasteryPoolProgress({
    required this.skill,
    this.realm = Realm.melvor,
    super.key,
  });

  final Skill skill;
  final Realm realm;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final skillState = state.skillState(skill);
    final currentXp = skillState.masteryPoolXpIn(realm);
    final maxXp = state.masteryPoolCap(skill, realm: realm);
    final buttons = [
      TextButton(
        onPressed: () => showDialog<void>(
          context: context,
          builder: (context) =>
              MasteryPoolCheckpointsDialog(skill: skill, realm: realm),
        ),
        child: const Text('View Checkpoints'),
      ),
      TextButton(
        onPressed: () => showDialog<void>(
          context: context,
          builder: (context) => SpendMasteryDialog(skill: skill, realm: realm),
        ),
        child: const Text('Spend XP'),
      ),
    ];

    final bar = MasteryPoolBar(currentXp: currentXp, maxXp: maxXp);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 500) {
            return Row(
              children: [
                Expanded(child: bar),
                const SizedBox(width: 8),
                ...buttons,
              ],
            );
          }
          return Column(
            children: [
              bar,
              Row(mainAxisAlignment: MainAxisAlignment.end, children: buttons),
            ],
          );
        },
      ),
    );
  }
}

class MasteryPoolBar extends StatelessWidget {
  const MasteryPoolBar({
    required this.currentXp,
    required this.maxXp,
    super.key,
  });

  final double currentXp;
  final int maxXp;

  @override
  Widget build(BuildContext context) {
    final progress = maxXp > 0 ? (currentXp / maxXp).clamp(0.0, 1.0) : 0.0;
    return Row(
      children: [
        const CachedImage(
          assetPath: 'assets/media/main/mastery_pool.png',
          size: 24,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(value: progress),
              ),
              const SizedBox(height: 4),
              Text(
                '${preciseNumberString(currentXp.floor())}'
                ' / ${preciseNumberString(maxXp)}'
                ' (${progressPercentString(progress)})',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class MasteryProgressCell extends StatelessWidget {
  const MasteryProgressCell({required this.masteryXp, super.key});
  final double masteryXp;

  @override
  Widget build(BuildContext context) {
    final progress = masteryProgressForXp(masteryXp);
    final isMaxLevel = progress.nextLevelXp == null;
    final progressLabel = isMaxLevel
        ? 'Max Level'
        : '${preciseNumberString(masteryXp.floor())} / '
              '${preciseNumberString(progress.nextLevelXp!)}';
    return Row(
      children: [
        const CachedImage(
          assetPath: 'assets/media/main/mastery_header.png',
          size: 16,
        ),
        const SizedBox(width: 4),
        Text('${progress.level}'),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            children: [
              Text(
                progressLabel,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(value: progress.progress),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
