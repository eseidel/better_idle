import 'dart:math';

import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/township.dart';
import 'package:logic/src/township_state.dart';
import 'package:meta/meta.dart';

/// Result of a township update containing the new state and produced GP.
class TownshipUpdateResult {
  const TownshipUpdateResult({
    required this.state,
    required this.gpProduced,
    required this.xpGained,
  });

  final TownshipState state;

  /// GP produced during this update (to be added to player currencies).
  final int gpProduced;

  /// XP gained during this update.
  final double xpGained;
}

/// Player-wide modifiers (equipment, potions, pets, shop) that adjust
/// [TownshipStats], resolved by `GlobalState.townshipModifiers`.
///
/// See `computeTownHappiness`, `computeTownEducation` and `getMaxStorage` in
/// Melvor's township.js.
@immutable
class TownshipModifiers {
  const TownshipModifiers({
    this.flatHappiness = 0,
    this.flatEducation = 0,
    this.maxStoragePercent = 0,
    this.gpProductionPercent = 0,
    this.taxPerCitizen = 0,
    this.repairCostPercent = 0,
    this.resourceProductionPercent = const {},
  });

  /// No modifiers.
  static const none = TownshipModifiers();

  /// Added to happiness before clamping.
  final int flatHappiness;

  /// Added to education before clamping.
  final int flatEducation;

  /// Percentage increase to maximum storage (10 = +10%).
  final int maxStoragePercent;

  /// Percentage change to the GP the town pays (`townshipGPProduction`).
  final int gpProductionPercent;

  /// Points added to the tax rate, a percentage of the GP each citizen
  /// yields (`townshipTaxPerCitizen`).
  final int taxPerCitizen;

  /// Percentage change to repair costs (-25 = 25% cheaper,
  /// `townshipRepairCost`).
  final double repairCostPercent;

  /// Percentage change to a resource's production, by resource
  /// (`townshipResourceProduction`). It adds to education.
  final Map<MelvorId, int> resourceProductionPercent;

  /// What multiplies [resourceId]'s production: education and the resource's
  /// own production modifier add up, as a percentage (Melvor:
  /// `Township.getResourceGainModifier`).
  double productionMultiplier(MelvorId resourceId, double education) =>
      1.0 + (education + (resourceProductionPercent[resourceId] ?? 0)) / 100.0;
}

/// Calculates computed township statistics from buildings and modifiers.
class TownshipStats {
  TownshipStats({
    required this.population,
    required this.happiness,
    required this.education,
    required this.health,
    required this.storage,
    required this.worship,
    this.taxRate = 0,
    this.gpProductionPercent = 0,
  });

  /// Calculates stats from current state and registry.
  factory TownshipStats.calculate(
    TownshipState state,
    TownshipRegistry registry, {
    TownshipModifiers modifiers = TownshipModifiers.none,
  }) {
    var population = basePopulation;
    var happiness = 0.0;
    var education = 0.0;
    // Use stored health from state (persisted value that can decrease/increase)
    var health = state.health;
    var storage = TownshipState.baseStorage;
    var worship = 0;

    // Sum up bonuses from all buildings in all biomes
    for (final biomeEntry in state.biomes.entries) {
      final biomeId = biomeEntry.key;
      final biomeState = biomeEntry.value;

      for (final buildingEntry in biomeState.buildings.entries) {
        final building = registry.buildingById(buildingEntry.key);
        if (building == null) continue;

        // Get biome-specific data for this building
        final biomeData = building.dataForBiome(biomeId);
        if (biomeData == null) continue;

        final buildingState = buildingEntry.value;
        final count = buildingState.count;
        final efficiencyMultiplier = buildingState.efficiency / 100.0;

        // Population bonus is not affected by efficiency
        population += biomeData.population * count;

        // Other bonuses are scaled by efficiency
        happiness += biomeData.happiness * count * efficiencyMultiplier;
        education += biomeData.education * count * efficiencyMultiplier;

        // Storage bonus is not affected by efficiency
        storage += biomeData.storage * count;
      }
    }

    // Apply season modifiers
    happiness += state.season.happinessModifier + modifiers.flatHappiness;
    education += state.season.educationModifier + modifiers.flatEducation;
    storage = max(
      1,
      (storage * (1 + modifiers.maxStoragePercent / 100)).floor(),
    );

    // Clamp values
    happiness = happiness.clamp(0, double.infinity);
    education = education.clamp(0, double.infinity);
    health = health.clamp(minHealth, maxHealth);
    worship = worship.clamp(0, 2000);

    // Township.taxRate: buildings (the Town Hall) plus the player's own
    // townshipTaxPerCitizen, capped.
    final taxRate =
        (state.buildingModifier('townshipTaxPerCitizen') +
                modifiers.taxPerCitizen)
            .floor()
            .clamp(0, maxTaxRate);

    return TownshipStats(
      population: population,
      happiness: happiness,
      education: education,
      health: health,
      storage: storage,
      worship: worship,
      taxRate: taxRate,
      gpProductionPercent: modifiers.gpProductionPercent,
    );
  }

