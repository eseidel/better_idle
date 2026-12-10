import 'package:logic/src/agility_state.dart';
import 'package:logic/src/astrology_state.dart';
import 'package:logic/src/cartography.dart';
import 'package:logic/src/cartography_state.dart';
import 'package:logic/src/combat_effects/merged_applicator.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart'
    show EffectApplicator;
import 'package:logic/src/data/damage_type.dart';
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
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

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
  bool matchesMastery(ModifierScope? scope, {required bool autoScopeToAction}) {
    if (scope == null) return true;
    if (!autoScopeToAction) return true; // Global modifier, no filtering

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
/// Those sources are shop purchases, claimed tokens, found pets, astrology
/// constellations, the Archaeology museum's rewards, active agility pillars,
/// Cartography's points of interest and travel events,
/// equipped gear other than summoning tablets (its modifiers and equipment
/// stats) and the item synergies that gear completes. The rest depend on the
/// query or on live state and stay in the provider: mastery and the mastery
/// pool (which action, and its level), the potion for the skill, summoning
/// tablets and synergies (relevance to the skill or combat style), agility
/// obstacles (halving their negatives depends on obstacle mastery), prayers,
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
  );

  /// Builds the table from the given sources.
  factory ModifierTable.build(
    Registries registries, {
    required ShopState shop,
    required Set<MelvorId> unlockedPets,
    required AstrologyState astrology,
    required Map<EquipmentSlot, Item> gearSlots,
    AgilityState agility = const AgilityState.empty(),
    Map<MelvorId, int> claimedTokens = const {},
    Set<MelvorId> museumDonations = const {},
    TownshipSeason? townshipSeason,
    TownshipDeity? townshipDeity,
    int townshipDeityCheckpoints = 0,
    CartographyBonuses cartographyBonuses = CartographyBonuses.none,
    PointOfInterest? standingOnPoi,
    SkillTreeState skillTrees = const SkillTreeState.empty(),
  }) {
    final nodes = [
      for (final unlocked in skillTrees.all)
        if (registries.skillTrees
                .tree(unlocked.skill, unlocked.treeId)
                ?.node(unlocked.nodeId)
            case final node?)
          node,
    ];
    return ModifierTable.fromSources(
      registries,
      modifiers: [
        // Each purchase counts once per time it was bought (Melvor: shop.js
        // computeProvidedStats), so 50 bank slots give bankSpace 50.
        for (final MapEntry(key: id, value: count)
            in shop.purchaseCounts.entries)
          if (count > 0)
            if (registries.shop.byId(id) case final purchase?
                // Raid upgrades belong to the raid player only.
                when !registries.shop.isGolbinRaidPurchase(purchase))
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
      ],
      conditionalModifiers: [
        for (final node in nodes) ...node.conditionalModifiers,
      ],
      enemyModifiers: [
        for (final petId in unlockedPets)
          ...registries.pets.byId(petId).enemyModifiers.modifiers,
      ],
      applicators: [
        for (final petId in unlockedPets)
          ...registries.pets.byId(petId).combatEffects,
      ],
      gearSlots: gearSlots,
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
  }) {
    final buckets = <String, _Bucket>{};
    void addAll(Iterable<ModifierData> modifiers) {
      for (final mod in modifiers) {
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
    );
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

  /// The total of modifier [name] that applies to [query].
  num sum(String name, ModifierQuery query) => _buckets[name]?.sum(query) ?? 0;
}

/// Reuses [ModifierTable]s across states whose sources are the same objects.
///
/// State is immutable and copies share unchanged fields, so object identity
/// is an exact and cheap invalidation test: buying from the shop, finding a
/// pet, upgrading a constellation or changing gear
/// replaces that object, and the next lookup builds a new table. Using
/// charges of a tablet or ammo keeps the gear map, so it does not.
///
/// It remembers a few tables, not one, so that the solver, which alternates
/// between sibling states, does not rebuild on every switch.
class ModifierTableCache {
  ModifierTableCache(this._registries);

  static const _capacity = 8;

  final Registries _registries;
  final List<_CacheEntry> _entries = [];

  /// The table for these sources, built if no cached one matches.
  ModifierTable tableFor({
    required ShopState shop,
    required Set<MelvorId> unlockedPets,
    required AstrologyState astrology,
    required Map<EquipmentSlot, Item> gearSlots,
    AgilityState agility = const AgilityState.empty(),
    Map<MelvorId, int> claimedTokens = const {},
    Set<MelvorId> museumDonations = const {},
    TownshipSeason? townshipSeason,
    TownshipDeity? townshipDeity,
    int townshipDeityCheckpoints = 0,
    CartographyBonuses cartographyBonuses = CartographyBonuses.none,
    PointOfInterest? standingOnPoi,
    SkillTreeState skillTrees = const SkillTreeState.empty(),
  }) {
    for (var i = 0; i < _entries.length; i++) {
      final e = _entries[i];
      if (identical(e.shop, shop) &&
          identical(e.agility, agility) &&
          identical(e.claimedTokens, claimedTokens) &&
          identical(e.unlockedPets, unlockedPets) &&
          identical(e.astrology, astrology) &&
          identical(e.gearSlots, gearSlots) &&
          identical(e.museumDonations, museumDonations) &&
          identical(e.townshipSeason, townshipSeason) &&
          identical(e.townshipDeity, townshipDeity) &&
          e.townshipDeityCheckpoints == townshipDeityCheckpoints &&
          identical(e.cartographyBonuses, cartographyBonuses) &&
          identical(e.standingOnPoi, standingOnPoi) &&
          identical(e.skillTrees, skillTrees)) {
        if (i != 0) _entries.insert(0, _entries.removeAt(i));
        return e.table;
      }
    }
    final table = ModifierTable.build(
      _registries,
      shop: shop,
      agility: agility,
      claimedTokens: claimedTokens,
      unlockedPets: unlockedPets,
      astrology: astrology,
      gearSlots: gearSlots,
      museumDonations: museumDonations,
      townshipSeason: townshipSeason,
      townshipDeity: townshipDeity,
      townshipDeityCheckpoints: townshipDeityCheckpoints,
      cartographyBonuses: cartographyBonuses,
      standingOnPoi: standingOnPoi,
      skillTrees: skillTrees,
    );
    _entries.insert(
      0,
      _CacheEntry(
        shop,
        agility,
        claimedTokens,
        unlockedPets,
        astrology,
        gearSlots,
        museumDonations,
        townshipSeason,
        townshipDeity,
        townshipDeityCheckpoints,
        cartographyBonuses,
        standingOnPoi,
        skillTrees,
        table,
      ),
    );
    if (_entries.length > _capacity) _entries.removeLast();
    return table;
  }
}

class _CacheEntry {
  _CacheEntry(
    this.shop,
    this.agility,
    this.claimedTokens,
    this.unlockedPets,
    this.astrology,
    this.gearSlots,
    this.museumDonations,
    this.townshipSeason,
    this.townshipDeity,
    this.townshipDeityCheckpoints,
    this.cartographyBonuses,
    this.standingOnPoi,
    this.skillTrees,
    this.table,
  );

  final ShopState shop;
  final AgilityState agility;
  final Map<MelvorId, int> claimedTokens;
  final Set<MelvorId> unlockedPets;
  final AstrologyState astrology;
  final Map<EquipmentSlot, Item> gearSlots;
  final Set<MelvorId> museumDonations;
  final TownshipSeason? townshipSeason;
  final TownshipDeity? townshipDeity;
  final int townshipDeityCheckpoints;
  final CartographyBonuses cartographyBonuses;
  final PointOfInterest? standingOnPoi;
  final SkillTreeState skillTrees;
  final ModifierTable table;
}
