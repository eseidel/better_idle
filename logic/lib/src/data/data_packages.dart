import 'package:logic/src/data/actions.dart' show Skill;
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:meta/meta.dart';

/// Turns Melvor data packages into the flat list of data files `MelvorData`
/// parses, the way `Game.registerDataPackage` in game.js does.
///
/// [packages] must be in registration order: base packages first, then
/// expansions in `Expansion` order. For each package this:
///
/// - keeps its `data`;
/// - adds each `dependentData` block whose namespace is one of [packages]',
///   registered under the depending package's namespace, as Melvor does;
/// - applies its `modifications` (and those of the dependent data) to the
///   objects earlier packages defined. The base game patches itself this way
///   too: melvorFull adds Ash to the Firemaking skillcape and locks the
///   Passive slot behind Into the Mist;
/// - drops content this game cannot represent yet, see
///   [withoutUnsupportedContent].
///
/// The first package also gets Normal damage, which Melvor registers in
/// code under the base namespace (`Game.normalDamage`), so that Into the
/// Abyss can modify it like any other damage type.
///
/// Modifications edit the parsed JSON of earlier packages in place, so the
/// caller must hand over freshly decoded maps it does not share.
List<Map<String, dynamic>> resolveDataPackages(
  List<Map<String, dynamic>> packages,
) {
  final namespaces = {for (final p in packages) p['namespace'] as String};
  final resolved = <Map<String, dynamic>>[];

  for (final (index, package) in packages.indexed) {
    final namespace = package['namespace'] as String;
    resolved.add(index == 0 ? _withNormalDamage(package) : package);

    final dependents = package['dependentData'] as List<dynamic>? ?? const [];
    for (final dependent in dependents.cast<Map<String, dynamic>>()) {
      if (!namespaces.contains(dependent['namespace'])) continue;
      final data = dependent['data'] as Map<String, dynamic>?;
      if (data != null) resolved.add({'namespace': namespace, 'data': data});
      final modifications = dependent['modifications'] as Map<String, dynamic>?;
      if (modifications != null) {
        applyDataModifications(resolved, modifications);
      }
    }

    final modifications = package['modifications'] as Map<String, dynamic>?;
    if (modifications != null) {
      applyDataModifications(resolved, modifications);
    }
  }
  return resolved.map(withoutUnsupportedContent).toList();
}

/// [package] with Normal damage ahead of any damage types it defines.
Map<String, dynamic> _withNormalDamage(Map<String, dynamic> package) {
  final data = package['data'] as Map<String, dynamic>? ?? const {};
  return {
    ...package,
    'data': {
      ...data,
      'damageTypes': [
        {...DamageTypeDefinition.normalJson, 'immuneTo': <dynamic>[]},
        ...?data['damageTypes'] as List<dynamic>?,
      ],
    },
  };
}

/// Data lists whose entries name a realm and only make sense inside it.
/// Items and monsters are kept: they exist regardless of where they are
/// found, and the bank must be able to hold them. Combat areas, slayer
/// areas and strongholds load in every realm and carry it.
const _realmScopedLists = {'slayerTaskCategories'};

/// Returns [file] without the expansion content no system here implements:
///
/// - skill data for skills missing from [Skill] (Into the Abyss's
///   Harvesting and Corruption), since nothing could train them;
/// - slayer task categories in a realm other than Melvor (Into the
///   Abyss's abyssal tasks).
///
/// A skill's abyssal objects are kept: each skill's parser drops them until
/// it reads their realm and abyssal level (`SkillDataEntry.melvorRealmOnly`).
///
/// Base-game files pass through unchanged.
// TODO(eseidel): Load these as the new skills, abyssal levels and realms
// land (#296).
Map<String, dynamic> withoutUnsupportedContent(Map<String, dynamic> file) {
  final data = file['data'] as Map<String, dynamic>?;
  if (data == null) return file;

  final filtered = <String, dynamic>{...data};
  for (final key in _realmScopedLists) {
    final list = data[key] as List<dynamic>?;
    if (list != null) filtered[key] = list.where(Realm.isMelvorJson).toList();
  }

  final skillData = data['skillData'] as List<dynamic>?;
  if (skillData != null) {
    filtered['skillData'] = [
      for (final skill in skillData.cast<Map<String, dynamic>>())
        if (Skill.maybeFromId(MelvorId(skill['skillID'] as String)) != null)
          skill,
    ];
  }
  return {...file, 'data': filtered};
}

