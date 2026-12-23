import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart'
    show EffectApplicator;
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/registries.dart' show compareByIndex;
import 'package:logic/src/data/shop.dart' show ShopRequirement;
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/time_away.dart';
import 'package:meta/meta.dart';

export 'package:logic/src/data/display_order.dart';

/// Costs and provides for a building in a specific biome.
@immutable
class BuildingBiomeData {
  const BuildingBiomeData({
    required this.biomeId,
    required this.costs,
    required this.population,
    required this.happiness,
    required this.education,
    required this.storage,
    required this.production,
    this.worship = 0,
    this.fortification = 0,
    this.soulStorage = 0,
  });

  factory BuildingBiomeData.fromJson(
    Map<String, dynamic> costJson,
    Map<String, dynamic> providesJson, {
    required String namespace,
  }) {
    final biomeId = MelvorId.fromJsonWithNamespace(
      costJson['biomeID'] as String,
      defaultNamespace: namespace,
    );

    // Parse costs
    final costsJson = costJson['cost'] as List<dynamic>? ?? [];
    final costs = <MelvorId, int>{};
    for (final cost in costsJson) {
      final costMap = cost as Map<String, dynamic>;
      final resourceId = MelvorId.fromJsonWithNamespace(
        costMap['id'] as String,
        defaultNamespace: namespace,
      );
      final quantity = (costMap['quantity'] as num).toInt();
      costs[resourceId] = quantity;
    }

    // Parse provides
    final resourcesJson = providesJson['resources'] as List<dynamic>? ?? [];
    final production = <MelvorId, double>{};
    for (final resource in resourcesJson) {
      final resourceMap = resource as Map<String, dynamic>;
      final resourceId = MelvorId.fromJsonWithNamespace(
        resourceMap['id'] as String,
        defaultNamespace: namespace,
      );
      final quantity = (resourceMap['quantity'] as num).toDouble();
      production[resourceId] = quantity;
    }

    return BuildingBiomeData(
      biomeId: biomeId,
      costs: costs,
      population: providesJson['population'] as int? ?? 0,
      happiness: (providesJson['happiness'] as num?)?.toDouble() ?? 0,
      education: (providesJson['education'] as num?)?.toDouble() ?? 0,
      storage: providesJson['storage'] as int? ?? 0,
      production: production,
      worship: (providesJson['worship'] as num?)?.toDouble() ?? 0,
      fortification: (providesJson['fortification'] as num?)?.toDouble() ?? 0,
      soulStorage: providesJson['soulStorage'] as int? ?? 0,
    );
  }

  final MelvorId biomeId;

  /// Resource costs (resourceId -> amount). Includes GP.
  final Map<MelvorId, int> costs;

  /// Population provided by this building in this biome.
  final int population;

  /// Happiness provided by this building in this biome.
  final double happiness;

  /// Education provided by this building in this biome.
  final double education;

  /// Storage provided by this building in this biome.
  final int storage;

  /// Worship provided by this building in this biome (Statues, Chapel).
  final double worship;

  /// Fortification, in percent, provided by this building in this biome
  /// (Into the Abyss walls and altars).
  final double fortification;

  /// Soul storage provided by this building in this biome, which holds the
  /// abyssal resources.
  final int soulStorage;

  /// Resources produced per town update (resourceId -> amount per tick).
  final Map<MelvorId, double> production;
}

/// A Township building definition.
@immutable
class TownshipBuilding {
  const TownshipBuilding({
    required this.id,
    required this.name,
    required this.tier,
    required this.biomeData,
    required this.validBiomes,
    this.media,
    this.maxUpgrades = 0,
    this.upgradesFrom,
    this.canDegrade = true,
    this.modifiers = const ModifierDataSet([]),
    this.conditionalModifiers = const [],
    this.realm = Realm.melvor,
    this.abyssalTier = 0,
    this.requirements = const [],
  });

