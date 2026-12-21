import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/action_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/style.dart';

/// A dialog that displays the skill level milestones for a skill.
/// Shows what actions unlock at each level.
class SkillMilestonesDialog extends StatelessWidget {
  const SkillMilestonesDialog({required this.skill, super.key});

  final Skill skill;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final skillState = state.skillState(skill);
    final currentLevel = skillState.skillLevel;

    // Get all skill actions for this skill, sorted by unlock level.
    final actions = state.registries.actionsForSkill(skill).toList()
      ..sort((a, b) => a.unlockLevel.compareTo(b.unlockLevel));

    return AlertDialog(
      title: Row(
        children: [
          SkillImage(skill: skill, size: 28),
          const SizedBox(width: 8),
          Expanded(child: Text('${skill.name} Milestones')),
        ],
      ),
      // AlertDialog sizes its content to its intrinsic width, which made the
      // list only as wide as its longest name. Ask for a comfortable width;
      // the dialog clamps it to the screen on phones.
      content: SizedBox(
        width: _dialogContentWidth,
        child: actions.isEmpty
            ? const Text(
                'No milestones available for this skill.',
                style: TextStyle(color: Style.textColorSecondary),
              )
            : SingleChildScrollView(
                child: _SkillMilestonesList(
                  actions: actions,
                  currentLevel: currentLevel,
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

const double _dialogContentWidth = 520;
const double _levelColumnWidth = 56;
// ActionImage's default size.
const double _iconSize = 24;

/// One row per action: a fixed-width level column, the action's icon and
/// its name. The name wraps inside an [Expanded] so a long one never moves
/// the other columns, and the level and icon stay on its first line.
class _SkillMilestonesList extends StatelessWidget {
  const _SkillMilestonesList({
    required this.actions,
    required this.currentLevel,
  });

  final List<SkillAction> actions;
  final int currentLevel;

  @override
  Widget build(BuildContext context) {
    const bold = TextStyle(fontWeight: FontWeight.bold);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: Style.textColorSecondary)),
          ),
          child: Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                SizedBox(
                  width: _levelColumnWidth,
                  child: Text(
                    'Level',
                    style: bold,
                    textAlign: TextAlign.center,
                  ),
                ),
                SizedBox(width: 12),
                Expanded(child: Text('Unlocks', style: bold)),
              ],
            ),
          ),
        ),
        for (final action in actions)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _MilestoneRow(
              action: action,
              isUnlocked: currentLevel >= action.unlockLevel,
            ),
          ),
      ],
    );
  }
}

class _MilestoneRow extends StatelessWidget {
  const _MilestoneRow({required this.action, required this.isUnlocked});

  final SkillAction action;
  final bool isUnlocked;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          key: const ValueKey('milestoneLevel'),
          width: _levelColumnWidth,
          height: _iconSize,
          alignment: Alignment.center,
          decoration: isUnlocked
              ? BoxDecoration(
                  color: Style.successColor.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(4),
                )
              : null,
          child: Text(
            '${action.unlockLevel}',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(width: 12),
        ActionImage(action: action),
        const SizedBox(width: 8),
        Expanded(
          // A one-line name centers on the icon; a wrapped one starts level
          // with it.
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _iconSize),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(action.name),
            ),
          ),
        ),
      ],
    );
  }
}

/// A button that opens the skill milestones dialog for a skill.
class SkillMilestonesButton extends StatelessWidget {
  const SkillMilestonesButton({required this.skill, super.key});

  final Skill skill;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: () => showDialog<void>(
        context: context,
        builder: (context) => SkillMilestonesDialog(skill: skill),
      ),
      icon: SkillImage(skill: skill, size: 20),
      label: const Text('Skill Milestones'),
    );
  }
}
