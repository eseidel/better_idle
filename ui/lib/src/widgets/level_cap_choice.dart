import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/style.dart';

/// The level cap pick waiting on the player, if any: one button per
/// offered skill, showing its cap now and after
/// (`SkillCapIncreaseModalElement`).
///
/// Melvor pops a modal the moment a dungeon earns picks and offers
/// "Choose later"; here a toast says so and the pick waits on this card
/// (on the combat and Ancient Relics pages), so it never interrupts combat.
class LevelCapChoiceCard extends StatelessWidget {
  const LevelCapChoiceCard({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final next = state.nextLevelCapChoice;
    if (next == null) return const SizedBox.shrink();
    final (:increase, :choice) = next;
    final abyssal = increase.levelType == LevelCapType.abyssal;
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              abyssal ? 'Raise an abyssal level cap' : 'Raise a level cap',
              style: theme.textTheme.titleMedium,
            ),
            Text(
              '${choice.left} ${choice.left == 1 ? 'pick' : 'picks'} left',
              style: theme.textTheme.bodySmall?.copyWith(
                color: Style.textColorSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final skill in choice.options)
                  _OptionButton(increase: increase, skill: skill),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionButton extends StatelessWidget {
  const _OptionButton({required this.increase, required this.skill});

  final SkillLevelCapIncrease increase;
  final Skill skill;

  @override
  Widget build(BuildContext context) {
    final (:current, :next) = context.state.levelCapChoicePreview(
      increase,
      skill,
    );
    return OutlinedButton.icon(
      icon: SkillImage(skill: skill, size: 24),
      label: Text('${skill.name}: $current → $next'),
      onPressed: () => context.dispatch(
        ChooseLevelCapIncreaseAction(increaseId: increase.id, skill: skill),
      ),
    );
  }
}
