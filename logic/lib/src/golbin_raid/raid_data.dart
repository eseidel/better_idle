import 'package:logic/src/data/items.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/modifier_metadata.dart';
import 'package:meta/meta.dart';

/// The kinds of reward offered between Golbin Raid waves.
enum RaidItemCategory {
  weapons(offerCount: 3),
  armour(offerCount: 4),
  // Plus an offer to top up the ammo already in the quiver.
  ammo(offerCount: 2),
  // Plus an offer to top up every rune already held.
  runes(offerCount: 2),
  food(offerCount: 3),
  // Rerolled every fifth wave once the passive slot is unlocked.
  passives(offerCount: 1);

  const RaidItemCategory({required this.offerCount});

  /// How many distinct items an offer of this category rolls
  /// (RaidManager.setEquipmentSelection).
  final int offerCount;
}

/// An item a Golbin Crate can unlock, and its weight in the crate's roll.
@immutable
class RaidCrateItem {
  const RaidCrateItem(this.item, this.weight);

  final Item item;
  final int weight;
}

/// A modifier the raid can offer between waves, before its value is rolled.
///
/// Melvor lists these by alias key (`decreasedMeleeEvasion`); the alias is
/// resolved at load so a choice holds the real modifier and a signed value.
@immutable
class RaidModifierChoice {
  const RaidModifierChoice({
    required this.name,
    required this.baseValue,
    required this.isHarmful,
  });

  /// The modifier id (e.g. `meleeEvasion`).
  final String name;

  /// The value at a roll of 1; offers multiply it by 1 to 5.
  final num baseValue;

  /// Whether this modifier hurts whoever holds it. A harmful pick in the
  /// positive round goes to the golbins, a helpful one to the player, and
  /// the other way round in the negative round (selectRandomModifier).
  final bool isHarmful;
}

/// Golbin Raid's data: what the raid player starts with, the items its wave
/// rewards can offer, Golbin Crate contents and the random modifiers.
///
/// Merged from every loaded data package (melvorDemo holds most of it;
/// melvorFull and the expansions add banned items).
@immutable
class GolbinRaidRegistry {
  const GolbinRaidRegistry({
    required this.startingWeapons,
    required this.startingFood,
    required this.startingAmmo,
    required this.startingRunes,
    required this.crateItems,
    required this.golbinPassiveIds,
    required this.modifierChoices,
    required this.playerModifiers,
    required Map<RaidItemCategory, List<List<Item>>> pools,
    required Map<RaidItemCategory, List<List<Item>>> exclusivePools,
    this.specialAttackIds = const [],
  }) : _pools = pools,
       _exclusivePools = exclusivePools;

  /// No raid data, for tests that don't load Melvor's.
  const GolbinRaidRegistry.empty()
    : startingWeapons = const [],
      startingFood = null,
      startingAmmo = null,
      startingRunes = const [],
      crateItems = const [],
      golbinPassiveIds = const [],
      modifierChoices = const [],
      playerModifiers = const ModifierDataSet([]),
      specialAttackIds = const [],
      _pools = const {},
      _exclusivePools = const {};

  /// Weapons the raid player can start with; `golbinRaidStartingWeapon`
  /// picks a later one (RaidPlayer.equipDefaultWeapon).
  final List<Item> startingWeapons;

  /// Food equipped at the start of a raid, 10 of it.
  final Item? startingFood;

  /// Ammo in the quiver at the start of a raid.
  final ItemStack? startingAmmo;

  /// Runes held at the start of a raid, before `golbinRaidStartingRuneCount`.
  final List<ItemStack> startingRunes;

  /// What a Golbin Crate can unlock.
  final List<RaidCrateItem> crateItems;

  /// Passives a golbin can roll.
  final List<MelvorId> golbinPassiveIds;

  /// Modifiers offered between waves on Medium and Hard.
  final List<RaidModifierChoice> modifierChoices;

