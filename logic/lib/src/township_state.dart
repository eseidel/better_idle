import 'dart:math';

import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/township.dart';
import 'package:logic/src/tick.dart';
import 'package:logic/src/township_update.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:meta/meta.dart';

/// A building the town has built in one biome: what it provides there,
/// how many copies stand and the efficiency that scales them.
typedef BuiltBuilding = ({
  MelvorId biomeId,
  TownshipBuilding building,
  BuildingBiomeData provides,
  int count,
  double efficiency,
});

/// Resources that can be used for healing township health.
enum HealingResource {
  herbs(id: MelvorId('melvorF:Herbs')),
  potions(id: MelvorId('melvorF:Potions'));

  const HealingResource({required this.id});

  /// The MelvorId for this healing resource.
  final MelvorId id;
}

/// Ticks per hour (3600 seconds * 10 ticks/second).
const int ticksPerHour = 36000;

/// Ticks between casual task assignments (5 hours).
const int ticksPerCasualTask = ticksPerHour * 5;

/// The most casual tasks a town can have assigned at once.
const int maxActiveCasualTasks = 5;

/// State for a single building type in a biome.
@immutable
class BuildingState {
  const BuildingState({required this.count, this.efficiency = 100.0});

  const BuildingState.empty() : this(count: 0);

  factory BuildingState.fromJson(Map<String, dynamic> json) {
    return BuildingState(
      count: json['count'] as int,
      efficiency: (json['efficiency'] as num?)?.toDouble() ?? 100.0,
    );
  }

  /// Number of this building type built.
  final int count;

  /// Building efficiency (20-100%), degrades over time.
  final double efficiency;

  BuildingState copyWith({int? count, double? efficiency}) {
    return BuildingState(
      count: count ?? this.count,
      efficiency: efficiency ?? this.efficiency,
    );
  }

  Map<String, dynamic> toJson() {
    return {'count': count, if (efficiency != 100.0) 'efficiency': efficiency};
  }
}

/// State for a single biome containing buildings.
@immutable
class BiomeState {
  const BiomeState({this.buildings = const {}});

  const BiomeState.empty() : this();

  factory BiomeState.fromJson(Map<String, dynamic> json) {
    final buildingsJson = json['buildings'] as Map<String, dynamic>? ?? {};
    final buildings = <MelvorId, BuildingState>{};
    for (final entry in buildingsJson.entries) {
      buildings[MelvorId.fromJson(entry.key)] = BuildingState.fromJson(
        entry.value as Map<String, dynamic>,
      );
    }
    return BiomeState(buildings: buildings);
  }

  /// Buildings in this biome (buildingId -> state).
  final Map<MelvorId, BuildingState> buildings;

  /// Returns the state for a specific building, or empty if not built.
  BuildingState buildingState(MelvorId buildingId) {
    return buildings[buildingId] ?? const BuildingState.empty();
  }

  /// Returns the total count of a specific building type.
  int buildingCount(MelvorId buildingId) {
    return buildings[buildingId]?.count ?? 0;
  }

  BiomeState copyWith({Map<MelvorId, BuildingState>? buildings}) {
    return BiomeState(buildings: buildings ?? this.buildings);
  }

  /// Returns a copy with the building state updated. A building with no
  /// copies keeps an entry only while it is damaged: an upgrade not yet built
  /// decays in its predecessors' place.
  BiomeState withBuildingState(MelvorId buildingId, BuildingState state) {
    final newBuildings = Map<MelvorId, BuildingState>.from(buildings);
    if (state.count > 0 || state.efficiency < 100) {
      newBuildings[buildingId] = state;
    } else {
      newBuildings.remove(buildingId);
    }
    return BiomeState(buildings: newBuildings);
  }

  Map<String, dynamic> toJson() {
    return {
      if (buildings.isNotEmpty)
        'buildings': buildings.map(
          (key, value) => MapEntry(key.toJson(), value.toJson()),
        ),
    };
  }
}

/// State for a Township task (main or casual).
@immutable
class TownshipTaskState {
  const TownshipTaskState({
    required this.taskId,
    this.progress = const {},
    this.completed = false,
  });

  factory TownshipTaskState.fromJson(Map<String, dynamic> json) {
    final progressJson = json['progress'] as Map<String, dynamic>? ?? {};
    final progress = progressJson.map(
      (key, value) => MapEntry(key, value as int),
    );
    return TownshipTaskState(
      taskId: MelvorId.fromJson(json['taskId'] as String),
      progress: progress,
      completed: json['completed'] as bool? ?? false,
    );
  }

  final MelvorId taskId;

  /// Progress toward task requirements (requirement type -> current value).
  final Map<String, int> progress;

  /// Whether the task has been completed.
  final bool completed;

  TownshipTaskState copyWith({
    MelvorId? taskId,
    Map<String, int>? progress,
    bool? completed,
  }) {
    return TownshipTaskState(
      taskId: taskId ?? this.taskId,
      progress: progress ?? this.progress,
      completed: completed ?? this.completed,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'taskId': taskId.toJson(),
      if (progress.isNotEmpty) 'progress': progress,
      if (completed) 'completed': completed,
    };
  }
}

/// How many times [building]'s modifiers apply with the copies built across
/// [biomes] (see [TownshipBuilding.modifierScale]).
({double positive, double negative}) buildingModifierScale(
  TownshipBuilding building,
  Map<MelvorId, BiomeState> biomes,
) => TownshipBuilding.modifierScale(
  biomes.values.map((biome) {
    final state = biome.buildingState(building.id);
    return (count: state.count, efficiency: state.efficiency);
  }),
);

