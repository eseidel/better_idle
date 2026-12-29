import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/equipment_slots.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/requirements.dart';
import 'package:ui/src/widgets/style.dart';

/// Equips [item] from its item sheet: one row per slot it fits, showing what
/// is worn there now.
class EquipSection extends StatelessWidget {
  const EquipSection({required this.item, required this.onClose, super.key});

  final Item item;

  /// Closes the sheet once the item is equipped.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final unmet = state.unmetEquipRequirements(item);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text('Equip', style: Theme.of(context).textTheme.titleMedium),
        if (unmet.isNotEmpty) _EquipRequirements(requirements: unmet),
        for (final slot in item.validSlots.where(state.isSlotUnlocked))
          _EquipSlotRow(
            item: item,
            slot: slot,
            canEquip: unmet.isEmpty,
            onClose: onClose,
          ),
      ],
    );
  }
}

class _EquipSlotRow extends StatelessWidget {
  const _EquipSlotRow({
    required this.item,
    required this.slot,
    required this.canEquip,
    required this.onClose,
  });

  final Item item;
  final EquipmentSlot slot;
  final bool canEquip;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final slotDef = state.registries.equipmentSlots[slot];
    final worn = state.equipment.gearInSlot(slot);
    final remaining = worn == null ? null : remainingInSlot(state, slot, worn);
    final slotName = switch (slot) {
      EquipmentSlot.summon1 => 'Summon 1',
      EquipmentSlot.summon2 => 'Summon 2',
      _ => slotDef?.emptyName ?? slot.jsonName,
    };

    // A worn stack (ammo, tablets, consumables) is topped up with all the
    // bank holds.
    final isWorn = worn == item;
    final unequips = isWorn && !slot.isStackSlot;
    final label = worn == null
        ? 'Equip'
        : !isWorn
        ? 'Swap'
        : unequips
        ? 'Unequip'
        : 'Add ${formatCount(state.inventory.countOfItem(item))}';

    return Row(
      spacing: 12,
      children: [
        Container(
          width: 48,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Style.cellBackgroundColor,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: Style.cellBorderColor),
          ),
          child: worn == null
              ? CachedImage(assetPath: slotDef?.emptyMedia, size: 36)
              : ItemImage(item: worn, size: 36),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                slotName,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(
                worn?.name ?? 'Empty',
                style: TextStyle(
                  color: worn == null
                      ? Style.textColorMuted
                      : Style.textColorInfo,
                  fontSize: 12,
                ),
              ),
              if (remaining != null)
                Text(
                  remaining.label,
                  style: const TextStyle(
                    color: Style.textColorSecondary,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ),
        ElevatedButton(
          onPressed: unequips
              ? () => context.dispatch(UnequipGearAction(slot: slot))
              : canEquip
              ? () {
                  context.dispatch(EquipGearAction(item: item, slot: slot));
                  onClose();
                }
              : null,
          child: Text(label),
        ),
      ],
    );
  }
}

/// What [requirements] still stop the item being worn.
class _EquipRequirements extends StatelessWidget {
  const _EquipRequirements({required this.requirements});

  final List<ShopRequirement> requirements;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(
          'Requirements not met:',
          style: TextStyle(color: Style.unmetRequirementColor, fontSize: 12),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 8),
          child: UnmetRequirements(
            requirements: requirements,
            registries: context.state.registries,
          ),
        ),
      ],
    );
  }
}
