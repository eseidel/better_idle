import 'package:logic/src/data/combat.dart' show CombatZone;
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart' show ShopRequirement;
import 'package:logic/src/json.dart';
import 'package:meta/meta.dart';

/// Monster selection criteria for a slayer task category.
@immutable
sealed class MonsterSelection {
  const MonsterSelection();

  factory MonsterSelection.fromJson(Map<String, dynamic> json) {
    final type = json['type'] as String;
    return switch (type) {
      'CombatLevel' => CombatLevelSelection.fromJson(json),
      'Abyss' => AbyssSelection(MelvorId.fromJson(json['areaID'] as String)),
      _ => throw ArgumentError('Unknown monster selection type: $type'),
    };
  }
}

/// Selects monsters based on their combat level range.
@immutable
class CombatLevelSelection extends MonsterSelection {
  const CombatLevelSelection({required this.minLevel, this.maxLevel});

  factory CombatLevelSelection.fromJson(Map<String, dynamic> json) {
    return CombatLevelSelection(
      minLevel: json['minLevel'] as int,
      maxLevel: json['maxLevel'] as int?,
    );
  }

  final int minLevel;

  /// The highest eligible combat level, or null for no upper bound.
  final int? maxLevel;

  /// Whether a monster of [combatLevel] falls in this range.
  bool contains(int combatLevel) =>
      combatLevel >= minLevel && (maxLevel == null || combatLevel <= maxLevel!);
}

/// Selects monsters from an Into the Abyss depth's monster list.
// TODO(eseidel): Roll abyssal slayer tasks with the Abyss depths (#296).
@immutable
class AbyssSelection extends MonsterSelection {
  const AbyssSelection(this.areaId);

  /// The abyss depth whose monsters are eligible.
  final MelvorId areaId;
}

/// A currency reward as a percentage of monster HP.
@immutable
class CurrencyReward {
  const CurrencyReward({required this.currency, required this.percent});

  factory CurrencyReward.fromJson(Map<String, dynamic> json) {
    final currencyId = MelvorId.fromJson(json['id'] as String);
    final currency = Currency.fromId(currencyId);
    return CurrencyReward(currency: currency, percent: json['percent'] as int);
  }

  final Currency currency;
  final int percent;
}

/// A slayer task category (tier) like Easy, Normal, Hard, Elite, Master.
@immutable
class SlayerTaskCategory {
  const SlayerTaskCategory({
    required this.id,
    required this.name,
    required this.level,
    required this.rollCost,
    required this.extensionCost,
    required this.extensionMultiplier,
    required this.currencyRewards,
    required this.monsterSelection,
    required this.baseTaskLength,
    this.previousCategoryId,
  });

  factory SlayerTaskCategory.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final rewards =
        maybeList(json['currencyRewards'], CurrencyReward.fromJson) ?? [];

    final selectionJson = json['monsterSelection'] as Map<String, dynamic>;

    final previousCategory = json['previousCategory'] as String?;

    return SlayerTaskCategory(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      level: json['level'] as int,
      rollCost: CurrencyCosts.fromJson(json['rollCost'] as List<dynamic>?),
      extensionCost: CurrencyCosts.fromJson(
        json['extensionCost'] as List<dynamic>?,
      ),
      extensionMultiplier: json['extensionMultiplier'] as int,
      currencyRewards: rewards,
      monsterSelection: MonsterSelection.fromJson(selectionJson),
      baseTaskLength: json['baseTaskLength'] as int,
      previousCategoryId: previousCategory != null
          ? MelvorId.fromJson(previousCategory)
          : null,
    );
  }

  final MelvorId id;
  final String name;
  final int level;
  final CurrencyCosts rollCost;
  final CurrencyCosts extensionCost;
  final int extensionMultiplier;
  final List<CurrencyReward> currencyRewards;
  final MonsterSelection monsterSelection;
  final int baseTaskLength;
  final MelvorId? previousCategoryId;
}

/// An area effect applied to players in a slayer area.
@immutable
class SlayerAreaEffect {
  const SlayerAreaEffect({
    required this.target,
    required this.modifiers,
    required this.magnitude,
  });