/// Applies one package's `modifications` block to [dataFiles], the files
/// registered before it. Mirrors `Game.applyDataModifications` in game.js for
/// the kinds of object this codebase models.
///
/// Kinds not applied yet, because nothing here models them: `modifiers`
/// (aliases and scoped descriptions), `pages` and
/// `skillLevelCapIncreases`.
///
/// `shopUpgradeChains` needs no patch: it only moves a chain's root to the
/// expansion's top tier, and `ShopRegistry` walks its chains from the
/// purchase requirements, which already lead there.
// TODO(eseidel): Apply the remaining kinds as their systems land
// (#294, #295, #296).
void applyDataModifications(
  List<Map<String, dynamic>> dataFiles,
  Map<String, dynamic> modifications,
) {
  final skillData = modifications['skillData'] as List<dynamic>? ?? const [];
  for (final entry in skillData.cast<Map<String, dynamic>>()) {
    final skillId = entry['skillID'] as String;
    final data = entry['data'] as Map<String, dynamic>;
    for (final MapEntry(key: listKey, value: patches) in data.entries) {
      for (final patch in (patches as List<dynamic>)) {
        final patchMap = patch as Map<String, dynamic>;
        final target = _findSkillObject(
          dataFiles,
          skillId: skillId,
          listKey: listKey,
          id: patchMap['id'] as String,
        );
        _patchObject(target, patchMap);
      }
    }
  }

  // FletchingRecipe.applyDataModification appends alternative costs.
  final fletching = modifications['fletchingRecipes'] as List<dynamic>?;
  for (final patch in (fletching ?? const []).cast<Map<String, dynamic>>()) {
    final recipe = _findSkillObject(
      dataFiles,
      skillId: 'melvorD:Fletching',
      listKey: 'recipes',
      id: patch['id'] as String,
    );
    final costs = (recipe['alternativeCosts'] as List<dynamic>?) ?? [];
    recipe['alternativeCosts'] = [
      ...costs,
      ...patch['alternativeCosts'] as List<dynamic>,
    ];
  }

  // CookingCategory.applyDataModification unshifts each upgrade in turn, so
  // the list stays ordered from the best upgrade to the worst.
  final cooking = modifications['cookingCategories'] as List<dynamic>?;
  for (final patch in (cooking ?? const []).cast<Map<String, dynamic>>()) {
    final category = _findSkillObject(
      dataFiles,
      skillId: 'melvorD:Cooking',
      listKey: 'categories',
      id: patch['id'] as String,
    );
    final upgrades = (category['shopUpgradeIDs'] as List<dynamic>?) ?? [];
    final added = patch['shopUpgradeIDs'] as List<dynamic>;
    category['shopUpgradeIDs'] = [...added.reversed, ...upgrades];
  }

  // Item, Pet, EquipmentSlot and DamageType.applyDataModification edit
  // fields in place: modifier maps merge, `consumesOn`, `requirements` and
  // `immuneTo` lists grow or shrink.
  for (final listKey in const [
    'items',
    'pets',
    'equipmentSlots',
    'damageTypes',
    // Into the Abyss gives Adventure its abyssalLevelCapCost
    // (Gamemode.applyDataModification).
    'gamemodes',
  ]) {
    final patches = modifications[listKey] as List<dynamic>? ?? const [];
    for (final patch in patches.cast<Map<String, dynamic>>()) {
      final target = _findDataObject(
        dataFiles,
        listKey: listKey,
        id: patch['id'] as String,
      );
      _patchObject(target, patch);
    }
  }

  // ShopPurchase.applyDataModification records per-gamemode overrides. They
  // are kept as lists of `{gamemodeID, ...}` entries, a later entry for a
  // gamemode winning, under keys that don't collide with the purchase's own
  // `purchaseRequirements` and `cost`.
  const shopOverrideKeys = {
    'buyLimitOverrides': 'buyLimitOverrides',
    'purchaseRequirements': 'gamemodePurchaseRequirements',
    'cost': 'gamemodeCosts',
  };
  final shop = modifications['shopPurchases'] as List<dynamic>?;
  for (final patch in (shop ?? const []).cast<Map<String, dynamic>>()) {
    final purchase = _findDataObject(
      dataFiles,
      listKey: 'shopPurchases',
      id: patch['id'] as String,
    );
    for (final MapEntry(:key, :value) in patch.entries) {
      if (key == 'id') continue;
      final field = shopOverrideKeys[key];
      if (field == null) throw StateError('Unknown shopPurchases patch: $key');
      final existing = purchase[field] as List<dynamic>? ?? const [];
      purchase[field] = [...existing, ...value as List<dynamic>];
    }
  }

  // CombatArea and Dungeon.applyDataModification record per-gamemode entry
  // requirements and dungeon rewards (Ancient Relics chains its dungeons
  // and adds rewards to them).
  for (final listKey in const [
    'combatAreas',
    'slayerAreas',
    'dungeons',
    'strongholds',
  ]) {
    final patches = modifications[listKey] as List<dynamic>? ?? const [];
    for (final patch in patches.cast<Map<String, dynamic>>()) {
      final area = _findDataObject(
        dataFiles,
        listKey: listKey,
        id: patch['id'] as String,
      );
      for (final MapEntry(:key, :value) in patch.entries) {
        switch (key) {
          case 'id':
            continue;
          case 'gamemodeEntryRequirements':
            _patchGameModeEntryRequirements(
              area,
              value as Map<String, dynamic>,
            );
          case 'gamemodeRewardItemIDs':
            final added = (value as Map<String, dynamic>)['add'];
            area['gamemodeRewardItemIDs'] = [
              ...?area['gamemodeRewardItemIDs'] as List<dynamic>?,
              ...?added as List<dynamic>?,
            ];
          default:
            throw StateError('Unknown $listKey patch: $key');
        }
      }
    }
  }

  // CombatAreaCategory.applyDataModification removes areas, then inserts
  // each added run of ids at its anchor.
  final categories = modifications['combatAreaCategories'] as List<dynamic>?;
  for (final patch in (categories ?? const []).cast<Map<String, dynamic>>()) {
    final category = _findDataObject(
      dataFiles,
      listKey: 'combatAreaCategories',
      id: patch['id'] as String,
    );
    final areasPatch = patch['areas'] as Map<String, dynamic>;
    category['areas'] = insertOrderedIds(
      (category['areas'] as List<dynamic>).cast<String>(),
      remove: (areasPatch['remove'] as List<dynamic>? ?? const [])
          .cast<String>(),
      insertions: (areasPatch['add'] as List<dynamic>? ?? const [])
          .cast<Map<String, dynamic>>(),
    );
  }
}

