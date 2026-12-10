// Tests for the combat pieces that work without GlobalState, which Golbin
// Raid's player and golbins share with the main combat loop.
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

const _levels = MonsterLevels(
  hitpoints: 10,
  attack: 50,
  strength: 50,
  defense: 50,
  ranged: 50,
  magic: 50,
);

CombatAction _monster({double attackSpeed = 2.4}) => CombatAction(
  id: ActionId.test(Skill.combat, 'Dummy'),
  name: 'Dummy',
  levels: _levels,
  attackType: AttackType.melee,
  attackSpeed: attackSpeed,
  lootChance: 0,
  minGpDrop: 0,
  maxGpDrop: 0,
  equipmentStats: const EquipmentStats({'stabAttackBonus': 10}),
);

void main() {
  group('PlayerCombatStats.compute', () {
    test('reads levels and gear from its arguments', () {
      final stats = PlayerCombatStats.compute(
        levels: _levels,
        attackStyle: AttackStyle.stab,
        bonuses: StubModifierProvider({
          'flatStabAttackBonus': 20,
          'equipmentAttackSpeed': 2400,
        }),
      );
      // (50 + 9) * (20 + 64) = 4956 (Character.computeAccuracy).
      expect(stats.accuracy, 4956);
      expect(stats.attackSpeed, 2.4);
    });

    test('attackIntervalScale halves the raid player interval', () {
      // RaidPlayer.modifyAttackInterval halves the interval.
      final stats = PlayerCombatStats.compute(
        levels: _levels,
        attackStyle: AttackStyle.stab,
        bonuses: StubModifierProvider({'equipmentAttackSpeed': 2400}),
        attackIntervalScale: 0.5,
      );
      expect(stats.attackSpeed, 1.2);
    });

    test('magic uses the given spell and damage bonus', () {
      const spell = AttackSpell(
        id: MelvorId('melvorD:Test_Strike'),
        name: 'Test Strike',
        level: 1,
        runes: {},
        maxHit: 10,
        spellbookId: MelvorId('melvorD:Standard'),
      );
      PlayerCombatStats magic({int bonus = 0}) => PlayerCombatStats.compute(
        levels: _levels,
        attackStyle: AttackStyle.standard,
        bonuses: StubModifierProvider(),
        attackSpell: spell,
        magicDamageBonus: bonus,
      );
      expect(magic(bonus: 50).maxHit, greaterThan(magic().maxHit));
    });
  });

  group('MonsterCombatStats.withModifiers', () {
    test('applies every modifier the callback resolves', () {
      final action = _monster();
      final plain = MonsterCombatStats.withModifiers(action, (_) => 0);
      expect(plain.accuracy, MonsterCombatStats.fromAction(action).accuracy);

      final halved = MonsterCombatStats.withModifiers(
        action,
        (name) => name == 'halveAttackInterval' ? 1 : 0,
      );
      expect(halved.attackSpeed, 1.2);

      final accurate = MonsterCombatStats.withModifiers(
        action,
        (name) => name == 'accuracyRating' ? 10 : 0,
      );
      expect(accurate.accuracy, (plain.accuracy * 1.1).floor());
    });
  });

  test('withModifiers scales stats before modifiers (Golbin)', () {
    final action = _monster();
    final plain = MonsterCombatStats.withModifiers(action, (_) => 0);
    final scaled = MonsterCombatStats.withModifiers(
      action,
      (_) => 0,
      scale: const EnemyStatScale(accuracy: 1.1, maxHit: 1.1, evasion: 1.1),
    );
    expect(scaled.accuracy, greaterThan(plain.accuracy));
    expect(scaled.maxHit, greaterThan(plain.maxHit));
    expect(scaled.meleeEvasion, greaterThan(plain.meleeEvasion));
  });

  test('standardMagicMaxHit uses the magic level, not a spell', () {
    final mage = CombatAction(
      id: ActionId.test(Skill.combat, 'Mage'),
      name: 'Mage',
      levels: _levels,
      attackType: AttackType.magic,
      attackSpeed: 3,
      lootChance: 0,
      minGpDrop: 0,
      maxGpDrop: 0,
    );
    final noSpell = MonsterCombatStats.withModifiers(mage, (_) => 0);
    final standard = MonsterCombatStats.withModifiers(
      mage,
      (_) => 0,
      standardMagicMaxHit: true,
    );
    expect(noSpell.maxHit, 1);
    // No bonus: floor(10 * (2.2 + 50/10)) = 72
    // (Character.calculateStandardMaxHit).
    expect(standard.maxHit, 72);
  });

  group('CombatCalculator damage', () {
    test('playerHitDamage applies triangle, resistance, then dealt %', () {
      final target = MonsterCombatStats.withModifiers(
        _monster(),
        (name) => name == 'flatResistance' ? 50 : 0,
      );
      expect(
        CombatCalculator.playerHitDamage(
          100,
          triangle: CombatTriangleModifiers.neutral,
          target: target,
          damageDealtPercent: 0,
        ),
        50,
      );
      expect(
        CombatCalculator.playerHitDamage(
          100,
          triangle: CombatTriangleModifiers.neutral,
          target: target,
          damageDealtPercent: 20,
        ),
        60,
      );
    });

    test('enemyHitDamage applies dealt %, resistance, then taken %', () {
      expect(
        CombatCalculator.enemyHitDamage(
          100,
          damageDealtPercent: 10,
          resistance: 0.5,
          triangle: CombatTriangleModifiers.neutral,
          defender: StubModifierProvider({'damageTaken': -10}),
        ),
        // floor(floor(110 * 0.5) * 0.9) = 49.
        49,
      );
    });

    test('reflectDamage sums percent, rolled and flat reflection', () {
      final random = Random(1);
      final reflected = CombatCalculator.reflectDamage(
        StubModifierProvider({
          'reflectDamage': 10,
          'rolledReflectDamage': 10,
          'flatReflectDamage': 3,
        }),
        damageTaken: 50,
        playerMaxHit: 100,
        random: random,
      );
      // 5 from the percent, 3 flat, 1-10 rolled.
      expect(reflected, inInclusiveRange(9, 18));
      expect(
        CombatCalculator.reflectDamage(
          StubModifierProvider(),
          damageTaken: 50,
          playerMaxHit: 100,
          random: random,
        ),
        0,
      );
    });
  });

  test('calculateMonsterSpawnTicks takes a base spawn time', () {
    expect(calculateMonsterSpawnTicks(0), 30);
    // RaidPlayer's base spawn interval is 1500 ms.
    expect(
      calculateMonsterSpawnTicks(
        -500,
        base: const Duration(milliseconds: 1500),
      ),
      10,
    );
  });
}
