import 'package:collection/collection.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/equipment_set_selector.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/item_synergies.dart';
import 'package:ui/src/widgets/style.dart';

/// "485 charges left", or "No charges left" once depleted.
String chargesLabel(int charges) => charges <= 0
    ? 'No charges left'
    : '$charges ${charges == 1 ? 'charge' : 'charges'} left';

/// How much is left of [item], worn in [slot], and how to say so: ammo,
/// tablets and other stacked gear run out by the piece, some gloves by the
/// charge. Null for gear that isn't used up.
({int count, String label})? remainingInSlot(
  GlobalState state,
  EquipmentSlot slot,
  Item item,
) {
  if (slot.isStackSlot) {
    final count = state.equipment.stackCountInSlot(slot);
    return (count: count, label: '${preciseNumberString(count)} left');
  }
  if (!item.usesCharges) return null;
  final charges = state.itemChargeCount(item.id);
  return (count: charges, label: chargesLabel(charges));
}

/// The worn gear whose charges [skill] spends (Thieving Gloves, say) and how
/// many are left, for the skill's page. Tapping it opens the equipment.
class SkillGearCharges extends StatelessWidget {
  const SkillGearCharges({required this.skill, super.key});

  final Skill skill;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final items = state.equipment.gearSlots.values.where(
      (item) => spendsChargesIn(item, skill),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final item in items)
          _GearCharges(item: item, charges: state.itemChargeCount(item.id)),
      ],
    );
  }
}

class _GearCharges extends StatelessWidget {
  const _GearCharges({required this.item, required this.charges});

  final Item item;
  final int charges;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '${item.name}\n${chargesLabel(charges)}',
      child: InkWell(
        onTap: () => showDialog<void>(
          context: context,
          builder: (_) => const EquipmentGridDialog(),
        ),
        borderRadius: BorderRadius.circular(4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: Style.equippedItemBackgroundColor,
                borderRadius: BorderRadius.circular(4),
              ),
              child: ItemImage(item: item, size: 20),
            ),
            const SizedBox(width: 4),
            Text(
              preciseNumberString(charges),
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: charges > 0 ? null : Style.errorColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Displays the player's equipped gear in a simple list format.
class EquipmentSlotsList extends StatelessWidget {
  const EquipmentSlotsList({super.key});

  /// The slots to display (excludes summons/enhancements for now).
  static const List<EquipmentSlot> _displaySlots = [
    EquipmentSlot.weapon,
    EquipmentSlot.shield,
    EquipmentSlot.helmet,
    EquipmentSlot.platebody,
    EquipmentSlot.platelegs,
    EquipmentSlot.boots,
    EquipmentSlot.gloves,
    EquipmentSlot.cape,
    EquipmentSlot.amulet,
    EquipmentSlot.ring,
    EquipmentSlot.quiver,
    EquipmentSlot.consumable,
    EquipmentSlot.passive,
  ];

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final equipment = state.equipment;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Equipment',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        for (final slot in _displaySlots)
          _EquipmentSlotTile(slot: slot, item: equipment.gearInSlot(slot)),
        const ActiveItemSynergies(),
      ],
    );
  }
}

class _EquipmentSlotTile extends StatelessWidget {
  const _EquipmentSlotTile({required this.slot, required this.item});

  final EquipmentSlot slot;
  final Item? item;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final slotDef = state.registries.equipmentSlots[slot];
    final slotName = slotDef?.emptyName ?? slot.jsonName;
    final isLocked = !state.isSlotUnlocked(slot);
    final remaining = switch (item) {
      final item? => remainingInSlot(state, slot, item),
      null => null,
    };

    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: SizedBox(
        width: 32,
        height: 32,
        child: isLocked
            ? Container(
                decoration: BoxDecoration(
                  color: Style.containerBackgroundEmpty,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Style.iconColorDefault),
                ),
                child: const Icon(
                  Icons.lock_outline,
                  size: 16,
                  color: Style.textColorSecondary,
                ),
              )
            : item != null
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: Style.equippedItemBackgroundColor,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: ItemImage(item: item!),
              )
            : Container(
                decoration: BoxDecoration(
                  color: Style.containerBackgroundEmpty,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Style.iconColorDefault),
                ),
              ),
      ),
      title: Text(
        isLocked ? '$slotName (Locked)' : (item?.name ?? slotName),
        style: TextStyle(
          color: isLocked || item == null ? Style.textColorSecondary : null,
          fontStyle: isLocked || item == null ? FontStyle.italic : null,
        ),
      ),
      subtitle: isLocked
          ? const Text('Complete "Into the Mist"')
          : item != null
          ? (remaining == null ? null : Text(remaining.label))
          : Text(slotName),
      trailing: item != null && !isLocked
          ? IconButton(
              icon: const Icon(Icons.remove_circle_outline),
              iconSize: 20,
              tooltip: 'Unequip',
              onPressed: () {
                context.dispatch(UnequipGearAction(slot: slot));
              },
            )
          : null,
    );
  }
}

/// A compact grid view of equipment slots for use in the combat UI.
class EquipmentSlotsCompact extends StatelessWidget {
  const EquipmentSlotsCompact({super.key});

  static const List<EquipmentSlot> _displaySlots = [
    EquipmentSlot.weapon,
    EquipmentSlot.shield,
    EquipmentSlot.helmet,
    EquipmentSlot.platebody,
    EquipmentSlot.platelegs,
    EquipmentSlot.boots,
    EquipmentSlot.gloves,
    EquipmentSlot.cape,
    EquipmentSlot.amulet,
    EquipmentSlot.ring,
  ];

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final equipment = state.equipment;

    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final slot in _displaySlots)
          _CompactSlotCell(slot: slot, item: equipment.gearInSlot(slot)),
      ],
    );
  }
}

