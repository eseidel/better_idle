import 'package:logic/src/agility_state.dart';
import 'package:logic/src/astrology_state.dart';
import 'package:logic/src/cartography.dart';
import 'package:logic/src/cartography_state.dart';
import 'package:logic/src/combat_effects/merged_applicator.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart'
    show EffectApplicator;
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/game_mode.dart';
import 'package:logic/src/data/item_synergies.dart';
import 'package:logic/src/data/items.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/data/township.dart'
    show TownshipDeity, TownshipSeason;
import 'package:logic/src/data/world_map.dart' show PointOfInterest;
import 'package:logic/src/skill_tree_state.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/township_state.dart'
    show BiomeState, townshipConditionalModifiers;
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/global_mastery_bonuses.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// Summing a data set's entries for a query.
extension ModifierDataSetSum on ModifierDataSet {
  /// The entries for modifier [name] that apply to [query], added up.
  num sum(String name, ModifierQuery query) {
    num total = 0;
    for (final modifier in modifiers) {
      if (modifier.name != name) continue;
      for (final entry in modifier.entries) {
        if (query.matches(entry.scope)) total += entry.value;
      }
    }
    return total;
  }
}

/// The scope a modifier is asked for: which skill, action, item, category
/// and currency the caller is acting on. A modifier entry applies when
/// every field its scope names matches.
@immutable
class ModifierQuery {
  const ModifierQuery({
    this.skillId,
    this.actionId,
    this.itemId,
    this.categoryId,
    this.currencyId,
    this.anyCurrency = false,
    this.subcategoryIds = const {},
    this.effectGroups = const {},
    this.realm = Realm.melvor,
    this.damageType = DamageType.normal,
  });

  final MelvorId? skillId;
  final MelvorId? actionId;
  final MelvorId? itemId;
  final MelvorId? categoryId;

  /// The currency being gained or spent: an entry scoped to a currency
  /// (`currencyGain` for Slayer Coins) applies only to that currency
  /// (Melvor: `Currency.modQuery`).
  final MelvorId? currencyId;

  /// Whether entries scoped to any currency apply, totalling every
  /// currency's (a guard before asking per currency).
  final bool anyCurrency;

  /// The subcategories of the action: an entry scoped to a subcategory
  /// applies only when it is one of these.
  final Set<MelvorId> subcategoryIds;

  /// Combat effect groups the query is for: an entry scoped to an effect
  /// group applies only when its group is one of these.
  final Set<MelvorId> effectGroups;

  /// The realm the query is made in: the action's realm. A modifier scoped
  /// to a realm applies only there, so an abyssal mastery bonus never
  /// speeds up a Melvor action.
  final Realm realm;

  /// The damage type the query is for: the character's own, or for
  /// resistance the attacker's. A modifier scoped to a damage type applies
  /// only to it, so Abyssal resistance never reduces Normal damage
  /// (`DamageType.modQuery`).
  final DamageType damageType;

  /// Whether an entry with [scope] applies to this query.
  bool matches(ModifierScope? scope) {
    if (scope == null) return true; // Global modifier

    // Each scope field acts as a filter - if specified, it must match
    final effectGroup = scope.effectGroupId;
    if (effectGroup != null && !effectGroups.contains(effectGroup)) {
      return false;
    }
    if (scope.realmId != null && scope.realmId != realm.id) return false;
    final damageTypeId = scope.damageTypeId;
    if (damageTypeId != null && damageTypeId != damageType.id) return false;
    if (scope.skillId != null && scope.skillId != skillId) return false;
    if (scope.actionId != null && scope.actionId != actionId) return false;
    if (scope.itemId != null && scope.itemId != itemId) return false;
    if (scope.categoryId != null && scope.categoryId != categoryId) {
      return false;
    }
    if (scope.currencyId != null &&
        !anyCurrency &&
        scope.currencyId != currencyId) {
      return false;
    }
    final subcategory = scope.subcategoryId;
    if (subcategory != null && !subcategoryIds.contains(subcategory)) {
      return false;
    }

    return true;
  }

