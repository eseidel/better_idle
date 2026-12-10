import 'package:logic/src/data/items.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/spell_selection.dart';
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

/// Everything one equipment set holds (Melvor's `EquipmentSet`): its gear,
/// the prayers it has on and its combat spells. Switching sets switches all
/// three.
@immutable
class SetLoadout {
  const SetLoadout({
    this.gear = GearLoadout.empty,
    this.prayers = const {},
    this.spells = const SpellSelection.empty(),
  });

  factory SetLoadout.fromJson(ItemRegistry items, Map<String, dynamic> json) =>
      SetLoadout(
        gear: GearLoadout.fromJson(items, json),
        prayers: (json['prayers'] as List<dynamic>? ?? const [])
            .map((id) => MelvorId.fromJson(id as String))
            .toSet(),
        spells:
            SpellSelection.maybeFromJson(json['spells']) ??
            const SpellSelection.empty(),
      );

  static const empty = SetLoadout();

  final GearLoadout gear;

  /// The prayers on while this set is worn.
  final Set<MelvorId> prayers;

  /// The attack spell, curse and aura chosen for this set.
  final SpellSelection spells;

  bool get isEmpty =>
      gear.isEmpty && prayers.isEmpty && spells == const SpellSelection.empty();

  Map<String, dynamic> toJson() => {
    ...gear.toJson(),
    if (prayers.isNotEmpty)
      'prayers': prayers.map((id) => id.toJson()).toList(),
    if (spells != const SpellSelection.empty()) 'spells': spells.toJson(),
  };
}

/// The player's equipment sets (Melvor's `Player.equipmentSets`).
///
/// The selected set is what the player wears: its gear, prayers and spells
/// live in `GlobalState.equipment`, `prayer` and `spellSelection`, so
/// everything that reads them keeps working unchanged. This class stores
/// every other set's [SetLoadout], the selection, and the names the player
/// gave their sets.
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
          int.parse(key): SetLoadout.fromJson(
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

  /// The sets not being worn, by set index. Never has an entry for
  /// [selected]; empty sets have no entry.
  final Map<int, SetLoadout> stored;

  /// Names the player gave their sets, by set index.
  final Map<int, String> names;

  /// The display name of set [index]: the player's name for it, or
  /// "Set N" (1-based) if they never named it.
  String nameOf(int index) => names[index] ?? 'Set ${index + 1}';

  /// The stored set [index], which must not be [selected].
  SetLoadout loadoutOf(int index) {
    assert(index != selected, 'The selected set is worn, not stored');
    return stored[index] ?? SetLoadout.empty;
  }

  /// Makes [index] the selected set, storing [worn] (the set being left)
  /// under the old index. Returns the new sets and the set to wear.
  (EquipmentSets, SetLoadout) switchTo(int index, SetLoadout worn) {
    if (index == selected) return (this, worn);
    final newStored = Map<int, SetLoadout>.from(stored)..remove(index);
    if (!worn.isEmpty) newStored[selected] = worn;
    return (
      EquipmentSets(selected: index, stored: newStored, names: names),
      stored[index] ?? SetLoadout.empty,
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