class _CompactSlotCell extends StatelessWidget {
  const _CompactSlotCell({required this.slot, required this.item});

  final EquipmentSlot slot;
  final Item? item;

  @override
  Widget build(BuildContext context) {
    final slotDef = context.state.registries.equipmentSlots[slot];
    final slotName = slotDef?.emptyName ?? slot.jsonName;
    return Tooltip(
      message: item?.name ?? '$slotName (Empty)',
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: item == null
              ? Style.containerBackgroundEmpty
              : Style.equippedItemBackgroundColor,
          border: Border.all(color: Style.cellBorderColor),
          borderRadius: BorderRadius.circular(4),
        ),
        child: item != null
            ? Padding(
                padding: const EdgeInsets.all(4),
                child: ItemImage(item: item!),
              )
            : Center(
                child: Text(
                  slotName.substring(0, 1),
                  style: const TextStyle(
                    color: Style.textColorSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
      ),
    );
  }
}

/// A dialog that displays equipment slots in a visual grid layout
/// matching the Melvor Idle equipment screen.
class EquipmentGridDialog extends StatelessWidget {
  const EquipmentGridDialog({super.key});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Equipment'),
      content: const SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EquipmentSetSelector(),
            Center(widthFactor: 1, child: EquipmentGrid()),
            ActiveItemSynergies(),
          ],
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

/// A grid view of equipment slots positioned according to their gridPosition.
class EquipmentGrid extends StatelessWidget {
  const EquipmentGrid({super.key});

  static const double _cellSize = 56;
  static const double _cellSpacing = 4;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final slotRegistry = state.registries.equipmentSlots;
    final equipment = state.equipment;

    // The columns and rows in use. The data's columns start at 1.
    final cols = slotRegistry.all.map((def) => def.gridPosition.col);
    final rows = slotRegistry.all.map((def) => def.gridPosition.row);
    final minCol = cols.minOrNull ?? 0;
    final maxCol = cols.maxOrNull ?? 0;
    final minRow = rows.minOrNull ?? 0;
    final maxRow = rows.maxOrNull ?? 0;

    // Build a map of grid positions to slot definitions.
    final positionMap = <(int, int), EquipmentSlotDef>{};
    for (final slotDef in slotRegistry.all) {
      final pos = slotDef.gridPosition;
      positionMap[(pos.col, pos.row)] = slotDef;
    }

    final gridWidth =
        (maxCol - minCol + 1) * (_cellSize + _cellSpacing) - _cellSpacing;
    final gridHeight =
        (maxRow - minRow + 1) * (_cellSize + _cellSpacing) - _cellSpacing;

    return SizedBox(
      width: gridWidth,
      height: gridHeight,
      child: Stack(
        children: [
          for (var row = minRow; row <= maxRow; row++)
            for (var col = minCol; col <= maxCol; col++)
              if (positionMap.containsKey((col, row)))
                Positioned(
                  left: (col - minCol) * (_cellSize + _cellSpacing),
                  top: (row - minRow) * (_cellSize + _cellSpacing),
                  child: _GridSlotCell(
                    slotDef: positionMap[(col, row)]!,
                    item: equipment.gearInSlot(positionMap[(col, row)]!.slot),
                    size: _cellSize,
                  ),
                ),
        ],
      ),
    );
  }
}

class _GridSlotCell extends StatelessWidget {
  const _GridSlotCell({
    required this.slotDef,
    required this.item,
    required this.size,
  });

  final EquipmentSlotDef slotDef;
  final Item? item;
  final double size;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final isLocked = !state.isSlotUnlocked(slotDef.slot);
    final canUnequip = item != null && !isLocked;
    final remaining = switch (item) {
      final item? => remainingInSlot(state, slotDef.slot, item),
      null => null,
    };

    return GestureDetector(
      onTap: canUnequip ? () => _showUnequipDialog(context) : null,
      child: Tooltip(
        message: isLocked
            ? '${slotDef.emptyName} (Locked)'
            : item == null
            ? '${slotDef.emptyName} (Empty)'
            : [item!.name, ?remaining?.label].join('\n'),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: item == null || isLocked
                ? Style.containerBackgroundEmpty
                : Style.equippedItemBackgroundColor,
            border: Border.all(
              color: isLocked
                  ? Style.textColorSecondary
                  : Style.cellBorderColor,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
          child: isLocked
              ? const Icon(
                  Icons.lock_outline,
                  size: 20,
                  color: Style.textColorSecondary,
                )
              : item != null
              ? Stack(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: ItemImage(item: item!, size: size - 8),
                    ),
                    if (remaining != null)
                      Positioned(
                        right: 1,
                        bottom: 1,
                        // Dark behind it, as the art can be any color.
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          decoration: BoxDecoration(
                            color: Colors.black87,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            formatCount(remaining.count),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: remaining.count > 0
                                  ? Style.textColorPrimary
                                  : Style.errorColor,
                            ),
                          ),
                        ),
                      ),
                  ],
                )
              : CachedImage(assetPath: slotDef.emptyMedia, size: size - 8),
        ),
      ),
    );
  }

  void _showUnequipDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(item!.name),
        content: const Text('Unequip this item?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              context.dispatch(UnequipGearAction(slot: slotDef.slot));
              Navigator.of(dialogContext).pop();
            },
            child: const Text('Unequip'),
          ),
        ],
      ),
    );
  }
}
