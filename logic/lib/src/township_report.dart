import 'dart:math';

import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/township.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/township_state.dart';
import 'package:logic/src/township_update.dart';
import 'package:meta/meta.dart';

/// One source of a town stat or of a resource's production.
@immutable
class StatSource {
  const StatSource(this.label, this.value);

  final String label;

  /// What the source adds (negative takes away).
  final double value;

  @override
  String toString() => '$label: $value';
}

/// A town stat and where it comes from.
@immutable
class StatBreakdown {
  const StatBreakdown({
    required this.total,
    required this.sources,
    this.repairGain = 0,
  });

  /// The stat as the town has it.
  final double total;

  /// What adds up to [total], largest effect first.
  final List<StatSource> sources;

  /// What repairing every building would add: the share of each building's
  /// stat its lost efficiency takes away.
  final double repairGain;

  /// The source that takes the most away, or null if none does.
  StatSource? get worstSource {
    StatSource? worst;
    for (final source in sources) {
      if (source.value < (worst?.value ?? 0)) worst = source;
    }
    return worst;
  }
}

/// A Township resource's stock and where its production comes from.
@immutable
class ResourceBreakdown {
  const ResourceBreakdown({
    required this.resource,
    required this.stored,
    required this.maxAmount,
    required this.perHour,
    required this.producers,
    required this.bonusPercent,
  });

  final TownshipResource resource;
  final int stored;

  /// The most the town keeps: its share of storage under its cap.
  final int maxAmount;

  /// Production per town update, every multiplier applied.
  final double perHour;

  /// Production per update by building and biome, largest first.
  final List<StatSource> producers;

  /// Education plus the resource's own production modifier, in percent
  /// (Melvor: `getResourceGainModifier`).
  final double bonusPercent;

  /// Town updates (hours) until production reaches [maxAmount], or null if
  /// it never will.
  double? get hoursUntilFull {
    if (stored >= maxAmount) return 0;
    if (perHour <= 0) return null;
    return (maxAmount - stored) / perHour;
  }
}

/// How far a biome is built out (Melvor: `getBiomeProgress`).
@immutable
class BiomeProgress {
  const BiomeProgress({
    required this.biome,
    required this.built,
    required this.capacity,
    this.lockReason,
  });

  final TownshipBiome biome;

  /// Copies built of the buildings the biome holds.
  final int built;

  /// Copies the biome holds: every building's `maxUpgrades`.
  final int capacity;

  /// Why the biome is locked, or null when it is open.
  final String? lockReason;

  /// Built share, 0-1.
  double get fraction => capacity == 0 ? 0 : min(1, built / capacity);
}

/// A building worth building next: what one more copy adds to the town.
@immutable
class BuildSuggestion {
  const BuildSuggestion({
    required this.biomeId,
    required this.building,
    required this.populationGain,
    required this.happinessGain,
    required this.affordable,
  });

  final MelvorId biomeId;
  final TownshipBuilding building;

  /// Working citizens one more copy adds: the town's XP and taxes per update.
  final int populationGain;

  /// Happiness one more copy adds.
  final double happinessGain;

  /// Whether the player can pay for a copy now.
  final bool affordable;
}

/// Everything the Township summary shows: each stat with its sources, each
/// resource's production, biome progress and what to build next. Melvor
/// spreads these over tooltips; here they are computed in one place.
@immutable
class TownshipReport {
  const TownshipReport({
    required this.stats,
    required this.population,
    required this.happiness,
    required this.education,
    required this.storage,
    required this.resources,
    required this.biomes,
    required this.suggestions,
  });

