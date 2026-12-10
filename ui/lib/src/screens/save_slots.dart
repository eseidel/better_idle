import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/gravestone.dart';
import 'package:ui/src/services/save_slot_service.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_mode_widgets.dart';
import 'package:ui/src/widgets/game_scaffold.dart';

/// Screen for managing save slots.
class SaveSlotsPage extends StatefulWidget {
  const SaveSlotsPage({super.key});

  @override
  State<SaveSlotsPage> createState() => _SaveSlotsPageState();
}

class _SaveSlotsPageState extends State<SaveSlotsPage> {
  SaveSlotMeta? _meta;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadMeta();
  }

  Future<void> _loadMeta() async {
    final meta = await SaveSlotService.loadMeta();
    if (mounted) {
      setState(() {
        _meta = meta;
        _isLoading = false;
      });
    }
  }

  Future<void> _selectSlot(int slot, {required bool isEmpty}) async {
    final manager = SaveSlotManager.of(context);
    if (isEmpty) {
      final mode = await showNewGameSheet(
        context,
        context.state.registries.gameModes,
      );
      if (mode == null || !mounted) return;
      await manager.startNewGame(slot, mode);
    } else {
      if (slot == manager.activeSlot) return;
      await manager.switchSlot(slot);
    }
    await _loadMeta();
  }

  Future<void> _deleteSlot(int slot) async {
    final manager = SaveSlotManager.of(context);
    final confirmed = await confirmDeleteSave(context, slot: slot);
    if (confirmed && mounted) {
      await manager.deleteSlot(slot);
      await _loadMeta();
    }
  }

  Future<void> _enableExpansion(int slot, Expansion expansion) async {
    final manager = SaveSlotManager.of(context);
    final confirmed = await confirmEnableExpansion(
      context,
      slot: slot,
      expansion: expansion,
    );
    if (!confirmed || !mounted) return;
    setState(() => _isLoading = true);
    await manager.enableExpansion(slot, expansion);
    await _loadMeta();
  }

  /// The mode a slot plays, as far as its metadata says.
  GameMode? _modeOf(SlotInfo? info) {
    final id = info?.gameModeId;
    if (id == null) return null;
    final modes = context.state.registries.gameModes;
    return modes.all.where((m) => m.id == id).firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    return GameScaffold(
      title: const Text('Save Slots'),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _buildSlotList(),
    );
  }

  Widget _buildSlotList() {
    final manager = SaveSlotManager.of(context);
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: saveSlotCount,
      itemBuilder: (context, index) {
        final slotInfo = _meta?.slots[index];
        final isEmpty = slotInfo?.isEmpty ?? true;
        final isActive = index == manager.activeSlot;

        return SaveSlotCard(
          slotIndex: index,
          isEmpty: isEmpty,
          isActive: isActive,
          gameMode: _modeOf(slotInfo),
          isGameOver: slotInfo?.isGameOver ?? false,
          expansions: slotInfo?.expansions ?? const {},
          lastPlayedFormatted: slotInfo?.lastPlayed != null
              ? timeAgo(slotInfo!.lastPlayed!)
              : '',
          onTap: () => _selectSlot(index, isEmpty: isEmpty),
          onDelete: isEmpty ? null : () => _deleteSlot(index),
          onEnableExpansion: isEmpty
              ? null
              : (expansion) => _enableExpansion(index, expansion),
        );
      },
    );
  }
}

/// Asks the player to confirm turning [expansion] on for the save in
/// [slot], saying what it adds and that it is for good.
Future<bool> confirmEnableExpansion(
  BuildContext context, {
  required int slot,
  required Expansion expansion,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Add ${expansion.displayName} to Slot ${slot + 1}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_expansionSummary(expansion)),
          const SizedBox(height: 12),
          const Text(
            'Your progress carries over. '
            'An expansion stays on for this save once added.',
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Add expansion'),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

String _expansionSummary(Expansion expansion) => switch (expansion) {
  Expansion.throneOfTheHerald =>
    'Skill levels go up to 120, with new trees, ores, fish, recipes and '
        'superior skillcapes past level 99. XP you already earned past 99 '
        'counts right away.',
  Expansion.atlasOfDiscovery || Expansion.intoTheAbyss => throw ArgumentError(
    '${expansion.displayName} is not playable yet',
  ),
};

/// One save slot: its mode, when it was last played, its expansions, and
/// the actions on it.
class SaveSlotCard extends StatelessWidget {
  const SaveSlotCard({
    super.key,
    required this.slotIndex,
    required this.isEmpty,
    required this.isActive,
    required this.lastPlayedFormatted,
    required this.onTap,
    this.gameMode,
    this.isGameOver = false,
    this.expansions = const {},
    this.onDelete,
    this.onEnableExpansion,
  });

  final int slotIndex;
  final bool isEmpty;
  final bool isActive;
  final GameMode? gameMode;
  final bool isGameOver;
  final String lastPlayedFormatted;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  /// The expansions this slot's save plays.
  final Set<Expansion> expansions;

  /// Turns an expansion on for this slot, or null for an empty slot.
  final ValueChanged<Expansion>? onEnableExpansion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: isActive
            ? BorderSide(color: colorScheme.primary, width: 2)
            : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Slot ${slotIndex + 1}',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (isActive) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.primary,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              'Active',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colorScheme.onPrimary,
                              ),
                            ),
                          ),
                        ],
                        if (gameMode != null) ...[
                          const SizedBox(width: 8),
                          GameModeBadge(mode: gameMode!),
                        ],
                        if (isGameOver) ...[
                          const SizedBox(width: 8),
                          Text(
                            'Fallen',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colorScheme.error,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    if (isEmpty)
                      Text(
                        'Empty - Tap to start new game',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                      )
                    else
                      Text(
                        'Last played: $lastPlayedFormatted',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    if (!isEmpty) ...[
                      for (final expansion in expansions)
                        Text(
                          expansion.displayName,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colorScheme.tertiary,
                          ),
                        ),
                      if (onEnableExpansion != null)
                        for (final expansion in Expansion.playable)
                          if (!expansions.contains(expansion))
                            TextButton.icon(
                              icon: const Icon(Icons.add),
                              label: Text('Add ${expansion.displayName}'),
                              onPressed: () => onEnableExpansion!(expansion),
                            ),
                    ],
                  ],
                ),
              ),
              if (onDelete != null)
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: onDelete,
                  tooltip: 'Delete slot',
                ),
            ],
          ),
        ),
      ),
    );
  }
}
