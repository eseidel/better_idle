import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

const _maxed = SkillState(xp: 13034431, masteryPoolXp: 0);

ModifierData _modifier(String name, num value) => ModifierData(
  name: name,
  entries: [ModifierEntry(value: value)],
);

void main() {
  setUpAll(loadTestRegistries);

  group('EnemyModifiers', () {
    test('totals by name and drops zero totals', () {
      final modifiers = EnemyModifiers.sum([
        _modifier('flatResistance', -5),
        _modifier('flatResistance', -1),
        _modifier('evasion', -10),
        _modifier('evasion', 10),
      ]);
      expect(modifiers('flatResistance'), -6);
      expect(modifiers('evasion'), 0);
      expect(modifiers('maxHit'), 0);
    });

    test('equal sets are equal, so stats cache per set', () {
      final a = EnemyModifiers.sum([_modifier('evasion', -10)]);
      final b = EnemyModifiers.sum([_modifier('evasion', -10)]);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(EnemyModifiers.sum(const []), same(EnemyModifiers.none));
    });
  });

  // Enemy.computeModifiers (enemy.js) collects enemyModifiers from the
  // player's gear, pets, prayers and synergies;
  // Character.modifyResistance/modifyEvasion apply them to the enemy.
  group('GlobalState.enemyModifiers', () {
    num flatResistance(GlobalState state) =>
        state.enemyModifiers(ConditionContext.empty)('flatResistance');

    test('is empty with no sources', () {
      expect(
        GlobalState.test(testRegistries).enemyModifiers(ConditionContext.empty),
        EnemyModifiers.none,
      );
    });

    test('Battleheart lowers the enemy resistance', () {
      final state =
          GlobalState.test(
            testRegistries,
            skillStates: const {Skill.prayer: _maxed},
            prayer: const PrayerState(points: 100),
          ).togglePrayer(
            testRegistries.prayers.byId(const MelvorId('melvorF:Battleheart')),
          );
      expect(flatResistance(state), -5);
    });

    test('worn Ring of Power lowers the enemy resistance', () {
      final ring = testItems.byName('Ring of Power');
      final state = GlobalState.test(
        testRegistries,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {EquipmentSlot.ring: ring},
        ),
      );
      expect(flatResistance(state), -5);
    });

    test('the Bone pet lowers the enemy resistance', () {
      final state = GlobalState.test(
        testRegistries,
        unlockedPets: {const MelvorId('melvorF:Bone')},
      );
      expect(flatResistance(state), -1);
    });
  });

  group('monster stats with enemy modifiers', () {
    test('lower a monster resistance and evasion', () {
      final monster = testRegistries.combat.monsters.firstWhere(
        (m) => MonsterCombatStats.fromAction(m).damageReduction >= 0.1,
      );
      final base = MonsterCombatStats.fromAction(monster);
      final modified = MonsterCombatStats.withEffects(
        monster,
        EffectContributions.none,
        fromPlayer: EnemyModifiers.sum([
          _modifier('flatResistance', -5),
          _modifier('evasion', -10),
        ]),
      );
      expect(
        modified.damageReduction,
        closeTo(base.damageReduction - 0.05, 1e-9),
      );
      expect(modified.meleeEvasion, lessThan(base.meleeEvasion));
      // The same set reuses the cached stats.
      expect(
        MonsterCombatStats.withEffects(
          monster,
          EffectContributions.none,
          fromPlayer: EnemyModifiers.sum([
            _modifier('evasion', -10),
            _modifier('flatResistance', -5),
          ]),
        ),
        same(modified),
      );
    });
  });
}