  factory TownshipBuilding.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final id = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );

    // Parse biome list
    final biomesJson = json['biomes'] as List<dynamic>? ?? [];
    final validBiomes = <MelvorId>{};
    for (final biome in biomesJson) {
      validBiomes.add(
        MelvorId.fromJsonWithNamespace(
          biome as String,
          defaultNamespace: namespace,
        ),
      );
    }

    // Parse costs and provides (paired by biomeID)
    final costsJson = json['cost'] as List<dynamic>? ?? [];
    final providesJson = json['provides'] as List<dynamic>? ?? [];

    // Build a map of biomeID -> provides data
    final providesMap = <String, Map<String, dynamic>>{};
    for (final provides in providesJson) {
      final providesData = provides as Map<String, dynamic>;
      final biomeId = providesData['biomeID'] as String;
      providesMap[biomeId] = providesData;
    }

    // Parse biome data
    final biomeData = <MelvorId, BuildingBiomeData>{};
    for (final cost in costsJson) {
      final costMap = cost as Map<String, dynamic>;
      final biomeIdStr = costMap['biomeID'] as String;
      final providesData = providesMap[biomeIdStr] ?? {};

      final data = BuildingBiomeData.fromJson(
        costMap,
        providesData,
        namespace: namespace,
      );
      biomeData[data.biomeId] = data;
    }

    // Parse media path, stripping query params (e.g., "?2").
    final media = (json['media'] as String?)?.split('?').first;

    return TownshipBuilding(
      id: id,
      name: json['name'] as String,
      tier: json['tier'] as int? ?? 1,
      biomeData: biomeData,
      validBiomes: validBiomes,
      media: media,
      maxUpgrades: json['maxUpgrades'] as int? ?? 0,
      upgradesFrom: json['upgradesFrom'] != null
          ? MelvorId.fromJsonWithNamespace(
              json['upgradesFrom'] as String,
              defaultNamespace: namespace,
            )
          : null,
      canDegrade: json['canDegrade'] as bool? ?? true,
      modifiers: ModifierDataSet.fromJson(
        json['modifiers'] as Map<String, dynamic>? ?? const {},
        namespace: namespace,
      ),
      conditionalModifiers: [
        for (final conditional
            in (json['conditionalModifiers'] as List<dynamic>? ?? const [])
                .cast<Map<String, dynamic>>())
          ConditionalModifier.fromJson(conditional, namespace: namespace),
      ],
      realm: Realm.fromJsonField(json['realm'], namespace: namespace),
      abyssalTier: json['abyssalTier'] as int? ?? 0,
      requirements: ShopRequirement.parseEntryRequirements(
        json['requirements'] as List<dynamic>?,
        namespace: namespace,
      ),
    );
  }

  final MelvorId id;
  final String name;

  /// Building tier (1-7); building needs the tier's
  /// [TownshipTierRequirement].
  final int tier;

  /// Biome-specific costs and provides.
  final Map<MelvorId, BuildingBiomeData> biomeData;

  /// Biomes where this building can be built.
  final Set<MelvorId> validBiomes;

  /// The asset path for this building's icon.
  final String? media;

  /// Maximum number of this building that can be built.
  final int maxUpgrades;

  /// The building this upgrades from, if any.
  final MelvorId? upgradesFrom;

  /// Whether this building degrades over time.
  final bool canDegrade;

  /// Modifiers the town gets from having this building, such as the Town
  /// Hall's `townshipTaxPerCitizen`. See [TownshipBuilding.modifierScale].
  final ModifierDataSet modifiers;

  /// Modifiers the player gets from having this building while their
  /// condition holds, such as the Abyssal Combat Lab's damage bonus with
  /// abyssal attacks. Unlike [modifiers] these reach beyond Township, so
  /// they join the player's modifier table, scaled like [modifiers].
  final List<ConditionalModifier> conditionalModifiers;

  /// The realm the building belongs to; Into the Abyss's are abyssal.
  final Realm realm;

  /// Abyssal tier (0 for none), needing that
  /// [TownshipAbyssalTierRequirement].
  final int abyssalTier;

  /// Other requirements to build it, such as completing a dungeon.
  final List<ShopRequirement> requirements;

  /// How many times [modifiers] apply when [built] copies of this building
  /// stand at the given efficiencies (percent), one entry per biome.
  ///
  /// A negative modifier applies once per copy. A positive one is scaled by
  /// efficiency, but each biome with the building counts at least once.
  /// See `setBuildingProvidedStatsMultiplier` in Melvor's township.js.
  static ({double positive, double negative}) modifierScale(
    Iterable<({int count, double efficiency})> built,
  ) {
    var positive = 0.0;
    var negative = 0.0;
    for (final (:count, :efficiency) in built) {
      if (count <= 0) continue;
      negative += count;
      positive += max(1, count * efficiency / 100);
    }
    return (positive: positive, negative: negative);
  }

  /// Returns true if this building can be built in the given biome.
  bool canBuildInBiome(MelvorId biomeId) => validBiomes.contains(biomeId);

  /// Returns the biome data for the given biome, or null if not found.
  BuildingBiomeData? dataForBiome(MelvorId biomeId) => biomeData[biomeId];
}

/// A Township biome definition.
@immutable
class TownshipBiome {
  const TownshipBiome({
    required this.id,
    required this.name,
    required this.tier,
    this.realm = Realm.melvor,
    this.abyssalTier = 0,
    this.requirements = const [],
  });

  factory TownshipBiome.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return TownshipBiome(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      tier: json['tier'] as int? ?? 1,
      realm: Realm.fromJsonField(json['realm'], namespace: namespace),
      abyssalTier: json['abyssalTier'] as int? ?? 0,
      requirements: ShopRequirement.parseEntryRequirements(
        json['requirements'] as List<dynamic>?,
        namespace: namespace,
      ),
    );
  }

  final MelvorId id;
  final String name;

  /// Biome tier; unlocks with the tier's [TownshipTierRequirement].
  final int tier;

  /// The realm the biome belongs to; Into the Abyss's are abyssal.
  final Realm realm;

  /// Abyssal tier (0 for none), needing that
  /// [TownshipAbyssalTierRequirement].
  final int abyssalTier;

  /// Other requirements to build here, such as completing a dungeon.
  final List<ShopRequirement> requirements;
}

/// The abyssal Township level and fortification an abyssal tier needs
/// (Melvor: `Township.abyssalTierRequirements`, checked by
/// `checkAbyssalTierReqs`).
@immutable
class TownshipAbyssalTierRequirement {
  const TownshipAbyssalTierRequirement({
    required this.abyssalLevel,
    required this.fortification,
  });

  /// Abyssal Township level needed.
  final int abyssalLevel;

  /// Current fortification (fortification scaled by health), in percent.
  final double fortification;

  /// Each abyssal tier's requirement.
  static const Map<int, TownshipAbyssalTierRequirement> byTier = {
    1: TownshipAbyssalTierRequirement(abyssalLevel: 1, fortification: 0),
    2: TownshipAbyssalTierRequirement(abyssalLevel: 10, fortification: 0),
    3: TownshipAbyssalTierRequirement(abyssalLevel: 20, fortification: 2.5),
    4: TownshipAbyssalTierRequirement(abyssalLevel: 30, fortification: 7.5),
    5: TownshipAbyssalTierRequirement(abyssalLevel: 40, fortification: 30),
    6: TownshipAbyssalTierRequirement(abyssalLevel: 50, fortification: 70),
    7: TownshipAbyssalTierRequirement(abyssalLevel: 60, fortification: 120),
  };

  /// The requirement of abyssal [tier], or null for tier 0 (none); throws
  /// [ArgumentError] for a tier Melvor doesn't define.
  static TownshipAbyssalTierRequirement? of(int tier) => tier <= 0
      ? null
      : byTier[tier] ??
            (throw ArgumentError.value(tier, 'tier', 'Unknown abyssal tier'));
}

/// The Township level and population a building or biome tier needs
/// (Melvor: `Township.populationForTier`, checked by `checkTierReqs`).
@immutable
class TownshipTierRequirement {
  const TownshipTierRequirement({
    required this.level,
    required this.population,
  });

  /// Township level needed.
  final int level;

  /// Current population (population scaled by health) needed.
  final int population;

  /// Each tier's requirement.
  static const Map<int, TownshipTierRequirement> byTier = {
    1: TownshipTierRequirement(level: 1, population: 0),
    2: TownshipTierRequirement(level: 15, population: 0),
    3: TownshipTierRequirement(level: 35, population: 2500),
    4: TownshipTierRequirement(level: 60, population: 15000),
    5: TownshipTierRequirement(level: 80, population: 40000),
    6: TownshipTierRequirement(level: 100, population: 80000),
    7: TownshipTierRequirement(level: 110, population: 175000),
    8: TownshipTierRequirement(level: 99, population: 80000),
  };

