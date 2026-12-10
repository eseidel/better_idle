import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  const peri = MelvorId('melvorF:Peri');
  const otto = MelvorId('melvorF:Otto');
  const goldenGolbin = MelvorId('melvorD:GoldenGolbin');

  // CombatManager.rewardForEnemyDeath: each kill in a slayer area rolls
  // PetManager.rollForPet(area.pet), a 1 in weight chance.
  group('slayer area pets', () {
    SlayerArea area(String id) =>
        testRegistries.slayer.areas.byId(MelvorId(id))!;

    test('Perilous Peaks and Dark Waters carry Peri and Otto', () {
      final peaks = area('melvorF:Perilous_Peaks').pet!;
      expect(peaks.petId, peri);
      expect(peaks.weight, 7500);
      expect(area('melvorF:Dark_Waters').pet!.petId, otto);
    });

    Set<MelvorId> petsAfterKill(Random random) {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries))
        ..rewardKillPets(
          testRegistries.combatAction('Cow'),
          random,
          slayerArea: area('melvorF:Perilous_Peaks'),
        );
      return builder.state.unlockedPets;
    }

    test('a lucky kill finds the area pet', () {
      // nextInt returns 0: the 1 in 7500 roll hits.
      expect(petsAfterKill(FixedRandom(0)), contains(peri));
    });

    test('an unlucky kill does not', () {
      expect(petsAfterKill(Random(1)), isNot(contains(peri)));
    });
  });

  // BaseManager.onEnemyDeath: the Golden Golbin comes with the Golbin's
  // 42,069th kill.
  group('Golden Golbin', () {
    late CombatAction golbin;
    setUpAll(() => golbin = testRegistries.combatAction('Golbin'));

    Set<MelvorId> petsAfterKillWith(int priorKills) {
      final state = GlobalState.test(
        testRegistries,
        statistics: Statistics(monsterKills: {golbin.id.localId: priorKills}),
      );
      final builder = StateUpdateBuilder(state)
        ..trackMonsterKill(golbin.id.localId)
        ..rewardKillPets(golbin, Random(0));
      return builder.state.unlockedPets;
    }

    test('the Golbin carries the kill count pet', () {
      expect(golbin.killPet!.petId, goldenGolbin);
      expect(golbin.killPet!.kills, 42069);
    });

    test('unlocks on the 42,069th kill', () {
      expect(petsAfterKillWith(42068), contains(goldenGolbin));
    });

    test('not before', () {
      expect(petsAfterKillWith(42067), isNot(contains(goldenGolbin)));
    });

    // BaseManager.onEnemyDeath adds RaidStats.GolbinsKilled.
    test('raid golbins count toward it', () {
      final stats = const Statistics.empty().recordingRaid(
        kills: 42000,
        waves: 0,
        ticks: 0,
        coins: 0,
        died: true,
      );
      final state = GlobalState.test(
        testRegistries,
        statistics: Statistics(
          monsterKills: {golbin.id.localId: 68},
          raid: stats.raid,
        ),
      );
      final builder = StateUpdateBuilder(state)
        ..trackMonsterKill(golbin.id.localId)
        ..rewardKillPets(golbin, Random(0));
      expect(builder.state.unlockedPets, contains(goldenGolbin));
    });

    test('a raid kill can unlock it', () {
      final stats = Statistics(monsterKills: {golbin.id.localId: 42068});
      var state = GlobalState.test(
        testRegistries,
        statistics: stats,
      ).selectRaidDifficulty(RaidDifficulty.easy).startRaid(Random(0));
      final random = Random(0);
      for (var i = 0; i < 5000; i++) {
        final run = state.golbinRaid.run;
        if (run == null || run.kills > 0) break;
        state = state.advanceRaid(1, random);
      }
      expect(state.golbinRaid.run!.kills, 1);
      expect(state.unlockedPets, contains(goldenGolbin));
    });

    test('a fight kills the last Golbin and unlocks it', () {
      const level99 = SkillState(xp: 13034432, masteryPoolXp: 0);
      final state = GlobalState.test(
        testRegistries,
        statistics: Statistics(monsterKills: {golbin.id.localId: 42068}),
        skillStates: const {
          Skill.attack: level99,
          Skill.strength: level99,
          Skill.defence: level99,
          Skill.hitpoints: level99,
        },
      ).startAction(golbin, random: Random(0));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 3000, random: Random(0));
      final after = builder.build();
      expect(
        after.statistics.monsterKillCount(golbin.id.localId),
        greaterThanOrEqualTo(42069),
      );
      expect(after.unlockedPets, contains(goldenGolbin));
    });
  });

  // Skill.addMasteryXP: Saki unlocks when any action's mastery XP passes
  // level 120's.
  group('Saki', () {
    late SkillAction action;
    setUpAll(() => action = testRegistries.woodcutting.actions.first);

    Set<MelvorId> petsAfterMasteryXp(int xp) {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries))
        ..addActionMasteryXp(action.id, xp);
      return builder.state.unlockedPets;
    }

    test('unlocks past level 120 mastery XP', () {
      expect(petsAfterMasteryXp(startXpForLevel(120) + 1), contains(sakiPetId));
    });

    test('not at level 99', () {
      expect(
        petsAfterMasteryXp(startXpForLevel(99)),
        isNot(contains(sakiPetId)),
      );
    });
  });
}
