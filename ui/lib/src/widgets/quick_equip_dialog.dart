import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/equipment_slots.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/summon_equip_dialog.dart';

/// Shows a dialog for quickly equipping items relevant to a skill.
void showQuickEquipDialog(BuildContext context, Skill skill) {
  showDialog<void>(
    context: context,
    builder: (_) => QuickEquipDialog(skill: skill),
  );
}

/// Whether [item] helps [skill], so Quick Equip lists it first: for Combat,
/// any item with combat stats; otherwise one with modifiers for the skill.
bool _helpsSkill(Item item, Skill skill) => skill == Skill.combat
    ? item.equipmentStats != EquipmentStats.empty
    : item.hasModifiersForSkill(skill.id);

/// Items the player pinned to one skill's Quick Equip (Melvor's
/// `Minibar.customItems`), shown first in their slot.
///
/// Remembered in [UiPreferences], per skill.
abstract final class QuickEquipPins {
  static String _key(Skill skill) => 'quickEquipPins.${skill.name}';

  /// The items pinned for [skill].
  static Set<MelvorId> of(Skill skill) => {
    ...?uiPreferences.getStringList(_key(skill))?.map(MelvorId.fromJson),
  };

  /// Pins [item] for [skill], or unpins it if it was pinned.
  static void toggle(Skill skill, MelvorId item) {
    final pins = of(skill);
    if (!pins.remove(item)) pins.add(item);
    uiPreferences.setStringList(_key(skill), [
      for (final id in pins) id.toJson(),
    ]);
  }
}

/// A dialog that displays equippable items grouped by slot: items pinned
/// for the skill first, then skill-relevant ones. Long-press an item to pin
/// or unpin it.
class QuickEquipDialog extends StatefulWidget {
  const QuickEquipDialog({required this.skill, super.key});

  final Skill skill;

  @override
  State<QuickEquipDialog> createState() => _QuickEquipDialogState();
}

class _QuickEquipDialogState extends State<QuickEquipDialog> {
  late Set<MelvorId> _pins = QuickEquipPins.of(widget.skill);

  Skill get skill => widget.skill;

  void _togglePin(Item item) {
    QuickEquipPins.toggle(skill, item.id);
    setState(() => _pins = QuickEquipPins.of(skill));
  }

  /// Slots to display, in the same order as EquipmentSlotsList.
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

    // Gather equippable items from inventory, grouped by slot.
    final itemsBySlot = <EquipmentSlot, List<Item>>{};
    for (final stack in state.inventory.items) {
      final item = stack.item;
      if (!item.isEquippable || item.isSummonTablet) continue;
      // Group under the first valid display slot.
      for (final slot in _displaySlots) {
        if (item.canEquipInSlot(slot)) {
          itemsBySlot.putIfAbsent(slot, () => []).add(item);
          break;
        }
      }
    }

    // Sort items within each slot: pinned first, then skill-relevant, then
    // alphabetically.
    for (final items in itemsBySlot.values) {
      items.sort((a, b) {
        final aPinned = _pins.contains(a.id);
        if (aPinned != _pins.contains(b.id)) return aPinned ? -1 : 1;
        final aRelevant = _helpsSkill(a, skill);
        final bRelevant = _helpsSkill(b, skill);
        if (aRelevant != bRelevant) return aRelevant ? -1 : 1;
        return a.name.compareTo(b.name);
      });
    }

    // Only show slots that have items in inventory or are equipped.
    final slotsToShow = _displaySlots.where((slot) {
      return itemsBySlot.containsKey(slot) ||
          equipment.gearInSlot(slot) != null;
    }).toList();