  /// Scope matching for mastery bonuses, whose action scope is a template
  /// filled in with the action being performed.
  bool matchesMastery(ModifierScope? scope) {
    if (scope == null) return true;

    // For autoScopeToAction = true, the actionId in scope is a template
    // placeholder. We only check skillId and categoryId.
    if (scope.realmId != null && scope.realmId != realm.id) return false;
    if (scope.skillId != null && scope.skillId != skillId) return false;
    if (scope.categoryId != null && scope.categoryId != categoryId) {
      return false;
    }

    // itemId scope still applies (e.g., for item-specific bonuses)
    if (scope.itemId != null && scope.itemId != itemId) return false;
    if (scope.currencyId != null &&
        !anyCurrency &&
        scope.currencyId != currencyId) {
      return false;
    }
    final subcategory = scope.subcategoryId;
    if (subcategory != null && !subcategoryIds.contains(subcategory)) {
      return false;
    }

    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is ModifierQuery &&
      other.skillId == skillId &&
      other.actionId == actionId &&
      other.itemId == itemId &&
      other.categoryId == categoryId &&
      other.currencyId == currencyId &&
      other.anyCurrency == anyCurrency &&
      other.realm == realm &&
      other.damageType == damageType &&
      _sameSet(other.subcategoryIds, subcategoryIds) &&
      _sameSet(other.effectGroups, effectGroups);

  @override
  int get hashCode => Object.hash(
    skillId,
    actionId,
    itemId,
    categoryId,
    currencyId,
    anyCurrency,
    realm,
    damageType,
    subcategoryIds.length,
    effectGroups.length,
  );

  // The sets nearly always come from the registries, so identity settles
  // most comparisons.
  static bool _sameSet(Set<MelvorId> a, Set<MelvorId> b) =>
      identical(a, b) || (a.length == b.length && a.containsAll(b));
}

/// The entries for one modifier name: unscoped values pre-summed, scoped
/// ones kept for matching.
class _Bucket {
  num global = 0;
  final List<ModifierEntry> scoped = [];

  void add(ModifierEntry entry) {
    if (entry.scope == null) {
      global += entry.value;
    } else {
      scoped.add(entry);
    }
  }

  num sum(ModifierQuery query) {
    var total = global;
    for (final entry in scoped) {
      if (query.matches(entry.scope)) total += entry.value;
    }
    return total;
  }
}

/// The modifiers from every source whose contribution does not depend on
/// what is being asked, flattened into an index by modifier name.
///
/// Those sources are the game mode's player modifiers, shop purchases,
/// claimed tokens, found pets, found Ancient Relics, astrology
/// constellations, the Archaeology museum's rewards, active agility
/// pillars, Cartography's points of interest and travel events,
/// equipped gear other than summoning tablets (its modifiers and equipment
/// stats) and the item synergies that gear completes. The rest depend on the
/// query or on live state and stay in the provider: mastery and the mastery
/// pool (which action, and its level), the potion for the skill, summoning
/// tablets and synergies (relevance to the skill or combat style), agility
/// obstacles (halving their negatives depends on obstacle mastery, so they
/// are indexed here but summed by the provider), prayers,
/// auras, the slayer area effect, and every conditional modifier, gear's
/// included, so HP% and enemy HP% conditions are evaluated on each lookup.
///
/// A table is built from the source objects themselves; [ModifierTableCache]
/// reuses it while those objects are unchanged.
class ModifierTable {
  ModifierTable._(
    this._buckets,
    this.gearConditionalModifiers,
    this.itemSynergies,
    this.enemyModifiers,
    this.applicators,
    this._obstacleEntries,
    this.disabledModifiers,
  ) : _conditionalsByName = _indexByName(gearConditionalModifiers);