  /// The requirement of [tier]; throws [ArgumentError] for a tier Melvor
  /// doesn't define.
  static TownshipTierRequirement of(int tier) =>
      byTier[tier] ?? (throw ArgumentError.value(tier, 'tier', 'Unknown'));
}

/// Something a building or biome needs that the town doesn't have yet.
@immutable
class TownshipUnmetRequirement {
  /// Needs [need], such as "15,000 population"; the town is at [have].
  const TownshipUnmetRequirement(String need, {required String have})
    : message = 'Requires $need (now $have)';

  /// A requirement whose [message] already says it all.
  const TownshipUnmetRequirement.described(this.message);

  /// What to tell the player.
  final String message;
}

/// A Township resource definition.
@immutable
class TownshipResource {
  const TownshipResource({
    required this.id,
    required this.name,
    required this.type,
    this.media,
    this.startingAmount = 0,
    this.storage = TownshipStorage.normal,
  });

  factory TownshipResource.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    // Parse media path, stripping query params (e.g., "?2").
    final media = (json['media'] as String?)?.split('?').first;

    return TownshipResource(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      type: json['type'] as String? ?? 'Raw',
      media: media,
      startingAmount: json['startingAmount'] as int? ?? 0,
      storage: json['storageType'] == 'Soul'
          ? TownshipStorage.soul
          : TownshipStorage.normal,
    );
  }

  final MelvorId id;
  final String name;

  /// Resource type (e.g., 'Currency', 'Raw').
  final String type;

  /// The asset path for this resource's icon.
  final String? media;

  /// Starting amount when Township is unlocked.
  final int startingAmount;

  /// Which storage holds it.
  final TownshipStorage storage;

  /// If true, this resource (like GP) deposits directly to player bank.
  bool get depositsToBank => type == 'Currency';
}

/// The two pools Township resources are stored in (Melvor: a resource's
/// `storageType`).
enum TownshipStorage {
  /// Storage, from Barns and the like; holds the base game's resources.
  normal,

  /// Soul storage, from Into the Abyss's buildings; holds the abyssal
  /// resources.
  soul,
}

/// A biome-specific production modifier (e.g., +25% production in Mountains).
@immutable
class BiomeProductionModifier {
  const BiomeProductionModifier({required this.biomeId, required this.value});

  factory BiomeProductionModifier.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return BiomeProductionModifier(
      biomeId: MelvorId.fromJsonWithNamespace(
        json['categoryID'] as String,
        defaultNamespace: namespace,
      ),
      value: (json['value'] as num).toDouble(),
    );
  }

  /// The biome this modifier applies to.
  final MelvorId biomeId;

  /// The percentage modifier value (e.g., 25 for +25%, -50 for -50%).
  final double value;
}

/// Modifiers for a deity (base or checkpoint).
@immutable
class DeityModifiers {
  const DeityModifiers({
    this.buildingProduction = const [],
    this.buildingCost = 0,
    this.others = const ModifierDataSet([]),
  });

  factory DeityModifiers.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final productionJson =
        json['townshipBuildingProduction'] as List<dynamic>? ?? [];
    final production = productionJson
        .map(
          (e) => BiomeProductionModifier.fromJson(
            e as Map<String, dynamic>,
            namespace: namespace,
          ),
        )
        .toList();

    return DeityModifiers(
      buildingProduction: production,
      buildingCost: (json['townshipBuildingCost'] as num?)?.toDouble() ?? 0,
      others: ModifierDataSet.fromJson({
        for (final entry in json.entries)
          if (!_townKeys.contains(entry.key)) entry.key: entry.value,
      }, namespace: namespace),
    );
  }

  /// The modifiers read into [buildingProduction] and [buildingCost]; all
  /// others go to [others].
  static const _townKeys = {
    'townshipBuildingProduction',
    'townshipBuildingCost',
  };

  /// Per-biome production modifiers.
  final List<BiomeProductionModifier> buildingProduction;

  /// Global building cost modifier (percentage, e.g., -25 for -25% cost).
  final double buildingCost;

  /// The deity's other modifiers (Bane's `enableNightfallSeason`, The
  /// Herald's `townshipRepairCost`), which apply globally like any other
  /// source's.
  final ModifierDataSet others;

  /// Returns true if this modifier set has no effects.
  bool get isEmpty =>
      buildingProduction.isEmpty &&
      buildingCost == 0 &&
      others.modifiers.isEmpty;

  /// Returns the production modifier for a specific biome, or 0 if none.
  double productionModifierForBiome(MelvorId biomeId) {
    for (final mod in buildingProduction) {
      if (mod.biomeId == biomeId) return mod.value;
    }
    return 0;
  }
}

/// A Township deity for worship.
@immutable
class TownshipDeity {
  const TownshipDeity({
    required this.id,
    required this.name,
    this.isHidden = false,
    this.statueName = '',
    this.statueMedia,
    this.baseModifiers = const DeityModifiers(),
    this.checkpoints = const [],
    this.seasonMultipliers = const {},
    this.unlockRequirements = const [],
  });

  factory TownshipDeity.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    // Parse base modifiers (always active when deity is selected)
    final modifiersJson = json['modifiers'] as Map<String, dynamic>? ?? {};
    final baseModifiers = DeityModifiers.fromJson(
      modifiersJson,
      namespace: namespace,
    );

    // Parse checkpoint modifiers (unlocked at 5%, 25%, 50%, 85%, 95%)
    final checkpointsJson = json['checkpoints'] as List<dynamic>? ?? [];
    final checkpoints = checkpointsJson
        .map(
          (e) => DeityModifiers.fromJson(
            e as Map<String, dynamic>,
            namespace: namespace,
          ),
        )
        .toList();

    // Parse media path, stripping query params (e.g., "?2").
    final statueMedia = (json['statueMedia'] as String?)?.split('?').first;

