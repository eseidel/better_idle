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

    test('round-trips skill and general counters through JSON', () {
      final tally = StatisticsTally()
        ..addSkill(Skill.cooking, SkillStat.failures, 3)
        ..addSkill(Skill.cooking, SkillStat.actions, 10)
        ..addGeneral(GeneralStat.deaths, 2)
        ..recordKilledBy(cow);
      final statistics = const Statistics.empty().adding(tally);
      final loaded = Statistics.fromJson(statistics.toJson());
      expect(loaded.skillStat(Skill.cooking, SkillStat.failures), 3);
      expect(loaded.skillStat(Skill.cooking, SkillStat.actions), 10);
      expect(loaded.generalStat(GeneralStat.deaths), 2);
      expect(loaded.killedByCount(cow), 1);
    });

    test('round-trips per-monster counters through JSON', () {
      final tally = StatisticsTally()
        ..recordPlayerHit(cow, 7)
        ..recordPlayerMiss(cow)
        ..recordMonsterHit(cow, 3)
        ..addMonster(cow, MonsterStat.seen);
      final loaded = Statistics.fromJson(
        const Statistics.empty().adding(tally).toJson(),
      );
      expect(loaded.monsterStat(cow, MonsterStat.damageDealt), 7);
      expect(loaded.monsterStat(cow, MonsterStat.playerHits), 1);
      expect(loaded.monsterStat(cow, MonsterStat.playerMisses), 1);
      expect(loaded.monsterStat(cow, MonsterStat.damageTaken), 3);
      expect(loaded.monsterStat(cow, MonsterStat.monsterHits), 1);
      expect(loaded.monsterStat(cow, MonsterStat.seen), 1);
      expect(loaded.monsterStat(chicken, MonsterStat.seen), 0);
      // The general counters see the same hits.
      expect(loaded.generalStat(GeneralStat.damageDealt), 7);
      expect(loaded.generalStat(GeneralStat.attacksHit), 1);
      expect(loaded.generalStat(GeneralStat.attacksMissed), 1);
      expect(loaded.generalStat(GeneralStat.damageTaken), 3);
    });

    test('fromJson skips unknown skills and counters', () {
      final loaded = Statistics.fromJson(const {
        'general': {'deaths': 1, 'notAStat': 5},
        'skills': {
          'melvorD:Cooking': {'actions': 2, 'notAStat': 5},
          'melvorItA:Not_A_Skill': {'actions': 4},
        },
      });
      expect(loaded.generalStat(GeneralStat.deaths), 1);
      expect(loaded.general.length, 1);
      expect(loaded.skillStat(Skill.cooking, SkillStat.actions), 2);
      expect(loaded.skills.keys, [Skill.cooking]);
    });

    test('adding sums onto existing counters', () {
      final first = const Statistics.empty()
          .addingGeneral(GeneralStat.gpEarned, 10)
          .adding(
            StatisticsTally()..addSkill(Skill.mining, SkillStat.actions, 1),
          );
      final second = first.adding(
        StatisticsTally()
          ..addGeneral(GeneralStat.gpEarned, 5)
          ..addSkill(Skill.mining, SkillStat.actions, 2)
          ..recordMonsterKill(chicken),
      );
      expect(second.generalStat(GeneralStat.gpEarned), 15);
      expect(second.skillStat(Skill.mining, SkillStat.actions), 3);
      expect(second.totalMonsterKills, 1);
      // The original is unchanged.
      expect(first.skillStat(Skill.mining, SkillStat.actions), 1);
    });

    test('an empty tally returns the same statistics', () {
      const statistics = Statistics.empty();
      expect(identical(statistics.adding(StatisticsTally()), statistics), true);
    });

    test('tally clear resets every counter', () {
      final tally = StatisticsTally()
        ..addGeneral(GeneralStat.deaths, 1)
        ..addSkill(Skill.mining, SkillStat.actions, 1)
        ..recordMonsterKill(chicken)
        ..recordKilledBy(cow);
      expect(tally.isEmpty, false);
      tally
        ..clear()
        ..addGeneral(GeneralStat.deaths, 0);
      expect(tally.isEmpty, true);
    });

    test('item counters sum per item and round-trip through JSON', () {
      const logs = MelvorId('melvorD:Normal_Logs');
      const shrimp = MelvorId('melvorD:Shrimp');
      final stats = const Statistics.empty()
          .adding(
            StatisticsTally()
              ..addItem(logs, ItemStat.timesSold, 3)
              ..addItem(shrimp, ItemStat.timesEaten, 1),
          )
          .adding(StatisticsTally()..addItem(logs, ItemStat.timesSold, 2));
      expect(stats.itemStat(logs, ItemStat.timesSold), 5);
      expect(stats.itemStat(shrimp, ItemStat.timesEaten), 1);
      expect(stats.itemStat(shrimp, ItemStat.timesSold), 0);

      final loaded = Statistics.fromJson(stats.toJson());
      expect(loaded.itemStat(logs, ItemStat.timesSold), 5);
      expect(loaded.itemStat(shrimp, ItemStat.timesEaten), 1);
    });

    test('maybeFromJson returns null for null', () {
      expect(Statistics.maybeFromJson(null), isNull);
    });

    test('recordingRaid sums counters and keeps the best raid', () {
      final stats = const Statistics.empty()
          .recordingRaid(kills: 12, waves: 3, ticks: 900, coins: 40, died: true)
          .recordingRaid(kills: 5, waves: 1, ticks: 300, coins: 0, died: false);
      expect(stats.raidStat(RaidStat.golbinsKilled), 17);
      expect(stats.raidStat(RaidStat.wavesCompleted), 4);
      expect(stats.raidStat(RaidStat.deaths), 1);
      expect(stats.raidStat(RaidStat.raidCoinsEarned), 40);
      expect(stats.raidStat(RaidStat.ticksSpent), 1200);
      expect(stats.raidStat(RaidStat.longestRaidTicks), 900);
      expect(stats.raidStat(RaidStat.mostWavesCompleted), 3);

      final loaded = Statistics.fromJson(stats.toJson());
      for (final stat in RaidStat.values) {
        expect(loaded.raidStat(stat), stats.raidStat(stat), reason: '$stat');
      }
      // Adding a tally keeps raid counters.
      final added = stats.addingGeneral(GeneralStat.deaths, 1);
      expect(added.raidStat(RaidStat.golbinsKilled), 17);
    });
  });
}