  /// Builds the table from the main player's [sources].
  factory ModifierTable.build(Registries registries, ModifierSources sources) {
    final ModifierSources(
      :shop,
      :unlockedPets,
      :astrology,
      :gearSlots,
      :agility,
      :claimedTokens,
      :museumDonations,
      :townshipSeason,
      :townshipDeity,
      :townshipDeityCheckpoints,
      :townshipBiomes,
      :cartographyBonuses,
      :standingOnPoi,
      :skillTrees,
      :masteryBonuses,
      :foundRelics,
      :gameMode,
    ) = sources;
    // Each purchase counts once per time it was bought (Melvor: shop.js
    // computeProvidedStats), so 50 bank slots give bankSpace 50. Raid
    // upgrades belong to the raid player only.
    final purchases = [
      for (final MapEntry(key: id, value: count) in shop.purchaseCounts.entries)
        if (count > 0)
          if (registries.shop.byId(id) case final purchase?
              when !registries.shop.isGolbinRaidPurchase(purchase))
            (purchase, count),
    ];
    final relics = registries.ancientRelics.activeRelics(foundRelics);
    final nodes = [
      for (final unlocked in skillTrees.all)
        ?registries.skillTrees
            .tree(unlocked.skill, unlocked.treeId)
            ?.node(unlocked.nodeId),
    ];
    return ModifierTable.fromSources(
      registries,
      modifiers: [
        for (final (purchase, count) in purchases)
          for (final modifier in purchase.contains.modifiers.modifiers)
            modifier.times(count),
        for (final MapEntry(key: id, value: count) in claimedTokens.entries)
          for (final modifier in registries.items.byId(id).modifiers.modifiers)
            modifier.times(count),
        for (final petId in unlockedPets)
          ...registries.pets.byId(petId).modifiers.modifiers,
        for (final MapEntry(key: id, value: constellationState)
            in astrology.constellationStates.entries)
          if (registries.astrology.byId(id) case final constellation?)
            ...constellationState.activeModifiers(constellation),
        for (final reward in registries.archaeology.rewardsEarnedWith(
          museumDonations.length,
        ))
          ...reward.modifiers.modifiers,
        ...?townshipSeason?.modifiers.modifiers,
        ...?townshipDeity?.globalModifiers(townshipDeityCheckpoints),
        for (final pillar in agility.activePillars(registries.agility))
          ...pillar.modifiers.modifiers,
        ...cartographyModifiers(
          registries.cartography,
          cartographyBonuses,
          standingOn: standingOnPoi,
          doubleStandingOn: unlockedPets.contains(carthuluPetId),
        ),
        for (final node in nodes) ...node.modifiers.modifiers,
        ...masteryBonuses.modifiers,
        for (final relic in relics) ...relic.modifiers.modifiers,
        ...gameMode.playerModifiers.modifiers,
      ],
      conditionalModifiers: [
        // The purchases with conditional modifiers can be bought only once.
        for (final (purchase, _) in purchases)
          ...purchase.contains.conditionalModifiers,
        for (final MapEntry(key: id, value: constellationState)
            in astrology.constellationStates.entries)
          if (registries.astrology.byId(id) case final constellation?)
            ...constellationState.activeConditionalModifiers(constellation),
        for (final node in nodes) ...node.conditionalModifiers,
        ...?townshipSeason?.conditionalModifiers,
        ...townshipConditionalModifiers(registries.township, townshipBiomes),
        for (final relic in relics) ...relic.conditionalModifiers,
      ],
      enemyModifiers: [
        for (final petId in unlockedPets)
          ...registries.pets.byId(petId).enemyModifiers.modifiers,
        for (final MapEntry(key: id, value: constellationState)
            in astrology.constellationStates.entries)
          if (registries.astrology.byId(id) case final constellation?)
            ...constellationState.activeModifiers(constellation, enemy: true),
        ...?townshipSeason?.enemyModifiers.modifiers,
        for (final relic in relics) ...relic.enemyModifiers.modifiers,
        ...gameMode.enemyModifiers.modifiers,
      ],
      applicators: [
        for (final petId in unlockedPets)
          ...registries.pets.byId(petId).combatEffects,
        ...?townshipSeason?.combatEffects,
        ...standingOnCombatEffects(
          standingOnPoi,
          doubled: unlockedPets.contains(carthuluPetId),
        ),
        for (final relic in relics) ...relic.combatEffects,
      ],
      gearSlots: gearSlots,
      obstacleEntries: _activeObstacleEntries(registries, agility),
      disabledModifiers: gameMode.disabledModifiers,
    );
  }