    return TownshipDeity(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      isHidden: json['isHidden'] as bool? ?? false,
      statueName: json['statueName'] as String? ?? '',
      statueMedia: statueMedia,
      baseModifiers: baseModifiers,
      checkpoints: checkpoints,
      seasonMultipliers: {
        for (final entry
            in json['seasonMultiplier'] as List<dynamic>? ?? const [])
          MelvorId.fromJsonWithNamespace(
            (entry as Map<String, dynamic>)['seasonID'] as String,
            defaultNamespace: namespace,
          ): (entry['multiplier'] as num)
              .toDouble(),
      },
      unlockRequirements: ShopRequirement.parseEntryRequirements(
        json['unlockRequirements'] as List<dynamic>?,
        namespace: namespace,
      ),
    );
  }

  /// Worship checkpoint thresholds (percentages).
  /// Checkpoints unlock at 5%, 25%, 50%, 85%, and 95% worship.
  static const List<double> checkpointThresholds = [5, 25, 50, 85, 95];

  final MelvorId id;
  final String name;

  /// Whether this deity is hidden from the UI.
  final bool isHidden;

  /// Name of the statue for this deity.
  final String statueName;

  /// Media path for this deity's statue.
  final String? statueMedia;

  /// Base modifiers that are always active when this deity is selected.
  final DeityModifiers baseModifiers;

  /// How much this deity's positive modifiers are scaled in a season: Aeris
  /// doubles in Spring (Melvor: `Township.addProvidedStats`).
  final Map<MelvorId, double> seasonMultipliers;

  /// What the player must do before worshipping this deity, such as
  /// completing Impending Darkness for Bane. A requirement this game
  /// doesn't implement keeps the deity locked.
  final List<ShopRequirement> unlockRequirements;

  /// Checkpoint modifiers unlocked at increasing worship levels.
  /// Index 0 = 5%, Index 1 = 25%, Index 2 = 50%, Index 3 = 85%, Index 4 = 95%.
  final List<DeityModifiers> checkpoints;

  /// How many of [checkpoints] [worshipPercent] reaches.
  int checkpointsReachedAt(double worshipPercent) {
    var reached = 0;
    while (reached < checkpoints.length &&
        reached < checkpointThresholds.length &&
        worshipPercent >= checkpointThresholds[reached]) {
      reached++;
    }
    return reached;
  }

  /// Whether a checkpoint carries [DeityModifiers.others], so which are
  /// reached changes the deity's global modifiers.
  bool get hasCheckpointOthers =>
      checkpoints.any((checkpoint) => checkpoint.others.modifiers.isNotEmpty);

  /// The deity's global modifiers with [checkpointsReached] checkpoints
  /// reached: its base [DeityModifiers.others] and each reached
  /// checkpoint's (Melvor: `Township.addProvidedStats`). Building
  /// production and cost are read separately and are not among them.
  Iterable<ModifierData> globalModifiers(int checkpointsReached) => [
    ...baseModifiers.others.modifiers,
    for (final checkpoint in checkpoints.take(checkpointsReached))
      ...checkpoint.others.modifiers,
  ];

  /// Sums [value] over the base modifiers and the checkpoints unlocked at
  /// [worshipPercent]. In a season with a multiplier, the beneficial values
  /// (positive, or negative when [lowerIsBetter]) are scaled by it (Melvor:
  /// `ModifierTableEntry.getValue` with `Township.addProvidedStats`).
  double _sumUnlocked(
    double worshipPercent,
    double Function(DeityModifiers) value, {
    MelvorId? seasonId,
    bool lowerIsBetter = false,
  }) {
    final multiplier = seasonMultipliers[seasonId] ?? 1;
    double scaled(double v) => (v < 0) == lowerIsBetter ? v * multiplier : v;
    var total = scaled(value(baseModifiers));
    for (
      var i = 0;
      i < checkpoints.length && i < checkpointThresholds.length;
      i++
    ) {
      if (worshipPercent >= checkpointThresholds[i]) {
        total += scaled(value(checkpoints[i]));
      }
    }
    return total;
  }

  /// Returns the total production modifier for a biome at the given worship %.
  /// Includes base modifiers plus all unlocked checkpoint bonuses, the
  /// bonuses scaled in this deity's season.
  double productionModifierForBiome(
    MelvorId biomeId,
    double worshipPercent, {
    MelvorId? seasonId,
  }) => _sumUnlocked(
    worshipPercent,
    (m) => m.productionModifierForBiome(biomeId),
    seasonId: seasonId,
  );

  /// Returns human-readable descriptions of this deity's benefits.
  /// [biomeName] resolves a biome ID to its display name, and
  /// [describeOthers] (the modifier metadata's) its global modifiers.
  List<String> describeModifiers(
    String Function(MelvorId) biomeName, {
    List<String> Function(ModifierDataSet)? describeOthers,
  }) {
    final lines = <String>[];
    for (final mod in baseModifiers.buildingProduction) {
      final sign = mod.value > 0 ? '+' : '';
      lines.add(
        '$sign${mod.value.toInt()}% production in ${biomeName(mod.biomeId)}',
      );
    }
    if (baseModifiers.buildingCost != 0) {
      final sign = baseModifiers.buildingCost > 0 ? '+' : '';
      lines.add('$sign${baseModifiers.buildingCost.toInt()}% building cost');
    }
    lines.addAll(describeOthers?.call(baseModifiers.others) ?? const []);
    for (
      var i = 0;
      i < checkpoints.length && i < checkpointThresholds.length;
      i++
    ) {
      final cp = checkpoints[i];
      final threshold = checkpointThresholds[i].toInt();
      if (cp.isEmpty) continue;
      for (final mod in cp.buildingProduction) {
        final sign = mod.value > 0 ? '+' : '';
        lines.add(
          'At $threshold%: '
          '$sign${mod.value.toInt()}% production in '
          '${biomeName(mod.biomeId)}',
        );
      }
      if (cp.buildingCost != 0) {
        final sign = cp.buildingCost > 0 ? '+' : '';
        lines.add(
          'At $threshold%: '
          '$sign${cp.buildingCost.toInt()}% building cost',
        );
      }
      for (final line in describeOthers?.call(cp.others) ?? const <String>[]) {
        lines.add('At $threshold%: $line');
      }
    }
    return lines;
  }

  /// Returns the total building cost modifier at the given worship %.
  /// Includes base modifiers plus all unlocked checkpoint bonuses, the
  /// reductions scaled in this deity's season.
  double buildingCostModifier(double worshipPercent, {MelvorId? seasonId}) =>
      _sumUnlocked(
        worshipPercent,
        (m) => m.buildingCost,
        seasonId: seasonId,
        lowerIsBetter: true,
      );
}