/// Returns [ids] without [remove], then with each of [insertions] applied in
/// turn, the way `NamespacedArray.registerData` in namespaceRegistry.js
/// inserts: `{insertAt: Start | End | Before | After, ids, beforeID,
/// afterID}`.
@visibleForTesting
List<String> insertOrderedIds(
  List<String> ids, {
  List<String> remove = const [],
  List<Map<String, dynamic>> insertions = const [],
}) {
  final result = ids.where((id) => !remove.contains(id)).toList();
  for (final insertion in insertions) {
    final added = (insertion['ids'] as List<dynamic>).cast<String>();
    int anchorIndex(String key) {
      final anchor = insertion[key] as String;
      final index = result.indexOf(anchor);
      if (index == -1) {
        throw StateError('Cannot insert relative to missing id $anchor');
      }
      return index;
    }

    final index = switch (insertion['insertAt']) {
      'Start' => 0,
      'End' => result.length,
      'Before' => anchorIndex('beforeID'),
      'After' => anchorIndex('afterID') + 1,
      final other => throw StateError('Unknown insertAt: $other'),
    };
    result.insertAll(index, added);
  }
  return result;
}

/// Finds the object with namespaced [id] in the top-level [listKey] data list
/// across [dataFiles].
Map<String, dynamic> _findDataObject(
  List<Map<String, dynamic>> dataFiles, {
  required String listKey,
  required String id,
}) {
  final targetId = MelvorId(id);
  for (final file in dataFiles) {
    final namespace = file['namespace'] as String;
    final data = file['data'] as Map<String, dynamic>?;
    final objects = data?[listKey] as List<dynamic>? ?? const [];
    for (final object in objects.cast<Map<String, dynamic>>()) {
      final objectId = MelvorId.fromJsonWithNamespace(
        object['id'] as String,
        defaultNamespace: namespace,
      );
      if (objectId == targetId) return object;
    }
  }
  throw StateError('Cannot modify unregistered $listKey: $id');
}

