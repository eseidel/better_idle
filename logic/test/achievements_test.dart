import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

MelvorId _id(String localId) => MelvorId('melvorF:$localId');

Achievement _achievement(String localId) =>
    testRegistries.achievements.byId(_id(localId))!;

SkillState _atLevel(int level) =>
    SkillState(xp: startXpForLevel(level), masteryPoolXp: 0);

void main() {
  setUpAll(loadTestRegistries);

  group('AchievementRegistry', () {
    test('loads all 92 achievements from melvorFull.json', () {
      expect(testRegistries.achievements.all, hasLength(92));
    });

    test('names achievements from their conditions', () {
      expect(_achievement('NEW_ACHIEVEMENT_1_5').name, '99 Attack');
      expect(
        _achievement('NEW_ACHIEVEMENT_1_31').description,
        'Kill Mumma Chicken.',
      );
      expect(_achievement('NEW_ACHIEVEMENT_2_14').name, 'Fire Cape');
      expect(_achievement('NEW_ACHIEVEMENT_1_0').name, 'Welcome to Melvor');
      expect(_achievement('NEW_ACHIEVEMENT_2_26').name, '200 Bank Slots');
      expect(
        _achievement('NEW_ACHIEVEMENT_3_0').name,
        'Hardcore Mode: 99 Strength',
      );
    });

    test('every achievement has a rule', () {
      for (final achievement in testRegistries.achievements.all) {
        expect(achievement.conditions, isNotEmpty, reason: '${achievement.id}');
      }
    });

    test('indexes achievements by trigger', () {
      final byKill = testRegistries.achievements.triggeredBy(
        AchievementTrigger.monsterKill,
      );
      expect(byKill, contains(_achievement('NEW_ACHIEVEMENT_1_31')));
      expect(byKill, isNot(contains(_achievement('NEW_ACHIEVEMENT_1_5'))));
    });
  });

  group('Achievement.isMet', () {
    test('character created is met by a new save', () {
      final state = GlobalState.empty(testRegistries);
      expect(_achievement('NEW_ACHIEVEMENT_1_0').isMet(state), isTrue);
    });

    test('skill level requirement', () {
      final attack99 = _achievement('NEW_ACHIEVEMENT_1_5');
      expect(attack99.isMet(GlobalState.test(testRegistries)), isFalse);
      final state = GlobalState.test(
        testRegistries,
        skillStates: {Skill.attack: _atLevel(99)},
      );
      expect(attack99.isMet(state), isTrue);
      // Any skill at 99, and any skill leveled.
      expect(_achievement('NEW_ACHIEVEMENT_1_3').isMet(state), isTrue);
      expect(_achievement('NEW_ACHIEVEMENT_1_1').isMet(state), isTrue);
    });

    test('hardcore achievements need a hardcore save', () {
      final state = GlobalState.test(
        testRegistries,
        skillStates: {Skill.strength: _atLevel(99)},
      );
      expect(_achievement('NEW_ACHIEVEMENT_1_6').isMet(state), isTrue);
      expect(_achievement('NEW_ACHIEVEMENT_3_0').isMet(state), isFalse);
      final hardcore = GlobalState.test(
        testRegistries,
        skillStates: {Skill.strength: _atLevel(99)},
        gameMode: testRegistries.gameModes.byId(
          const MelvorId('melvorF:Hardcore'),
        ),
      );
      expect(_achievement('NEW_ACHIEVEMENT_3_0').isMet(hardcore), isTrue);
    });

    test('monster killed and killed by a plant', () {
      final tally = StatisticsTally()
        ..recordMonsterKill(const MelvorId('melvorD:MummaChicken'))
        ..recordKilledBy(const MelvorId('melvorD:Plant'));
      final state = GlobalState.test(
        testRegistries,
        statistics: const Statistics.empty().adding(tally),
      );
      expect(_achievement('NEW_ACHIEVEMENT_1_31').isMet(state), isTrue);
      expect(_achievement('NEW_ACHIEVEMENT_2_27').isMet(state), isTrue);
    });

    test('item found stays met after the item is gone', () {
      final lemon = testItems.byId(const MelvorId('melvorD:Lemon'));
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.empty(testItems)
            .adding(ItemStack(lemon, count: 1))
            .removing(ItemStack(lemon, count: 1)),
      );
      expect(_achievement('NEW_ACHIEVEMENT_2_20').isMet(state), isTrue);
    });

    test('pets, bank slots and mastery', () {
      final state = GlobalState.test(testRegistries);
      expect(_achievement('NEW_ACHIEVEMENT_1_2').isMet(state), isFalse);
      expect(_achievement('NEW_ACHIEVEMENT_2_25').isMet(state), isFalse);
      expect(_achievement('NEW_ACHIEVEMENT_1_4').isMet(state), isFalse);
      // Every completion category is unfinished on a new save.
      expect(_achievement('NEW_ACHIEVEMENT_1_26').isMet(state), isFalse);

      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final grown = state.copyWith(
        unlockedPets: {testRegistries.pets.pets.first.id},
        actionStates: {tree.id: ActionState(masteryXp: startXpForLevel(99))},
        shop: state.shop.withPurchase(
          const MelvorId('melvorD:Extra_Bank_Slot'),
          count: 100,
        ),
      );
      expect(_achievement('NEW_ACHIEVEMENT_1_2').isMet(grown), isTrue);
      expect(_achievement('NEW_ACHIEVEMENT_1_4').isMet(grown), isTrue);
      expect(_achievement('NEW_ACHIEVEMENT_2_25').isMet(grown), isTrue);
    });
  });

  group('achievementTriggersBetween', () {
    test('no change fires nothing', () {
      final state = GlobalState.test(testRegistries);
      expect(achievementTriggersBetween(state, state), isEmpty);
    });

    test('a level up fires skillLevel, reaching 99 fires skill99', () {
      final before = GlobalState.test(
        testRegistries,
        skillStates: {Skill.attack: _atLevel(98)},
      );
      final levelUp = before.copyWith(
        skillStates: {...before.skillStates, Skill.attack: _atLevel(99)},
      );
      expect(achievementTriggersBetween(before, levelUp), {
        AchievementTrigger.skillLevel,
        AchievementTrigger.skill99,
      });
      // XP without a level up fires nothing.
      final xpOnly = before.copyWith(
        skillStates: {
          ...before.skillStates,
          Skill.attack: SkillState(
            xp: startXpForLevel(98) + 1,
            masteryPoolXp: 0,
          ),
        },
      );
      expect(achievementTriggersBetween(before, xpOnly), isEmpty);
    });

    test('a first kill fires newMonster, a repeat kill does not', () {
      const chicken = MelvorId('melvorD:Chicken');
      final before = GlobalState.test(testRegistries);
      final first = before.copyWith(
        statistics: before.statistics.recordingMonsterKill(chicken),
      );
      expect(achievementTriggersBetween(before, first), {
        AchievementTrigger.monsterKill,
        AchievementTrigger.newMonster,
      });
      final second = first.copyWith(
        statistics: first.statistics.recordingMonsterKill(chicken),
      );
      expect(achievementTriggersBetween(first, second), {
        AchievementTrigger.monsterKill,
      });
    });

    test('a new item, a death, a pet and bank slots each fire', () {
      final before = GlobalState.test(testRegistries);
      final logs = testItems.byName('Normal Logs');
      final after = before.copyWith(
        inventory: before.inventory.adding(ItemStack(logs, count: 1)),
        statistics: before.statistics.adding(
          StatisticsTally()..recordKilledBy(const MelvorId('melvorD:Plant')),
        ),
        unlockedPets: {testRegistries.pets.pets.first.id},
        shop: before.shop.withPurchase(
          const MelvorId('melvorD:Extra_Bank_Slot'),
        ),
      );
      expect(achievementTriggersBetween(before, after), {
        AchievementTrigger.itemFound,
        AchievementTrigger.playerDied,
        AchievementTrigger.pet,
        AchievementTrigger.bankSlots,
      });
    });

    test('mastery reaching 99 fires mastery99', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final before = GlobalState.test(testRegistries);
      final after = before.copyWith(
        actionStates: {tree.id: ActionState(masteryXp: startXpForLevel(99))},
      );
      expect(achievementTriggersBetween(before, after), {
        AchievementTrigger.mastery99,
      });
    });
  });

  group('checkAchievements', () {
    test('a full check earns what a new save already meets', () {
      final state = GlobalState.empty(testRegistries);
      final check = checkAchievements(state);
      expect(check.earned.map((a) => a.id), [_id('NEW_ACHIEVEMENT_1_0')]);
      expect(check.state.earnedAchievements, {_id('NEW_ACHIEVEMENT_1_0')});
      // Earned achievements are not earned again.
      final again = checkAchievements(check.state);
      expect(again.earned, isEmpty);
      expect(identical(again.state, check.state), isTrue);
    });

    test('a triggered check only looks at that trigger', () {
      final state = GlobalState.test(
        testRegistries,
        skillStates: {Skill.attack: _atLevel(99)},
      );
      final byPet = checkAchievements(
        state,
        triggers: {AchievementTrigger.pet},
      );
      expect(byPet.earned, isEmpty);
      final byLevel = checkAchievements(
        state,
        triggers: {AchievementTrigger.skillLevel},
      );
      expect(
        byLevel.earned.map((a) => a.id),
        containsAll([
          _id('NEW_ACHIEVEMENT_1_1'),
          _id('NEW_ACHIEVEMENT_1_3'),
          _id('NEW_ACHIEVEMENT_1_5'),
        ]),
      );
    });

    test('checkAchievementsAfter earns from what changed', () {
      final before = GlobalState.test(testRegistries);
      final after = before.copyWith(
        statistics: before.statistics.recordingMonsterKill(
          const MelvorId('melvorD:MummaChicken'),
        ),
      );
      final check = checkAchievementsAfter(before, after);
      expect(check.earned.map((a) => a.id), [_id('NEW_ACHIEVEMENT_1_31')]);
    });

    test('earned achievements survive a save and load', () {
      final state = checkAchievements(GlobalState.empty(testRegistries)).state;
      final loaded = GlobalState.fromJson(testRegistries, state.toJson());
      expect(loaded.earnedAchievements, state.earnedAchievements);
    });
  });
}
