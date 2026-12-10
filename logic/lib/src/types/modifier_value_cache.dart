import 'package:logic/src/combat_effects/effect_contributions.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_spells.dart';
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/prayer.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/slayer.dart';
import 'package:logic/src/data/summoning_synergy.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/modifier_table.dart';
import 'package:meta/meta.dart';

/// The sources a `ModifierProvider` sums the same way whatever its
/// condition context: everything except whether conditions hold, the
/// mastery of the action asked about and agility obstacles (whose halving
/// reads obstacle mastery).
///
/// Two values are equal when they hold the same objects, like
/// [ModifierSources]: state is immutable and the registries hand out the
/// same objects, so identity is an exact and cheap test. The lists built
/// per call ([potions], [prayers]) compare element by element.
///
/// Adding an unconditional source to the provider means adding its field
/// here, to [==] and [hashCode].
@immutable
class FixedModifierSources {
  const FixedModifierSources({
    required this.table,
    required this.gearSlots,
    required this.combatTypeSkills,
    required this.synergy,
    required this.potions,
    required this.prayers,
    required this.unholyPrayerMultiplier,
    required this.attackStyleModifiers,
    required this.aura,
    required this.combatEffects,
    required this.actionModifiers,
    required this.slayerAreaEffect,
    required this.realm,
    required this.damageType,
  });

  final ModifierTable table;

  /// Equipped gear: the provider reads the summoning tablets in it.
  final Map<EquipmentSlot, Item> gearSlots;

  /// The skills of the combat style, which pick the relevant familiars, or
  /// null out of combat.
  final Set<Skill>? combatTypeSkills;
  final SummoningSynergy? synergy;

  /// The modifiers of every active potion.
  final List<ModifierDataSet> potions;
  final List<Prayer> prayers;
  final num unholyPrayerMultiplier;
  final ModifierDataSet attackStyleModifiers;
  final AuraSpell? aura;
  final EffectContributions combatEffects;
  final ModifierDataSet actionModifiers;
  final SlayerAreaEffect? slayerAreaEffect;

  /// The provider's realm and damage type, which its plain lookups ask for.
  final Realm realm;
  final DamageType damageType;

  @override
  bool operator ==(Object other) =>
      other is FixedModifierSources &&
      identical(other.table, table) &&
      identical(other.gearSlots, gearSlots) &&
      _sameSkills(other.combatTypeSkills, combatTypeSkills) &&
      identical(other.synergy, synergy) &&
      _sameElements(other.potions, potions) &&
      _sameElements(other.prayers, prayers) &&
      other.unholyPrayerMultiplier == unholyPrayerMultiplier &&
      identical(other.attackStyleModifiers, attackStyleModifiers) &&
      identical(other.aura, aura) &&
      other.combatEffects.sameModifiersAs(combatEffects) &&
      identical(other.actionModifiers, actionModifiers) &&
      _sameAreaEffect(other.slayerAreaEffect, slayerAreaEffect) &&
      other.realm == realm &&
      other.damageType == damageType;

  @override
  int get hashCode => Object.hash(
    identityHashCode(table),
    identityHashCode(gearSlots),
    combatTypeSkills?.length,
    identityHashCode(synergy),
    potions.length,
    prayers.length,
    unholyPrayerMultiplier,
    identityHashCode(attackStyleModifiers),
    identityHashCode(aura),
    combatEffects.modifiers.length,
    identityHashCode(actionModifiers),
    slayerAreaEffect?.magnitude,
    realm,
    damageType,
  );

  static bool _sameElements(List<Object> a, List<Object> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  static bool _sameSkills(Set<Skill>? a, Set<Skill>? b) =>
      identical(a, b) ||
      (a != null && b != null && a.length == b.length && a.containsAll(b));

  // The state builds a new effect per call from the area's own modifiers.
  static bool _sameAreaEffect(SlayerAreaEffect? a, SlayerAreaEffect? b) =>
      identical(a, b) ||
      (a != null &&
          b != null &&
          a.magnitude == b.magnitude &&
          identical(a.modifiers, b.modifiers));
}

/// What providers sharing [FixedModifierSources] keep for one modifier and
/// [query]: the [fixed] total (non-harmful agility obstacle entries
/// included), and what each provider resolves on a lookup: the
/// [conditionals] that give the modifier, whose conditions it evaluates,
/// and the [harmfulObstacleEntries], which its obstacle mastery may halve.
@immutable
class ResolvedModifier {
  const ResolvedModifier({
    required this.query,
    required this.fixed,
    required this.conditionals,
    required this.harmfulObstacleEntries,
  });

  final ModifierQuery query;
  final num fixed;
  final List<ConditionalModifier> conditionals;
  final List<ObstacleModifierEntry> harmfulObstacleEntries;
}

/// What providers built from the same [FixedModifierSources] have worked
/// out, by modifier name and query. The sources are immutable, so an entry
/// never goes stale.
class ModifierValues {
  ModifierValues(this._sources);

  final FixedModifierSources _sources;