/// The conditional modifiers the buildings built across [biomes] give the
/// player (the abyssal labs'), each scaled like the building's modifiers.
/// Melvor adds them to the player's stats with the building's multipliers
/// (township.js `computeProvidedStats`, statProvider.js `addStatObject`).
List<ConditionalModifier> townshipConditionalModifiers(
  TownshipRegistry registry,
  Map<MelvorId, BiomeState> biomes,
) => [
  for (final building in registry.buildings)
    if (building.conditionalModifiers.isNotEmpty)
      if (buildingModifierScale(building, biomes) case final scale
          when scale.negative > 0)
        for (final conditional in building.conditionalModifiers)
          conditional.scaled(scale.positive, negative: scale.negative),
];

/// Complete Township state.
@immutable
class TownshipState {
  const TownshipState({
    required this.registry,
    this.biomes = const {},
    this.resources = const {},
    this.resourceCaps = const {},
    this.worshipId,
    this.health = 100.0,
    this.seasonId,
    this.previousSeasonId,
    this.seasonUpdatesRemaining = defaultSeasonLength,
    this.ticksUntilUpdate = ticksPerHour,
    this.tasks = const {},
    this.completedMainTasks = const {},
    this.activeCasualTasks = const [],
    this.casualTaskTicksRemaining = 0,
  });

  const TownshipState.empty() : this(registry: const TownshipRegistry.empty());

  /// Creates a new TownshipState with resources initialized to their starting
  /// amounts from the registry.
  factory TownshipState.initial(TownshipRegistry registry) {
    final resources = <MelvorId, int>{};
    for (final resource in registry.resources) {
      if (resource.startingAmount > 0) {
        resources[resource.id] = resource.startingAmount;
      }
    }
    return TownshipState(registry: registry, resources: resources);
  }

  factory TownshipState.fromJson(
    TownshipRegistry registry,
    Map<String, dynamic> json,
  ) {
    // Parse biomes
    final biomesJson = json['biomes'] as Map<String, dynamic>? ?? {};
    final biomes = <MelvorId, BiomeState>{};
    for (final entry in biomesJson.entries) {
      biomes[MelvorId.fromJson(entry.key)] = BiomeState.fromJson(
        entry.value as Map<String, dynamic>,
      );
    }

    // Parse resources
    final resourcesJson = json['resources'] as Map<String, dynamic>? ?? {};
    final resources = <MelvorId, int>{};
    for (final entry in resourcesJson.entries) {
      resources[MelvorId.fromJson(entry.key)] = entry.value as int;
    }

    // Parse tasks
    final tasksJson = json['tasks'] as Map<String, dynamic>? ?? {};
    final tasks = <MelvorId, TownshipTaskState>{};
    for (final entry in tasksJson.entries) {
      tasks[MelvorId.fromJson(entry.key)] = TownshipTaskState.fromJson(
        entry.value as Map<String, dynamic>,
      );
    }

    // Parse completed main tasks
    final completedJson = json['completedMainTasks'] as List<dynamic>? ?? [];
    final completedMainTasks = completedJson
        .map((e) => MelvorId.fromJson(e as String))
        .toSet();

    final capsJson = json['resourceCaps'] as Map<String, dynamic>? ?? {};
    final resourceCaps = {
      for (final MapEntry(:key, :value) in capsJson.entries)
        MelvorId.fromJson(key): value as int,
    };

    final activeCasualJson = json['activeCasualTasks'] as List<dynamic>? ?? [];
    final activeCasualTasks = activeCasualJson
        .map((e) => MelvorId.fromJson(e as String))
        .toList();

    return TownshipState(
      registry: registry,
      biomes: biomes,
      resources: resources,
      resourceCaps: resourceCaps,
      worshipId: json['worshipId'] != null
          ? MelvorId.fromJson(json['worshipId'] as String)
          : null,
      health: (json['health'] as num?)?.toDouble() ?? 100.0,
      seasonId: MelvorId.maybeFromJson(json['season'] as String?),
      previousSeasonId: MelvorId.maybeFromJson(
        json['previousSeason'] as String?,
      ),
      seasonUpdatesRemaining:
          json['seasonUpdatesRemaining'] as int? ?? defaultSeasonLength,
      ticksUntilUpdate: json['ticksUntilUpdate'] as int? ?? ticksPerHour,
      tasks: tasks,
      completedMainTasks: completedMainTasks,
      activeCasualTasks: activeCasualTasks,
      casualTaskTicksRemaining: json['casualTaskTicksRemaining'] as int? ?? 0,
    );
  }

  static TownshipState? maybeFromJson(TownshipRegistry registry, dynamic json) {
    if (json == null) return null;
    return TownshipState.fromJson(registry, json as Map<String, dynamic>);
  }

  /// The township registry containing all static data.
  final TownshipRegistry registry;

  /// Biome states (biomeId -> biome state).
  final Map<MelvorId, BiomeState> biomes;

  /// Township resources (resourceId -> amount).
  /// Note: GP is not stored here, it goes directly to player currencies.
  final Map<MelvorId, int> resources;

  /// The share of storage, in percent, each resource may fill; a resource
  /// not listed may fill all of it ([maxResourceCap]). Melvor: `cap` on
  /// `TownshipResource`.
  final Map<MelvorId, int> resourceCaps;

  /// The highest (and default) resource cap: all of storage.
  static const int maxResourceCap = 100;

  /// Selected deity for worship (null if none selected).
  final MelvorId? worshipId;

  /// Current town health percentage (20-100%).
  /// Health decreases over time at Township level 15+ and can be restored
  /// by converting Herbs or Potions.
  final double health;

  /// Town updates a season lasts when the data doesn't say (Melvor: 72).
  static const int defaultSeasonLength = 72;

  /// Chance in percent that an enabled rare season replaces the next one
  /// (Melvor: `RARE_SEASON_CHANCE`).
  static const int rareSeasonChance = 20;

  /// The current season's ID; null means the first season.
  final MelvorId? seasonId;

  /// The season before a rare one, which the cycle resumes from.
  final MelvorId? previousSeasonId;

