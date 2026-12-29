import 'dart:math';

import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/combat_effects/combat_effect_registry.dart';
import 'package:logic/src/data/combat_effects/expression.dart';
import 'package:logic/src/data/combat_effects/special_attack.dart';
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

/// What the player's [attack] does, on one line: its hits, their damage and
/// what it applies. Written from the attack's own numbers, as its
/// description is a template only Melvor fills in.
String describeSpecialAttack(
  SpecialAttack attack, {
  required CombatEffectRegistry effects,
  required ModifierMetadataRegistry modifierMetadata,
  required int numberMultiplier,
}) {
  final hits = attack.attackCount;
  // A hit deals the sum of its terms. Hits that differ are listed in order.
  final each = {
    for (var hit = 0; hit < hits; hit++)
      [
        for (final roll in attack.damageForHit(hit))
          _describeDamage(roll, numberMultiplier),
      ].join(' plus '),
  }.where((text) => text.isNotEmpty).toList();
  Set<String> describe(List<EffectApplicator> applicators) => {
    for (final applicator in applicators)
      _describeAttackEffect(
        applicator,
        attack,
        effects: effects,
        modifierMetadata: modifierMetadata,
        numberMultiplier: numberMultiplier,
      ),
  };
  final prehit = describe(attack.prehitEffects);
  final onhit = describe(attack.onhitEffects);
  final sentences = [
    if (each.length > 1)
      '$hits hits: ${each.join(', then ')}'
    else if (each.isNotEmpty)
      hits > 1 ? '$hits hits of ${each.single}' : 'Hits for ${each.single}'
    else
      'Deals no damage',
    if (attack.cantMiss) "Can't miss",
    if (attack.lifesteal > 0) 'Heals ${attack.lifesteal}% of the damage',
    if (prehit.isNotEmpty) prehit.join(', '),
    if (onhit.isNotEmpty) 'On a hit: ${onhit.join(', ')}',
  ];
  return [
    for (final sentence in sentences)
      '${sentence[0].toUpperCase()}${sentence.substring(1)}.',
  ].join(' ');
}

/// What [applicator] does to a fighter. An effect named after its attack
/// says nothing by name, so its modifiers are listed instead.
String _describeAttackEffect(
  EffectApplicator applicator,
  SpecialAttack attack, {
  required CombatEffectRegistry effects,
  required ModifierMetadataRegistry modifierMetadata,
  required int numberMultiplier,
}) {
  final byName = _describeApplicator(applicator, effects);
  final selection = applicator.selection;
  if (selection is! SingleEffect) return byName;
  final effect = effects.effect(selection.effectId);
  if (effect.name != attack.name) return byName;
  final modifiers = [
    for (final group in effect.statGroups.values)
      ...modifierMetadata.describeModifiers(
        group.modifiers,
        numberMultiplier: numberMultiplier,
      ),
  ];
  if (modifiers.isEmpty) return byName;
  num? parameter(String name) =>
      selection.initialParams[name] ?? effect.parameters[name];
  final target = applicator.targetOverride ?? effect.target;
  final chance = applicator.chance;
  final turns = parameter('turns');
  final stacks = parameter('maxStacks');
  return [
    if (chance < 100) '$chance% chance: ',
    if (target == EffectTarget.target) 'the enemy gets ' else 'you get ',
    modifiers.join(', '),
    if (turns != null) ' for $turns turn${turns == 1 ? '' : 's'}',
    if (stacks != null && stacks > 1) ', up to $stacks times',
  ].join();
}

/// The most [roll] deals.
String _describeDamage(DamageRoll roll, int numberMultiplier) {
  final percent = '${roll.maxPercent}%';
  final fixed = roll.maxPercent * numberMultiplier;
  final isTarget = roll.character == DamageRollCharacter.target;
  final whose = isTarget ? "the enemy's" : 'your';
  return switch (roll.maxRoll) {
    // A `Normal` damage entry: a share of a whole min to max roll.
    DamageRollType.maxHit
        when roll.roll &&
            roll.minRoll == DamageRollType.minHit &&
            roll.minPercent == roll.maxPercent =>
      '$percent of ${isTarget ? "the enemy's normal" : 'normal'} damage',
    DamageRollType.maxHit when roll.roll => 'up to $percent of $whose max hit',
    DamageRollType.maxHit => '$percent of $whose max hit',
    DamageRollType.maxHP => '$percent of $whose max HP',
    DamageRollType.currentHP when roll.roll =>
      'up to $percent of $whose current HP',
    DamageRollType.currentHP => '$percent of $whose current HP',
    DamageRollType.fixed =>
      '${fixed == fixed.roundToDouble() ? fixed.toInt() : fixed} damage',
    // Formulas of a single attack each, too long to spell out here.
    _ => 'special damage',
  };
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
