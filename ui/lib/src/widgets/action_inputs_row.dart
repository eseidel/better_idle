import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/input_items_row.dart';
import 'package:ui/src/widgets/style.dart';

/// An action's inputs for a list row. An action with alternative input sets
/// (Arrow Shafts from any log) shows the one the player has picked and how
/// many others there are.
class ActionInputsRow extends StatelessWidget {
  const ActionInputsRow({required this.action, super.key});

  final SkillAction action;

  @override
  Widget build(BuildContext context) {
    final recipe = action.recipe;
    if (!recipe.hasAlternatives) return InputItemsRow(items: recipe.inputs);
    final selection = context.state
        .actionState(action.id)
        .recipeSelection(action);
    final others = recipe.alternatives!.length - 1;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        InputItemsRow(items: recipe.inputsFor(selection)),
        if (others > 0) ...[
          const SizedBox(width: 8),
          Text(
            '+$others more',
            style: const TextStyle(color: Style.textColorSecondary),
          ),
        ],
      ],
    );
  }
}