  /// Town updates left in the current season.
  final int seasonUpdatesRemaining;

  /// The current season, or null without season data.
  TownshipSeason? get season =>
      (seasonId == null ? null : registry.seasonById(seasonId!)) ??
      registry.seasonByOrder(0);

  /// Ticks until the season changes: the updates left after this one, plus
  /// the time to the next update (Melvor: `Township.seasonTimeRemaining`).
  Tick get seasonTicksRemaining =>
      (seasonUpdatesRemaining - 1) * ticksPerHour + ticksUntilUpdate;

  /// Ticks remaining until the next town update.
  final Tick ticksUntilUpdate;

  /// Tracked progress for main and active casual tasks
  /// (taskId -> task state).
  final Map<MelvorId, TownshipTaskState> tasks;

  /// Set of completed main task IDs.
  final Set<MelvorId> completedMainTasks;

  /// Casual task IDs currently assigned, oldest first.
  final List<MelvorId> activeCasualTasks;

  /// Ticks until the next casual task is assigned. Zero means one is due
  /// now, so a new town gets its first casual task straight away.
  final Tick casualTaskTicksRemaining;

  /// Base storage capacity.
  static const int baseStorage = 50000;

  /// Minimum health percentage (health can never fall below this).
  static const double minHealth = 20;

  /// Maximum health percentage without `townshipHealth`
  /// ([TownshipModifiers.maxHealth]; Melvor's `BASE_MAX_HEALTH`).
  static const double maxHealth = 100;

  // ---------------------------------------------------------------------------
  // Computed Properties
  // ---------------------------------------------------------------------------

  /// Returns the state for a specific biome, or empty if not unlocked.
  BiomeState biomeState(MelvorId biomeId) {
    return biomes[biomeId] ?? const BiomeState.empty();
  }

  /// Returns the state for a specific building in a biome.
  BuildingState buildingState(MelvorId biomeId, MelvorId buildingId) {
    return biomeState(biomeId).buildingState(buildingId);
  }

  /// Returns true if a building in a biome needs repair (efficiency < 100).
  /// An upgrade not yet built can: it decays for the buildings under it
  /// (Melvor: `getRepairCostInBiomeForBuilding`).
  bool buildingNeedsRepair(MelvorId biomeId, MelvorId buildingId) {
    final state = buildingState(biomeId, buildingId);
    if (state.efficiency >= 100) return false;
    return state.count > 0 ||
        registry.buildingById(buildingId)?.upgradesFrom != null;
  }

  /// Whether any building in [biomeId] needs repair.
  bool biomeNeedsRepair(MelvorId biomeId) => biomeState(
    biomeId,
  ).buildings.keys.any((id) => buildingNeedsRepair(biomeId, id));

  /// How many more copies of [buildingId] [biomeId] has room for: up to
  /// its `maxUpgrades`, or without limit when it has none.
  int buildingsRemaining(MelvorId biomeId, MelvorId buildingId) {
    final maxUpgrades = registry.buildingById(buildingId)?.maxUpgrades ?? 0;
    if (maxUpgrades <= 0) return 1 << 31;
    return max(0, maxUpgrades - buildingState(biomeId, buildingId).count);
  }

  /// Adds [count] copies of [buildingId] to [biomeId]. Building restores
  /// the building to full efficiency (Melvor: `TownshipBiome.addBuildings`).
  TownshipState withBuildingsAdded(
    MelvorId biomeId,
    MelvorId buildingId,
    int count,
  ) {
    final biome = biomeState(biomeId);
    final current = biome.buildingState(buildingId);
    return withBiomeState(
      biomeId,
      biome.withBuildingState(
        buildingId,
        BuildingState(count: current.count + count),
      ),
    );
  }

  /// Restores the buildings in [biomeId] that [repair] picks to full
  /// efficiency.
  TownshipState withRepairs(MelvorId biomeId, bool Function(MelvorId) repair) {
    var biome = biomeState(biomeId);
    for (final MapEntry(key: id, value: state) in biomeState(
      biomeId,
    ).buildings.entries) {
      if (state.efficiency >= 100 || !repair(id)) continue;
      biome = biome.withBuildingState(id, state.copyWith(efficiency: 100));
    }
    return withBiomeState(biomeId, biome);
  }

  /// Returns the active buildings for a biome, filtering upgrade chains so
  /// only the current tier in each chain is shown.
  List<TownshipBuilding> activeBuildingsForBiome(MelvorId biomeId) {
    final all = registry.buildingsForBiome(biomeId)
      ..sort((a, b) => registry.compareBuildings(a.id, b.id));

    return all.where((building) {
      // If this building upgrades from another, only show it when the
      // predecessor is at max upgrades in this biome.
      if (building.upgradesFrom != null) {
        final predecessor = registry.buildingById(building.upgradesFrom!);
        if (predecessor != null && !isBuildingMaxed(biomeId, predecessor.id)) {
          return false;
        }
      }

      // If this building is at max in this biome AND has a successor valid
      // for this biome, hide it so the successor takes over.
      if (isBuildingMaxed(biomeId, building.id)) {
        final successorId = registry.upgradesTo[building.id];
        if (successorId != null) {
          final successor = registry.buildingById(successorId);
          if (successor != null && successor.canBuildInBiome(biomeId)) {
            return false;
          }
        }
      }

      return true;
    }).toList();
  }

  /// Every building the town has built, by biome, with what it provides
  /// there and the efficiency that scales it.
  Iterable<BuiltBuilding> get builtBuildings sync* {
    for (final MapEntry(key: biomeId, value: biome) in biomes.entries) {
      for (final MapEntry(key: id, value: state) in biome.buildings.entries) {
        if (state.count <= 0) continue;
        final building = registry.buildingById(id);
        final provides = building?.dataForBiome(biomeId);
        if (building == null || provides == null) continue;
        yield (
          biomeId: biomeId,
          building: building,
          provides: provides,
          count: state.count,
          efficiency: providedEfficiency(biomeId, building),
        );
      }
    }
  }