  /// Builds the report for [state]'s town.
  factory TownshipReport.of(GlobalState state) {
    final township = state.township;
    final modifiers = state.townshipModifiers;
    final stats = TownshipStats.calculate(township, modifiers: modifiers);
    final seasonName = township.season?.name ?? 'Season';

    StatBreakdown buildingStat(
      double Function(BuildingBiomeData) provided, {
      required double total,
      List<StatSource> extra = const [],
    }) {
      final byBuilding = <MelvorId, double>{};
      var repairGain = 0.0;
      for (final built in township.builtBuildings) {
        final full = provided(built.provides) * built.count;
        if (full == 0) continue;
        final actual = full * built.efficiency / 100;
        byBuilding[built.building.id] =
            (byBuilding[built.building.id] ?? 0) + actual;
        repairGain += full - actual;
      }
      return StatBreakdown(
        total: total,
        repairGain: repairGain,
        sources: _sorted([
          for (final MapEntry(:key, :value) in byBuilding.entries)
            StatSource(_buildingName(township, key), value),
          ...extra,
        ]),
      );
    }

    List<StatSource> flat(int total, String name) {
      final season = _seasonValue(township.season, name);
      return [
        if (season != 0) StatSource(seasonName, season),
        if (total - season != 0) StatSource('Other modifiers', total - season),
      ];
    }

    final happiness = buildingStat(
      (p) => p.happiness,
      total: stats.happiness,
      extra: flat(modifiers.flatHappiness, 'flatTownshipHappiness'),
    );
    final education = buildingStat(
      (p) => p.education,
      total: stats.education,
      extra: flat(modifiers.flatEducation, 'flatTownshipEducation'),
    );

    final housing = buildingStat(
      (p) => p.population.toDouble(),
      total: stats.effectivePopulation.toDouble(),
    );
    final housed = housing.sources.fold<double>(0, (a, s) => a + s.value);
    final population = StatBreakdown(
      total: stats.effectivePopulation.toDouble(),
      repairGain: housing.repairGain,
      sources: [
        StatSource('Housing', housed),
        if (stats.population - housed != 0)
          StatSource(
            'Happiness ${_signed(stats.happiness)}%',
            stats.population - housed,
          ),
        if (stats.effectivePopulation != stats.population)
          StatSource(
            'Health ${stats.health.round()}%',
            (stats.effectivePopulation - stats.population).toDouble(),
          ),
      ],
    );

    final storageBuildings = buildingStat(
      (p) => p.storage.toDouble(),
      total: stats.storage.toDouble(),
    );
    final storageBase =
        TownshipState.baseStorage +
        storageBuildings.sources.fold<double>(0, (a, s) => a + s.value).floor();
    final storage = StatBreakdown(
      total: stats.storage.toDouble(),
      repairGain: storageBuildings.repairGain,
      sources: _sorted([
        const StatSource('Base storage', TownshipState.baseStorage + 0.0),
        ...storageBuildings.sources,
        if (stats.storage != storageBase)
          StatSource(
            'Storage ${_signed(modifiers.maxStoragePercent.toDouble())}%',
            (stats.storage - storageBase).toDouble(),
          ),
      ]),
    );

    return TownshipReport(
      stats: stats,
      population: population,
      happiness: happiness,
      education: education,
      storage: storage,
      resources: _resources(state, stats, modifiers),
      biomes: [
        for (final biome in township.registry.biomes)
          _biomeProgress(state, biome),
      ],
      suggestions: _suggestions(state, stats, modifiers),
    );
  }

  final TownshipStats stats;

  /// Working citizens: housing, scaled by happiness, then by health.
  final StatBreakdown population;
  final StatBreakdown happiness;
  final StatBreakdown education;
  final StatBreakdown storage;

  /// Resources the town stores or produces, in registry order.
  final List<ResourceBreakdown> resources;
  final List<BiomeProgress> biomes;

  /// The buildings that add the most working citizens per copy, best
  /// first. See [_suggestions].
  final List<BuildSuggestion> suggestions;

  /// The most suggestions the report makes.
  static const int maxSuggestions = 5;

