/// The player and the monster as the effect engine reads them.
library;

import 'package:logic/src/combat_effects/effect_engine.dart';
import 'package:logic/src/combat_stats.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/modifier_provider.dart';

/// Reads a [Stats] by the stat names effect expressions use.
num _stat(Stats stats, String name) => switch (name) {
  'maxHit' => stats.maxHit,
  'minHit' => stats.minHit,
  'attackInterval' => stats.attackSpeed * 1000,
  'damageReduction' => stats.damageReduction * 100,
  _ => 0,
};

/// The player, read lazily from [state]: most effect events (a DoT proc)
/// read nothing or one modifier, so stats are computed only when asked.
class PlayerCombatant implements CombatantView {
  PlayerCombatant(this.state, this._conditionContext);

  final GlobalState state;
  final ConditionContext Function() _conditionContext;

  /// The combat condition context, built on first use.
  late final ConditionContext conditionContext = _conditionContext();

  late final ModifierProvider modifiers = state.createCombatModifierProvider(
    conditionContext: conditionContext,
  );
  late final PlayerCombatStats stats = computePlayerStats(
    state,
    conditionContext: conditionContext,
  );

  @override
  late final int maxHitpoints = state.maxPlayerHp;

  @override
  bool get isBoss => false;

  @override
  bool get isImmuneToOpponent => false;

  @override
  num modifier(String name, {Set<MelvorId> effectGroups = const {}}) =>
      modifiers.effectGroupModifier(
        name,
        effectGroups.isEmpty ? modifiers.combatEffects.groups : effectGroups,
      );

  @override
  num stat(String name) => switch (name) {
    'accuracy' => stats.accuracy,
    'maxHitpoints' => maxHitpoints,
    'evasion.melee' => stats.meleeEvasion,
    'evasion.ranged' => stats.rangedEvasion,
    'evasion.magic' => stats.magicEvasion,
    _ => _stat(stats, name),
  };

  @override
  num level(String skill) {
    for (final candidate in Skill.values) {
      if (candidate.name == skill) {
        return state.skillState(candidate).skillLevel;
      }
    }
    return 0;
  }

  @override
  num get resistance => stats.damageReduction * 100;

  @override
  num applyDamageModifiers(num damage) =>
      damage * (1 + modifiers.damageDealt / 100);
}

/// A monster with its passives and active effects.
class MonsterCombatant implements CombatantView {
  MonsterCombatant(this.action, this.modifiers);

  final CombatAction action;
  final MonsterModifiers modifiers;

  late final MonsterCombatStats stats = MonsterCombatStats.withEffects(
    action,
    modifiers.effects,
  );

  @override
  int get maxHitpoints => action.maxHp;

  @override
  bool get isBoss => action.isBoss;

  @override
  bool get isImmuneToOpponent => false;

  @override
  num modifier(String name, {Set<MelvorId> effectGroups = const {}}) =>
      modifiers(name, effectGroups: effectGroups.isEmpty ? null : effectGroups);

  @override
  num stat(String name) => switch (name) {
    'accuracy' => stats.accuracy,
    'maxHitpoints' => maxHitpoints,
    'evasion.melee' => stats.meleeEvasion,
    'evasion.ranged' => stats.rangedEvasion,
    'evasion.magic' => stats.magicEvasion,
    _ => _stat(stats, name),
  };

  @override
  num level(String skill) => action.levels.byMelvorName(skill);

  @override
  num get resistance => stats.damageReduction * 100;

  @override
  num applyDamageModifiers(num damage) =>
      damage * (1 + modifiers('damageDealt') / 100);
}
