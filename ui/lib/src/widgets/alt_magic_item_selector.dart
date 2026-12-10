import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/style.dart';

/// Shows what an Alt. Magic [spell] works on and lets the player pick it:
/// an item from the bank, or a bar to superheat (Melvor's
/// `AltMagicItemMenuElement`).
class AltMagicItemSelector extends StatelessWidget {
  const AltMagicItemSelector({required this.spell, super.key});

  final AltMagicAction spell;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final selectionId = state.altMagicSelection(spell);
    final selection = selectionId == null
        ? null
        : state.registries.items.byId(selectionId);
    final prompt = spell.cost.picksBar ? 'Select Bar' : 'Select Item';

    return InkWell(
      onTap: () => _showDialog(context, state),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          border: Border.all(color: Style.cellBorderColor),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selection != null) ...[
              ItemImage(item: selection, size: 24),
              const SizedBox(width: 8),
              Text(selection.name, style: const TextStyle(fontSize: 12)),
            ] else
              Text(
                prompt,
                style: const TextStyle(
                  fontSize: 12,
                  color: Style.textColorSecondary,
                ),
              ),
            const SizedBox(width: 4),
            const Icon(Icons.arrow_drop_down, size: 20),
          ],
        ),
      ),
    );
  }

  /// The items the player can pick: bars Smithing makes, or the bank's
  /// items the spell accepts.
  List<Item> _choices(GlobalState state) {
    if (spell.cost.picksBar) {
      return [
        for (final recipe in state.registries.smithing.barRecipes)
          state.registries.items.byId(recipe.productId),
      ];
    }
    return [
      for (final stack in state.inventory.items)
        if (state.altMagicPickProblem(spell, stack.item.id) == null) stack.item,
    ];
  }

  void _showDialog(BuildContext context, GlobalState state) {
    final choices = _choices(state);
    final selectionId = state.altMagicSelection(spell);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(spell.name),
        content: SizedBox(
          width: 300,
          child: choices.isEmpty
              ? const Text(
                  'Nothing in the bank this spell can use.',
                  style: TextStyle(color: Style.textColorSecondary),
                )
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final item in choices)
                      _choiceTile(
                        context,
                        dialogContext,
                        state,
                        item,
                        selected: item.id == selectionId,
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Widget _choiceTile(
    BuildContext context,
    BuildContext dialogContext,
    GlobalState state,
    Item item, {
    required bool selected,
  }) {
    final problem = state.altMagicPickProblem(spell, item.id);
    return ListTile(
      leading: ItemImage(item: item),
      title: Text(item.name),
      subtitle: Text(problem ?? '${state.inventory.countOfItem(item)} in bank'),
      selected: selected,
      enabled: problem == null,
      onTap: () {
        context.dispatch(SelectAltMagicItemAction(spell, item.id));
        Navigator.pop(dialogContext);
      },
    );
  }
}
