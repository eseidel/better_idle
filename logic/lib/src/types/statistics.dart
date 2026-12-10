import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

/// Lifetime counters about what the player has done, kept across the whole
/// save. Mirrors the parts of Melvor's `Statistics` (statistics.js) that
/// gameplay reads.
///
/// Items found are counted by `Inventory` (`totalAcquiredCount`), since every
/// item enters the bank through `Inventory.adding`. Events that don't touch
/// the bank are recorded here, from the `StateUpdateBuilder` hook that
/// handles them (for example `trackMonsterKill`). New counters belong here
/// so the completion log and statistics screen read one source.
@immutable
class Statistics {
  const Statistics({this.monsterKills = const {}});

  const Statistics.empty() : monsterKills = const {};

  factory Statistics.fromJson(Map<String, dynamic> json) {
    final killsJson = json['monsterKills'] as Map<String, dynamic>? ?? {};
    return Statistics(
      monsterKills: killsJson.map(
        (key, value) => MapEntry(MelvorId.fromJson(key), value as int),
      ),
    );
  }

  /// Deserializes [Statistics] from a dynamic JSON value, or null if absent.
  static Statistics? maybeFromJson(dynamic json) {
    if (json == null) return null;
    return Statistics.fromJson(json as Map<String, dynamic>);
  }

  /// Monster ID to the number of times the player has killed it.
  ///
  /// Melvor's `MonsterStats.KilledByPlayer`.
  final Map<MelvorId, int> monsterKills;

  /// How many times the player has killed [monsterId].
  int monsterKillCount(MelvorId monsterId) => monsterKills[monsterId] ?? 0;

  /// Returns a copy with one more kill of [monsterId].
  Statistics recordingMonsterKill(MelvorId monsterId) {
    return Statistics(
      monsterKills: {
        ...monsterKills,
        monsterId: monsterKillCount(monsterId) + 1,
      },
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'monsterKills': monsterKills.map(
        (key, value) => MapEntry(key.toJson(), value),
      ),
    };
  }
}