/// A Township trade: spend one township resource to buy an item from the
/// Trading Post (`itemConversions.fromTownship` in the data).
///
/// The price is per item, in [resourceId]. See
/// `getBaseConvertFromTownshipRatio` in Melvor's township.js.
@immutable
class TownshipTrade {
  const TownshipTrade({
    required this.itemId,
    required this.resourceId,
    this.baseCost = 0,
    this.requirements = const [],
  });

  /// Trades are identified by the item they sell; there is one per item.
  MelvorId get id => itemId;

  /// Item that is received.
  final MelvorId itemId;

  /// Resource that is spent.
  final MelvorId resourceId;

  /// Explicit price per item, or 0 to price the item at its GP sell value.
  final int baseCost;

  /// What the player must have achieved before this trade is offered.
  final List<ShopRequirement> requirements;

  /// Smallest price per item, however large the discount.
  static const int minimumCost = 2;

  /// Resource cost of one item. [traderCostPercent] is the player's
  /// `townshipTraderCost` modifier (negative is cheaper).
  int costPerItem({required int itemValue, double traderCostPercent = 0}) {
    final base = baseCost > 0 ? baseCost : itemValue;
    final modified = (base * (1 + traderCostPercent / 100)).floor();
    return max(minimumCost, modified);
  }
}

/// A bank-to-Township conversion: turn an item into a Township resource
/// at the Trading Post (`itemConversions.toTownship` in the data). Only
/// Throne of the Herald defines any; the base game's list is empty.
///
/// See `getBaseConvertToTownshipRatio` in Melvor's township.js.
@immutable
class TownshipConversion {
  const TownshipConversion({
    required this.itemId,
    required this.resourceId,
    this.baseCost = 0,
    this.requirements = const [],
  });

  /// Item that is given up.
  final MelvorId itemId;

  /// Resource that is received.
  final MelvorId resourceId;

  /// Explicit resources per item, or 0 to rate the item by its sell value.
  final int baseCost;

  /// What the player must have achieved before this conversion is offered.
  final List<ShopRequirement> requirements;

  /// An item's sell value is divided by this to get resources per item.
  static const int sellValueDivisor = 25;

  /// Resources one item gives, at least 1. [traderCostPercent] is the
  /// `townshipTraderCost` modifier, which Melvor applies here too: a
  /// cheaper Trading Post also gives fewer resources per item.
  int resourcesPerItem({required int itemValue, double traderCostPercent = 0}) {
    final base = baseCost > 0 ? baseCost : itemValue / sellValueDivisor;
    return max(1, (base * (1 + traderCostPercent / 100)).floor());
  }
}

/// A Township season definition.
@immutable
class TownshipSeason {
  const TownshipSeason({
    required this.id,
    required this.name,
    required this.media,
    required this.seasonLength,
    required this.order,
    this.modifiers = const ModifierDataSet([]),
    this.conditionalModifiers = const [],
    this.enemyModifiers = const ModifierDataSet([]),
    this.combatEffects = const [],
    this.disableWorshipChange = false,
  });

  factory TownshipSeason.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return TownshipSeason(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      media: json['media'] as String?,
      seasonLength: json['seasonLength'] as int? ?? 72,
      order: json['order'] as int? ?? 0,
      modifiers: ModifierDataSet.fromJson(
        json['modifiers'] as Map<String, dynamic>? ?? const {},
        namespace: namespace,
      ),
      conditionalModifiers: [
        for (final conditional
            in (json['conditionalModifiers'] as List<dynamic>? ?? const [])
                .cast<Map<String, dynamic>>())
          ConditionalModifier.fromJson(conditional, namespace: namespace),
      ],
      enemyModifiers: ModifierDataSet.fromJson(
        json['enemyModifiers'] as Map<String, dynamic>? ?? const {},
        namespace: namespace,
      ),
      combatEffects: EffectApplicator.listFromJson(
        json['combatEffects'],
        namespace: namespace,
      ),
      disableWorshipChange: json['disableWorshipChange'] as bool? ?? false,
    );
  }

  final MelvorId id;
  final String name;

  /// Media path for the season icon.
  final String? media;

  /// Season length in town updates (hours).
  final int seasonLength;

  /// Place in the cycle: 0-3 are Spring to Winter, higher ones are the rare
  /// seasons (4 Nightfall, 5 Solar Eclipse, 6 Lemon, 7 Eternal Darkness).
  final int order;

  /// Global modifiers while this is the season.
  final ModifierDataSet modifiers;

  /// Modifiers the player gets this season while their condition holds,
  /// such as Solar Eclipse's faster respawns with Normal damage.
  final List<ConditionalModifier> conditionalModifiers;

  /// Modifiers enemies get this season (Eternal Darkness's corruptions).
  final ModifierDataSet enemyModifiers;

  /// Combat effects the player applies this season (Eternal Darkness's).
  final List<EffectApplicator> combatEffects;

  /// Whether the deity can't be changed during this season.
  final bool disableWorshipChange;
}

/// Types of goals for Township tasks.
enum TaskGoalType {
  /// Gain XP in a specific skill.
  skillXP,

  /// Obtain specific items (consumed on task completion).
  items,

  /// Kill specific monsters.
  monsters,

  /// Kill specific monsters while specific items are equipped.
  monsterWithItems,

  /// Discover points of interest on a world map (Atlas of Discovery's
  /// `numPOIs`; townshipTasks.js `TownshipPoiDiscoveryGoal`). The goal's id is
  /// the world map.
  pointsDiscovered,

  /// Buy dig site map refinements (Atlas of Discovery's `numRefinements`;
  /// `TownshipMapRefinementGoal`). The goal's id is the Cartography skill.
  mapRefinements,
}

/// A single goal within a Township task.
@immutable
class TaskGoal {
  const TaskGoal({
    required this.type,
    required this.id,
    required this.quantity,
    this.itemIds = const [],
  });

  factory TaskGoal.fromJson(
    Map<String, dynamic> json, {
    required TaskGoalType type,
    required String namespace,
  }) {
    MelvorId parseId(String key) => MelvorId.fromJsonWithNamespace(
      json[key] as String,
      defaultNamespace: namespace,
    );
    if (type == TaskGoalType.monsterWithItems) {
      return TaskGoal(
        type: type,
        id: parseId('monsterID'),
        quantity: json['quantity'] as int,
        itemIds: (json['itemIDs'] as List<dynamic>)
            .map(
              (id) => MelvorId.fromJsonWithNamespace(
                id as String,
                defaultNamespace: namespace,
              ),
            )
            .toList(),
      );
    }
    if (type == TaskGoalType.pointsDiscovered) {
      return TaskGoal(
        type: type,
        id: parseId('worldMapID'),
        quantity: json['quantity'] as int,
      );
    }
    return TaskGoal(
      type: type,
      id: parseId('id'),
      quantity: json['quantity'] as int,
    );
  }

