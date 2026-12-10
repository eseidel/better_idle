import 'dart:math';

import 'package:logic/src/data/combat.dart'
    show CombatZone, DungeonPetDrop, parseGameModeEntryRequirements;
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_rules.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/shop.dart' show ShopRequirement;
import 'package:logic/src/json.dart';
import 'package:logic/src/types/modifier.dart';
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
    this.realm = Realm.melvor,
    this.abyssalLevel = 0,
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
      realm: Realm.fromJsonField(json['realm'], namespace: namespace),
      abyssalLevel: json['abyssalLevel'] as int? ?? 0,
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

  /// The realm whose monsters this category's tasks ask for.
  final Realm realm;

  /// The abyssal Slayer level the category needs; 0 for a base-game one.
  final int abyssalLevel;

  /// Whether this is an Into the Abyss category, gated on and scaled by
  /// abyssal Slayer level and paying abyssal Slayer XP (slayer.js
  /// `SlayerTask.isAbyssal`).
  bool get isAbyssal => abyssalLevel > 0;
}

/// Who a slayer area's effect lands on.
enum AreaEffectTarget {
  player,
  enemy;

  static AreaEffectTarget fromJson(String json) => switch (json) {
    'Player' => player,
    'Enemy' => enemy,
    _ => throw ArgumentError('Unknown area effect target: $json'),
  };
}

/// A slayer area's effect: modifiers and an effect applicator given to the
/// player or to every enemy fought there.
///
/// Each modifier value and the applicator's chance are multiplied by the
/// effect's magnitude, less the player's `flatSlayerAreaEffectNegation`
/// (`BaseManager.addAreaEffect`, `Player.calculateAreaEffectValue`).
@immutable
class SlayerAreaEffect {
  const SlayerAreaEffect({
    required this.target,
    required this.magnitude,
    this.modifiers = const ModifierDataSet([]),
    this.applicator,
  });

  factory SlayerAreaEffect.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final applicator = json['applicator'] as Map<String, dynamic>?;
    return SlayerAreaEffect(
      target: AreaEffectTarget.fromJson(json['target'] as String),
      magnitude: json['magnitude'] as int,
      modifiers: ModifierDataSet.fromJson(
        json['modifiers'] as Map<String, dynamic>? ?? const {},
        namespace: namespace,
      ),
      applicator: applicator == null
          ? null
          : EffectApplicator.fromJson(applicator, namespace: namespace),
    );
  }

  final AreaEffectTarget target;

  /// The effect's strength before negation, e.g. 150 for "+150% Attack
  /// Interval".
  final int magnitude;

  /// Modifiers per point of magnitude.
  final ModifierDataSet modifiers;

  /// An effect the target tries to apply, its chance per point of magnitude.
  final EffectApplicator? applicator;

  /// Whether the effect does anything.
  bool get isEmpty => modifiers.modifiers.isEmpty && applicator == null;

  /// The magnitude, raised by [bonus], once the player's [negation] is
  /// taken off, never below 0 (`CombatManager.getAreaEffectMagnitude`).
  int magnitudeAfter(num negation, {int bonus = 0}) =>
      max(0, magnitude + bonus - negation.toInt());

  /// This effect at [magnitude] as a passive for the enemies in [area].
  ///
  /// Memoized per effect and magnitude, so every fight there sees the same
  /// passive object and monster stats cached by passive stay cached.
  CombatPassive enemyPassive(SlayerArea area, int magnitude) {
    final byMagnitude = _enemyPassives[this] ??= {};
    return byMagnitude[magnitude] ??= CombatPassive(
      id: area.id,
      name: area.name,
      description: area.areaEffectDescription,
      modifiers: modifiers.scaled(magnitude),
      applicators: [
        if (applicator case final applicator?) applicator.scaled(magnitude),
      ],
    );
  }

  static final _enemyPassives = Expando<Map<int, CombatPassive>>(
    'SlayerAreaEffect.enemyPassive',
  );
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
    this.gameModeEntryRequirements = const {},
    this.media,
    this.areaEffect,
    this.areaEffectDescription,
    this.pet,
    this.rules = ZoneCombatRules.none,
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
      areaEffect = SlayerAreaEffect.fromJson(
        areaEffectJson,
        namespace: namespace,
      );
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
      gameModeEntryRequirements: parseGameModeEntryRequirements(
        json,
        namespace: namespace,
      ),
      media: json['media'] as String?,
      areaEffect: areaEffect,
      areaEffectDescription: json['areaEffectDescription'] as String?,
      pet: DungeonPetDrop.maybeFromJson(json['pet'], namespace: namespace),
      rules: ZoneCombatRules.fromJson(json, namespace: namespace),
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
  final Map<MelvorId, List<ShopRequirement>> gameModeEntryRequirements;
  @override
  final String? media;
  final SlayerAreaEffect? areaEffect;
  final String? areaEffectDescription;

  /// The pet each kill here has a chance at (Peri, Otto).
  final DungeonPetDrop? pet;

  @override
  final ZoneCombatRules rules;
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
