import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(() async {
    await loadTestRegistries();
  });

  group('Skill', () {
    test('leveled skills leave out Combat and Alt. Magic', () {
      expect(Skill.leveled, isNot(contains(Skill.combat)));
      expect(Skill.leveled, isNot(contains(Skill.altMagic)));
      expect(Skill.leveled, contains(Skill.hitpoints));
      expect(Skill.leveled, contains(Skill.town));
      expect(Skill.leveled, hasLength(24));
    });

    test('mastery skills match Melvor', () {
      // altMagic.js and the combat skills return false from hasMastery.
      expect(Skill.altMagic.hasMastery, isFalse);
      expect(Skill.attack.hasMastery, isFalse);
      expect(Skill.town.hasMastery, isFalse);
      expect(Skill.woodcutting.hasMastery, isTrue);
      expect(Skill.farming.hasMastery, isTrue);
      expect(Skill.withMastery, hasLength(15));
    });
  });

  group('CompletionProgress', () {
    test('percent is current over maximum', () {
      expect(const CompletionProgress(1, 4).percent, 25);
    });

    test('nothing to do counts as complete', () {
      // completionLog.js CompletionProgress.getPercent returns 100 when
      // the maximum is 0.
      expect(CompletionProgress.zero.percent, 100);
      expect(CompletionProgress.zero.isComplete, isTrue);
    });

    test('adds component-wise', () {
      expect(
        const CompletionProgress(1, 2) + const CompletionProgress(3, 4),
        const CompletionProgress(4, 6),
      );
    });
  });

  group('Completion', () {
    test('registries leave out ignoreCompletion entries', () {
      final burnt = testItems.byName('Burnt Shrimp');
      expect(burnt.ignoreCompletion, isTrue);
      expect(testRegistries.completionItems, isNot(contains(burnt)));
      expect(
        testRegistries.completionItems,
        contains(testItems.byName('Normal Logs')),
      );
      expect(
        testRegistries.completionMonsters.map((m) => m.id.localId),
        isNot(contains(const MelvorId('melvorF:Bane'))),
      );
      expect(
        testRegistries.completionMonsters.map((m) => m.id.localId),
        contains(const MelvorId('melvorD:Chicken')),
      );
    });

    test('a fresh save starts at level 1 everywhere', () {
      final state = GlobalState.test(testRegistries);
      final completion = state.completion;

      final skillCount = Skill.leveled.length;
      expect(
        completion.skills,
        CompletionProgress(skillCount, skillCount * 99),
      );

      // Untrained actions count as mastery level 1.
      final actionCount = Skill.withMastery
          .map((s) => testRegistries.masteryActionsForSkill(s).length)
          .fold(0, (a, b) => a + b);
      expect(
        completion.mastery,
        CompletionProgress(actionCount, actionCount * 99),
      );

      expect(completion.items.current, 0);
      expect(completion.items.maximum, testRegistries.completionItems.length);
      expect(completion.monsters.current, 0);
      expect(completion.pets.current, 0);
    });

    test('counts skill levels up to 99', () {
      final state = GlobalState.test(
        testRegistries,
        skillStates: {
          Skill.woodcutting: SkillState(
            xp: startXpForLevel(99),
            masteryPoolXp: 0,
          ),
        },
      );
      expect(
        Completion.skillProgress(state, Skill.woodcutting),
        const CompletionProgress(99, 99),
      );
      expect(state.completion.skills.current, Skill.leveled.length - 1 + 99);
    });

    test('counts mastery levels per action', () {
      final normalTree = testRegistries.woodcuttingAction('Normal Tree');
      final state = GlobalState.test(
        testRegistries,
        actionStates: {
          normalTree.id: ActionState(masteryXp: startXpForLevel(10)),
        },
      );
      final trees = testRegistries.masteryActionsForSkill(Skill.woodcutting);
      expect(
        Completion.masteryProgress(state, Skill.woodcutting),
        CompletionProgress(trees.length - 1 + 10, trees.length * 99),
      );
      expect(
        Completion.masteryProgress(state, Skill.altMagic),
        CompletionProgress.zero,
      );
    });

    test('counts found items, killed monsters and unlocked pets', () {
      final logs = testItems.byName('Normal Logs');
      final pet = testRegistries.pets.completionPets.first;
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.empty(testItems).adding(ItemStack(logs, count: 1)),
        statistics: Statistics(
          monsterKills: {const MelvorId('melvorD:Chicken'): 2},
        ),
        unlockedPets: {pet.id},
      );
      final completion = state.completion;
      expect(completion.items.current, 1);
      expect(completion.monsters.current, 1);
      expect(completion.pets.current, 1);
    });

    test('percent is the mean of the five categories', () {
      // completionLog.js computeTotalProgressPercent.
      const completion = Completion(
        skills: CompletionProgress(1, 1),
        mastery: CompletionProgress(1, 2),
        items: CompletionProgress(0, 4),
        monsters: CompletionProgress(1, 4),
        pets: CompletionProgress.zero,
      );
      expect(completion.percent, (100 + 50 + 0 + 25 + 100) / 5);
    });

    test('GlobalState.completionPercent reflects progress', () {
      final fresh = GlobalState.test(testRegistries);
      expect(fresh.completionPercent, greaterThan(0));
      expect(fresh.completionPercent, fresh.completion.percent);

      final killed = GlobalState.test(
        testRegistries,
        statistics: Statistics(
          monsterKills: {const MelvorId('melvorD:Chicken'): 1},
        ),
      );
      expect(killed.completionPercent, greaterThan(fresh.completionPercent));
    });

    test('CompletionRequirement compares against completionPercent', () {
      final fresh = GlobalState.test(testRegistries);
      expect(fresh.completionPercent, lessThan(100));
      expect(const CompletionRequirement(percent: 100).isMet(fresh), isFalse);
      expect(const CompletionRequirement(percent: 0).isMet(fresh), isTrue);
    });
  });
}
