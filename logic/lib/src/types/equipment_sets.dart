import 'package:logic/src/data/items.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:meta/meta.dart';

/// The gear worn in one equipment set: items by slot plus the stack counts
/// of stacking slots (ammo, summoning tablets, consumables).
///
/// Food is not part of a loadout: as in Melvor (`Player.food`), the three
/// food slots are shared by every set.
@immutable
class GearLoadout {
  const GearLoadout({this.gearSlots = const {}, this.stackCounts = const {}});

  factory GearLoadout.fromJson(ItemRegistry items, Map<String, dynamic> json) {
    final gearJson = json['gearSlots'] as Map<String, dynamic>? ?? {};
    final countsJson = json['stackCounts'] as Map<String, dynamic>? ?? {};
    return GearLoadout(
      gearSlots: {
        for (final MapEntry(:key, :value) in gearJson.entries)
          EquipmentSlot.fromJson(key): items.byId(
            MelvorId.fromJson(value as String),
          ),
      },
      stackCounts: {
        for (final MapEntry(:key, :value) in countsJson.entries)
          EquipmentSlot.fromJson(key): value as int,
      },
    );
  }

  static const empty = GearLoadout();

  /// Equipped items by slot. Empty slots are absent.
  final Map<EquipmentSlot, Item> gearSlots;

  /// Stack sizes for stacking slots. Absent for non-stacking slots.
  final Map<EquipmentSlot, int> stackCounts;

  bool get isEmpty => gearSlots.isEmpty;

  /// Whether an item with [itemId] is worn in this loadout.
  bool contains(MelvorId itemId) =>
      gearSlots.values.any((item) => item.id == itemId);

  Map<String, dynamic> toJson() => {
    'gearSlots': gearSlots.map(
      (slot, item) => MapEntry(slot.toJson(), item.id.toJson()),
    ),
    if (stackCounts.isNotEmpty)
      'stackCounts': stackCounts.map(
        (slot, count) => MapEntry(slot.toJson(), count),
      ),
  };
}

/// The player's equipment sets (Melvor's `Player.equipmentSets`).
///
/// The selected set's gear is what the player wears, held in
/// `GlobalState.equipment` so everything that reads equipment keeps working
/// unchanged. This class stores the gear of every other set, the selection,
/// and the names the player gave their sets.
///
/// How many sets exist is not stored: it follows the `equipmentSets`
/// modifier (one set plus one per Extra Equipment Set purchase), so it is
/// passed in where it matters.
@immutable
class EquipmentSets {
  const EquipmentSets({
    this.selected = 0,
    this.stored = const {},
    this.names = const {},
  });

  factory EquipmentSets.fromJson(
    ItemRegistry items,
    Map<String, dynamic> json,
  ) {
    final storedJson = json['stored'] as Map<String, dynamic>? ?? {};
    final namesJson = json['names'] as Map<String, dynamic>? ?? {};
    return EquipmentSets(
      selected: json['selected'] as int? ?? 0,
      stored: {
        for (final MapEntry(:key, :value) in storedJson.entries)
          int.parse(key): GearLoadout.fromJson(
            items,
            value as Map<String, dynamic>,
          ),
      },
      names: {
        for (final MapEntry(:key, :value) in namesJson.entries)
          int.parse(key): value as String,
      },
    );
  }

  static EquipmentSets? maybeFromJson(ItemRegistry items, dynamic json) {
    if (json == null) return null;
    return EquipmentSets.fromJson(items, json as Map<String, dynamic>);
  }

  /// Longest name a player can give a set.
  static const int maxNameLength = 20;

  /// Index of the set being worn.
  final int selected;

  /// Gear of the sets not being worn, by set index. Never has an entry for
  /// [selected]; empty sets have no entry.
  final Map<int, GearLoadout> stored;

  /// Names the player gave their sets, by set index.
  final Map<int, String> names;

  /// The display name of set [index]: the player's name for it, or
  /// "Set N" (1-based) if they never named it.
  String nameOf(int index) => names[index] ?? 'Set ${index + 1}';

  /// The stored gear of set [index], which must not be [selected].
  GearLoadout loadoutOf(int index) {
    assert(index != selected, 'The selected set is worn, not stored');
    return stored[index] ?? GearLoadout.empty;
  }

  /// Makes [index] the selected set, storing [worn] (the gear of the set
  /// being left) under the old index. Returns the new sets and the gear to
  /// wear.
  (EquipmentSets, GearLoadout) switchTo(int index, GearLoadout worn) {
    if (index == selected) return (this, worn);
    final newStored = Map<int, GearLoadout>.from(stored)..remove(index);
    if (!worn.isEmpty) newStored[selected] = worn;
    return (
      EquipmentSets(selected: index, stored: newStored, names: names),
      stored[index] ?? GearLoadout.empty,
    );
  }

  /// Names set [index]. A blank name restores the default.
  EquipmentSets rename(int index, String name) {
    final trimmed = name.trim();
    final clipped = trimmed.length > maxNameLength
        ? trimmed.substring(0, maxNameLength)
        : trimmed;
    final newNames = Map<int, String>.from(names);
    if (clipped.isEmpty) {
      newNames.remove(index);
    } else {
      newNames[index] = clipped;
    }
    return EquipmentSets(selected: selected, stored: stored, names: newNames);
  }

  Map<String, dynamic> toJson() => {
    'selected': selected,
    if (stored.isNotEmpty)
      'stored': stored.map(
        (index, loadout) => MapEntry('$index', loadout.toJson()),
      ),
    if (names.isNotEmpty)
      'names': names.map((index, name) => MapEntry('$index', name)),
  };
}