/// The key under which [applyDataModifications] stores each game mode's
/// full entry requirements for an area: a list of `{gamemodeID,
/// requirements}` that replace the area's `entryRequirements` in that mode.
const gameModeEntryRequirementsKey = 'resolvedGamemodeEntryRequirements';

/// Applies one `gamemodeEntryRequirements` patch to [area]
/// (`CombatArea.applyDataModification`): the mode's requirements so far,
/// else the area's own, without those of the `remove` types and with the
/// `add` ones.
void _patchGameModeEntryRequirements(
  Map<String, dynamic> area,
  Map<String, dynamic> patch,
) {
  final modeId = patch['gamemodeID'] as String;
  final resolved = [
    ...?area[gameModeEntryRequirementsKey] as List<dynamic>?,
  ].cast<Map<String, dynamic>>();
  final existing = resolved.where((e) => e['gamemodeID'] == modeId);
  final current = existing.isEmpty
      ? [...?area['entryRequirements'] as List<dynamic>?]
      : existing.first['requirements'] as List<dynamic>;
  final removed = {...?patch['remove'] as List<dynamic>?};
  area[gameModeEntryRequirementsKey] = [
    for (final entry in resolved)
      if (entry['gamemodeID'] != modeId) entry,
    {
      'gamemodeID': modeId,
      'requirements': [
        for (final req in current.cast<Map<String, dynamic>>())
          if (!removed.contains(req['type'])) req,
        ...?patch['add'] as List<dynamic>?,
      ],
    },
  ];
}

/// Finds the object with namespaced [id] in the [listKey] list of
/// [skillId]'s data across [dataFiles].
Map<String, dynamic> _findSkillObject(
  List<Map<String, dynamic>> dataFiles, {
  required String skillId,
  required String listKey,
  required String id,
}) {
  final targetId = MelvorId(id);
  for (final file in dataFiles) {
    final namespace = file['namespace'] as String;
    final data = file['data'] as Map<String, dynamic>?;
    final skills = data?['skillData'] as List<dynamic>? ?? const [];
    for (final skill in skills.cast<Map<String, dynamic>>()) {
      if (skill['skillID'] != skillId) continue;
      final skillContent = skill['data'] as Map<String, dynamic>;
      final objects = skillContent[listKey] as List<dynamic>? ?? const [];
      for (final object in objects.cast<Map<String, dynamic>>()) {
        final objectId = MelvorId.fromJsonWithNamespace(
          object['id'] as String,
          defaultNamespace: namespace,
        );
        if (objectId == targetId) return object;
      }
    }
  }
  throw StateError('Cannot modify unregistered $skillId $listKey: $id');
}

/// Applies a modification [patch] to [target]: `{add, remove}` fields edit
/// the existing list or modifier map, anything else replaces the field.
void _patchObject(Map<String, dynamic> target, Map<String, dynamic> patch) {
  for (final MapEntry(:key, :value) in patch.entries) {
    if (key == 'id') continue;
    if (value is Map<String, dynamic> &&
        (value.containsKey('add') || value.containsKey('remove'))) {
      target[key] = _patchCollection(target[key], value, field: key);
    } else {
      target[key] = value;
    }
  }
}

Object _patchCollection(
  Object? existing,
  Map<String, dynamic> patch, {
  required String field,
}) {
  final add = patch['add'];
  final remove = patch['remove'] as List<dynamic>? ?? const [];
  if (existing is List || (existing == null && add is! Map)) {
    // A list of ids or of typed entries (requirements, consumesOn): drop the
    // removed ids or types, append the added entries.
    bool removed(Object? entry) =>
        remove.contains(entry) ||
        (entry is Map<String, dynamic> && remove.contains(entry['type']));
    return [
      ...?(existing as List<dynamic>?)?.where((e) => !removed(e)),
      ...?add as List<dynamic>?,
    ];
  }
  if (existing == null || existing is Map<String, dynamic>) {
    // A modifier map: remove whole keys, then merge added values.
    final result = {...?existing as Map<String, dynamic>?}
      ..removeWhere((k, _) => remove.contains(k));
    final added = add as Map<String, dynamic>? ?? const {};
    for (final MapEntry(:key, :value) in added.entries) {
      final current = result[key];
      result[key] = current is List && value is List
          ? [...current, ...value]
          : value;
    }
    return result;
  }
  throw StateError('Cannot patch $field of type ${existing.runtimeType}');
}
