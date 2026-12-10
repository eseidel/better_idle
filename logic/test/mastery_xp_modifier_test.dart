import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  late SkillAction tree;
  late AstrologyAction deedree;

  setUpAll(() async {
    await loadTestRegistries();
    tree = testRegistries.woodcuttingAction('Normal Tree');
    deedree = testRegistries.astrology.byId(const MelvorId('melvorF:Deedree'))!;
  });

  ModifierScope woodcutting({MelvorId? actionId}) =>
      ModifierScope(skillId: Skill.woodcutting.id, actionId: actionId);

  /// The mastery XP one completion of [action] gives in [state].
  int masteryXp(GlobalState state, SkillAction action) {
    final modifiers = state.createActionModifierProvider(
      action,
      conditionContext: ConditionContext.empty,
      consumesOnType: null,
    );
    return xpPerAction(state, action, modifiers).masteryXp;
  }

  // Skill.getMasteryXPToAddForAction: the base amount times
  // 1 + getMasteryXPModifier(action) / 100.
  group('masteryXP', () {
    late GlobalState base;

    setUp(() => base = GlobalState.test(testRegistries));

    test('without the modifier mastery XP is the base amount', () {
      expect(masteryXp(base, tree), base.masteryXpPerAction(tree));
    });

    test('a skill-wide bonus scales mastery XP', () {
      final state = GlobalState.test(
        testRegistries,
        equipment: ringWithModifier('masteryXP', 100, scope: woodcutting()),
      );
      // +100% doubles it, give or take the truncation to whole points.
      final doubled = masteryXp(state, tree);
      final plain = base.masteryXpPerAction(tree);
      expect(doubled, inInclusiveRange(plain * 2 - 1, plain * 2 + 1));
      expect(doubled, greaterThan(plain));
    });

    test('a bonus for another action does not apply', () {
      final state = GlobalState.test(
        testRegistries,
        equipment: ringWithModifier(
          'masteryXP',
          100,
          scope: woodcutting(actionId: const MelvorId('melvorD:Oak_Tree')),
        ),
      );
      expect(masteryXp(state, tree), base.masteryXpPerAction(tree));
    });
  });

  // Skill.getMasteryXPToAddForAction halves the amount, after the bonus,
  // while halveMasteryXP is positive.
  group('halveMasteryXP', () {
    test('halves mastery XP', () {
      // A high mastery level, so the amount is well clear of the minimum 1.
      final mastered = {tree.id: ActionState(masteryXp: startXpForLevel(90))};
      final plain = GlobalState.test(testRegistries, actionStates: mastered);
      final state = GlobalState.test(
        testRegistries,
        actionStates: mastered,
        equipment: ringWithModifier('halveMasteryXP', 1),
      );
      final full = plain.masteryXpPerAction(tree);
      expect(full, greaterThan(10));
      expect(
        masteryXp(state, tree),
        inInclusiveRange(full ~/ 2 - 1, full ~/ 2),
      );
    });

    test('halves after the bonus', () {
      double multiplier(List<ModifierData> modifiers) {
        final ring = Item(
          id: const MelvorId('test:mastery_ring'),
          name: 'Mastery ring',
          itemType: 'Equipment',
          sellsFor: 1,
          validSlots: const [EquipmentSlot.ring],
          modifiers: ModifierDataSet(modifiers),
        );
        final state = GlobalState.test(
          testRegistries,
          equipment: const Equipment.empty()
              .equipGear(ring, EquipmentSlot.ring)
              .$1,
        );
        return state.masteryXpMultiplier(
          tree,
          state.createActionModifierProvider(
            tree,
            conditionContext: ConditionContext.empty,
            consumesOnType: null,
          ),
        );
      }

      final bonus = ModifierData(
        name: 'masteryXP',
        entries: [ModifierEntry(value: 100, scope: woodcutting())],
      );
      const halve = ModifierData(
        name: 'halveMasteryXP',
        entries: [ModifierEntry(value: 1)],
      );
      expect(multiplier([bonus]), 2);
      // (1 + 100 / 100) / 2.
      expect(multiplier([bonus, halve]), 1);
    });
  });

  // Skill.getMasteryXPModifier adds, for each constellation with a
  // masteryXPModifier, that modifier's value times the constellation's
  // maxed modifier count (AstrologyRecipe.maxValueModifiers).
  group('constellation mastery XP modifiers', () {
    AstrologyState maxed(int count) {
      final standard = [
        for (var i = 0; i < deedree.standardModifiers.length; i++)
          i < count ? deedree.standardModifiers[i].maxCount : 0,
      ];
      return AstrologyState(
        constellationStates: {
          deedree.id.localId: ConstellationModifierState(
            standardLevels: standard,
          ),
        },
      );
    }

    GlobalState state(int maxedModifiers) => GlobalState.test(
      testRegistries,
      astrology: maxed(maxedModifiers),
      equipment: ringWithModifier(
        'skillMasteryXPPerDeedree',
        50,
        scope: woodcutting(),
      ),
    );

    test('the constellation parses its mastery XP modifier', () {
      expect(deedree.masteryXpModifier, 'skillMasteryXPPerDeedree');
    });

    test('counts the modifiers bought to their maximum', () {
      expect(maxed(2).stateFor(deedree.id.localId).maxedCount(deedree), 2);
      expect(maxed(0).stateFor(deedree.id.localId).maxedCount(deedree), 0);
    });

    double bonus(GlobalState state) => state.masteryXpBonusPercent(
      tree,
      state.createActionModifierProvider(
        tree,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      ),
    );

    test('each maxed modifier adds the modifier value', () {
      // The constellation's own upgrades may add plain masteryXP too, so
      // compare against the same astrology without the ring.
      double perDeedree(int count) =>
          bonus(state(count)) -
          bonus(GlobalState.test(testRegistries, astrology: maxed(count)));
      expect(perDeedree(1), 50);
      expect(perDeedree(2), 100);
      expect(
        masteryXp(state(2), tree),
        greaterThan(
          masteryXp(
            GlobalState.test(testRegistries, astrology: maxed(2)),
            tree,
          ),
        ),
      );
    });

    test('nothing is added while no modifier is maxed', () {
      final plain = GlobalState.test(testRegistries);
      expect(masteryXp(state(0), tree), plain.masteryXpPerAction(tree));
    });
  });
}
