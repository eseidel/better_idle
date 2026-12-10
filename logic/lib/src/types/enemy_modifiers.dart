import 'package:collection/collection.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// Modifiers the player's side gives the monster they fight: gear, pets,
/// prayers and synergies (Melvor's `Enemy.computeModifiers`), totalled by
/// name.
///
/// Equal sets compare equal, so monster stats can be cached per set rather
/// than recomputed every attack.
@immutable
class EnemyModifiers {
  EnemyModifiers._(this._totals)
    : hashCode = const MapEquality<String, num>().hash(_totals);

  /// Totals every entry of [modifiers] by name, dropping those that sum
  /// to zero.
  factory EnemyModifiers.sum(Iterable<ModifierData> modifiers) {
    final totals = <String, num>{};
    for (final modifier in modifiers) {
      for (final entry in modifier.entries) {
        totals[modifier.name] = (totals[modifier.name] ?? 0) + entry.value;
      }
    }
    totals.removeWhere((_, total) => total == 0);
    return totals.isEmpty ? none : EnemyModifiers._(Map.unmodifiable(totals));
  }

  static final EnemyModifiers none = EnemyModifiers._(const {});

  final Map<String, num> _totals;

  bool get isEmpty => _totals.isEmpty;

  /// The total of modifier [name].
  num call(String name) => _totals[name] ?? 0;

  @override
  final int hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EnemyModifiers &&
          const MapEquality<String, num>().equals(_totals, other._totals);

  @override
  String toString() => 'EnemyModifiers($_totals)';
}