  /// Builds a table from [modifiers], [conditionalModifiers] (and
  /// [enemyModifiers], those the sources give the enemy, and
  /// [applicators], the combat effects they apply) and the gear in
  /// [gearSlots]: its modifiers, equipment stats and completed item
  /// synergies. The main
  /// player's table is [ModifierTable.build]; Golbin Raid's player builds
  /// its own from raid sources.
  factory ModifierTable.fromSources(
    Registries registries, {
    required Iterable<ModifierData> modifiers,
    required Map<EquipmentSlot, Item> gearSlots,
    Iterable<ModifierData> enemyModifiers = const [],
    Iterable<EffectApplicator> applicators = const [],
    Iterable<ConditionalModifier> conditionalModifiers = const [],
    Map<String, List<ObstacleModifierEntry>> obstacleEntries = const {},
    Set<String> disabledModifiers = const {},
  }) {
    final buckets = <String, _Bucket>{};
    void addAll(Iterable<ModifierData> modifiers) {
      for (final mod in modifiers) {
        if (disabledModifiers.contains(mod.name)) continue;
        final bucket = buckets[mod.name] ??= _Bucket();
        mod.entries.forEach(bucket.add);
      }
    }

    addAll(modifiers);

    final enemy = <ModifierData>[...enemyModifiers];

    void addStats(EquipmentStats stats) {
      for (final stat in EquipmentStatModifier.values) {
        stats
            .modifierEntries(stat)
            .forEach((buckets[stat.name] ??= _Bucket()).add);
      }
    }

    final conditionals = <ConditionalModifier>[...conditionalModifiers];
    final allApplicators = <EffectApplicator>[...applicators];
    for (final MapEntry(key: slot, value: item) in gearSlots.entries) {
      final providesStats =
          registries.equipmentSlots[slot]?.providesEquipStats ?? true;
      // Familiars' enemy modifiers count like any gear's
      // (Enemy.addPlayerEquipmentModifiers).
      if (providesStats) enemy.addAll(item.enemyModifiers.modifiers);
      // Familiars' effects apply in every fight (Player.mergeInherited-
      // EffectApplicators walks all equipment that provides stats).
      if (providesStats) allApplicators.addAll(item.combatEffects);
      if (slot.isSummonSlot && item.isSummonTablet) continue;
      addAll(item.modifiers.modifiers);
      if (providesStats) addStats(item.equipmentStats);
      conditionals.addAll(item.conditionalModifiers);
    }

    // Item synergies depend only on the gear, so they change with it.
    final synergies = registries.itemSynergies.activeForGear(gearSlots.values);
    for (final synergy in synergies) {
      addAll(synergy.modifiers.modifiers);
      addStats(synergy.equipmentStats);
      conditionals.addAll(synergy.conditionalModifiers);
      enemy.addAll(synergy.enemyModifiers.modifiers);
      allApplicators.addAll(synergy.combatEffects);
    }

    return ModifierTable._(
      buckets,
      List.unmodifiable(conditionals),
      synergies,
      List.unmodifiable(enemy),
      MergedApplicator.mergeAll(allApplicators),
      obstacleEntries,
      disabledModifiers,
    );
  }

  /// The entries of every active agility obstacle, by modifier name. An
  /// obstacle is active when it and every slot before it are built
  /// (Melvor: agility.js forEachActiveObstacle), in every realm's course.
  static Map<String, List<ObstacleModifierEntry>> _activeObstacleEntries(
    Registries registries,
    AgilityState agility,
  ) {
    final index = <String, List<ObstacleModifierEntry>>{};
    for (final course in agility.courses.values) {
      final activeObstacles = course.activeObstacleCount;
      for (var slot = 0; slot < activeObstacles; slot++) {
        final obstacleId = course.obstacleInSlot(slot)!.localId;
        final obstacle = registries.agility.byId(obstacleId);
        if (obstacle == null) continue;
        for (final modifier in obstacle.modifiers.modifiers) {
          final definition = registries.modifierMetadata.byId(modifier.name);
          final entries = index[modifier.name] ??= [];
          for (final entry in modifier.entries) {
            entries.add((
              obstacleId: obstacleId,
              entry: entry,
              // Melvor (agility.js, obstacle negative multiplier) halves
              // the entries that hurt the player (`isNegative`), whatever
              // their sign.
              harmful: definition?.isHarmful(entry.value) ?? entry.value < 0,
            ));
          }
        }
      }
    }
    return index;
  }

  static Map<String, List<ConditionalModifier>> _indexByName(
    List<ConditionalModifier> conditionals,
  ) {
    final index = <String, List<ConditionalModifier>>{};
    for (final conditional in conditionals) {
      for (final name in {
        for (final modifier in conditional.modifiers.modifiers) modifier.name,
      }) {
        (index[name] ??= []).add(conditional);
      }
    }
    return index;
  }

  final Map<String, _Bucket> _buckets;

  /// Conditional modifiers on equipped gear (not tablets), the item
  /// synergies it completes and other sources (unlocked skill tree nodes),
  /// for the provider to evaluate against the live condition context.
  final List<ConditionalModifier> gearConditionalModifiers;

  /// The item synergies the equipped gear completes.
  final List<ItemSynergy> itemSynergies;

  /// Unconditional modifiers these sources give the enemy: worn gear
  /// (familiars included), pets and item synergies.
  final List<ModifierData> enemyModifiers;

