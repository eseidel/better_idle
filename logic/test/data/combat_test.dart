import 'package:logic/logic.dart';
import 'package:test/test.dart';

void main() {
  group('MonsterLevels', () {
    group('combatLevel', () {
      test('calculates combat level for melee-focused monster', () {
        const levels = MonsterLevels(
          hitpoints: 10,
          attack: 8,
          strength: 9,
          defense: 5,
          ranged: 1,
          magic: 1,
        );
        // base = (5 + 10) / 4 = 3.75
        // melee = 8 + 9 = 17
        // ranged = 1 * 1.5 = 1.5
        // magic = 1 * 1.5 = 1.5
        // maxOffense = 17
        // combatLevel = floor(3.75 + 17 * 0.325) = floor(3.75 + 5.525) = 9
        expect(levels.combatLevel, 9);
      });

      test('calculates combat level for ranged-focused monster', () {
        const levels = MonsterLevels(
          hitpoints: 20,
          attack: 1,
          strength: 1,
          defense: 10,
          ranged: 30,
          magic: 1,
        );
        // base = (10 + 20) / 4 = 7.5
        // melee = 1 + 1 = 2
        // ranged = 30 * 1.5 = 45
        // magic = 1 * 1.5 = 1.5
        // maxOffense = 45
        // combatLevel = floor(7.5 + 45 * 0.325) = floor(7.5 + 14.625) = 22
        expect(levels.combatLevel, 22);
      });

      test('calculates combat level for magic-focused monster', () {
        const levels = MonsterLevels(
          hitpoints: 15,
          attack: 1,
          strength: 1,
          defense: 8,
          ranged: 1,
          magic: 25,
        );
        // base = (8 + 15) / 4 = 5.75
        // melee = 1 + 1 = 2
        // ranged = 1 * 1.5 = 1.5
        // magic = 25 * 1.5 = 37.5
        // maxOffense = 37.5
        // combatLevel = floor(5.75 + 37.5 * 0.325) = floor(5.75 + 12.1875) = 17
        expect(levels.combatLevel, 17);
      });

      test('calculates combat level for balanced monster', () {
        const levels = MonsterLevels(
          hitpoints: 50,
          attack: 40,
          strength: 45,
          defense: 30,
          ranged: 40,
          magic: 40,
        );
        // base = (30 + 50) / 4 = 20
        // melee = 40 + 45 = 85
        // ranged = 40 * 1.5 = 60
        // magic = 40 * 1.5 = 60
        // maxOffense = 85 (melee wins)
        // combatLevel = floor(20 + 85 * 0.325) = floor(20 + 27.625) = 47
        expect(levels.combatLevel, 47);
      });
    });
  });

  group('MonsterCombatStats.fromAction', () {
    CombatAction monster({
      required AttackType attackType,
      MonsterLevels levels = const MonsterLevels(
        hitpoints: 10,
        attack: 5,
        strength: 20,
        defense: 5,
        ranged: 30,
        magic: 10,
      ),
      Map<String, int> equipment = const {},
      double? attackSpellMaxHit,
    }) {
      return CombatAction(
        id: ActionId.test(Skill.combat, 'Test Monster'),
        name: 'Test Monster',
        levels: levels,
        attackType: attackType,
        attackSpeed: 2.4,
        lootChance: 0,
        minGpDrop: 0,
        maxGpDrop: 0,
        equipmentStats: EquipmentStats(equipment),
        attackSpellMaxHit: attackSpellMaxHit,
      );
    }

    test('melee without equipment uses the base formulas', () {
      final stats = MonsterCombatStats.fromAction(
        monster(attackType: AttackType.melee),
        numberMultiplier: 10,
      );
      // Character.calculateStandardMaxHit(20, 0):
      // floor(10 * (1.3 + 29/10)) = 42
      expect(stats.maxHit, 42);
      // Character.computeMinHit starts at 1.
      expect(stats.minHit, 1);
      // Character.calculateStandardStat: (Attack 5 + 9) * (0 + 64)
      expect(stats.accuracy, 896);
      // (Defence 5 + 9) * 64
      expect(stats.meleeEvasion, 896);
      expect(stats.rangedEvasion, 896);
      // Character.computeEvasion: floor(5 * 0.3 + 10 * 0.7) = 8; 17 * 64
      expect(stats.magicEvasion, 1088);
      expect(stats.damageReduction, 0);
      expect(stats.attackSpeed, 2.4);
    });

    test('melee uses stab, strength and defence equipment bonuses', () {
      final stats = MonsterCombatStats.fromAction(
        monster(
          attackType: AttackType.melee,
          equipment: const {
            'stabAttackBonus': 20,
            'slashAttackBonus': 100,
            'meleeStrengthBonus': 30,
            'meleeDefenceBonus': 10,
            'rangedDefenceBonus': 20,
            'magicDefenceBonus': 30,
            'damageReduction': 5,
          },
        ),
        numberMultiplier: 10,
      );
      // floor(10 * (1.3 + 2.9 + 30/80 + 29*30/640)) = floor(59.34) = 59
      expect(stats.maxHit, 59);
      // Enemy.getAccuracyValues uses the stab bonus for melee.
      expect(stats.accuracy, 14 * (20 + 64));
      expect(stats.meleeEvasion, 14 * (10 + 64));
      expect(stats.rangedEvasion, 14 * (20 + 64));
      expect(stats.magicEvasion, 17 * (30 + 64));
      expect(stats.damageReduction, closeTo(0.05, 1e-9));
    });

    test('ranged uses ranged level and ranged bonuses', () {
      final stats = MonsterCombatStats.fromAction(
        monster(
          attackType: AttackType.ranged,
          equipment: const {'rangedAttackBonus': 15, 'rangedStrengthBonus': 10},
        ),
        numberMultiplier: 10,
      );
      // floor(10 * (1.3 + 39/10 + 10/80 + 39*10/640)) = floor(59.34) = 59
      expect(stats.maxHit, 59);
      expect(stats.accuracy, (30 + 9) * (15 + 64));
    });

    test('magic uses the selected spell max hit and magic damage bonus', () {
      final stats = MonsterCombatStats.fromAction(
        monster(
          attackType: AttackType.magic,
          equipment: const {'magicAttackBonus': 30, 'magicDamageBonus': -9},
          attackSpellMaxHit: 9.5,
        ),
        numberMultiplier: 10,
      );
      // Character.computeMagicMaxHit:
      // floor(10 * 9.5 * (1 - 9/100) * (1 + 11/200)) = floor(91.20) = 91
      expect(stats.maxHit, 91);
      expect(stats.accuracy, (10 + 9) * (30 + 64));
    });

    test('magic without a known spell still hits for at least 1', () {
      final stats = MonsterCombatStats.fromAction(
        monster(attackType: AttackType.magic),
        numberMultiplier: 10,
      );
      expect(stats.maxHit, 1);
    });

    test('random attack type is treated as melee', () {
      final random = MonsterCombatStats.fromAction(
        monster(attackType: AttackType.random),
        numberMultiplier: 10,
      );
      final melee = MonsterCombatStats.fromAction(
        monster(attackType: AttackType.melee),
        numberMultiplier: 10,
      );
      expect(random.maxHit, melee.maxHit);
      expect(random.accuracy, melee.accuracy);
    });

    test('damage reduction is capped at 95%', () {
      final stats = MonsterCombatStats.fromAction(
        monster(
          attackType: AttackType.melee,
          equipment: const {'damageReduction': 120},
        ),
        numberMultiplier: 10,
      );
      expect(stats.damageReduction, 0.95);
    });

    test('applyDamageReduction floors the reduced damage', () {
      final stats = MonsterCombatStats.fromAction(
        monster(
          attackType: AttackType.melee,
          equipment: const {'damageReduction': 5},
        ),
        numberMultiplier: 10,
      );
      // Character.modifyAttackDamage: floor(damage * (1 - 5/100))
      expect(stats.applyDamageReduction(100), 95);
      expect(stats.applyDamageReduction(7), 6);
    });
  });
}
