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
    this.buildingCostPercent = 0,
    this.resourceProductionPercent = const {},
    this.minimumEfficiency = 0,
    this.rareSeasonOrders = const [],
    this.maxSoulStoragePercent = 0,
    this.healthBonus = 0,
    this.disableHealthDegradation = false,
    this.xpPercent = 0,
  });

  /// No modifiers.
  static const none = TownshipModifiers();

  /// Added to happiness before clamping.
  final int flatHappiness;

  /// Added to education before clamping.
  final int flatEducation;

  /// Percentage increase to maximum storage (10 = +10%).
  final int maxStoragePercent;

  /// Percentage increase to maximum soul storage
  /// (`townshipMaxSoulStorage`).
  final int maxSoulStoragePercent;

  /// Percentage change to the GP the town pays (`townshipGPProduction`).
  final int gpProductionPercent;

  /// Points added to the tax rate, a percentage of the GP each citizen
  /// yields (`townshipTaxPerCitizen`).
  final int taxPerCitizen;

  /// Percentage change to repair costs (-25 = 25% cheaper,
  /// `townshipRepairCost`).
  final double repairCostPercent;

  /// Percentage change to building costs from the player's sources
  /// (skillcapes and the like, `townshipBuildingCost`); the deity's is
  /// added by [TownshipState.buildingCostPercent].
  final int buildingCostPercent;

  /// Percentage change to a resource's production, by resource
  /// (`townshipResourceProduction`). It adds to education.
  final Map<MelvorId, double> resourceProductionPercent;

  /// The rare seasons the player's `enable*Season` modifiers allow, by
  /// season order: 4 Nightfall, 5 Solar Eclipse, 6 Lemon, 7 Eternal
  /// Darkness (Melvor: `Township.tickSeason`).
  final List<int> rareSeasonOrders;

  /// Points added to the 20% floor that decay cannot take a building below
  /// (`minimumTownshipBuildingEfficiency`).
  final int minimumEfficiency;

  /// Points added to the town's maximum health (`townshipHealth`,
  /// Township.maxHealth).
  final int healthBonus;

  /// Whether the town's health never decays
  /// (`disableTownshipHealthDegradation`, Township.applyPreTickTownUpdates).
  final bool disableHealthDegradation;

  /// Township's XP modifier percent: skillXP scoped to it plus
  /// nonCombatSkillXP (Skill.getXPModifier). The hourly XP goes through
  /// Skill.modifyXP (`Township.tick` calls `this.addXP`).
  final num xpPercent;

  /// The town's maximum health percentage: 100 plus [healthBonus].
  double get maxHealth => TownshipState.maxHealth + healthBonus;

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
    this.soulStorage = 1,
    this.fortification = 0,
  });

  /// Calculates stats from the town's buildings and the player's modifiers.
  factory TownshipStats.calculate(
    TownshipState state, {
    TownshipModifiers modifiers = TownshipModifiers.none,
  }) {
    // Melvor: computeTownHappiness, computeTownPopulation,
    // computeTownEducation, computeBuildingStorage, computeSoulStorage and
    // computeFortification. What each building provides is scaled by the
    // efficiency of its upgrade chain.
    var basePopulation = 0.0;
    var happiness = 0.0;
    var education = 0.0;
    var buildingStorage = 0.0;
    var buildingSoulStorage = 0.0;
    var fortification = 0.0;
    for (final built in state.builtBuildings) {
      final scale = built.count * built.efficiency / 100;
      basePopulation += built.provides.population * scale;
      happiness += built.provides.happiness * scale;
      education += built.provides.education * scale;
      buildingStorage += built.provides.storage * scale;
      buildingSoulStorage += built.provides.soulStorage * scale;
      fortification += built.provides.fortification * scale;
    }

    // The season's happiness and education arrive through [modifiers].
    happiness += modifiers.flatHappiness;
    education += modifiers.flatEducation;
    // Education can go negative (Winter) and then slows production.
    education = education.floorToDouble();

    // Happiness scales the population, and can shrink it when negative.
    final population = max(0, (basePopulation * (1 + happiness / 100)).floor());

    final storage = max(
      1,
      ((TownshipState.baseStorage + buildingStorage.floor()) *
              (1 + modifiers.maxStoragePercent / 100))
          .floor(),
    );
    // getMaxSoulStorage: there is no base soul storage.
    final soulStorage = max(
      1,
      (buildingSoulStorage.floor() *
              (1 + modifiers.maxSoulStoragePercent / 100))
          .floor(),
    );
    final health = state.health.clamp(minHealth, modifiers.maxHealth);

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
      worship: state.worship,
      taxRate: taxRate,
      gpProductionPercent: modifiers.gpProductionPercent,
      soulStorage: soulStorage,
      fortification: fortification,
    );
  }

  /// GP a citizen yields at a tax rate of 100%.
  static const int gpPerCitizen = 15;

  /// The tax rate never goes above this percentage (`Township.taxRate`).
  static const int maxTaxRate = 80;

  /// Minimum health percentage (health can never fall below this).
  static const double minHealth = TownshipState.minHealth;

  /// Maximum health percentage without `townshipHealth`
  /// ([TownshipModifiers.maxHealth]).
  static const double maxHealth = TownshipState.maxHealth;

  /// Citizens the buildings house, scaled by happiness.
  final int population;

  /// Percent; above 100 or below 0 scales [population] the same way.
  final double happiness;
  final double education; // Can exceed 100%
  final double health; // 0-100%
  final int storage;
  final int worship; // 0-2000

  /// Most abyssal resources the town can hold, together.
  final int soulStorage;

  /// Fortification, in percent, the buildings provide.
  final double fortification;

  /// [fortification] scaled by health, never negative (Melvor:
  /// `currentFortification`). Abyssal tiers need it.
  double get currentFortification => max(0, fortification * health / 100);

  /// The capacity of [kind] of storage.
  int capacity(TownshipStorage kind) => switch (kind) {
    TownshipStorage.normal => storage,
    TownshipStorage.soul => soulStorage,
  };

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

  /// Education modifier for resource production (1% bonus per 1% education).
  double get educationProductionMultiplier => 1.0 + (education / 100.0);

  /// Citizens who work and pay taxes: [population] at the town's health
  /// (Melvor: `currentPopulation`). It is also the XP each update gives.
  int get effectivePopulation => (population * health / 100).floor();
}

