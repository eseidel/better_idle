import 'dart:math';

import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_effects/combat_effect_registry.dart';
import 'package:logic/src/data/combat_effects/expression.dart';
import 'package:logic/src/types/modifier_metadata.dart';
import 'package:meta/meta.dart';

/// An active effect as the combat screen shows it.
@immutable
class EffectDisplay {
  const EffectDisplay({required this.effect, this.count});

  /// The effect's definition: name and icon.
  final CombatEffect effect;

  /// The number shown on the icon, from the effect's `turnText` (turns,
  /// procs or stacks left, by template). Null shows none.
  final int? count;

  /// The effects on one combatant that have an icon, in application order.
  static List<EffectDisplay> of(
    CombatantEffects effects,
    CombatEffectRegistry registry,
  ) => [
    for (final active in effects.effects)
      if (registry.effect(active.effectId) case final effect
          when !effect.noIcon)
        EffectDisplay(effect: effect, count: _count(effect, active)),
  ];

  static int? _count(CombatEffect effect, ActiveEffect active) =>
      effect.turnText?.evaluate(_ActiveEffectScope(active)).floor();
}

/// What [passive] does, one line each: Melvor's description when it has
/// one, otherwise its modifiers and then the effects it applies. Most
/// combat event passives have no description of their own.
List<String> describePassive(
  CombatPassive passive, {
  required ModifierMetadataRegistry modifierMetadata,
  required CombatEffectRegistry effects,
  required int numberMultiplier,
}) {
  if (passive.description case final description?) return [description];
  return [
    ...modifierMetadata.describeModifiers(
      passive.modifiers,
      numberMultiplier: numberMultiplier,
    ),
    for (final applicator in passive.applicators)
      _describeApplicator(applicator, effects),
  ];
}

String _describeApplicator(
  EffectApplicator applicator,
  CombatEffectRegistry effects,
) {
  final name = switch (applicator.selection) {
    SingleEffect(:final effectId) => effects.effect(effectId).name,
    EffectTableRoll(:final tableId) => tableId.name,
  };
  final chance = applicator.chance;
  return chance >= 100 ? 'Applies $name' : '$chance% chance to apply $name';
}

/// Reads an active effect's own parameters and stat groups; anything else
/// reads as 0 (a display needs no battle).
class _ActiveEffectScope implements EffectScope {
  _ActiveEffectScope(this.active);

  final ActiveEffect active;

  @override
  num read(EffectRef ref) => switch (ref) {
    ParameterRef(:final name) => active.parameters[name] ?? 0,
    StatGroupRef(:final name) => active.statGroups[name] ?? 0,
    _ => 0,
  };

  // Display never rolls.
  @override
  double nextDouble() => _random.nextDouble();

  static final _random = Random(0);
}
