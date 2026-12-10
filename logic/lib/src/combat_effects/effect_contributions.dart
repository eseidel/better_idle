import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_effects/combat_effect_registry.dart';
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// What one combatant's active effects add to it: modifiers and applicators,
/// each already scaled by its stat group's value, plus the active groups.
///
/// Derived from a [CombatantEffects] and memoized on it, so it is rebuilt
/// only when that combatant's effects change (a new [CombatantEffects]).
@immutable
class EffectContributions {
  const EffectContributions._({
    required this.modifiers,
    required this.applicators,
    required this.groups,
  });

  /// The contributions of [effects], cached per [effects] instance.
  factory EffectContributions.of(
    CombatantEffects effects,
    CombatEffectRegistry registry,
  ) {
    if (effects.isEmpty) return none;
    final cached = _cache[effects];
    if (cached != null && identical(cached.$1, registry)) return cached.$2;
    final computed = EffectContributions._compute(effects, registry);
    _cache[effects] = (registry, computed);
    return computed;
  }

  factory EffectContributions._compute(
    CombatantEffects effects,
    CombatEffectRegistry registry,
  ) {
    final modifiers = <ModifierData>[];
    final applicators = <({EffectApplicator applicator, num multiplier})>[];
    final groups = <MelvorId>{};
    for (final active in effects.effects) {
      final effect = registry.effect(active.effectId);
      groups.addAll(effect.effectGroups);
      for (final MapEntry(key: name, value: group)
          in effect.statGroups.entries) {
        final value = active.statGroups[name] ?? 0;
        if (value == 0) continue;
        for (final modifier in group.modifiers.modifiers) {
          modifiers.add(
            ModifierData(
              name: modifier.name,
              entries: [
                for (final entry in modifier.entries)
                  ModifierEntry(value: entry.value * value, scope: entry.scope),
              ],
            ),
          );
        }
        // Negative stat values never apply applicators (setStats clamps
        // the multiplier at zero).
        if (value > 0) {
          for (final applicator in group.applicators) {
            applicators.add((applicator: applicator, multiplier: value));
          }
        }
      }
    }
    return EffectContributions._(
      modifiers: modifiers,
      applicators: applicators,
      groups: groups,
    );
  }

  /// Contributions of no effects.
  static const none = EffectContributions._(
    modifiers: [],
    applicators: [],
    groups: {},
  );

  static final _cache = Expando<(CombatEffectRegistry, EffectContributions)>(
    'EffectContributions',
  );

  /// Every stat group's modifiers, scaled by the group's value.
  final List<ModifierData> modifiers;

  /// Applicators from stat groups, with the value that scales their chance.
  final List<({EffectApplicator applicator, num multiplier})> applicators;

  /// Every effect group with at least one active effect.
  final Set<MelvorId> groups;

  bool get isEmpty => modifiers.isEmpty && applicators.isEmpty;

  /// Sum of modifier [name]'s entries that are unscoped or scoped to one of
  /// [effectGroups] and to [damageType].
  num modifier(
    String name, {
    Set<MelvorId> effectGroups = const {},
    DamageType damageType = DamageType.normal,
  }) => sumModifier(
    modifiers,
    name,
    effectGroups: effectGroups,
    damageType: damageType,
  );
}

/// Sum of modifier [name]'s entries in [modifiers] that are not scoped to an
/// effect group or are scoped to one of [effectGroups], and are not scoped
/// to a damage type other than [damageType].
num sumModifier(
  Iterable<ModifierData> modifiers,
  String name, {
  Set<MelvorId> effectGroups = const {},
  DamageType damageType = DamageType.normal,
}) {
  num total = 0;
  for (final modifier in modifiers) {
    if (modifier.name != name) continue;
    for (final entry in modifier.entries) {
      final scope = entry.scope;
      if (scope != null) {
        final group = scope.effectGroupId;
        if (group != null && !effectGroups.contains(group)) continue;
        final type = scope.damageTypeId;
        if (type != null && type != damageType.id) continue;
      }
      total += entry.value;
    }
  }
  return total;
}