  static List<ResourceBreakdown> _resources(
    GlobalState state,
    TownshipStats stats,
    TownshipModifiers modifiers,
  ) {
    final township = state.township;
    final producers = <MelvorId, Map<String, double>>{};
    for (final built in township.builtBuildings) {
      final deity =
          1 + township.getProductionModifierForBiome(built.biomeId) / 100;
      for (final MapEntry(key: resourceId, value: base)
          in built.provides.production.entries) {
        if (township.registry.resourceById(resourceId).depositsToBank) {
          continue;
        }
        // The formula of TownshipState.productionRatesPerHour.
        final amount =
            base *
            built.count *
            modifiers.productionMultiplier(resourceId, stats.education) *
            deity *
            built.efficiency /
            100;
        if (amount <= 0) continue;
        final biome = township.registry.biomeById(built.biomeId)?.name ?? '';
        final label =
            '${_buildingName(township, built.building.id)} '
            '($biome)';
        final byLabel = producers.putIfAbsent(resourceId, () => {});
        byLabel[label] = (byLabel[label] ?? 0) + amount;
      }
    }
    final rates = township.productionRatesPerHour(modifiers: modifiers);
    return [
      for (final resource in township.registry.resources)
        if (!resource.depositsToBank &&
            (township.resourceAmount(resource.id) > 0 ||
                (rates[resource.id] ?? 0) > 0))
          ResourceBreakdown(
            resource: resource,
            stored: township.resourceAmount(resource.id),
            maxAmount: township.maxResourceAmount(
              resource.id,
              stats.capacity(resource.storage),
            ),
            perHour: rates[resource.id] ?? 0,
            producers: _sorted([
              for (final MapEntry(:key, :value)
                  in (producers[resource.id] ?? const {}).entries)
                StatSource(key, value),
            ]),
            bonusPercent:
                stats.education +
                (modifiers.resourceProductionPercent[resource.id] ?? 0),
          ),
    ];
  }

  static BiomeProgress _biomeProgress(GlobalState state, TownshipBiome biome) {
    final township = state.township;
    var built = 0;
    var capacity = 0;
    for (final building in township.registry.buildingsForBiome(biome.id)) {
      built += township.buildingState(biome.id, building.id).count;
      capacity += building.maxUpgrades;
    }
    return BiomeProgress(
      biome: biome,
      built: built,
      capacity: capacity,
      lockReason: state.townshipBiomeLockReason(biome),
    );
  }

  /// For every building the town could build now (biome and tier open, not
  /// maxed), what one more copy adds to the working population, which
  /// drives Township XP and taxes. Building also restores the building's
  /// efficiency, so a damaged building's gain includes its repair.
  static List<BuildSuggestion> _suggestions(
    GlobalState state,
    TownshipStats stats,
    TownshipModifiers modifiers,
  ) {
    final township = state.township;
    final suggestions = <BuildSuggestion>[];
    for (final biome in township.registry.biomes) {
      if (!state.isTownshipBiomeUnlocked(biome)) continue;
      for (final building in township.activeBuildingsForBiome(biome.id)) {
        final unmet = state.unmetTownshipBuildingRequirements(
          building,
          stats: stats,
        );
        if (unmet.isNotEmpty) continue;
        if (township.buildingsRemaining(biome.id, building.id) <= 0) continue;
        final after = TownshipStats.calculate(
          township.withBuildingsAdded(biome.id, building.id, 1),
          modifiers: modifiers,
        );
        final gain = after.effectivePopulation - stats.effectivePopulation;
        if (gain <= 0) continue;
        suggestions.add(
          BuildSuggestion(
            biomeId: biome.id,
            building: building,
            populationGain: gain,
            happinessGain: after.happiness - stats.happiness,
            affordable: state.canAffordTownshipBuildingCosts(
              biome.id,
              building.id,
            ),
          ),
        );
      }
    }
    suggestions.sort((a, b) => b.populationGain.compareTo(a.populationGain));
    return suggestions.take(maxSuggestions).toList();
  }

  static double _seasonValue(TownshipSeason? season, String name) {
    final modifier = season?.modifiers.byName(name);
    if (modifier == null) return 0;
    return modifier.entries.fold<double>(0, (a, e) => a + e.value);
  }

  static String _buildingName(TownshipState township, MelvorId id) {
    final building = township.registry.buildingById(id);
    if (building == null) return id.localId;
    return township.registry.buildingDisplayName(
      building,
      township.selectedDeity,
    );
  }

  static List<StatSource> _sorted(List<StatSource> sources) =>
      sources..sort((a, b) => b.value.abs().compareTo(a.value.abs()));

  static String _signed(double value) {
    final rounded = value.round();
    return rounded >= 0 ? '+$rounded' : '$rounded';
  }
}
