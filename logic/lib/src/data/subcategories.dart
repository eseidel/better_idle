import 'package:logic/src/data/combat.dart';
import 'package:logic/src/data/items.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/types/equipment_slot.dart';

/// The subcategories Melvor gives a recipe from what it makes, on top of the
/// ones its data names (`getRecipeAutoSubcategory` in crafting.js,
/// fletching.js and runecrafting.js).

/// Rings and amulets are jewelry, consumable gear is a consumable.
MelvorId? craftingSubcategory(Item? product) {
  if (product == null) return null;
  final slots = product.validSlots;
  if (slots.contains(EquipmentSlot.ring) ||
      slots.contains(EquipmentSlot.amulet)) {
    return const MelvorId('melvorF:Jewelry');
  }
  if (slots.contains(EquipmentSlot.consumable)) {
    return const MelvorId('melvorF:Consumables');
  }
  return null;
}

/// Ammunition is sorted by its type.
MelvorId? fletchingSubcategory(Item? product) => switch (product?.ammoType) {
  'Arrows' => const MelvorId('melvorF:Arrows'),
  'Javelins' => const MelvorId('melvorF:Javelins'),
  'Bolts' => const MelvorId('melvorF:Bolts'),
  _ => null,
};

/// Magic weapons are staves when they occupy the shield slot, wands
/// otherwise.
MelvorId? runecraftingSubcategory(Item? product) {
  if (product == null || product.attackType != AttackType.magic) return null;
  return product.occupiesSlots.contains(EquipmentSlot.shield)
      ? const MelvorId('melvorF:Staves')
      : const MelvorId('melvorF:Wands');
}
