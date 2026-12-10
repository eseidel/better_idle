import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/save_slot_service.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_mode_widgets.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/router.dart';
import 'package:ui/src/widgets/style.dart';

/// Shown in place of every game screen once a permadeath character has
/// died. The save stays on disk until the player deletes it here or from
/// Save Slots, after an explicit confirmation.
class GravestonePage extends StatelessWidget {
  const GravestonePage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final gravestone = state.gravestone!;
    final theme = Theme.of(context);
    final totalLevel = state.registries.leveledSkills.fold<int>(
      0,
      (sum, skill) => sum + state.skillState(skill).skillLevel,
    );
    final manager = SaveSlotManager.maybeOf(context);

    return GameScaffold(
      title: const Text('Fallen'),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.dangerous, size: 72, color: Style.errorColor),
              const SizedBox(height: 16),
              Text(
                'Your character has fallen',
                style: theme.textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              GameModeBadge(mode: state.gameMode),
              const SizedBox(height: 16),
              Text('Slain by ${gravestone.killedBy}'),
              Text(
                'Total level $totalLevel · Combat level ${state.combatLevel}',
              ),
              const SizedBox(height: 24),
              const Text(
                'This save can no longer be played. It stays in its slot '
                'until you delete it.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Style.textColorSecondary),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                icon: const Icon(Icons.save),
                label: const Text('Save Slots'),
                onPressed: () => router.goNamed('save_slots'),
              ),
              if (manager != null) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.delete_forever),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Style.errorColor,
                  ),
                  label: const Text('Delete and start over'),
                  onPressed: () => _deleteAndStartOver(context, manager),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _deleteAndStartOver(
    BuildContext context,
    SaveSlotManager manager,
  ) async {
    final registries = context.state.registries;
    final confirmed = await confirmDeleteSave(
      context,
      slot: manager.activeSlot,
    );
    if (!confirmed || !context.mounted) return;
    final meta = await SaveSlotService.loadMeta();
    if (!context.mounted) return;
    final choice = await showNewGameSheet(
      context,
      registries.gameModes,
      expansions: meta.newGameExpansions,
    );
    if (choice == null) return;
    await manager.startNewGame(manager.activeSlot, choice);
  }
}

/// Asks the player to confirm deleting the save in [slot]. The Delete button
/// stays disabled until they tick that they understand it cannot be undone,
/// so a stray tap on a phone cannot erase a save.
Future<bool> confirmDeleteSave(
  BuildContext context, {
  required int slot,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => _ConfirmDeleteDialog(slot: slot),
  );
  return confirmed ?? false;
}

class _ConfirmDeleteDialog extends StatefulWidget {
  const _ConfirmDeleteDialog({required this.slot});

  final int slot;

  @override
  State<_ConfirmDeleteDialog> createState() => _ConfirmDeleteDialogState();
}

class _ConfirmDeleteDialogState extends State<_ConfirmDeleteDialog> {
  bool _understood = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Delete Slot ${widget.slot + 1}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('This erases all progress in this slot.'),
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _understood,
            onChanged: (value) => setState(() => _understood = value ?? false),
            title: const Text('I understand this cannot be undone'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _understood ? () => Navigator.of(context).pop(true) : null,
          style: TextButton.styleFrom(foregroundColor: Style.errorColor),
          child: const Text('Delete'),
        ),
      ],
    );
  }
}