  /// The efficiency that scales what [building] provides in [biomeId]: that
  /// of the building its upgrade chain has reached there, so damage to an
  /// upgrade also lowers what the buildings under it provide (Melvor:
  /// `getCurrentBuildingInUpgradeChain`).
  double providedEfficiency(MelvorId biomeId, TownshipBuilding building) {
    var root = building;
    while (root.upgradesFrom != null) {
      final from = registry.buildingById(root.upgradesFrom!);
      if (from == null) break;
      root = from;
    }
    final biome = biomeState(biomeId);
    var current = root;
    var previous = root;
    while (true) {
      final nextId = registry.upgradesTo[previous.id];
      final next = nextId == null ? null : registry.buildingById(nextId);
      if (next == null) break;
      if (biome.buildingCount(next.id) > 0 ||
          biome.buildingCount(previous.id) == previous.maxUpgrades) {
        current = next;
      }
      previous = next;
    }
    return biome.buildingState(current.id).efficiency;
  }

  /// Whether [buildingId] has been built to its maximum in [biomeId] and has
  /// an upgrade, so its upgrade has taken over (Melvor:
  /// `hasBuildingBeenUpgraded`).
  bool hasBeenUpgraded(MelvorId biomeId, MelvorId buildingId) =>
      registry.upgradesTo[buildingId] != null &&
      isBuildingMaxed(biomeId, buildingId);

  /// Returns true if a building has reached its max upgrades in a biome.
  bool isBuildingMaxed(MelvorId biomeId, MelvorId buildingId) {
    final building = registry.buildingById(buildingId);
    if (building == null || building.maxUpgrades <= 0) return false;
    return buildingState(biomeId, buildingId).count >= building.maxUpgrades;
  }

  /// Returns the total count of a building across all biomes.
  int totalBuildingCount(MelvorId buildingId) {
    var count = 0;
    for (final biome in biomes.values) {
      count += biome.buildingCount(buildingId);
    }
    return count;
  }

  /// Returns the amount of a specific resource.
  int resourceAmount(MelvorId resourceId) {
    return resources[resourceId] ?? 0;
  }

  /// The share of storage, in percent, [resourceId] may fill.
  int resourceCap(MelvorId resourceId) =>
      resourceCaps[resourceId] ?? maxResourceCap;

  /// The most of [resourceId] the town keeps with [storage]: its
  /// [resourceCap] share, rounded down (Melvor: `getMaxResourceAmount`).
  int maxResourceAmount(MelvorId resourceId, int storage) =>
      storage * resourceCap(resourceId) ~/ maxResourceCap;

  /// Caps [resourceId] at [percent] of storage, clamped to 0-100 (Melvor:
  /// `setResourceCap`). The next town update discards any excess.
  TownshipState setResourceCap(MelvorId resourceId, int percent) {
    final cap = percent.clamp(0, maxResourceCap);
    final caps = Map<MelvorId, int>.from(resourceCaps);
    if (cap == maxResourceCap) {
      caps.remove(resourceId);
    } else {
      caps[resourceId] = cap;
    }
    return copyWith(resourceCaps: caps);
  }

  /// Throws away up to [amount] of [resourceId] to free storage (Melvor:
  /// `processYeet`).
  TownshipState discardResource(MelvorId resourceId, int amount) {
    final discarded = min(amount, resourceAmount(resourceId));
    if (discarded <= 0) return this;
    return removeResource(resourceId, discarded);
  }

  /// Returns the number of completed main tasks.
  int get completedMainTaskCount => completedMainTasks.length;

  /// The completed main tasks that belong to [realm] (Melvor:
  /// `getTasksCompletedInRealm`).
  int completedMainTaskCountIn(Realm realm) => registry.tasks
      .where(
        (task) => task.realm == realm && completedMainTasks.contains(task.id),
      )
      .length;

  /// Township stats from buildings and season alone, ignoring player
  /// modifiers. Prefer `GlobalState.townshipStats` for anything displayed or
  /// applied to the game.
  TownshipStats get unmodifiedStats => TownshipStats.calculate(this);

  /// Returns the selected deity for worship, or null if none selected.
  TownshipDeity? get selectedDeity {
    final id = worshipId;
    if (id == null) return null;
    return registry.deityById(id);
  }

  /// The resources filling normal storage (excluding currencies).
  int get totalResourcesStored => resourcesStoredIn(TownshipStorage.normal);

  /// The resources filling [kind] of storage (Melvor: `getUsedStorage`,
  /// `getUsedSoulStorage`).
  int resourcesStoredIn(TownshipStorage kind) {
    var total = 0;
    for (final resource in registry.resources) {
      if (!resource.depositsToBank && resource.storage == kind) {
        total += resourceAmount(resource.id);
      }
    }
    return total;
  }

  /// Calculates hourly production rates for all resources.
  /// Returns a map of resourceId -> production per hour.
  ///
  /// Pass the player's [modifiers] (`GlobalState.townshipModifiers`) to get
  /// the rates the hourly update really produces: education, which scales
  /// production, includes flat bonuses from equipment, potions and pets.
  Map<MelvorId, double> productionRatesPerHour({
    TownshipModifiers modifiers = TownshipModifiers.none,
  }) {
    final currentStats = TownshipStats.calculate(this, modifiers: modifiers);
    final production = <MelvorId, double>{};
    final deityMultipliers = <MelvorId, double>{};

    for (final built in builtBuildings) {
      // The selected deity's production bonus for the biome (25 = +25%).
      final deityMultiplier = deityMultipliers[built.biomeId] ??=
          1 + getProductionModifierForBiome(built.biomeId) / 100;

      for (final MapEntry(key: resourceId, value: baseAmount)
          in built.provides.production.entries) {
        // Currencies (GP) are never produced; the town pays GP in taxes.
        if (registry.resourceById(resourceId).depositsToBank) continue;
        // Melvor: getSingleResourceGainAmountInBiome. Education and the
        // resource's own modifier, the deity, then efficiency.
        final amount =
            baseAmount *
            built.count *
            modifiers.productionMultiplier(resourceId, currentStats.education) *
            deityMultiplier *
            built.efficiency /
            100;
        if (amount <= 0) continue;
        production[resourceId] = (production[resourceId] ?? 0) + amount;
      }
    }

    return production;
  }

