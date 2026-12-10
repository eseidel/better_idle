import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

Equipment _ringWith(String modifier, num value, Skill skill) => Equipment(
  foodSlots: const [null, null, null],
  selectedFoodSlot: 0,
  gearSlots: {
    EquipmentSlot.ring: Item.test(
      'Hidden Level Ring',
      gp: 0,
      modifiers: ModifierDataSet([
        ModifierData(
          name: modifier,
          entries: [
            ModifierEntry(
              value: value,
              scope: ModifierScope(skillId: skill.id),
            ),
          ],
        ),
      ]),
    ),
  },
);

void main() {
  setUpAll(loadTestRegistries);

  // Player.computeLevels adds ModifierTable.getHiddenSkillLevels to each
  // combat level: floor(level * per3 / 3) + flat.
  group('withHiddenSkillLevels', () {
    test('adds the flat levels', () {
      final modifiers = StubModifierProvider({'flatHiddenSkillLevel': 5});
      expect(withHiddenSkillLevels(modifiers, Skill.strength, 40), 45);
    });

    test('adds a third of the level per point of Per3Levels', () {
      final modifiers = StubModifierProvider({
        'flatHiddenSkillLevelPer3Levels': 1,
      });
      expect(withHiddenSkillLevels(modifiers, Skill.strength, 40), 53);
    });

    test('adds nothing without the modifiers', () {
      expect(
        withHiddenSkillLevels(StubModifierProvider({}), Skill.strength, 40),
        40,
      );
    });
  });

  group('in combat stats', () {
    const level40 = SkillState(xp: 37224, masteryPoolXp: 0);

    PlayerCombatStats statsFor(Equipment equipment) {
      final state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        skillStates: const {Skill.strength: level40},
      );
      return PlayerCombatStats.fromState(
        state,
        conditionContext: ConditionContext.empty,
      );
    }

    test('hidden Strength raises the max hit', () {
      final plain = statsFor(const Equipment.empty());
      final boosted = statsFor(
        _ringWith('flatHiddenSkillLevel', 30, Skill.strength),
      );
      expect(boosted.maxHit, greaterThan(plain.maxHit));
    });

    test('hidden Hitpoints raises max HP by 10 per level', () {
      final plain = GlobalState.test(testRegistries);
      final boosted = GlobalState.test(
        testRegistries,
        equipment: _ringWith('flatHiddenSkillLevel', 5, Skill.hitpoints),
      );
      expect(boosted.maxPlayerHp, plain.maxPlayerHp + 50);
    });
  });
}
