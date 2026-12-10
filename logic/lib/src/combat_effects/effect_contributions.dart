import 'dart:math';

import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_effects/combat_effect_registry.dart';
import 'package:logic/src/data/combat_effects/expression.dart';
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
    this.prayerMultiplier = 0,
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
    num prayerMultiplier = 0;
    for (final active in effects.effects) {
      final effect = registry.effect(active.effectId);
      groups.addAll(effect.effectGroups);
      prayerMultiplier = max(
        prayerMultiplier,
        _prayerMultiplier(effect, active),
      );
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
      prayerMultiplier: prayerMultiplier,
    );
  }

  /// The unholy prayer multiplier [active] sets: the value of its
  /// [UpdatePrayerModifiers] run when a parameter changes, read from its
  /// current parameters. An effect without one sets none (0).
  static num _prayerMultiplier(CombatEffect effect, ActiveEffect active) {
    for (final behavior in effect.behaviors) {
      if (behavior is! UpdatePrayerModifiers) continue;
      if (!behavior.triggers.any(
        (t) => t.event == EffectEvent.parameterChanged,
      )) {
        continue;
      }
      return behavior.updateTo.evaluate(_ParameterScope(active.parameters));
    }
    return 0;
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

  /// How strongly the opponent's unholy prayers apply: the Unholy Mark's
  /// stacks (`Player.unholyPrayerMultiplier`), 0 without one.
  final num prayerMultiplier;

  bool get isEmpty =>
      modifiers.isEmpty && applicators.isEmpty && prayerMultiplier == 0;

  /// Whether [other] gives the same [modifiers] in the same [groups].
  /// Effects whose turns or stacks change without changing what they add
  /// give new contributions that are the same in this sense.
  bool sameModifiersAs(EffectContributions other) {
    if (identical(this, other)) return true;
    if (modifiers.length != other.modifiers.length ||
        groups.length != other.groups.length ||
        !groups.containsAll(other.groups)) {
      return false;
    }
    for (var i = 0; i < modifiers.length; i++) {
      if (modifiers[i] != other.modifiers[i]) return false;
    }
    return true;
  }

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

/// Reads an effect's own parameters (`p.name`); anything else is 0.
class _ParameterScope implements EffectScope {
  _ParameterScope(this.parameters);

  final Map<String, num> parameters;

  @override
  num read(EffectRef ref) =>
      ref is ParameterRef ? parameters[ref.name] ?? 0 : 0;

  @override
  double nextDouble() => 0;
}