  // ---------------------------------------------------------------------------
  // Task Methods
  // ---------------------------------------------------------------------------

  /// Returns the current progress for a task.
  /// Returns null if the task doesn't exist.
  TownshipTaskState? taskProgress(MelvorId taskId) => tasks[taskId];

  /// Updates progress for a task goal.
  TownshipState updateTaskProgress(
    MelvorId taskId,
    TaskGoalType goalType,
    MelvorId targetId,
    int amount,
  ) {
    final currentProgress = tasks[taskId] ?? TownshipTaskState(taskId: taskId);
    final goalKey = '${goalType.name}:${targetId.fullId}';
    final newProgress = Map<String, int>.from(currentProgress.progress);
    newProgress[goalKey] = (newProgress[goalKey] ?? 0) + amount;

    final updatedTasks = Map<MelvorId, TownshipTaskState>.from(tasks);
    updatedTasks[taskId] = currentProgress.copyWith(progress: newProgress);

    return copyWith(tasks: updatedTasks);
  }

  /// Gets the current progress toward a specific goal within a task.
  int getGoalProgress(MelvorId taskId, TaskGoal goal) {
    final progress = tasks[taskId];
    if (progress == null) return 0;
    final goalKey = '${goal.type.name}:${goal.id.fullId}';
    return progress.progress[goalKey] ?? 0;
  }

  /// Assigns a random casual task from [candidates], skipping any that are
  /// already active. Does nothing if [maxActiveCasualTasks] are active or no
  /// candidate is left.
  TownshipState assignCasualTask(
    Iterable<TownshipTask> candidates,
    Random random,
  ) {
    if (activeCasualTasks.length >= maxActiveCasualTasks) return this;
    final available = candidates
        .where((task) => !activeCasualTasks.contains(task.id))
        .toList();
    if (available.isEmpty) return this;
    final task = available[random.nextInt(available.length)];
    return copyWith(activeCasualTasks: [...activeCasualTasks, task.id]);
  }

  /// Removes an assigned casual task and discards its progress, so it starts
  /// fresh if assigned again.
  TownshipState removeCasualTask(MelvorId taskId) {
    return copyWith(
      activeCasualTasks: activeCasualTasks.where((id) => id != taskId).toList(),
      tasks: Map<MelvorId, TownshipTaskState>.from(tasks)..remove(taskId),
    );
  }

  // ---------------------------------------------------------------------------
  // Worship Methods
  // ---------------------------------------------------------------------------

  /// The buildings a new town starts with, one each, by biome (Melvor:
  /// `Township.addStartingBuildings`).
  static const List<({MelvorId biome, MelvorId building})> startingBuildings = [
    (biome: MelvorId('melvorF:Grasslands'), building: _basicShelter),
    (biome: MelvorId('melvorF:Grasslands'), building: _farmland),
    (biome: MelvorId('melvorF:Forest'), building: _woodcuttersCamp),
    (biome: MelvorId('melvorF:Mountains'), building: _minersPit),
  ];
  static const _basicShelter = MelvorId('melvorF:Basic_Shelter');
  static const _farmland = MelvorId('melvorF:Farmland');
  static const _woodcuttersCamp = MelvorId('melvorF:Woodcutters_Camp');
  static const _minersPit = MelvorId('melvorF:Miners_Pit');

  /// Selects a deity for worship.
  ///
  /// The first choice founds the town with its [startingBuildings].
  /// Changing from one deity to another tears down every building that
  /// provides worship and drops all other buildings to at most 50%
  /// efficiency (Melvor: `confirmChangeOfWorship`).
  TownshipState selectWorship(MelvorId deityId) {
    final deity = registry.deityById(deityId);
    if (deity == null) throw StateError('Unknown deity: $deityId');
    if (worshipId == null) {
      return _withStartingBuildings().copyWith(worshipId: deityId);
    }
    if (worshipId == deityId) return this;
    return copyWith(
      worshipId: deityId,
      biomes: {
        for (final MapEntry(key: biomeId, value: biome) in biomes.entries)
          biomeId: BiomeState(
            buildings: {
              for (final MapEntry(key: id, value: state)
                  in biome.buildings.entries)
                if ((registry
                            .buildingById(id)
                            ?.dataForBiome(biomeId)
                            ?.worship ??
                        0) <=
                    0)
                  id: state.copyWith(efficiency: min(state.efficiency, 50)),
            },
          ),
      },
    );
  }

  /// Adds each of [startingBuildings] the town doesn't have yet. A registry
  /// without one (a test fixture) skips it.
  TownshipState _withStartingBuildings() {
    var town = this;
    for (final (:biome, :building) in startingBuildings) {
      if (registry.biomeById(biome) == null) continue;
      if (registry.buildingById(building) == null) continue;
      if (town.buildingState(biome, building).count > 0) continue;
      town = town.withBiomeState(
        biome,
        town
            .biomeState(biome)
            .withBuildingState(building, const BuildingState(count: 1)),
      );
    }
    return town;
  }

  /// Most worship a town can have.
  static const int maxWorship = 2000;

  /// Worship the town's buildings provide (Statues, Chapels), each scaled by
  /// its efficiency, from 0 to [maxWorship] (Melvor: `computeWorship`).
  int get worship {
    var total = 0.0;
    for (final built in builtBuildings) {
      total += built.count * built.provides.worship * built.efficiency / 100;
    }
    return total.floor().clamp(0, maxWorship);
  }

