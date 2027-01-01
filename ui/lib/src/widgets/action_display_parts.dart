import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/widgets/action_grid.dart' show levelRequirementText;
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/disabled_button_tooltip.dart';
import 'package:ui/src/widgets/item_count_badge_cell.dart';
import 'package:ui/src/widgets/labeled_section.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/style.dart';

// The pieces every selected-action panel (ProductionActionDisplay,
// SkillActionDisplay) is built from, so they look and behave the same.

/// The panel around a selected action, highlighted while it runs.
class ActionDisplayFrame extends StatelessWidget {
  const ActionDisplayFrame({
    required this.isActive,
    required this.child,
    super.key,
  });

  final bool isActive;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isActive
            ? Style.activeColorLight
            : Style.containerBackgroundLight,
        border: Border.all(
          color: isActive ? Style.activeColor : Style.iconColorDefault,
          width: isActive ? 2 : 1,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: child,
    );
  }
}

/// Stands in for a selected action the player's [skill] level (or abyssal
/// level) cannot do yet.
class LockedActionCard extends StatelessWidget {
  const LockedActionCard({
    required this.action,
    required this.skill,
    super.key,
  });

  final SkillAction action;
  final Skill skill;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Style.cellBackgroundColorLocked,
        border: Border.all(color: Style.textColorSecondary),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.lock, size: 48, color: Style.textColorSecondary),
          const SizedBox(height: 8),
          Text(
            action.name,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('Unlocked at '),
              SkillImage(skill: skill, size: 16),
              Text(' ${levelRequirementText(context.state, action)}'),
            ],
          ),
        ],
      ),
    );
  }
}

/// What one action consumes beside how many the player has, in two
/// columns: "Requires:" and "You Have:". An input the shop sells can be
/// tapped to buy more.
class RequiresHaveRow extends StatelessWidget {
  const RequiresHaveRow({required this.inputs, super.key});

  final Map<MelvorId, int> inputs;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: LabeledSection(
            label: 'Requires',
            child: ItemCountBadgesRow.required(items: inputs, buyable: true),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: LabeledSection(
            label: 'You Have',
            child: inputs.isEmpty
                ? const Text(
                    'N/A',
                    style: TextStyle(color: Style.textColorSecondary),
                  )
                : ItemCountBadgesRow.inventory(items: inputs, buyable: true),
          ),
        ),
      ],
    );
  }
}

/// Picks between an action's alternative recipes; each option shows its
/// inputs, bordered by whether the player has enough, and how many the
/// player's materials can make.
class RecipeSelector extends StatelessWidget {
  const RecipeSelector({
    required this.action,
    required this.selectedIndex,
    super.key,
  });

  final SkillAction action;
  final int selectedIndex;

  @override
  Widget build(BuildContext context) {
    final recipes = action.recipe.alternatives!;
    return LabeledSection(
      label: 'Recipe',
      // The menu is as wide as the button: fit both to the widest recipe
      // rather than the page.
      child: IntrinsicWidth(
        child: DropdownButton<int>(
          value: selectedIndex,
          isExpanded: true,
          items: [
            for (var index = 0; index < recipes.length; index++)
              DropdownMenuItem(
                value: index,
                child: _RecipeOption(action: action, index: index),
              ),
          ],
          onChanged: (newIndex) {
            if (newIndex != null && newIndex != selectedIndex) {
              context.dispatch(
                SetRecipeAction(actionId: action.id, recipeIndex: newIndex),
              );
            }
          },
        ),
      ),
    );
  }
}

class _RecipeOption extends StatelessWidget {
  const _RecipeOption({required this.action, required this.index});

  final SkillAction action;
  final int index;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final inputs = state.effectiveInputs(action, recipeIndex: index);
    if (inputs.isEmpty) return const Text('Unknown');
    final canMake = state.maxProducible(action, recipeIndex: index);
    return Row(
      children: [
        for (final MapEntry(key: id, value: required) in inputs.entries)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Builder(
              builder: (context) {
                final item = state.registries.items.byId(id);
                return ItemCountBadgeCell(
                  item: item,
                  count: required,
                  hasEnough: state.inventory.countOfItem(item) >= required,
                  inradius: 24,
                );
              },
            ),
          ),
        if (canMake != null) ...[
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Makes ${formatCount(canMake)}',
              textAlign: TextAlign.end,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: canMake > 0 ? null : Style.textColorSecondary,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Starts [action], or stops it while it runs; when it cannot start, a
/// tooltip says why.
class ActionStartButton extends StatelessWidget {
  const ActionStartButton({
    required this.action,
    required this.buttonText,
    required this.onStart,
    super.key,
  });

  final SkillAction action;

  /// The label while the action is not running (e.g. "Create", "Fish").
  final String buttonText;

  /// Toggles the action.
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final isActive = state.isActionActive(action);
    final canStart = state.canStartAction(action);
    return DisabledButtonTooltip(
      message: !canStart && !isActive ? state.cannotStartReason(action) : null,
      child: ElevatedButton(
        onPressed: canStart || isActive ? onStart : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: isActive ? Style.activeColor : null,
        ),
        child: Text(isActive ? 'Stop' : buttonText),
      ),
    );
  }
}

/// The trailing end of an action list row: a check when [isSelected] and,
/// given [onStart], an [ActionStartIconButton].
class ActionRowTrailing extends StatelessWidget {
  const ActionRowTrailing({
    required this.action,
    required this.isSelected,
    this.onStart,
    super.key,
  });

  final SkillAction action;
  final bool isSelected;
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    final onStart = this.onStart;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isSelected)
          const Icon(Icons.check_circle, color: Style.selectedColor),
        if (onStart != null)
          ActionStartIconButton(action: action, onStart: onStart),
      ],
    );
  }
}

/// A compact play/stop button for a row in an action list, so an action
/// starts in one tap without first selecting it. [onStart] selects and
/// toggles the action.
class ActionStartIconButton extends StatelessWidget {
  const ActionStartIconButton({
    required this.action,
    required this.onStart,
    super.key,
  });

  final SkillAction action;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final isActive = state.isActionActive(action);
    final canStart = state.canStartAction(action);
    return DisabledButtonTooltip(
      message: !canStart && !isActive ? state.cannotStartReason(action) : null,
      child: IconButton(
        tooltip: isActive ? 'Stop ${action.name}' : 'Start ${action.name}',
        icon: Icon(
          isActive ? Icons.stop_circle : Icons.play_circle,
          color: isActive ? Style.activeColor : null,
        ),
        onPressed: canStart || isActive ? onStart : null,
      ),
    );
  }
}