  /// Parses the `goals` object of a task definition.
  static List<TaskGoal> listFromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    const typesByKey = {
      'skillXP': TaskGoalType.skillXP,
      'items': TaskGoalType.items,
      'monsters': TaskGoalType.monsters,
      'monsterWithItems': TaskGoalType.monsterWithItems,
      'numPOIs': TaskGoalType.pointsDiscovered,
    };
    final refinements = json['numRefinements'] as int?;
    return [
      for (final MapEntry(:key, value: type) in typesByKey.entries)
        for (final goal in json[key] as List<dynamic>? ?? const [])
          TaskGoal.fromJson(
            goal as Map<String, dynamic>,
            type: type,
            namespace: namespace,
          ),
      if (refinements != null)
        TaskGoal(
          type: TaskGoalType.mapRefinements,
          id: Skill.cartography.id,
          quantity: refinements,
        ),
    ];
  }

  /// Type of goal.
  final TaskGoalType type;

  /// Target ID (skill, item, or monster).
  final MelvorId id;

  /// Required quantity (XP amount, item count, or kill count).
  final int quantity;

  /// Items that must be equipped when the kill happens, for
  /// [TaskGoalType.monsterWithItems] goals. Empty for other goal types.
  final List<MelvorId> itemIds;

  /// Returns the display name for this goal.
  ///
  /// For skill XP goals, returns the skill name + " XP".
  /// For item goals, returns the item name.
  /// For monster goals, returns the monster name.
  /// For points of interest, names the world map from [cartography].
  String displayName(
    ItemRegistry items,
    CombatRegistry combat, {
    CartographyRegistry? cartography,
  }) => switch (type) {
    TaskGoalType.skillXP => '${id.localId} XP',
    TaskGoalType.items => items.byId(id).name,
    TaskGoalType.monsters ||
    TaskGoalType.monsterWithItems => combat.monsterById(id).name,
    TaskGoalType.pointsDiscovered =>
      'points of interest in '
          '${cartography?.worldMapById(id)?.name ?? id.localId}',
    TaskGoalType.mapRefinements => 'map refinements',
  };

  /// Returns the asset path for this goal's icon.
  ///
  /// For skill XP goals, returns the skill icon path.
  /// For item goals, returns the item's media path.
  /// For monster goals, returns the monster's media path.
  String asset(ItemRegistry items, CombatRegistry combat) => switch (type) {
    TaskGoalType.skillXP => Skill.fromId(id).assetPath,
    TaskGoalType.items => items.byId(id).media!,
    TaskGoalType.monsters ||
    TaskGoalType.monsterWithItems => combat.monsterById(id).media!,
    TaskGoalType.pointsDiscovered ||
    TaskGoalType.mapRefinements => Skill.cartography.assetPath,
  };
}

/// Types of rewards for Township tasks.
enum TaskRewardType {
  /// Item reward.
  item,

  /// Currency reward (GP, Slayer Coins, etc.).
  currency,

  /// Skill XP reward.
  skillXP,

  /// Township resource reward.
  townshipResource,
}

/// A reward for completing a Township task.
@immutable
class TaskReward {
  const TaskReward({
    required this.type,
    required this.id,
    required this.quantity,
  });

  factory TaskReward.fromJson(
    Map<String, dynamic> json, {
    required TaskRewardType type,
    required String namespace,
  }) {
    return TaskReward(
      type: type,
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      quantity: json['quantity'] as int,
    );
  }

  /// Parses the `rewards` object of a task definition.
  static List<TaskReward> listFromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    const typesByKey = {
      'items': TaskRewardType.item,
      'currencies': TaskRewardType.currency,
      'skillXP': TaskRewardType.skillXP,
      'townshipResources': TaskRewardType.townshipResource,
    };
    return [
      for (final MapEntry(:key, value: type) in typesByKey.entries)
        for (final reward in json[key] as List<dynamic>? ?? const [])
          TaskReward.fromJson(
            reward as Map<String, dynamic>,
            type: type,
            namespace: namespace,
          ),
    ];
  }

  /// Converts [rewards] to Changes for display in toasts/dialogs.
  ///
  /// Note: Township resource rewards are not included since they don't
  /// appear in the standard toast display.
  static Changes toChanges(List<TaskReward> rewards, ItemRegistry items) {
    var changes = const Changes.empty();
    for (final reward in rewards) {
      switch (reward.type) {
        case TaskRewardType.item:
          final item = items.byId(reward.id);
          changes = changes.adding(ItemStack(item, count: reward.quantity));
        case TaskRewardType.currency:
          final currency = Currency.fromIdString(reward.id.fullId);
          changes = changes.addingCurrency(currency, reward.quantity);
        case TaskRewardType.skillXP:
          final skill = Skill.fromId(reward.id);
          changes = changes.addingSkillXp(skill, reward.quantity);
        case TaskRewardType.townshipResource:
          // Township resources don't show in the standard toast
          break;
      }
    }
    return changes;
  }

  /// Type of reward.
  final TaskRewardType type;

  /// Reward ID (item, currency, skill, or resource).
  final MelvorId id;

  /// Quantity of the reward.
  final int quantity;

  /// Returns the display name for this reward.
  ///
  /// For item rewards, returns the item name.
  /// For currency rewards, returns the currency abbreviation.
  /// For skill XP rewards, returns the skill name + " XP".
  /// For township resource rewards, returns the resource name.
  String displayName(ItemRegistry items, TownshipRegistry township) =>
      switch (type) {
        TaskRewardType.item => items.byId(id).name,
        TaskRewardType.currency => Currency.fromIdString(
          id.fullId,
        ).abbreviation,
        TaskRewardType.skillXP => '${Skill.fromId(id).name} XP',
        TaskRewardType.townshipResource => township.resourceById(id).name,
      };

  /// Returns the asset path for this reward's icon.
  ///
  /// For item rewards, returns the item's media path.
  /// For currency rewards, returns the currency's asset path.
  /// For skill XP rewards, returns the skill's icon path.
  /// For township resource rewards, returns the resource's media path.
  String? asset(ItemRegistry items, TownshipRegistry township) =>
      switch (type) {
        TaskRewardType.item => items.byId(id).media,
        TaskRewardType.currency => Currency.fromIdString(id.fullId).assetPath,
        TaskRewardType.skillXP => Skill.fromId(id).assetPath,
        TaskRewardType.townshipResource => township.resourceById(id).media,
      };
}

