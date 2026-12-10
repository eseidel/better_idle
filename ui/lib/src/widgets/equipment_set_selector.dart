import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/context_extensions.dart';

/// One chip per equipment set: tap to wear that set. Long-press a chip, or
/// tap the pencil, to rename.
///
/// Shows nothing until the player owns a second set, since there is nothing
/// to choose between. Brings its own bottom spacing when shown.
class EquipmentSetSelector extends StatelessWidget {
  const EquipmentSetSelector({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final count = state.equipmentSetCount;
    if (count < 2) return const SizedBox.shrink();
    final sets = state.equipmentSets;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var i = 0; i < count; i++)
            GestureDetector(
              onLongPress: () => _rename(context, i, sets.nameOf(i)),
              child: ChoiceChip(
                key: ValueKey('equipment-set-$i'),
                label: Text(sets.nameOf(i)),
                selected: i == sets.selected,
                onSelected: (_) =>
                    context.dispatch(SwitchEquipmentSetAction(i)),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.edit_outlined, size: 18),
            tooltip: 'Rename ${sets.nameOf(sets.selected)}',
            visualDensity: VisualDensity.compact,
            onPressed: () =>
                _rename(context, sets.selected, sets.nameOf(sets.selected)),
          ),
        ],
      ),
    );
  }

  Future<void> _rename(BuildContext context, int index, String current) =>
      showDialog<String>(
        context: context,
        builder: (_) => _RenameSetDialog(initial: current),
      ).then((name) {
        if (name == null || !context.mounted) return;
        context.dispatch(RenameEquipmentSetAction(index, name));
      });
}

class _RenameSetDialog extends StatefulWidget {
  const _RenameSetDialog({required this.initial});

  final String initial;

  @override
  State<_RenameSetDialog> createState() => _RenameSetDialogState();
}

class _RenameSetDialogState extends State<_RenameSetDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial)
        ..selection = TextSelection(
          baseOffset: 0,
          extentOffset: widget.initial.length,
        );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename set'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: EquipmentSets.maxNameLength,
        decoration: const InputDecoration(hintText: 'Leave blank for default'),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}