  /// GP a citizen yields at a tax rate of 100%.
  static const int gpPerCitizen = 15;

  /// The tax rate never goes above this percentage (`Township.taxRate`).
  static const int maxTaxRate = 80;

  /// Base population when Township starts (matches Melvor Idle).
  static const int basePopulation = 7;

  /// Minimum health percentage (health can never fall below this).
  static const double minHealth = TownshipState.minHealth;

  /// Maximum health percentage.
  static const double maxHealth = TownshipState.maxHealth;

  final int population;
  final double happiness; // Can exceed 100%
  final double education; // Can exceed 100%
  final double health; // 0-100%
  final int storage;
  final int worship; // 0-2000

  /// Percent of [gpPerCitizen] each citizen pays per update: the Town Hall's
  /// `townshipTaxPerCitizen` plus the player's, capped at [maxTaxRate].
  final int taxRate;

  /// Percentage change to tax GP (`townshipGPProduction`).
  final int gpProductionPercent;

  /// The GP one hourly update pays: each current citizen yields
  /// [gpPerCitizen] GP at [taxRate], then `townshipGPProduction` (Melvor:
  /// `Township.getGPGainRate`).
  int get gpPerUpdate {
    if (taxRate <= 0) return 0;
    final gain = effectivePopulation * gpPerCitizen * taxRate / 100;
    return max(0, (gain * (1 + gpProductionPercent / 100)).floor());
  }

  /// Happiness modifier for XP (1% bonus per 1% happiness).
  double get happinessXpMultiplier => 1.0 + (happiness / 100.0);

  /// Education modifier for resource production (1% bonus per 1% education).
  double get educationProductionMultiplier => 1.0 + (education / 100.0);

  /// Health modifier for population (reduces if below maxHealth%).
  double get healthPopulationMultiplier => health / maxHealth;

  /// Effective population after health modifier.
  int get effectivePopulation =>
      (population * healthPopulationMultiplier).floor();
}

/// Processes building degradation for a single biome.
BiomeState _degradeBuildings(
  BiomeState biomeState,
  TownshipRegistry registry,
  Random random,
) {
  final newBuildings = <MelvorId, BuildingState>{};

  for (final entry in biomeState.buildings.entries) {
    final building = registry.buildingById(entry.key);
    final buildingState = entry.value;

    // Storage buildings don't degrade (canDegrade = false)
    if (building == null || !building.canDegrade) {
      newBuildings[entry.key] = buildingState;
      continue;
    }

    // Each building has a 25% chance to lose 1% efficiency (min 20%)
    var newEfficiency = buildingState.efficiency;
    for (var i = 0; i < buildingState.count; i++) {
      if (random.nextDouble() < 0.25) {
        newEfficiency = (newEfficiency - 1).clamp(20.0, 100.0);
      }
    }

    newBuildings[entry.key] = buildingState.copyWith(efficiency: newEfficiency);
  }

  return biomeState.copyWith(buildings: newBuildings);
}

