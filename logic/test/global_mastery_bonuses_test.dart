import 'package:logic/logic.dart';
import 'package:logic/src/types/global_mastery_bonuses.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Melvor adds every reached mastery pool checkpoint and every mastery level
// bonus to the skill's providedStats, which feed the player's global
// modifiers (SkillWithMastery.addMasteryPoolBonusStats and
// addMasteryLevelBonusStats in skill.js). So a checkpoint or level bonus
// whose entries aren't scoped to its own skill applies to every skill.
void main() {
  setUpAll(loadTestRegistries);

  /// [skill] with its Melvor-realm mastery pool [percent] full.
  SkillState poolAt(Skill skill, double percent) => SkillState(
    xp: 0,
    masteryPoolXp:
        (maxMasteryPoolXpForSkill(testRegistries, skill) * percent / 100)
            .ceilToDouble(),
  );

  double masteryXpBonus(GlobalState state, SkillAction action) => state
      .createActionModifierProvider(
        action,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      )
      .masteryXP(skillId: action.skill.id);

  group('mastery pool checkpoints', () {
    test("Firemaking's 95% checkpoint adds 5% mastery XP to every skill", () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final base = GlobalState.test(testRegistries);
      final state = GlobalState.test(
        testRegistries,
        skillStates: {Skill.firemaking: poolAt(Skill.firemaking, 95)},
      );
      // Firemaking's 10% checkpoint is scoped to Firemaking, so only the 95%
      // one (+5, Melvor realm) reaches Woodcutting.
      expect(masteryXpBonus(state, tree) - masteryXpBonus(base, tree), 5);
    });

    test('a checkpoint below its percent does not apply', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final base = GlobalState.test(testRegistries);
      final state = GlobalState.test(
        testRegistries,
        skillStates: {Skill.firemaking: poolAt(Skill.firemaking, 94)},
      );
      expect(masteryXpBonus(state, tree), masteryXpBonus(base, tree));
    });

    test("a skill's own checkpoint still applies only to that skill", () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final log = testRegistries.firemakingAction('Burn Normal Logs');
      final state = GlobalState.test(
        testRegistries,
        skillStates: {Skill.woodcutting: poolAt(Skill.woodcutting, 10)},
      );
      final base = GlobalState.test(testRegistries);
      expect(masteryXpBonus(state, tree) - masteryXpBonus(base, tree), 5);
      expect(masteryXpBonus(state, log), masteryXpBonus(base, log));
    });

    test("Woodcutting's 50% checkpoint pays 50% more for logs sold", () {
      final logs = testRegistries.items.byName('Normal Logs');
      final stack = ItemStack(logs, count: 100);
      GlobalState withLogs(Map<Skill, SkillState> skills) => GlobalState.test(
        testRegistries,
        skillStates: skills,
        inventory: Inventory.fromItems(testRegistries.items, [stack]),
      );
      final plain = withLogs(const {}).sellItem(stack);
      final bonus = withLogs({
        Skill.woodcutting: poolAt(Skill.woodcutting, 50),
      }).sellItem(stack);
      expect(bonus.gp, plain.gp * 3 ~/ 2);
    });

    test('Cooking 95% raises food healing outside Cooking', () {
      final base = GlobalState.test(testRegistries);
      final state = GlobalState.test(
        testRegistries,
        skillStates: {Skill.cooking: poolAt(Skill.cooking, 95)},
      );
      int healing(GlobalState s) => s
          .createGlobalModifierProvider(
            conditionContext: ConditionContext.empty,
          )
          .foodHealingValue(actionId: null);
      expect(healing(state) - healing(base), 10);
    });
  });

  group('mastery level bonuses', () {
    test('Firemaking mastery 99 adds 0.25% mastery XP to every skill per log '
        'at 99', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final normal = testRegistries.firemakingAction('Burn Normal Logs');
      final oak = testRegistries.firemakingAction('Burn Oak Logs');
      final mastered = ActionState(masteryXp: startXpForLevel(99));
      final base = GlobalState.test(testRegistries);
      final one = GlobalState.test(
        testRegistries,
        actionStates: {normal.id: mastered},
      );
      final two = GlobalState.test(
        testRegistries,
        actionStates: {normal.id: mastered, oak.id: mastered},
      );
      expect(masteryXpBonus(one, tree) - masteryXpBonus(base, tree), 0.25);
      expect(masteryXpBonus(two, tree) - masteryXpBonus(base, tree), 0.5);
      // Burning a log not at 99 still counts the others.
      expect(masteryXpBonus(two, oak) - masteryXpBonus(base, oak), 0.5);
    });

    test('auto-scoped level bonuses stay with their action', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final oak = testRegistries.woodcuttingAction('Oak Tree');
      final state = GlobalState.test(
        testRegistries,
        actionStates: {tree.id: ActionState(masteryXp: startXpForLevel(99))},
      );
      final base = GlobalState.test(testRegistries);
      int interval(GlobalState s, SkillAction a) => s
          .createActionModifierProvider(
            a,
            conditionContext: ConditionContext.empty,
            consumesOnType: null,
          )
          .getModifier(
            'flatSkillInterval',
            skillId: a.skill.id,
            actionId: a.id.localId,
          )
          .toInt();
      // Normal Tree's mastery 99 takes 0.2s off Normal Tree only.
      expect(interval(state, tree) - interval(base, tree), -200);
      expect(interval(state, oak), interval(base, oak));
    });
  });

  group('GlobalMasteryBonuses', () {
    test('equal when the same bonuses are reached', () {
      GlobalMasteryBonuses of(GlobalState s) =>
          testRegistries.modifierTables.masteryBonusesFor(s);
      final a = GlobalState.test(
        testRegistries,
        skillStates: {Skill.firemaking: poolAt(Skill.firemaking, 96)},
      );
      final b = GlobalState.test(
        testRegistries,
        skillStates: {Skill.firemaking: poolAt(Skill.firemaking, 97)},
      );
      final none = GlobalState.test(testRegistries);
      expect(of(a), of(b));
      expect(of(none), GlobalMasteryBonuses.none);
      expect(of(a), isNot(of(none)));
      // The same table serves both.
      expect(identical(a.modifierTable, b.modifierTable), isTrue);
    });

    test('a skill XP gain keeps the reached bonuses', () {
      // A fight replaces the skill states on every hit; the bonuses come
      // back as the same object, so the table cache matches at once.
      final a = GlobalState.test(
        testRegistries,
        skillStates: {Skill.firemaking: poolAt(Skill.firemaking, 96)},
      );
      final b = a.copyWith(
        skillStates: {
          ...a.skillStates,
          Skill.attack: const SkillState(xp: 1000, masteryPoolXp: 0),
        },
      );
      final cache = testRegistries.modifierTables;
      expect(
        identical(cache.masteryBonusesFor(a), cache.masteryBonusesFor(b)),
        isTrue,
      );
      // Reaching a mastery level bonus still counts.
      final burnt = b.copyWith(
        actionStates: {
          for (final action in testRegistries.firemaking.actions)
            action.id: ActionState(masteryXp: 13034431),
        },
      );
      expect(cache.masteryBonusesFor(burnt), isNot(cache.masteryBonusesFor(b)));
    });
  });
}