  factory SlayerAreaEffect.fromJson(Map<String, dynamic> json) {
    final modifiers = <String, int>{};
    final modifiersJson = json['modifiers'] as Map<String, dynamic>? ?? {};
    for (final entry in modifiersJson.entries) {
      // Expansion areas scope some modifiers to an effect group or damage
      // type (a list of {..., value}); those need scoped area effects.
      // TODO(eseidel): Support scoped slayer area modifiers (#294).
      final value = entry.value;
      if (value is int) modifiers[entry.key] = value;
    }

    return SlayerAreaEffect(
      target: json['target'] as String,
      modifiers: modifiers,
      magnitude: json['magnitude'] as int,
    );
  }

  final String target;
  final Map<String, int> modifiers;
  final int magnitude;
}

/// A slayer area containing monsters that require slayer level/items.
@immutable
class SlayerArea implements CombatZone {
  const SlayerArea({
    required this.id,
    required this.name,
    required this.monsterIds,
    required this.difficulty,
    required this.entryRequirements,
    this.media,
    this.areaEffect,
    this.areaEffectDescription,
  });

  factory SlayerArea.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final monsterIds = (json['monsterIDs'] as List<dynamic>)
        .map(
          (id) => MelvorId.fromJsonWithNamespace(
            id as String,
            defaultNamespace: namespace,
          ),
        )
        .toList();

    final difficultyRaw = json['difficulty'] as List<dynamic>? ?? [];
    final difficulty = difficultyRaw.map((e) => e as int).toList();

    final requirements = ShopRequirement.parseEntryRequirements(
      json['entryRequirements'] as List<dynamic>?,
      namespace: namespace,
    );

    SlayerAreaEffect? areaEffect;
    final areaEffectJson = json['areaEffect'] as Map<String, dynamic>?;
    if (areaEffectJson != null) {
      areaEffect = SlayerAreaEffect.fromJson(areaEffectJson);
    }

    return SlayerArea(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      monsterIds: monsterIds,
      difficulty: difficulty,
      entryRequirements: requirements,
      media: json['media'] as String?,
      areaEffect: areaEffect,
      areaEffectDescription: json['areaEffectDescription'] as String?,
    );
  }

  @override
  final MelvorId id;
  @override
  final String name;
  @override
  final List<MelvorId> monsterIds;
  final List<int> difficulty;
  @override
  final List<ShopRequirement> entryRequirements;
  @override
  final String? media;
  final SlayerAreaEffect? areaEffect;
  final String? areaEffectDescription;
}

/// Registry for slayer task categories.
@immutable
class SlayerTaskCategoryRegistry {
  SlayerTaskCategoryRegistry(List<SlayerTaskCategory> categories)
    : _categories = categories {
    _byId = {for (final cat in _categories) cat.id: cat};
  }

  final List<SlayerTaskCategory> _categories;
  late final Map<MelvorId, SlayerTaskCategory> _byId;

  /// Returns all task categories.
  List<SlayerTaskCategory> get all => _categories;

  /// The category with [id], or null if there is none.
  SlayerTaskCategory? maybeById(MelvorId id) => _byId[id];

  /// Returns a category by ID, or throws if not found.
  SlayerTaskCategory byId(MelvorId id) {
    final category = _byId[id];
    if (category == null) {
      throw StateError('Slayer task category not found: $id');
    }
    return category;
  }
}

/// Registry for slayer areas.
@immutable
class SlayerAreaRegistry {
  SlayerAreaRegistry(List<SlayerArea> areas) : _areas = areas {
    _byId = {for (final area in _areas) area.id: area};
  }

  final List<SlayerArea> _areas;
  late final Map<MelvorId, SlayerArea> _byId;

  /// Returns all slayer areas.
  List<SlayerArea> get all => _areas;

  /// Returns an area by ID.
  SlayerArea? byId(MelvorId id) => _byId[id];
}

/// Combined registry for all slayer-related data.
@immutable
class SlayerRegistry {
  const SlayerRegistry({required this.taskCategories, required this.areas});

  final SlayerTaskCategoryRegistry taskCategories;
  final SlayerAreaRegistry areas;

  /// Returns a task category by ID, or throws if not found.
  SlayerTaskCategory categoryById(MelvorId id) => taskCategories.byId(id);
}