/// Task difficulty categories.
enum TaskCategory {
  easy,
  normal,
  hard,
  veryHard,
  elite,

  /// Throne of the Herald's task list.
  throneOfTheHerald,

  /// Atlas of Discovery's task list.
  atlasOfDiscovery,

  /// Into the Abyss's task list.
  intoTheAbyss,

  /// Repeatable tasks assigned at random over time. The only tasks that
  /// reward Township resources.
  casual;

  /// Parses a category from the API string format.
  static TaskCategory fromString(String value) {
    return switch (value) {
      'Easy' => TaskCategory.easy,
      'Normal' => TaskCategory.normal,
      'Hard' => TaskCategory.hard,
      'VeryHard' => TaskCategory.veryHard,
      'Elite' => TaskCategory.elite,
      'melvorTotH:TotH' => TaskCategory.throneOfTheHerald,
      'melvorAoD:AoD' => TaskCategory.atlasOfDiscovery,
      'melvorItA:ItA' => TaskCategory.intoTheAbyss,
      _ => throw ArgumentError('Unknown task category: $value'),
    };
  }

  /// Returns the display name for this category.
  String get displayName {
    return switch (this) {
      TaskCategory.easy => 'Easy',
      TaskCategory.normal => 'Normal',
      TaskCategory.hard => 'Hard',
      TaskCategory.veryHard => 'Very Hard',
      TaskCategory.elite => 'Elite',
      TaskCategory.throneOfTheHerald => 'Throne of the Herald',
      TaskCategory.atlasOfDiscovery => 'Atlas of Discovery',
      TaskCategory.intoTheAbyss => 'Into the Abyss',
      TaskCategory.casual => 'Casual',
    };
  }
}

/// A Township task definition.
@immutable
class TownshipTask {
  const TownshipTask({
    required this.id,
    required this.category,
    this.description = '',
    this.goals = const [],
    this.rewards = const [],
    this.requirements = const [],
    this.realm = Realm.melvor,
  });

  factory TownshipTask.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return TownshipTask(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      category: TaskCategory.fromString(json['category'] as String),
      description: json['description'] as String? ?? '',
      goals: TaskGoal.listFromJson(
        json['goals'] as Map<String, dynamic>? ?? const {},
        namespace: namespace,
      ),
      rewards: TaskReward.listFromJson(
        json['rewards'] as Map<String, dynamic>? ?? const {},
        namespace: namespace,
      ),
      realm: Realm.fromJsonField(json['realm'], namespace: namespace),
    );
  }

  /// Parses an entry of the `casualTasks` list, which has no category but
  /// does have requirements gating when it can be assigned.
  factory TownshipTask.casualFromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final requirements = ShopRequirement.parseEntryRequirements(
      json['requirements'] as List<dynamic>?,
      namespace: namespace,
    );
    return TownshipTask(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      category: TaskCategory.casual,
      goals: TaskGoal.listFromJson(
        json['goals'] as Map<String, dynamic>? ?? const {},
        namespace: namespace,
      ),
      rewards: TaskReward.listFromJson(
        json['rewards'] as Map<String, dynamic>? ?? const {},
        namespace: namespace,
      ),
      requirements: requirements,
    );
  }

  /// The realm the task belongs to; Into the Abyss's are abyssal.
  final Realm realm;

  final MelvorId id;

  /// Task difficulty category.
  final TaskCategory category;

  /// Optional description/hint for the task.
  final String description;

  /// Goals that must be completed.
  final List<TaskGoal> goals;

  /// Rewards for completing this task.
  ///
  /// For casual tasks the GP, Slayer Coin and Township XP amounts here are
  /// placeholders; the real amounts scale with the player's levels. See
  /// `GlobalState.taskRewards`.
  final List<TaskReward> rewards;

  /// Requirements that must be met before a casual task can be assigned.
  /// Empty for main tasks.
  final List<ShopRequirement> requirements;

  /// Whether this is a casual (repeatable, randomly assigned) task.
  bool get isCasual => category == TaskCategory.casual;
}

/// The Township tasks with a goal of killing one monster
/// ([TownshipRegistry.tasksKilling]): the main ones in order, and the
/// casual ones by id.
typedef TasksKilling = ({
  List<TownshipTask> main,
  Map<MelvorId, TownshipTask> casual,
});

/// Registry containing all Township data.
@immutable
class TownshipRegistry {
  const TownshipRegistry({
    this.buildings = const [],
    this.biomes = const [],
    this.resources = const [],
    this.deities = const [],
    this.trades = const [],
    this.conversions = const [],
    this.seasons = const [],
    this.tasks = const [],
    this.casualTasks = const [],
    this.buildingSortIndex = const {},
    this.upgradesTo = const {},
  });

  // TODO(eseidel): copyWith could end up with an empty registry.
  const TownshipRegistry.empty() : this();

  final List<TownshipBuilding> buildings;
  final List<TownshipBiome> biomes;
  final List<TownshipResource> resources;
  final List<TownshipDeity> deities;
  final List<TownshipTrade> trades;

  /// Bank items that convert into Township resources.
  final List<TownshipConversion> conversions;
  final List<TownshipSeason> seasons;

  /// Main tasks, each completable once.
  final List<TownshipTask> tasks;

  /// Casual tasks, assigned at random over time and repeatable.
  final List<TownshipTask> casualTasks;

  /// Maps building ID to its display order index.
  final Map<MelvorId, int> buildingSortIndex;

  /// Maps a building ID to the building that upgrades from it.
  /// Inverse of [TownshipBuilding.upgradesFrom].
  final Map<MelvorId, MelvorId> upgradesTo;

  // ---------------------------------------------------------------------------
  // Building lookups
  // ---------------------------------------------------------------------------