  /// Modifiers the raid player always has (its auto-eat).
  final ModifierDataSet playerModifiers;

  /// The special attacks of every raid equipment item, once per item that
  /// has it, which alt offers draw from (RaidManager.specialAttackSelection).
  final List<MelvorId> specialAttackIds;

  final Map<RaidItemCategory, List<List<Item>>> _pools;
  final Map<RaidItemCategory, List<List<Item>>> _exclusivePools;

  /// The level requirement brackets: an item whose highest skill
  /// requirement is below `itemLevelBrackets[i]` joins bracket `i`
  /// (RaidManager.itemLevelBrackets).
  static const itemLevelBrackets = [70, 85, 121];

  /// Items of [category] that can be offered in wave bracket [bracket]
  /// with [ownedCrateItems] unlocked: every bracket up to it, plus the
  /// crate items owned in those brackets (RaidManager.getItemSelection).
  List<Item> offerPool(
    RaidItemCategory category, {
    required int bracket,
    required Set<MelvorId> ownedCrateItems,
  }) {
    final general = _pools[category] ?? const [];
    final exclusive = _exclusivePools[category] ?? const [];
    return [
      for (var i = 0; i <= bracket && i < general.length; i++) ...general[i],
      for (var i = 0; i <= bracket && i < exclusive.length; i++)
        ...exclusive[i].where((item) => ownedCrateItems.contains(item.id)),
    ];
  }
}

/// The wave bracket an item belongs to by its highest skill requirement, or
/// null if no bracket takes it (RaidManager.computeItemSelection).
int? raidItemBracket(Item item) {
  var maxLevel = 0;
  for (final req in item.equipRequirements) {
    final level = switch (req) {
      SkillLevelRequirement(:final level) => level,
      AllSkillLevelsRequirement(:final level) => level,
      _ => 0,
    };
    if (level > maxLevel) maxLevel = level;
  }
  final index = GolbinRaidRegistry.itemLevelBrackets.indexWhere(
    (bracket) => maxLevel < bracket,
  );
  return index < 0 ? null : index;
}

/// Namespaces whose items never appear in the raid.
const _excludedNamespaces = {'melvorItA', 'melvorAprilFools2024'};