  /// The effect applicators of the table's sources (found pets), the
  /// equipped gear and the item synergies it completes, merged, for the
  /// player in combat.
  final List<MergedApplicator> applicators;

  /// Modifiers that count for nothing, from any source, in the save's game
  /// mode ([GameMode.disabledModifiers]). The table holds none of them, and
  /// the provider skips them in its other sources.
  final Set<String> disabledModifiers;

  /// Whether modifier [name] counts for nothing ([disabledModifiers]).
  bool isDisabled(String name) =>
      disabledModifiers.isNotEmpty && disabledModifiers.contains(name);

  /// The total of modifier [name] that applies to [query].
  num sum(String name, ModifierQuery query) => _buckets[name]?.sum(query) ?? 0;

  final Map<String, List<ConditionalModifier>> _conditionalsByName;

  /// Those of [gearConditionalModifiers] that give modifier [name].
  List<ConditionalModifier> conditionalModifiersGiving(String name) =>
      _conditionalsByName[name] ?? const [];

  final Map<String, List<ObstacleModifierEntry>> _obstacleEntries;

  /// The entries for modifier [name] of the active agility obstacles. They
  /// are not summed in [sum] because a harmful one is halved by
  /// `halveAgilityObstacleNegatives`, which comes from the obstacle's
  /// mastery; the provider resolves that.
  List<ObstacleModifierEntry> obstacleEntries(String name) =>
      _obstacleEntries[name] ?? const [];

  /// The active obstacles with a harmful entry, whose mastery decides
  /// whether `halveAgilityObstacleNegatives` halves it.
  late final List<MelvorId> harmfulObstacleIds = {
    for (final entries in _obstacleEntries.values)
      for (final entry in entries)
        if (entry.harmful) entry.obstacleId,
  }.toList(growable: false);
}

/// One entry of an active agility obstacle's modifiers: the obstacle (its
/// local id), the entry, and whether it hurts the player.
typedef ObstacleModifierEntry = ({
  MelvorId obstacleId,
  ModifierEntry entry,
  bool harmful,
});

/// What the main player's [ModifierTable] is built from: the parts of the
/// game state that give global modifiers.
///
/// Two sources are equal when they hold the same objects. State is
/// immutable and copies share unchanged fields, so identity is an exact and
/// cheap invalidation test: buying from the shop, finding a pet, upgrading a
/// constellation or changing gear replaces that object. Using charges of a
/// tablet or ammo keeps the gear map, so it does not.
///
/// Adding a modifier source means adding its field here, to [==] and
/// [hashCode], and reading it in [ModifierTable.build].
@immutable
class ModifierSources {
  const ModifierSources({
    required this.shop,
    required this.unlockedPets,
    required this.astrology,
    required this.gearSlots,
    this.agility = const AgilityState.empty(),
    this.claimedTokens = const {},
    this.museumDonations = const {},
    this.townshipSeason,
    this.townshipDeity,
    this.townshipDeityCheckpoints = 0,
    this.townshipBiomes = const {},
    this.cartographyBonuses = CartographyBonuses.none,
    this.standingOnPoi,
    this.skillTrees = const SkillTreeState.empty(),
    this.masteryBonuses = GlobalMasteryBonuses.none,
    this.foundRelics = const {},
    this.gameMode = GameMode.defaultStandard,
  });

  final ShopState shop;
  final Set<MelvorId> unlockedPets;
  final AstrologyState astrology;
  final Map<EquipmentSlot, Item> gearSlots;
  final AgilityState agility;

  /// Mastery tokens claimed into modifiers, by item id.
  final Map<MelvorId, int> claimedTokens;
  final Set<MelvorId> museumDonations;

  /// The town's season, which applies once a deity is chosen.
  final TownshipSeason? townshipSeason;
  final TownshipDeity? townshipDeity;

  /// The worship checkpoints [townshipDeity] has reached.
  final int townshipDeityCheckpoints;

  /// The town's buildings, for the conditional modifiers some give the
  /// player (`townshipConditionalModifiers`). The map is replaced only when
  /// a building is built, repaired or degrades, so identity is cheap.
  final Map<MelvorId, BiomeState> townshipBiomes;
  final CartographyBonuses cartographyBonuses;
  final PointOfInterest? standingOnPoi;

  /// The skill tree nodes unlocked.
  final SkillTreeState skillTrees;

  /// The mastery pool checkpoints and unscoped mastery level bonuses
  /// reached, which apply to every skill.
  final GlobalMasteryBonuses masteryBonuses;

