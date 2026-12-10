/// Applicators from several sources combined into one roll.
library;

import 'package:collection/collection.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:meta/meta.dart';

/// One chance a [MergedApplicator] gets from one source: `chance` percent,
/// counted only while `condition` holds when it has one.
typedef ApplicatorChance = ({num chance, ModifierCondition? condition});

/// Applicators that would apply the same thing at the same time, merged so
/// they roll once with their chances added (Character.mergeEffectApplicator).
///
/// Two Poison Virulence Rings' worth of poison is one 40% roll, not two 20%
/// rolls.
@immutable
class MergedApplicator {
  const MergedApplicator(this.applicator, this.chances);

  /// The first applicator merged in; its selection, trigger, target and
  /// barrier rule stand for all of them. Its own chance is in [chances].
  final EffectApplicator applicator;

  /// Every merged applicator's chance, with the condition it came with.
  final List<ApplicatorChance> chances;

  /// Merges [applicators] (CombatEffectApplicator.matches and merge): those
  /// with the same effect or table, initial parameters, trigger, target and
  /// barrier rule become one.
  ///
  /// Merges into a copy of [into] when given, so more sources can join
  /// an already merged list.
  static List<MergedApplicator> mergeAll(
    Iterable<EffectApplicator> applicators, {
    List<MergedApplicator> into = const [],
  }) {
    final merged = <EffectApplicator, List<ApplicatorChance>>{
      for (final entry in into) entry.applicator: [...entry.chances],
    };
    for (final applicator in applicators) {
      final match = merged.keys.firstWhereOrNull(
        (other) => _sameApplication(other, applicator),
      );
      (merged[match ?? applicator] ??= []).add((
        chance: applicator.chance,
        condition: applicator.condition,
      ));
    }
    return [
      for (final MapEntry(:key, :value) in merged.entries)
        MergedApplicator(key, List.unmodifiable(value)),
    ];
  }
}

const _paramsEqual = MapEquality<String, num>();

bool _sameApplication(EffectApplicator a, EffectApplicator b) {
  if (a.appliesWhen != b.appliesWhen ||
      a.targetOverride != b.targetOverride ||
      a.bypassBarrier != b.bypassBarrier) {
    return false;
  }
  return switch ((a.selection, b.selection)) {
    (final SingleEffect x, final SingleEffect y) =>
      x.effectId == y.effectId &&
          _paramsEqual.equals(x.initialParams, y.initialParams),
    (final EffectTableRoll x, final EffectTableRoll y) =>
      x.tableId == y.tableId,
    _ => false,
  };
}