  /// Returns the current worship percentage (0-100).
  double get worshipPercent => worship / maxWorship * 100;

  /// Gets the production modifier for a specific biome from the selected deity.
  /// Returns 0 if no deity is selected.
  /// The value is a percentage (e.g., 25 for +25%, -50 for -50%).
  double getProductionModifierForBiome(MelvorId biomeId) {
    final deityId = worshipId;
    if (deityId == null) return 0;

    final deity = registry.deityById(deityId);
    if (deity == null) return 0;

    return deity.productionModifierForBiome(
      biomeId,
      worshipPercent,
      seasonId: season?.id,
    );
  }

  /// Gets the building cost modifier from the selected deity.
  /// Returns 0 if no deity is selected.
  /// The value is a percentage (e.g., -25 for -25% cost).
  double getBuildingCostModifier() {
    final deityId = worshipId;
    if (deityId == null) return 0;

    final deity = registry.deityById(deityId);
    if (deity == null) return 0;

    return deity.buildingCostModifier(worshipPercent, seasonId: season?.id);
  }

  /// The total of modifier [name] that the town's buildings provide, such
  /// as the Town Hall's `townshipTaxPerCitizen` or the Farmers Market's
  /// `townshipRepairCost`. Unscoped entries count, plus those scoped to
  /// [actionId] (the Cemetery's `townshipResourceProduction` for Potions).
  ///
  /// Melvor adds these to the player's modifiers (township.js
  /// `addProvidedStats`); only Township reads them, so they are read here.
  /// See [TownshipBuilding.modifierScale] for how copies and efficiency
  /// scale each building's modifiers.
  double buildingModifier(String name, {MelvorId? actionId}) {
    var total = 0.0;
    for (final building in registry.buildings) {
      final modifier = building.modifiers.byName(name);
      if (modifier == null) continue;
      final scale = modifierScale(building);
      for (final entry in modifier.entries) {
        final scope = entry.scope;
        if (scope != null && (actionId == null || scope.actionId != actionId)) {
          continue;
        }
        final value = entry.value;
        total += value * (value >= 0 ? scale.positive : scale.negative);
      }
    }
    return total;
  }

  /// How many times [building]'s modifiers apply with the copies built
  /// across the town's biomes.
  ({double positive, double negative}) modifierScale(
    TownshipBuilding building,
  ) => buildingModifierScale(building, biomes);

  // ---------------------------------------------------------------------------
  // Building Cost Methods
  // ---------------------------------------------------------------------------

  /// The most building costs can be discounted, in percent (Melvor:
  /// `DECREASED_BUILDING_COST_CAP`).
  static const double buildingCostCap = -80;

  /// The total `townshipBuildingCost`: the deity's (with its season
  /// scaling) and the player's [TownshipModifiers.buildingCostPercent].
  double buildingCostPercent(TownshipModifiers modifiers) =>
      getBuildingCostModifier() + modifiers.buildingCostPercent;

  /// [quantity] of a resource with [costPercent] applied, the discount
  /// capped at [buildingCostCap] and rounded down (Melvor:
  /// `modifyBuildingResourceCost`).
  static int modifiedBuildingCost(int quantity, double costPercent) =>
      (quantity * (1 + max(costPercent, buildingCostCap) / 100)).floor();

  /// Whether [resourceId] is a currency (GP), which building cost
  /// modifiers never change.
  bool isCurrencyResource(MelvorId resourceId) =>
      Currency.isGpId(resourceId) ||
      registry.resources.any(
        (resource) => resource.id == resourceId && resource.type == 'Currency',
      );

  /// [baseCosts] with the building cost modifiers applied to every
  /// resource but GP (Melvor: `canAffordBuilding`, `subtractBuildingCosts`).
  Map<MelvorId, int> buildingCostsWithModifier(
    Map<MelvorId, int> baseCosts, {
    TownshipModifiers modifiers = TownshipModifiers.none,
  }) {
    final costPercent = buildingCostPercent(modifiers);
    if (costPercent == 0) return baseCosts;
    return {
      for (final MapEntry(key: id, value: quantity) in baseCosts.entries)
        id: isCurrencyResource(id)
            ? quantity
            : modifiedBuildingCost(quantity, costPercent),
    };
  }

  // ---------------------------------------------------------------------------
  // Repair Methods
  // ---------------------------------------------------------------------------

  /// What repairing [buildingId] in [biomeId] costs, by resource (Melvor:
  /// `getRepairCostInBiomeForBuilding` and
  /// `getSingleResourceRepairCostForBuilding`): each building cost, with
  /// the building cost modifiers, times the copies built and the share of
  /// efficiency lost, with `townshipRepairCost`, divided by 3, rounded down
  /// and at least 1.
  ///
  /// Nothing for a building at full efficiency or upgraded past (it no
  /// longer decays). An upgrade with no copies yet is repaired at its
  /// predecessor's count and costs.
  Map<MelvorId, int> repairCosts(
    MelvorId biomeId,
    MelvorId buildingId, {
    TownshipModifiers modifiers = TownshipModifiers.none,
  }) {
    var building = registry.buildingById(buildingId);
    if (building == null) return {};

    final bState = buildingState(biomeId, buildingId);
    if (bState.efficiency >= 100 || hasBeenUpgraded(biomeId, buildingId)) {
      return {};
    }

    var count = bState.count;
    if (count == 0) {
      final predecessorId = building.upgradesFrom;
      if (predecessorId == null) return {};
      building = registry.buildingById(predecessorId);
      if (building == null) return {};
      count = buildingState(biomeId, predecessorId).count;
    }

    final biomeData = building.dataForBiome(biomeId);
    if (biomeData == null) return {};

    final costPercent = buildingCostPercent(modifiers);
    final lost = 1 - bState.efficiency / 100;
    return {
      for (final MapEntry(key: id, value: quantity) in biomeData.costs.entries)
        id: max(
          1,
          ((modifiedBuildingCost(quantity, costPercent) * count * lost) *
                      (1 + modifiers.repairCostPercent / 100))
                  .floor() ~/
              3,
        ),
    };
  }