/// Chance per update that each built building loses efficiency.
const double _decayChance = 0.25;

/// Lowest efficiency decay leaves a building at, before modifiers.
const double _minimumEfficiency = 20;

/// Each building type in each biome has one chance to lose 1% efficiency,
/// unless it cannot degrade or its upgrade has taken over (Melvor:
/// `reduceAllBuildingEfficiency`). A maxed building's upgrade decays even
/// before any is built, since Melvor adds it to the biome with no copies
/// (`buildBuilding`) and its efficiency is what the chain provides at.
Map<MelvorId, BiomeState> _decayBuildings(
  TownshipState state,
  Random random,
  TownshipModifiers modifiers,
) {
  final floor = _minimumEfficiency + modifiers.minimumEfficiency;
  return {
    for (final MapEntry(key: biomeId, value: biome) in state.biomes.entries)
      biomeId: _decayCandidates(state, biomeId, biome)
          .where((id) => _decays(state, biomeId, id, random))
          .fold(biome, (decayed, id) {
            final building = decayed.buildingState(id);
            return decayed.withBuildingState(
              id,
              building.copyWith(
                efficiency: max(floor, building.efficiency - 1),
              ),
            );
          }),
  };
}

/// The buildings in [biome] that can decay: those it has, plus each maxed
/// building's upgrade, built or not.
Iterable<MelvorId> _decayCandidates(
  TownshipState state,
  MelvorId biomeId,
  BiomeState biome,
) sync* {
  yield* biome.buildings.keys;
  for (final MapEntry(key: id, value: building) in biome.buildings.entries) {
    final upgradeId = state.registry.upgradesTo[id];
    if (upgradeId == null || biome.buildings.containsKey(upgradeId)) continue;
    final upgrade = state.registry.buildingById(upgradeId);
    if (upgrade == null || !upgrade.canBuildInBiome(biomeId)) continue;
    if (state.isBuildingMaxed(biomeId, id) && building.count > 0) {
      yield upgradeId;
    }
  }
}

