import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/style.dart';

/// The player's selected food with eat, cycle, unequip and equip-from-bank
/// controls, so food never needs a trip to the bank.
class CompactFoodSelector extends StatelessWidget {
  const CompactFoodSelector({required this.equipment, super.key});

  final Equipment equipment;

  @override
  Widget build(BuildContext context) {
    final selectedSlot = equipment.selectedFoodSlot;
    final selectedFood = equipment.selectedFood;
    // With Auto Swap Food an empty selected slot still eats the next food.
    final canEat = context.state.canEatFood;
    final numberMultiplier = context.state.numberMultiplier;

    // Find previous/next slots with food for navigation
    int? findPrevSlot() {
      for (var i = selectedSlot - 1; i >= 0; i--) {
        if (equipment.foodSlots[i] != null) return i;
      }
      // Wrap around
      for (var i = foodSlotCount - 1; i > selectedSlot; i--) {
        if (equipment.foodSlots[i] != null) return i;
      }
      return null;
    }

    int? findNextSlot() {
      for (var i = selectedSlot + 1; i < foodSlotCount; i++) {
        if (equipment.foodSlots[i] != null) return i;
      }
      // Wrap around
      for (var i = 0; i < selectedSlot; i++) {
        if (equipment.foodSlots[i] != null) return i;
      }
      return null;
    }

    final prevSlot = findPrevSlot();
    final nextSlot = findNextSlot();
    final hasMultipleFood = prevSlot != null && prevSlot != selectedSlot;

    return Row(
      children: [
        // Left arrow
        IconButton(
          icon: const Icon(Icons.chevron_left, size: 20),
          onPressed: hasMultipleFood
              ? () =>
                    context.dispatch(SelectFoodSlotAction(slotIndex: prevSlot))
              : null,
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        ),
        // Food display
        Expanded(
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: selectedFood != null
                  ? Style.containerBackgroundFilled
                  : Style.containerBackgroundEmpty,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: Style.iconColorDefault),
            ),
            child: selectedFood != null
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      ItemImage(item: selectedFood.item, size: 24),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          selectedFood.item.name,
                          style: const TextStyle(fontSize: 13),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'x${formatCount(selectedFood.count)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Style.textColorSecondary,
                        ),
                      ),
                      const SizedBox(width: 4),
                      GestureDetector(
                        onTap: () => context.dispatch(
                          UnequipFoodAction(slotIndex: selectedSlot),
                        ),
                        child: const Icon(
                          Icons.close,
                          size: 16,
                          color: Style.textColorSecondary,
                        ),
                      ),
                    ],
                  )
                : const Center(
                    child: Text(
                      'No food equipped',
                      style: TextStyle(
                        fontSize: 12,
                        color: Style.textColorSecondary,
                      ),
                    ),
                  ),
          ),
        ),
        // Right arrow
        IconButton(
          icon: const Icon(Icons.chevron_right, size: 20),
          onPressed: hasMultipleFood
              ? () =>
                    context.dispatch(SelectFoodSlotAction(slotIndex: nextSlot!))
              : null,
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        ),
        IconButton(
          icon: const Icon(Icons.add, size: 20),
          tooltip: 'Equip food',
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => const FoodPickerDialog(),
          ),
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        ),
        const SizedBox(width: 4),
        // Eat button
        SizedBox(
          height: 36,
          child: ElevatedButton(
            onPressed: canEat ? () => context.dispatch(EatFoodAction()) : null,
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: Text(
              selectedFood != null
                  ? 'Eat +${selectedFood.item.healsFor(numberMultiplier)}'
                  : 'Eat',
            ),
          ),
        ),
      ],
    );
  }
}

/// Lists the food in the bank, best healing first; tapping one equips the
/// whole stack.
class FoodPickerDialog extends StatelessWidget {
  const FoodPickerDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final food =
        state.inventory.items.where((s) => s.item.isConsumable).toList()..sort(
          (a, b) =>
              (b.item.baseHealing ?? 0).compareTo(a.item.baseHealing ?? 0),
        );
    return AlertDialog(
      title: const Text('Equip Food'),
      content: SizedBox(
        width: double.maxFinite,
        child: food.isEmpty
            ? const Text('No food in the bank.')
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final stack in food)
                    _FoodTile(
                      stack: stack,
                      canEquip: state.equipment.canEquipFood(stack.item),
                    ),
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

class _FoodTile extends StatelessWidget {
  const _FoodTile({required this.stack, required this.canEquip});

  final ItemStack stack;
  final bool canEquip;

  @override
  Widget build(BuildContext context) {
    final item = stack.item;
    return ListTile(
      leading: ItemImage(item: item, size: 32),
      title: Text(item.name),
      subtitle: Text(
        canEquip
            ? 'Heals ${item.healsFor(context.state.numberMultiplier)} - '
                  'x${formatCount(stack.count)}'
            : 'Food slots full',
      ),
      enabled: canEquip,
      onTap: () {
        context.dispatch(QuickEquipAction(stack: stack));
        Navigator.of(context).pop();
      },
    );
  }
}