  /// What repairing every building in [biomeId] costs, by resource
  /// (Melvor: `getTotalRepairCostInBiome`).
  Map<MelvorId, int> biomeRepairCosts(
    MelvorId biomeId, {
    TownshipModifiers modifiers = TownshipModifiers.none,
  }) {
    final costs = <MelvorId, int>{};
    for (final buildingId in biomeState(biomeId).buildings.keys) {
      _addCosts(costs, repairCosts(biomeId, buildingId, modifiers: modifiers));
    }
    return costs;
  }

  /// What repairing every building in every biome costs, by resource.
  Map<MelvorId, int> totalRepairCosts({
    TownshipModifiers modifiers = TownshipModifiers.none,
  }) {
    final costs = <MelvorId, int>{};
    for (final biomeId in biomes.keys) {
      _addCosts(costs, biomeRepairCosts(biomeId, modifiers: modifiers));
    }
    return costs;
  }

  /// Whether every cost of [buildingId] in [biomeId] is a currency or a
  /// resource kept in [storage], which picks the buildings a storage's
  /// Repair All covers (Melvor: `getTotalRepairCostForStorage`).
  bool repairsFromStorage(
    MelvorId biomeId,
    MelvorId buildingId,
    TownshipStorage storage,
  ) {
    final costs = registry
        .buildingById(buildingId)
        ?.dataForBiome(biomeId)
        ?.costs;
    if (costs == null) return false;
    return costs.keys.every(
      (id) =>
          isCurrencyResource(id) ||
          registry.resourceById(id).storage == storage,
    );
  }

  /// What repairing every building that [repairsFromStorage] [storage]
  /// costs, by resource (Melvor: `getTotalRepairCostForStorage`).
  Map<MelvorId, int> storageRepairCosts(
    TownshipStorage storage, {
    TownshipModifiers modifiers = TownshipModifiers.none,
  }) {
    final costs = <MelvorId, int>{};
    for (final MapEntry(key: biomeId, value: biome) in biomes.entries) {
      for (final buildingId in biome.buildings.keys) {
        if (!repairsFromStorage(biomeId, buildingId, storage)) continue;
        _addCosts(
          costs,
          repairCosts(biomeId, buildingId, modifiers: modifiers),
        );
      }
    }
    return costs;
  }

  static void _addCosts(Map<MelvorId, int> into, Map<MelvorId, int> costs) {
    for (final MapEntry(:key, :value) in costs.entries) {
      into[key] = (into[key] ?? 0) + value;
    }
  }

  /// Returns true if any building needs repair.
  bool get hasAnyBuildingNeedingRepair => biomes.keys.any(biomeNeedsRepair);

  // ---------------------------------------------------------------------------
  // State Updates
  // ---------------------------------------------------------------------------

  TownshipState copyWith({
    Map<MelvorId, BiomeState>? biomes,
    Map<MelvorId, int>? resources,
    Map<MelvorId, int>? resourceCaps,
    MelvorId? worshipId,
    double? health,
    MelvorId? seasonId,
    MelvorId? previousSeasonId,
    int? seasonUpdatesRemaining,
    Tick? ticksUntilUpdate,
    Map<MelvorId, TownshipTaskState>? tasks,
    Set<MelvorId>? completedMainTasks,
    List<MelvorId>? activeCasualTasks,
    Tick? casualTaskTicksRemaining,
  }) {
    return TownshipState(
      registry: registry,
      biomes: biomes ?? this.biomes,
      resources: resources ?? this.resources,
      resourceCaps: resourceCaps ?? this.resourceCaps,
      worshipId: worshipId ?? this.worshipId,
      health: health ?? this.health,
      seasonId: seasonId ?? this.seasonId,
      previousSeasonId: previousSeasonId ?? this.previousSeasonId,
      seasonUpdatesRemaining:
          seasonUpdatesRemaining ?? this.seasonUpdatesRemaining,
      ticksUntilUpdate: ticksUntilUpdate ?? this.ticksUntilUpdate,
      tasks: tasks ?? this.tasks,
      completedMainTasks: completedMainTasks ?? this.completedMainTasks,
      activeCasualTasks: activeCasualTasks ?? this.activeCasualTasks,
      casualTaskTicksRemaining:
          casualTaskTicksRemaining ?? this.casualTaskTicksRemaining,
    );
  }

  /// Returns a copy with the biome state updated.
  TownshipState withBiomeState(MelvorId biomeId, BiomeState state) {
    final newBiomes = Map<MelvorId, BiomeState>.from(biomes);
    newBiomes[biomeId] = state;
    return copyWith(biomes: newBiomes);
  }

  /// Returns a copy with resources added.
  TownshipState addResource(MelvorId resourceId, int amount) {
    final newResources = Map<MelvorId, int>.from(resources);
    newResources[resourceId] = (newResources[resourceId] ?? 0) + amount;
    return copyWith(resources: newResources);
  }

  /// Returns a copy with resources removed.
  /// Throws if insufficient resources.
  TownshipState removeResource(MelvorId resourceId, int amount) {
    final current = resources[resourceId] ?? 0;
    if (current < amount) {
      throw StateError('Insufficient $resourceId: have $current, need $amount');
    }
    final newResources = Map<MelvorId, int>.from(resources);
    final newAmount = current - amount;
    if (newAmount > 0) {
      newResources[resourceId] = newAmount;
    } else {
      newResources.remove(resourceId);
    }
    return copyWith(resources: newResources);
  }

