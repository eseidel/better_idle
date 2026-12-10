import 'package:logic/src/data/combat_effects/combat_effect.dart'
    show EffectApplicator;
import 'package:logic/src/data/items.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/json.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/src/types/equipment.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// Resolves an item id to its [Item], or null when unknown.
typedef ItemLookup = Item? Function(MelvorId id);

/// One piece of gear a synergy asks for.
@immutable
sealed class SynergyRequirement {
  const SynergyRequirement();

  /// Parses an entry of a synergy's `itemIDs`: an item id, or one of the
  /// weapon classes `ThrowingWeapon` and `Melee2HWeapon`.
  factory SynergyRequirement.fromJson(
    String json, {
    required String namespace,
  }) => switch (json) {
    'ThrowingWeapon' => const AnyThrowingWeapon(),
    'Melee2HWeapon' => const AnyTwoHandedMeleeWeapon(),
    _ => SpecificItem(
      MelvorId.fromJsonWithNamespace(json, defaultNamespace: namespace),
    ),
  };

  /// Whether [item] satisfies this requirement.
  bool isMetBy(Item item);

  /// Display text for the requirement.
  String describe(ItemLookup lookup);
}

/// Requires one particular item.
class SpecificItem extends SynergyRequirement {
  const SpecificItem(this.id);

  final MelvorId id;

  @override
  bool isMetBy(Item item) => item.id == id;

  @override
  String describe(ItemLookup lookup) => lookup(id)?.name ?? id.name;
}

/// Requires any javelin or throwing knife.
class AnyThrowingWeapon extends SynergyRequirement {
  const AnyThrowingWeapon();

  @override
  bool isMetBy(Item item) => item.isThrowingWeapon;

  @override
  String describe(ItemLookup lookup) => 'Throwing Weapon';
}

/// Requires any two-handed melee weapon.
class AnyTwoHandedMeleeWeapon extends SynergyRequirement {
  const AnyTwoHandedMeleeWeapon();

  @override
  bool isMetBy(Item item) => item.isTwoHandedMelee;

  @override
  String describe(ItemLookup lookup) => '2H Melee Weapon';
}

/// A bonus granted while every one of [requirements] is equipped at once.
///
/// See `ItemSynergy` in Melvor's itemSynergies.js and
/// `computeItemSynergies` in player.js.
@immutable
class ItemSynergy {
  const ItemSynergy({
    required this.requirements,
    this.modifiers = const ModifierDataSet([]),
    this.enemyModifiers = const ModifierDataSet([]),
    this.conditionalModifiers = const [],
    this.equipmentStats = EquipmentStats.empty,
    this.combatEffects = const [],
  });

  factory ItemSynergy.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final modifiersJson = json['playerModifiers'] as Map<String, dynamic>?;
    return ItemSynergy(
      requirements: [
        for (final id in json['itemIDs'] as List<dynamic>)
          SynergyRequirement.fromJson(id as String, namespace: namespace),
      ],
      modifiers: modifiersJson != null
          ? ModifierDataSet.fromJson(modifiersJson, namespace: namespace)
          : const ModifierDataSet([]),
      enemyModifiers: ModifierDataSet.fromJson(
        json['enemyModifiers'] as Map<String, dynamic>? ?? const {},
        namespace: namespace,
      ),
      conditionalModifiers:
          maybeList<ConditionalModifier>(
            json['conditionalModifiers'],
            (e) => ConditionalModifier.fromJson(e, namespace: namespace),
          ) ??
          const [],
      equipmentStats: EquipmentStats.fromJson(
        json['equipmentStats'] as List<dynamic>?,
      ),
      combatEffects: EffectApplicator.listFromJson(
        json['combatEffects'],
        namespace: namespace,
      ),
    );
  }

  final List<SynergyRequirement> requirements;

  /// Modifiers applied while the synergy is active.
  final ModifierDataSet modifiers;

  /// Modifiers this gives the enemy the player fights (Melvor's
  /// `enemyModifiers`), such as lowering its resistance.
  final ModifierDataSet enemyModifiers;

  /// Modifiers applied while the synergy is active and a condition holds.
  final List<ConditionalModifier> conditionalModifiers;

  /// Combat stats added while the synergy is active.
  final EquipmentStats equipmentStats;

  /// Effects the synergy may apply in combat while active.
  final List<EffectApplicator> combatEffects;

  /// Whether the items in [gear] satisfy every requirement.
  bool isMetBy(Iterable<Item> gear) =>
      requirements.every((requirement) => gear.any(requirement.isMetBy));

  /// Display name, e.g. "Bob's Rake + Bob's Gloves Synergy".
  String name(ItemLookup lookup) =>
      '${requirements.map((r) => r.describe(lookup)).join(' + ')} Synergy';
}

/// All item synergies, indexed by the items that can complete them.
@immutable
class ItemSynergyRegistry {
  ItemSynergyRegistry(this.all) : _byItem = _index(all);

  const ItemSynergyRegistry.empty() : all = const [], _byItem = const {};

  final List<ItemSynergy> all;
  final Map<MelvorId, List<ItemSynergy>> _byItem;

  /// Every synergy names at least one specific item (weapon classes only ever
  /// appear alongside one), so one of those is the index key.
  static Map<MelvorId, List<ItemSynergy>> _index(List<ItemSynergy> all) {
    final index = <MelvorId, List<ItemSynergy>>{};
    for (final synergy in all) {
      for (final requirement in synergy.requirements) {
        if (requirement is SpecificItem) {
          index.putIfAbsent(requirement.id, () => []).add(synergy);
        }
      }
    }
    return index;
  }

  /// Synergies that the gear in [equipment] completes.
  List<ItemSynergy> activeFor(Equipment equipment) =>
      activeForGear(equipment.gearSlots.values);

  /// Synergies that [gear], the equipped items, completes.
  ///
  /// Allocates nothing when no equipped item is part of a synergy.
  List<ItemSynergy> activeForGear(Iterable<Item> gear) {
    if (all.isEmpty) return const [];
    List<ItemSynergy>? active;
    for (final item in gear) {
      final candidates = _byItem[item.id];
      if (candidates == null) continue;
      for (final synergy in candidates) {
        if ((active?.contains(synergy) ?? false) || !synergy.isMetBy(gear)) {
          continue;
        }
        (active ??= []).add(synergy);
      }
    }
    return active ?? const [];
  }

  /// Synergies that [item] is part of, to show what it could unlock.
  List<ItemSynergy> involving(Item item) => [
    for (final synergy in all)
      if (synergy.requirements.any((r) => r.isMetBy(item))) synergy,
  ];
}

/// Parses `itemSynergies` from every data file.
ItemSynergyRegistry parseItemSynergies(List<Map<String, dynamic>> dataFiles) {
  final synergies = <ItemSynergy>[];
  for (final file in dataFiles) {
    final namespace = file['namespace'] as String;
    final data = file['data'] as Map<String, dynamic>?;
    final entries = data?['itemSynergies'] as List<dynamic>?;
    if (entries == null) continue;
    for (final json in entries) {
      synergies.add(
        ItemSynergy.fromJson(
          json as Map<String, dynamic>,
          namespace: namespace,
        ),
      );
    }
  }
  return ItemSynergyRegistry(synergies);
}