  /// Returns a building by ID, or null if not found.
  TownshipBuilding? buildingById(MelvorId id) {
    for (final building in buildings) {
      if (building.id == id) return building;
    }
    return null;
  }

  /// Returns all buildings that can be built in a biome.
  List<TownshipBuilding> buildingsForBiome(MelvorId biomeId) {
    return buildings.where((b) => b.canBuildInBiome(biomeId)).toList();
  }

  /// Comparator for sorting building IDs according to display order.
  int compareBuildings(MelvorId a, MelvorId b) =>
      compareByIndex(buildingSortIndex, a, b);

  // ---------------------------------------------------------------------------
  // Biome lookups
  // ---------------------------------------------------------------------------

  /// Returns a biome by ID, or null if not found.
  TownshipBiome? biomeById(MelvorId id) {
    for (final biome in biomes) {
      if (biome.id == id) return biome;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Resource lookups
  // ---------------------------------------------------------------------------

  /// Returns a resource by ID, or throws if not found.
  TownshipResource resourceById(MelvorId id) {
    for (final resource in resources) {
      if (resource.id == id) return resource;
    }
    throw StateError('Unknown township resource: $id');
  }

  // ---------------------------------------------------------------------------
  // Deity lookups
  // ---------------------------------------------------------------------------

  /// Returns a deity by ID, or null if not found.
  TownshipDeity? deityById(MelvorId id) {
    for (final deity in deities) {
      if (deity.id == id) return deity;
    }
    return null;
  }

  /// Returns all visible deities.
  List<TownshipDeity> get visibleDeities {
    return deities.where((d) => !d.isHidden).toList();
  }

  // ---------------------------------------------------------------------------
  // Trade lookups
  // ---------------------------------------------------------------------------

  /// Returns a trade by ID, or null if not found.
  TownshipTrade? tradeById(MelvorId id) {
    for (final trade in trades) {
      if (trade.id == id) return trade;
    }
    return null;
  }

  /// Returns a trade by item ID, or null if not found.
  TownshipTrade? tradeByItemId(MelvorId itemId) {
    for (final trade in trades) {
      if (trade.itemId == itemId) return trade;
    }
    return null;
  }

  /// Returns all trades for a resource.
  List<TownshipTrade> tradesForResource(MelvorId resourceId) {
    return trades.where((t) => t.resourceId == resourceId).toList();
  }

  /// The bank items that convert into [resourceId].
  List<TownshipConversion> conversionsForResource(MelvorId resourceId) =>
      conversions.where((c) => c.resourceId == resourceId).toList();

  /// The conversion of [itemId] into [resourceId], or null if none.
  TownshipConversion? conversion(MelvorId itemId, MelvorId resourceId) {
    for (final conversion in conversions) {
      if (conversion.itemId == itemId && conversion.resourceId == resourceId) {
        return conversion;
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Season lookups
  // ---------------------------------------------------------------------------

  /// Returns a season by ID, or null if not found.
  TownshipSeason? seasonById(MelvorId id) {
    for (final season in seasons) {
      if (season.id == id) return season;
    }
    return null;
  }

  /// Returns the season with [order], or the first season if none has it
  /// (Melvor: `tickSeason`). Null only without season data.
  TownshipSeason? seasonByOrder(int order) {
    for (final season in seasons) {
      if (season.order == order) return season;
    }
    return orderedSeasons.firstOrNull;
  }

  /// Returns seasons in order.
  List<TownshipSeason> get orderedSeasons {
    return List<TownshipSeason>.from(seasons)
      ..sort((a, b) => a.order.compareTo(b.order));
  }

  // ---------------------------------------------------------------------------
  // Task lookups
  // ---------------------------------------------------------------------------

  /// The tasks with a goal of killing [monsterId]. Indexed once per
  /// registry: every kill asks.
  TasksKilling tasksKilling(MelvorId monsterId) =>
      (_tasksKilling[this] ??= _indexTasksKilling())[monsterId] ??
      (main: const [], casual: const {});

  static final _tasksKilling = Expando<Map<MelvorId, TasksKilling>>(
    'TownshipRegistry.tasksKilling',
  );

  Map<MelvorId, TasksKilling> _indexTasksKilling() {
    Iterable<MelvorId> monstersOf(TownshipTask task) => {
      for (final goal in task.goals)
        if (goal.type == TaskGoalType.monsters ||
            goal.type == TaskGoalType.monsterWithItems)
          goal.id,
    };
    final index = <MelvorId, TasksKilling>{};
    TasksKilling entry(MelvorId monster) =>
        index[monster] ??= (main: [], casual: {});
    for (final task in tasks) {
      for (final monster in monstersOf(task)) {
        entry(monster).main.add(task);
      }
    }
    for (final task in casualTasks) {
      for (final monster in monstersOf(task)) {
        entry(monster).casual[task.id] = task;
      }
    }
    return index;
  }

  /// Returns a main or casual task by ID, or throws if not found.
  TownshipTask taskById(MelvorId id) {
    for (final task in tasks.followedBy(casualTasks)) {
      if (task.id == id) return task;
    }
    throw StateError('Unknown township task: $id');
  }

  /// Returns all tasks for a specific category.
  List<TownshipTask> tasksForCategory(TaskCategory category) {
    return tasks.where((t) => t.category == category).toList();
  }

  // ---------------------------------------------------------------------------
  // Statue building resolution
  // ---------------------------------------------------------------------------

  /// The ID of the Statue building which has dynamic name/media based on deity.
  static const statuesBuildingId = MelvorId('melvorF:Statues');

  /// Returns the display name for a building, resolving the Statue building's
  /// name based on the selected deity.
  ///
  /// If [deity] is null or the building is not the Statue, returns the
  /// building's default name.
  String buildingDisplayName(TownshipBuilding building, TownshipDeity? deity) {
    if (building.id == statuesBuildingId && deity != null) {
      return deity.statueName.isNotEmpty ? deity.statueName : building.name;
    }
    return building.name;
  }

  /// Returns the display media for a building, resolving the Statue building's
  /// media based on the selected deity.
  ///
  /// If [deity] is null or the building is not the Statue, returns the
  /// building's default media.
  String? buildingDisplayMedia(
    TownshipBuilding building,
    TownshipDeity? deity,
  ) {
    if (building.id == statuesBuildingId && deity != null) {
      return deity.statueMedia ?? building.media;
    }
    return building.media;
  }
}