  /// Counts down one town update of the season and, when it ends, moves to
  /// the next. Each rare season in [rareSeasonOrders] (enabled by an
  /// `enable*Season` modifier) rolls [rareSeasonChance]% to come next
  /// instead, the last success winning; after a rare season the cycle
  /// resumes from the season before it (Melvor: `Township.tickSeason`).
  TownshipState tickSeason(
    Random random, {
    List<int> rareSeasonOrders = const [],
  }) {
    if (seasonUpdatesRemaining > 1) {
      return copyWith(seasonUpdatesRemaining: seasonUpdatesRemaining - 1);
    }
    final current = season;
    var order = current?.order ?? 0;
    var previous = previousSeasonId;
    var rare = false;
    for (final rareOrder in rareSeasonOrders) {
      if (random.nextDouble() * 100 < rareSeasonChance) {
        order = rareOrder;
        previous = current?.id;
        rare = true;
      }
    }
    if (!rare) {
      if (order > 3) {
        order =
            (previous == null ? null : registry.seasonById(previous))?.order ??
            0;
      }
      order = order < 3 ? order + 1 : 0;
    }
    final next = registry.seasonByOrder(order);
    return copyWith(
      seasonId: next?.id,
      previousSeasonId: previous,
      seasonUpdatesRemaining: next?.seasonLength ?? defaultSeasonLength,
    );
  }

  // ---------------------------------------------------------------------------
  // Health / Healing Methods
  // ---------------------------------------------------------------------------

  /// Returns the amount of a healing resource currently stored.
  int healingResourceAmount(HealingResource resource) =>
      resourceAmount(resource.id);

  /// Returns the hourly production rate for a healing resource.
  double healingResourceProductionPerHour(
    HealingResource resource, {
    TownshipModifiers modifiers = TownshipModifiers.none,
  }) => productionRatesPerHour(modifiers: modifiers)[resource.id] ?? 0;

  /// Returns the cost in resource to heal 1% health: 10% of the hourly
  /// production rate, rounded down, at least 1 (Melvor:
  /// `getIncreaseHealthCost`).
  int costPerHealthPercent(
    HealingResource resource, {
    TownshipModifiers modifiers = TownshipModifiers.none,
  }) {
    final rate = healingResourceProductionPerHour(
      resource,
      modifiers: modifiers,
    );
    return max((rate / 10).floor(), 1);
  }

  /// Returns the maximum health percent that can be gained with the resource.
  /// Returns 0 if no resource available or no production.
  int maxHealableWith(
    HealingResource resource, {
    TownshipModifiers modifiers = TownshipModifiers.none,
  }) {
    final amount = healingResourceAmount(resource);
    if (amount == 0) return 0;
    final costPer = costPerHealthPercent(resource, modifiers: modifiers);
    if (costPer == 0) return 0;
    final maxFromResources = amount ~/ costPer;
    final healthNeeded = (modifiers.maxHealth - health).ceil();
    return maxFromResources.clamp(0, healthNeeded);
  }

  /// Heals the town using the specified healing resource.
  /// [amount] is the number of health percent to restore.
  /// Throws if insufficient resources.
  TownshipState healWith(
    HealingResource resource,
    int amount, {
    TownshipModifiers modifiers = TownshipModifiers.none,
  }) {
    if (amount <= 0) return this;
    final cost = costPerHealthPercent(resource, modifiers: modifiers) * amount;
    final available = healingResourceAmount(resource);
    if (available < cost) {
      throw StateError(
        'Insufficient ${resource.name}: have $available, need $cost',
      );
    }
    final newHealth = (health + amount).clamp(minHealth, modifiers.maxHealth);
    return removeResource(resource.id, cost).copyWith(health: newHealth);
  }

  /// Clears the worship selection.
  TownshipState clearWorship() {
    return TownshipState(
      registry: registry,
      biomes: biomes,
      resources: resources,
      resourceCaps: resourceCaps,
      health: health,
      seasonId: seasonId,
      previousSeasonId: previousSeasonId,
      seasonUpdatesRemaining: seasonUpdatesRemaining,
      ticksUntilUpdate: ticksUntilUpdate,
      tasks: tasks,
      completedMainTasks: completedMainTasks,
      activeCasualTasks: activeCasualTasks,
      casualTaskTicksRemaining: casualTaskTicksRemaining,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (biomes.isNotEmpty)
        'biomes': biomes.map(
          (key, value) => MapEntry(key.toJson(), value.toJson()),
        ),
      if (resources.isNotEmpty)
        'resources': resources.map(
          (key, value) => MapEntry(key.toJson(), value),
        ),
      if (resourceCaps.isNotEmpty)
        'resourceCaps': resourceCaps.map(
          (key, value) => MapEntry(key.toJson(), value),
        ),
      if (worshipId != null) 'worshipId': worshipId!.toJson(),
      if (health != 100.0) 'health': health,
      if (seasonId != null) 'season': seasonId!.toJson(),
      if (previousSeasonId != null)
        'previousSeason': previousSeasonId!.toJson(),
      if (seasonUpdatesRemaining != defaultSeasonLength)
        'seasonUpdatesRemaining': seasonUpdatesRemaining,
      if (ticksUntilUpdate != ticksPerHour)
        'ticksUntilUpdate': ticksUntilUpdate,
      if (tasks.isNotEmpty)
        'tasks': tasks.map(
          (key, value) => MapEntry(key.toJson(), value.toJson()),
        ),
      if (completedMainTasks.isNotEmpty)
        'completedMainTasks': completedMainTasks
            .map((e) => e.toJson())
            .toList(),
      if (activeCasualTasks.isNotEmpty)
        'activeCasualTasks': activeCasualTasks.map((e) => e.toJson()).toList(),
      if (casualTaskTicksRemaining != 0)
        'casualTaskTicksRemaining': casualTaskTicksRemaining,
    };
  }
}
