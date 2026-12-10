import 'package:logic/src/astrology_state.dart';
import 'package:logic/src/data/item_synergies.dart';
import 'package:logic/src/data/items.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/skill_tree_state.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// The scope a modifier is asked for: which skill, action, item and category
/// the caller is acting on. A modifier entry applies when every field its
/// scope names matches.
@immutable
class ModifierQuery {
  const ModifierQuery({
    this.skillId,
    this.actionId,
    this.itemId,
    this.categoryId,
    this.effectGroups = const {},
    this.realm = Realm.melvor,
  });

  final MelvorId? skillId;
  final MelvorId? actionId;
  final MelvorId? itemId;
  final MelvorId? categoryId;

  /// Combat effect groups the query is for: an entry scoped to an effect
  /// group applies only when its group is one of these.
  final Set<MelvorId> effectGroups;

  /// The realm the query is made in: the action's realm. A modifier scoped
  /// to a realm applies only there, so an abyssal mastery bonus never
  /// speeds up a Melvor action.
  final Realm realm;

  /// Whether an entry with [scope] applies to this query.
  bool matches(ModifierScope? scope) {
    if (scope == null) return true; // Global modifier

    // Each scope field acts as a filter - if specified, it must match
    final effectGroup = scope.effectGroupId;
    if (effectGroup != null && !effectGroups.contains(effectGroup)) {
      return false;
    }
    if (scope.realmId != null && scope.realmId != realm.id) return false;
    if (scope.skillId != null && scope.skillId != skillId) return false;
    if (scope.actionId != null && scope.actionId != actionId) return false;
    if (scope.itemId != null && scope.itemId != itemId) return false;
    if (scope.categoryId != null && scope.categoryId != categoryId) {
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
/// Those sources are shop purchases, found pets, astrology constellations,
/// the Archaeology museum's rewards, equipped gear other than summoning
/// tablets (its modifiers and equipment stats) and the item synergies that
/// gear completes. The rest depend on the query or on live state and stay in
/// the provider: mastery and the mastery pool (which action, and its level),
/// the potion for the skill, summoning tablets and synergies (relevance to
/// the skill or combat style), agility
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
  );

  /// Builds the table from the given sources.
  factory ModifierTable.build(
    Registries registries, {
    required ShopState shop,
    required Set<MelvorId> unlockedPets,
    required AstrologyState astrology,
    required Map<EquipmentSlot, Item> gearSlots,
    Set<MelvorId> museumDonations = const {},
    SkillTreeState skillTrees = const SkillTreeState.empty(),
  }) {
    final buckets = <String, _Bucket>{};
    void addAll(Iterable<ModifierData> modifiers) {
      for (final mod in modifiers) {
        final bucket = buckets[mod.name] ??= _Bucket();
        mod.entries.forEach(bucket.add);
      }
    }

    for (final entry in shop.purchaseCounts.entries) {
      if (entry.value <= 0) continue;
      final purchase = registries.shop.byId(entry.key);
      if (purchase == null) continue;
      // Raid upgrades belong to the raid player only.
      if (registries.shop.isGolbinRaidPurchase(purchase)) continue;
      addAll(purchase.contains.modifiers.modifiers);
    }

    for (final petId in unlockedPets) {
      addAll(registries.pets.byId(petId).modifiers.modifiers);
    }

    for (final entry in astrology.constellationStates.entries) {
      final constellation = registries.astrology.byId(entry.key);
      if (constellation == null) continue;
      addAll(entry.value.activeModifiers(constellation));
    }

    for (final reward in registries.archaeology.rewardsEarnedWith(
      museumDonations.length,
    )) {
      addAll(reward.modifiers.modifiers);
    }

    final conditionals = <ConditionalModifier>[];
    for (final unlocked in skillTrees.all) {
      final node = registries.skillTrees
          .tree(unlocked.skill, unlocked.treeId)
          ?.node(unlocked.nodeId);
      if (node == null) continue;
      addAll(node.modifiers.modifiers);
      conditionals.addAll(node.conditionalModifiers);
    }

    void addStats(EquipmentStats stats) {
      for (final stat in EquipmentStatModifier.values) {
        final value = stats.getAsModifier(stat);
        if (value == null) continue;
        (buckets[stat.name] ??= _Bucket()).add(ModifierEntry(value: value));
      }
    }

    for (final MapEntry(key: slot, value: item) in gearSlots.entries) {
      if (slot.isSummonSlot && item.isSummonTablet) continue;
      addAll(item.modifiers.modifiers);
      final providesStats =
          registries.equipmentSlots[slot]?.providesEquipStats ?? true;
      if (providesStats) addStats(item.equipmentStats);
      conditionals.addAll(item.conditionalModifiers);
    }

    // Item synergies depend only on the gear, so they change with it.
    final synergies = registries.itemSynergies.activeForGear(gearSlots.values);
    for (final synergy in synergies) {
      addAll(synergy.modifiers.modifiers);
      addStats(synergy.equipmentStats);
      conditionals.addAll(synergy.conditionalModifiers);
    }

    return ModifierTable._(buckets, List.unmodifiable(conditionals), synergies);
  }

  final Map<String, _Bucket> _buckets;

  /// Conditional modifiers on equipped gear (not tablets), the item
  /// synergies it completes and unlocked skill tree nodes, for the provider
  /// to evaluate against the live condition context.
  final List<ConditionalModifier> gearConditionalModifiers;

  /// The item synergies the equipped gear completes.
  final List<ItemSynergy> itemSynergies;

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
    Set<MelvorId> museumDonations = const {},
    SkillTreeState skillTrees = const SkillTreeState.empty(),
  }) {
    for (var i = 0; i < _entries.length; i++) {
      final e = _entries[i];
      if (identical(e.shop, shop) &&
          identical(e.unlockedPets, unlockedPets) &&
          identical(e.astrology, astrology) &&
          identical(e.gearSlots, gearSlots) &&
          identical(e.museumDonations, museumDonations) &&
          identical(e.skillTrees, skillTrees)) {
        if (i != 0) _entries.insert(0, _entries.removeAt(i));
        return e.table;
      }
    }
    final table = ModifierTable.build(
      _registries,
      shop: shop,
      unlockedPets: unlockedPets,
      astrology: astrology,
      gearSlots: gearSlots,
      museumDonations: museumDonations,
      skillTrees: skillTrees,
    );
    _entries.insert(
      0,
      _CacheEntry(
        shop,
        unlockedPets,
        astrology,
        gearSlots,
        museumDonations,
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
    this.unlockedPets,
    this.astrology,
    this.gearSlots,
    this.museumDonations,
    this.skillTrees,
    this.table,
  );

  final ShopState shop;
  final Set<MelvorId> unlockedPets;
  final AstrologyState astrology;
  final Map<EquipmentSlot, Item> gearSlots;
  final Set<MelvorId> museumDonations;
  final SkillTreeState skillTrees;
  final ModifierTable table;
}