  /// Every conditional modifier a provider with these sources could
  /// evaluate: those of the equipped summoning tablets unless a synergy
  /// replaces them, the table's, the synergy's and the active prayers'
  /// (scaled for unholy ones). A lookup evaluates those of the tablets
  /// relevant to it only, a subset.
  late final List<ConditionalModifier> conditionals = [
    if (_sources.synergy == null)
      for (final slot in const [EquipmentSlot.summon1, EquipmentSlot.summon2])
        if (_sources.gearSlots[slot] case final item? when item.isSummonTablet)
          ...item.conditionalModifiers,
    ..._sources.table.gearConditionalModifiers,
    ...?_sources.synergy?.conditionalModifiers,
    for (final prayer in _sources.prayers)
      ...prayer.conditionalModifiersFor(_sources.unholyPrayerMultiplier),
  ];

  /// The effect groups of the sources' combat effects. Providers sharing
  /// these values ask with this one set, so telling a query in them from
  /// one asked about other groups is an identity check.
  Set<MelvorId> get effectGroups => _sources.combatEffects.groups;

  // Nearly every lookup in a fight is unscoped, or scoped to a skill or a
  // currency only, in the provider's own realm and effect groups. Those
  // are kept by damage type, then keyed by a string naming the skill or
  // currency ([_simpleKey]), which is far cheaper to hash than the whole
  // query, on the web most of all, where a string key is a plain property
  // lookup.
  final List<Map<String, Map<String, ResolvedModifier>>> _bySimpleKey = [
    for (final _ in DamageType.values) {},
  ];
  final Map<String, Map<ModifierQuery, ResolvedModifier>> _byQuery = {};

  /// The entry for [name] asked about [skillId] alone (or nothing) for
  /// [damageType], in the sources' realm and [effectGroups], or null if not
  /// worked out yet.
  ResolvedModifier? forSkill(
    String name,
    MelvorId? skillId,
    DamageType damageType,
  ) => _bySimpleKey[damageType.index][name]?[skillId?.fullId ?? ''];

  /// The entry for [name] and [query], or null if not worked out yet.
  ResolvedModifier? lookup(String name, ModifierQuery query) {
    final key = _simpleKey(query);
    if (key != null) return _bySimpleKey[query.damageType.index][name]?[key];
    return _byQuery[name]?[query];
  }

  /// Records [resolved] as [name]'s entry for [query] and returns it.
  ResolvedModifier store(
    String name,
    ModifierQuery query,
    ResolvedModifier resolved,
  ) {
    final key = _simpleKey(query);
    if (key != null) {
      return (_bySimpleKey[query.damageType.index][name] ??= {})[key] =
          resolved;
    }
    return (_byQuery[name] ??= {})[query] = resolved;
  }

  /// The key of a query scoped to at most one skill or one currency (or
  /// any currency), in the sources' realm and [effectGroups]: the skill's
  /// id ('' for none), or the currency's after a `$` (which no id holds).
  /// Null for any other query.
  String? _simpleKey(ModifierQuery query) {
    if (query.actionId != null ||
        query.itemId != null ||
        query.categoryId != null ||
        query.subcategoryIds.isNotEmpty ||
        query.realm != _sources.realm ||
        !identical(query.effectGroups, effectGroups)) {
      return null;
    }
    final currencyId = query.currencyId;
    if (currencyId == null && !query.anyCurrency) {
      return query.skillId?.fullId ?? '';
    }
    if (query.skillId != null) return null;
    return query.anyCurrency ? r'$any' : '\$${currencyId!.fullId}';
  }
}

/// Shares [ModifierValues] between providers built from equal
/// [FixedModifierSources]: in a fight the state builds a provider for each
/// attack, and each would otherwise sum every source again for the same
/// few dozen modifiers.
///
/// It remembers a few sources, not one, so a fight whose effects come and
/// go, or the solver alternating between sibling states, does not start
/// over on every switch.
class ModifierValueCache {
  static const _capacity = 8;

  final List<(FixedModifierSources, ModifierValues)> _entries = [];

  /// The values for [sources], empty if no cached ones match.
  ModifierValues valuesFor(FixedModifierSources sources) {
    for (var i = 0; i < _entries.length; i++) {
      final (cachedSources, values) = _entries[i];
      if (cachedSources == sources) {
        if (i != 0) _entries.insert(0, _entries.removeAt(i));
        return values;
      }
    }
    final values = ModifierValues(sources);
    _entries.insert(0, (sources, values));
    if (_entries.length > _capacity) _entries.removeLast();
    return values;
  }
}

/// A few results recently worked out, by the inputs they came from, most
/// recent first: for results derived from a provider's lookups and kept
/// with its [ModifierValues] (the player's combat stats, max HP).
///
/// Inputs are compared with `==` in turn, never hashed: there are only a
/// few, nearly always the first matches, and hashing a key of many fields
/// costs more than comparing it, on the web most of all.
class RecentResults<K, V> {
  RecentResults({this.capacity = 8});

  /// How many results are kept; the least recently used is dropped first.
  final int capacity;

  final List<(K, V)> _entries = [];

  /// The result for [inputs], or null if it is not among the recent ones.
  V? lookup(K inputs) {
    for (var i = 0; i < _entries.length; i++) {
      final entry = _entries[i];
      if (entry.$1 == inputs) {
        if (i != 0) {
          _entries
            ..removeAt(i)
            ..insert(0, entry);
        }
        return entry.$2;
      }
    }
    return null;
  }

  /// Records [result] for [inputs] and returns it.
  V store(K inputs, V result) {
    _entries.insert(0, (inputs, result));
    if (_entries.length > capacity) _entries.removeLast();
    return result;
  }
}