/// Parses Golbin Raid data from every package in [dataFiles].
///
/// [items] resolves item ids and supplies the item pools; [modifiers]
/// resolves the random modifiers' alias keys.
GolbinRaidRegistry parseGolbinRaid(
  List<Map<String, dynamic>> dataFiles, {
  required ItemRegistry items,
  required ModifierMetadataRegistry modifiers,
}) {
  final banned = <MelvorId>{};
  final bannedPassives = <MelvorId>{};
  final crateItems = <RaidCrateItem>[];
  final passiveIds = <MelvorId>[];
  final startingWeapons = <Item>[];
  final startingRunes = <ItemStack>[];
  final modifierChoices = <RaidModifierChoice>[];
  final playerModifiers = <ModifierData>[];
  Item? startingFood;
  ItemStack? startingAmmo;

  for (final file in dataFiles) {
    final namespace = file['namespace'] as String;
    final data = file['data'] as Map<String, dynamic>?;
    final raid = data?['golbinRaid'] as Map<String, dynamic>?;
    if (raid == null) continue;
    MelvorId id(Object? json) => MelvorId.fromJsonWithNamespace(
      json! as String,
      defaultNamespace: namespace,
    );

    for (final json in raid['bannedItems'] as List<dynamic>? ?? const []) {
      banned.add(id(json));
    }
    for (final json
        in raid['bannedPassiveItems'] as List<dynamic>? ?? const []) {
      bannedPassives.add(id(json));
    }
    for (final json
        in (raid['crateItems'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>()) {
      crateItems.add(
        RaidCrateItem(items.byId(id(json['itemID'])), json['weight'] as int),
      );
    }
    for (final json in raid['golbinPassives'] as List<dynamic>? ?? const []) {
      passiveIds.add(id(json));
    }
    for (final json in raid['startingWeapons'] as List<dynamic>? ?? const []) {
      startingWeapons.add(items.byId(id(json)));
    }
    if (raid['startingFood'] != null) {
      startingFood = items.byId(id(raid['startingFood']));
    }
    final ammo = raid['startingAmmo'] as Map<String, dynamic>?;
    if (ammo != null) {
      startingAmmo = ItemStack(
        items.byId(id(ammo['id'])),
        count: ammo['quantity'] as int,
      );
    }
    for (final json
        in (raid['startingRunes'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>()) {
      startingRunes.add(
        ItemStack(items.byId(id(json['id'])), count: json['quantity'] as int),
      );
    }
    for (final json
        in (raid['randomModifiers'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>()) {
      final choice = _modifierChoice(
        json['key'] as String,
        json['multiplier'] as num? ?? 1,
        modifiers,
      );
      if (choice != null) modifierChoices.add(choice);
    }
    final player = raid['playerModifiers'] as Map<String, dynamic>?;
    if (player != null) {
      playerModifiers.addAll(
        ModifierDataSet.fromJson(player, namespace: namespace).modifiers,
      );
    }
  }

  final pools = {
    for (final c in RaidItemCategory.values) c: [<Item>[], <Item>[], <Item>[]],
  };
  final exclusivePools = {
    for (final c in RaidItemCategory.values) c: [<Item>[], <Item>[], <Item>[]],
  };
  final specialAttackIds = <MelvorId>[];
  for (final item in items.all) {
    if (banned.contains(item.id)) continue;
    if (_excludedNamespaces.contains(item.id.namespace)) continue;
    final target = item.golbinRaidExclusive ? exclusivePools : pools;
    if (item.isEquippable && !item.canEquipInSlot(EquipmentSlot.summon1)) {
      final bracket = raidItemBracket(item);
      if (bracket == null) continue;
      for (final (:attackId, chance: _) in item.specialAttacks) {
        specialAttackIds.add(attackId);
      }
      final category = item.itemType == 'Weapon'
          ? RaidItemCategory.weapons
          : item.canEquipInSlot(EquipmentSlot.quiver)
          ? RaidItemCategory.ammo
          : RaidItemCategory.armour;
      target[category]![bracket].add(item);
      if (item.canEquipInSlot(EquipmentSlot.passive) &&
          !bannedPassives.contains(item.id)) {
        target[RaidItemCategory.passives]![0].add(item);
      }
    } else if (item.type == 'Rune') {
      target[RaidItemCategory.runes]![0].add(item);
    } else if (item.itemType == 'Food') {
      target[RaidItemCategory.food]![0].add(item);
    }
  }

  return GolbinRaidRegistry(
    startingWeapons: startingWeapons,
    startingFood: startingFood,
    startingAmmo: startingAmmo,
    startingRunes: startingRunes,
    crateItems: crateItems,
    golbinPassiveIds: passiveIds,
    modifierChoices: modifierChoices,
    playerModifiers: ModifierDataSet(playerModifiers),
    pools: pools,
    exclusivePools: exclusivePools,
    specialAttackIds: specialAttackIds,
  );
}

/// Resolves a random-modifier alias key (`decreasedMeleeEvasion`) to a
/// choice, as `Game.getModifierValuesFromData` does: a negative alias
/// flips the value's sign. Null when the key names no known modifier.
RaidModifierChoice? _modifierChoice(
  String key,
  num multiplier,
  ModifierMetadataRegistry modifiers,
) {
  final alias = modifiers.resolveAlias(key);
  final name = alias?.modifierId ?? key;
  final metadata = modifiers.byId(name);
  if (metadata == null) return null;
  final value = alias != null && alias.isNegative ? -multiplier : multiplier;
  return RaidModifierChoice(
    name: name,
    baseValue: value,
    isHarmful: metadata.isHarmful(value),
  );
}