    return AlertDialog(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Quick Equip — ${skill.name}'),
          Text(
            'Long-press an item to pin it first for ${skill.name}.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
      content: SizedBox(
        width: 350,
        child: slotsToShow.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'No equippable items in your bank.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Style.textColorSecondary),
                ),
              )
            : ListView.builder(
                shrinkWrap: true,
                itemCount: slotsToShow.length,
                itemBuilder: (context, index) {
                  final slot = slotsToShow[index];
                  return _SlotSection(
                    slot: slot,
                    skill: skill,
                    pins: _pins,
                    onTogglePin: _togglePin,
                    equippedItem: equipment.gearInSlot(slot),
                    bankItems: itemsBySlot[slot] ?? const [],
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => const EquipmentGridDialog(),
          ),
          child: const Text('Equipment'),
        ),
        if (hasSummonContent(state, skill))
          TextButton(
            onPressed: () => showSummonEquipDialog(context, skill),
            child: const Text('Summons'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

/// A section in the quick equip dialog for a single slot.
class _SlotSection extends StatelessWidget {
  const _SlotSection({
    required this.slot,
    required this.skill,
    required this.equippedItem,
    required this.bankItems,
    required this.pins,
    required this.onTogglePin,
  });

  final EquipmentSlot slot;
  final Skill skill;
  final Item? equippedItem;
  final List<Item> bankItems;
  final Set<MelvorId> pins;
  final ValueChanged<Item> onTogglePin;

  @override
  Widget build(BuildContext context) {
    final slotDef = context.state.registries.equipmentSlots[slot];
    final slotName = slotDef?.emptyName ?? slot.jsonName;
    final hasRelevantItems = bankItems.any(
      (item) => pins.contains(item.id) || _helpsSkill(item, skill),
    );

    final remaining = switch (equippedItem) {
      final item? => remainingInSlot(context.state, slot, item)?.label,
      null => null,
    };

    return ExpansionTile(
      initiallyExpanded: hasRelevantItems,
      leading: equippedItem != null
          ? SizedBox(
              width: 24,
              height: 24,
              child: ItemImage(item: equippedItem!, size: 24),
            )
          : const Icon(
              Icons.circle_outlined,
              size: 24,
              color: Style.textColorSecondary,
            ),
      title: Text(slotName),
      subtitle: equippedItem != null
          ? Text(
              [equippedItem!.name, ?remaining].join(' · '),
              style: const TextStyle(fontSize: 12),
            )
          : const Text(
              'Empty',
              style: TextStyle(fontSize: 12, color: Style.textColorSecondary),
            ),
      children: [
        if (bankItems.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              'No items in bank for this slot',
              style: TextStyle(
                fontSize: 12,
                color: Style.textColorSecondary,
                fontStyle: FontStyle.italic,
              ),
            ),
          )
        else
          for (final item in bankItems)
            _EquippableItemTile(
              item: item,
              slot: slot,
              skill: skill,
              isEquipped: equippedItem?.id == item.id,
              isPinned: pins.contains(item.id),
              onTogglePin: () => onTogglePin(item),
            ),
      ],
    );
  }
}

/// A tile for a single equippable item.
class _EquippableItemTile extends StatelessWidget {
  const _EquippableItemTile({
    required this.item,
    required this.slot,
    required this.skill,
    required this.isEquipped,
    required this.isPinned,
    required this.onTogglePin,
  });

  final Item item;
  final EquipmentSlot slot;
  final Skill skill;
  final bool isEquipped;
  final bool isPinned;
  final VoidCallback onTogglePin;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final unmetReqs = state.unmetEquipRequirements(item);
    final isRelevant = _helpsSkill(item, skill);
    // A worn stack (ammo, consumables) can be topped up from the bank.
    final canTap = unmetReqs.isEmpty && (!isEquipped || slot.isStackSlot);

    // Outside the ListTile, which ignores gestures while disabled, so an
    // equipped item can be pinned too.
    return GestureDetector(
      child: ListTile(
        dense: true,
        leading: ItemImage(item: item, size: 24),
        title: Row(
          children: [
            if (isPinned)
              const Padding(
                padding: EdgeInsets.only(right: 4),
                child: Icon(Icons.push_pin, size: 14, semanticLabel: 'Pinned'),
              ),
            Flexible(
              child: Text(
                item.name,
                style: TextStyle(
                  fontWeight: isRelevant || isPinned ? FontWeight.bold : null,
                ),
              ),
            ),
          ],
        ),
        onLongPress: onTogglePin,
        subtitle: unmetReqs.isNotEmpty
            ? Text(
                'Requirements not met',
                style: TextStyle(
                  fontSize: 12,
                  color: Style.unmetRequirementColor,
                ),
              )
            : slot.isStackSlot
            ? Text(
                '${formatCount(state.inventory.countOfItem(item))} in bank',
                style: const TextStyle(fontSize: 12),
              )
            : null,
        selected: isEquipped,
        trailing: isEquipped ? const Icon(Icons.check, size: 20) : null,
        enabled: canTap,
        onTap: canTap
            ? () {
                context.dispatch(EquipGearAction(item: item, slot: slot));
              }
            : null,
      ),
    );
  }
}
