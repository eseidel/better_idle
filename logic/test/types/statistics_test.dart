import 'package:logic/logic.dart';
import 'package:test/test.dart';

void main() {
  const chicken = MelvorId('melvorD:Chicken');
  const cow = MelvorId('melvorD:Cow');

  group('Statistics', () {
    test('empty has no kills', () {
      expect(const Statistics.empty().monsterKillCount(chicken), 0);
    });

    test('recordingMonsterKill counts each monster separately', () {
      final statistics = const Statistics.empty()
          .recordingMonsterKill(chicken)
          .recordingMonsterKill(chicken)
          .recordingMonsterKill(cow);
      expect(statistics.monsterKillCount(chicken), 2);
      expect(statistics.monsterKillCount(cow), 1);
    });

    test('round-trips through JSON', () {
      final statistics = Statistics(monsterKills: {chicken: 4, cow: 1});
      final loaded = Statistics.fromJson(statistics.toJson());
      expect(loaded.monsterKills, statistics.monsterKills);
    });

    test('maybeFromJson returns null for null', () {
      expect(Statistics.maybeFromJson(null), isNull);
    });
  });
}