/// Calculates resource production from all buildings.
Map<MelvorId, int> _calculateProduction(
  TownshipState state,
  TownshipRegistry registry,
  TownshipStats stats,
  TownshipModifiers modifiers,
) {
  final production = <MelvorId, int>{};

  for (final biomeEntry in state.biomes.entries) {
    final biomeId = biomeEntry.key;
    final biomeState = biomeEntry.value;

    // Get deity production modifier for this biome (e.g., 25 = +25%)
    final deityModifier = state.getProductionModifierForBiome(biomeId);
    final deityMultiplier = 1.0 + (deityModifier / 100.0);

    for (final buildingEntry in biomeState.buildings.entries) {
      final building = registry.buildingById(buildingEntry.key);
      if (building == null) continue;

      // Get biome-specific data for this building
      final biomeData = building.dataForBiome(biomeId);
      if (biomeData == null) continue;

      final buildingState = buildingEntry.value;
      final count = buildingState.count;
      final efficiencyMultiplier = buildingState.efficiency / 100.0;

      // Calculate production for each resource this building produces
      // Currencies (GP) are never produced; the town pays GP in taxes.
      for (final prodEntry in biomeData.production.entries) {
        final resourceId = prodEntry.key;
        if (registry.resourceById(resourceId).depositsToBank) continue;
        final baseAmount = prodEntry.value;

        // Production is scaled by:
        // - Building count
        // - Building efficiency
        // - Education bonus
        // - Deity worship bonus (per-biome)
        final amount =
            (baseAmount *
                    count *
                    efficiencyMultiplier *
                    modifiers.productionMultiplier(
                      resourceId,
                      stats.education,
                    ) *
                    deityMultiplier)
                .floor();

        production[resourceId] = (production[resourceId] ?? 0) + amount;
      }
    }
  }

  return production;
}

/// Processes a single Township update (called hourly).
///
/// Returns the updated state along with GP produced and XP gained.
/// [townshipLevel] is used to determine if health can decrease (level 15+).
TownshipUpdateResult processTownUpdate(
  TownshipState state,
  TownshipRegistry registry,
  Random random, {
  required int townshipLevel,
  TownshipModifiers modifiers = TownshipModifiers.none,
}) {
  // 1. Calculate current stats before degradation
  final stats = TownshipStats.calculate(state, registry, modifiers: modifiers);

  // 2. Apply building degradation
  final newBiomes = <MelvorId, BiomeState>{};
  for (final entry in state.biomes.entries) {
    newBiomes[entry.key] = _degradeBuildings(entry.value, registry, random);
  }

  // 3. Calculate resource production
  final production = _calculateProduction(state, registry, stats, modifiers);

  // 4. Add produced resources to storage. The town's tax pays the player
  // GP (Melvor: `Township.addResources`).
  final newResources = Map<MelvorId, int>.from(state.resources);
  final gpProduced = stats.gpPerUpdate;
  var totalStoredResources = newResources.values.fold<int>(0, (a, b) => a + b);

  for (final entry in production.entries) {
    final spaceAvailable = stats.storage - totalStoredResources;
    final amountToAdd = entry.value.clamp(0, spaceAvailable);
    if (amountToAdd > 0) {
      newResources[entry.key] = (newResources[entry.key] ?? 0) + amountToAdd;
      totalStoredResources += amountToAdd;
    }
  }

  // 5. Calculate XP gained (1 XP per effective citizen, modified by happiness)
  final xpGained = stats.effectivePopulation * stats.happinessXpMultiplier;

  // 6. Health decrease chance (25% chance to lose 1% at level 15+)
  var newHealth = state.health;
  if (townshipLevel >= 15 && random.nextDouble() < 0.25) {
    newHealth = (newHealth - 1).clamp(
      TownshipState.minHealth,
      TownshipState.maxHealth,
    );
  }

  // 7. Create updated state
  final newState = state.copyWith(
    biomes: newBiomes,
    resources: newResources,
    health: newHealth,
    worship: stats.worship.clamp(0, 2000),
  );

  return TownshipUpdateResult(
    state: newState,
    gpProduced: gpProduced,
    xpGained: xpGained,
  );
}

/// GP and Township XP one hourly update would give [state], before building
/// degradation and random effects.
///
/// Planners use this as the town's background income rate; the update
/// itself is [processTownUpdate].
({int gp, double xp}) townshipIncomePerUpdate(
  TownshipState state,
  TownshipRegistry registry, {
  TownshipModifiers modifiers = TownshipModifiers.none,
}) {
  final stats = TownshipStats.calculate(state, registry, modifiers: modifiers);
  return (
    gp: stats.gpPerUpdate,
    xp: stats.effectivePopulation * stats.happinessXpMultiplier,
  );
}