bool _decays(
  TownshipState state,
  MelvorId biomeId,
  MelvorId buildingId,
  Random random,
) {
  final building = state.registry.buildingById(buildingId);
  if (building == null || !building.canDegrade) return false;
  if (state.hasBeenUpgraded(biomeId, buildingId)) return false;
  return random.nextDouble() < _decayChance;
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
  final stats = TownshipStats.calculate(state, modifiers: modifiers);

  // 2. Apply building decay
  final newBiomes = _decayBuildings(state, random, modifiers);

  // 3. Calculate resource production
  final production = state.productionRatesPerHour(modifiers: modifiers);

  // 4. Add produced resources to storage, in resource order: each gets what
  // fits in the storage left, then is held to its cap, which also discards
  // any excess left by a lowered cap. The town's tax pays the player GP
  // (Melvor: `Township.addResources`).
  // Each resource fills its own storage, normal or soul
  // (`getMaxRawCreationAmount`).
  final newResources = Map<MelvorId, int>.from(state.resources);
  final gpProduced = stats.gpPerUpdate;
  final used = {
    for (final kind in TownshipStorage.values)
      kind: state.resourcesStoredIn(kind),
  };
  for (final resource in registry.resources) {
    if (resource.depositsToBank) continue;
    final capacity = stats.capacity(resource.storage);
    final before = newResources[resource.id] ?? 0;
    final produced = (production[resource.id] ?? 0.0).floor();
    final room = max<int>(0, capacity - used[resource.storage]!);
    final added = before + min<int>(produced, room);
    final after = min<int>(
      added,
      state.maxResourceAmount(resource.id, capacity),
    );
    if (after == before) continue;
    if (after > 0) {
      newResources[resource.id] = after;
    } else {
      newResources.remove(resource.id);
    }
    used[resource.storage] = used[resource.storage]! + after - before;
  }

  // 5. Township XP.
  final xpGained = _xpPerUpdate(stats, modifiers);

  // 6. Health decrease chance (25% chance to lose 1% at level 15+), unless
  // disableTownshipHealthDegradation (Township.applyPreTickTownUpdates).
  var newHealth = state.health;
  if (townshipLevel >= 15 &&
      random.nextDouble() < 0.25 &&
      !modifiers.disableHealthDegradation) {
    newHealth = (newHealth - 1).clamp(
      TownshipState.minHealth,
      modifiers.maxHealth,
    );
  }

  // 7. Create updated state; the season ticks last (Melvor: `tick`).
  final newState = state
      .copyWith(biomes: newBiomes, resources: newResources, health: newHealth)
      .tickSeason(random, rareSeasonOrders: modifiers.rareSeasonOrders);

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
  final stats = TownshipStats.calculate(state, modifiers: modifiers);
  return (gp: stats.gpPerUpdate, xp: _xpPerUpdate(stats, modifiers));
}

/// One XP per current citizen (Melvor: `baseXPRate`), after Township's XP
/// modifiers: `Township.tick` grants it through `this.addXP`, so
/// Skill.modifyXP applies.
double _xpPerUpdate(TownshipStats stats, TownshipModifiers modifiers) =>
    stats.effectivePopulation * (1 + modifiers.xpPercent / 100);
