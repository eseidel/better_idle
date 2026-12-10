import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/disabled_button_tooltip.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/style.dart';

/// Says [skill] is locked and, in modes that sell unlocks, offers to buy it
/// for the next unlock cost in one tap.
class SkillUnlockPanel extends StatelessWidget {
  const SkillUnlockPanel({required this.skill, this.onUnlocked, super.key});

  final Skill skill;

  /// Called after the skill is bought (to close a dialog, say).
  final VoidCallback? onUnlocked;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final cost = state.nextSkillUnlockCost;
    final gp = state.currency(Currency.gp);
    final theme = Theme.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SkillImage(skill: skill, size: 48),
        const SizedBox(height: 12),
        Text('${skill.name} is locked', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (skill == Skill.corruption)
          const Text(
            'Complete the Into the Abyss dungeon to unlock it.',
            textAlign: TextAlign.center,
          )
        else if (cost == null)
          Text(
            '${state.gameMode.name} does not let you unlock skills.',
            textAlign: TextAlign.center,
          )
        else ...[
          Text(
            'Unlock it for ${formatCredits(cost)} GP. '
            'Each skill you unlock costs more than the last.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          DisabledButtonTooltip(
            message: gp < cost
                ? 'You need ${formatCredits(cost - gp)} more GP'
                : null,
            child: FilledButton.icon(
              icon: const Icon(Icons.lock_open),
              label: Text('Unlock ${skill.name}'),
              onPressed: gp < cost
                  ? null
                  : () {
                      context.dispatch(UnlockSkillAction(skill));
                      onUnlocked?.call();
                    },
            ),
          ),
        ],
      ],
    );
  }
}

/// Shows [SkillUnlockPanel] in a dialog that closes once the skill is bought.
Future<void> showSkillUnlockDialog(BuildContext context, Skill skill) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      content: SkillUnlockPanel(
        skill: skill,
        onUnlocked: () => Navigator.of(dialogContext).pop(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

/// Stands in for a skill's page while the skill is locked.
class LockedSkillPage extends StatelessWidget {
  const LockedSkillPage({required this.skill, super.key});

  final Skill skill;

  @override
  Widget build(BuildContext context) {
    return GameScaffold(
      title: Text(skill.name),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: SkillUnlockPanel(skill: skill),
        ),
      ),
    );
  }
}

/// Text style for a skill the player has not unlocked.
const lockedSkillStyle = TextStyle(color: Style.textColorSecondary);