  /// The Ancient Relics found.
  final Set<MelvorId> foundRelics;

  /// The save's game mode: its player and enemy modifiers, and the
  /// modifiers it disables.
  final GameMode gameMode;

  @override
  bool operator ==(Object other) =>
      other is ModifierSources &&
      identical(other.shop, shop) &&
      identical(other.unlockedPets, unlockedPets) &&
      identical(other.astrology, astrology) &&
      identical(other.gearSlots, gearSlots) &&
      identical(other.agility, agility) &&
      identical(other.claimedTokens, claimedTokens) &&
      identical(other.museumDonations, museumDonations) &&
      identical(other.townshipSeason, townshipSeason) &&
      identical(other.townshipDeity, townshipDeity) &&
      other.townshipDeityCheckpoints == townshipDeityCheckpoints &&
      identical(other.townshipBiomes, townshipBiomes) &&
      identical(other.cartographyBonuses, cartographyBonuses) &&
      identical(other.standingOnPoi, standingOnPoi) &&
      identical(other.skillTrees, skillTrees) &&
      other.masteryBonuses == masteryBonuses &&
      identical(other.foundRelics, foundRelics) &&
      identical(other.gameMode, gameMode);

  @override
  int get hashCode => Object.hash(
    identityHashCode(shop),
    identityHashCode(unlockedPets),
    identityHashCode(astrology),
    identityHashCode(gearSlots),
    identityHashCode(agility),
    identityHashCode(claimedTokens),
    identityHashCode(museumDonations),
    identityHashCode(townshipSeason),
    identityHashCode(townshipDeity),
    townshipDeityCheckpoints,
    identityHashCode(townshipBiomes),
    identityHashCode(cartographyBonuses),
    identityHashCode(standingOnPoi),
    identityHashCode(skillTrees),
    masteryBonuses,
    identityHashCode(foundRelics),
    identityHashCode(gameMode),
  );
}

/// Reuses [ModifierTable]s across states whose [ModifierSources] are equal.
///
/// It remembers a few tables, not one, so that the solver, which alternates
/// between sibling states, does not rebuild on every switch.
class ModifierTableCache {
  ModifierTableCache(this._registries);

  static const _capacity = 8;

  final Registries _registries;
  final List<(ModifierSources, ModifierTable)> _entries = [];

  Object? _masterySkillStates;
  Object? _masteryActionStates;
  List<(ModifierDataSet, int)> _masteryLevelBonuses = const [];
  GlobalMasteryBonuses _masteryBonuses = GlobalMasteryBonuses.none;

  /// The global mastery bonuses [state] has reached. Worked out again only
  /// when its skill or action states are replaced, and the level bonuses,
  /// which walk every mastery action, only when the action states are: a
  /// fight replaces the skill states on every hit but never the action
  /// states. The same object comes back while the result is unchanged, so
  /// the table is rebuilt only when a checkpoint or level is reached, or
  /// pool XP is spent.
  GlobalMasteryBonuses masteryBonusesFor(GlobalState state) {
    final skillStates = state.skillStates;
    final actionStates = state.actionStates;
    if (identical(_masterySkillStates, skillStates) &&
        identical(_masteryActionStates, actionStates)) {
      return _masteryBonuses;
    }
    _masterySkillStates = skillStates;
    if (!identical(_masteryActionStates, actionStates)) {
      _masteryActionStates = actionStates;
      _masteryLevelBonuses = GlobalMasteryBonuses.levelBonusesReached(
        _registries,
        state.actionState,
      );
    }
    final bonuses = GlobalMasteryBonuses.of(
      pool: GlobalMasteryBonuses.poolBonusesReached(
        _registries,
        state.skillState,
      ),
      levels: _masteryLevelBonuses,
    );
    if (bonuses != _masteryBonuses) _masteryBonuses = bonuses;
    return _masteryBonuses;
  }

  /// The table for [sources], built if no cached one matches.
  ModifierTable tableFor(ModifierSources sources) {
    for (var i = 0; i < _entries.length; i++) {
      final (cachedSources, table) = _entries[i];
      if (cachedSources == sources) {
        if (i != 0) _entries.insert(0, _entries.removeAt(i));
        return table;
      }
    }
    final table = ModifierTable.build(_registries, sources);
    _entries.insert(0, (sources, table));
    if (_entries.length > _capacity) _entries.removeLast();
    return table;
  }
}
