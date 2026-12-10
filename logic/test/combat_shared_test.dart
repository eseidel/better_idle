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
        numberMultiplier: 10,
      );
      // (50 + 9) * (20 + 64) = 4956 (Character.computeAccuracy).
      expect(stats.accuracy, 4956);
      expect(stats.attackSpeed, 2.4);
    });

    // Player.modifyResistance and Character.modifyResistance: flat points,
    // then the percent `resistance` modifier, halved by halveResistance.
    group('resistance', () {
      PlayerCombatStats stats(
        Map<String, num> values, {
        MonsterLevels levels = _levels,
        AttackStyle style = AttackStyle.stab,
        Item? weapon,
        bool boss = false,
        bool prayer = false,
      }) => PlayerCombatStats.compute(
        levels: levels,
        attackStyle: style,
        bonuses: StubModifierProvider(values),
        weapon: weapon,
        isFightingBoss: boss,
        hasActivePrayer: prayer,
        numberMultiplier: 10,
      );

      test('the percent resistance modifier scales flat resistance', () {
        expect(stats({'flatResistance': 40}).damageReduction, 0.40);
        // Mark of Death's -50% halves it, not -50 points.
        expect(
          stats({'flatResistance': 40, 'resistance': -50}).damageReduction,
          0.20,
        );
        // halveResistance halves on any nonzero value.
        expect(
          stats({'flatResistance': 40, 'halveResistance': -1}).damageReduction,
          0.20,
        );
      });

      test('the multiplier also scales per-attack-type resistance', () {
        final scaled = stats({
          'flatResistance': 40,
          'flatResistanceAgainstMelee': 20,
          'resistance': -50,
        });
        expect(
          scaled.damageReductionAgainst(AttackType.melee),
          closeTo(0.30, 1e-9),
        );
        expect(scaled.damageReductionAgainst(AttackType.ranged), 0.20);
      });

      test('flatResistancePer30Defence counts each 30 Defence levels', () {
        const defence99 = MonsterLevels(
          hitpoints: 10,
          attack: 1,
          strength: 1,
          defense: 99,
          ranged: 1,
          magic: 1,
        );
        expect(
          stats({
            'flatResistancePer30Defence': 1,
          }, levels: defence99).damageReduction,
          0.03,
        );
      });

      test('bonuses gated on a boss, a prayer, or magic with a 2H weapon', () {
        expect(stats({'flatResistanceAgainstBosses': 4}).damageReduction, 0);
        expect(
          stats({'flatResistanceAgainstBosses': 4}, boss: true).damageReduction,
          0.04,
        );
        expect(stats({'flatResistanceWithActivePrayer': 4}).damageReduction, 0);
        expect(
          stats({
            'flatResistanceWithActivePrayer': 4,
          }, prayer: true).damageReduction,
          0.04,
        );
        final staff = Item.test(
          'Two Handed Staff',
          gp: 1,
          occupiesSlots: const [EquipmentSlot.shield],
        );
        const values = {'flatResistanceWithMagic2HWeapon': 8};
        expect(stats(values, weapon: staff).damageReduction, 0);
        expect(
          stats(
            values,
            style: AttackStyle.standard,
            weapon: staff,
          ).damageReduction,
          0.08,
        );
      });
    });

    // Character/Player.getAccuracyModifier, modifyAccuracy,
    // getMaxHitModifier and getEvasionModifiers.
    group('fight-dependent stat modifiers', () {
      PlayerCombatStats stats(
        Map<String, num> values, {
        AttackStyle style = AttackStyle.stab,
        Item? weapon,
        CombatType? enemy,
        int? enemyHpPercent,
        EquipmentStats? enemyEquipment,
        bool prayer = false,
        int prayerCost = 0,
      }) => PlayerCombatStats.compute(
        levels: _levels,
        attackStyle: style,
        bonuses: StubModifierProvider(values),
        weapon: weapon,
        enemyAttackType: enemy,
        enemyHpPercent: enemyHpPercent,
        enemyEquipment: enemyEquipment,
        hasActivePrayer: prayer,
        activePrayerCost: prayerCost,
        numberMultiplier: 10,
      );
      final base = stats(const {});
      int boosted(int value, num percent) =>
          (value * (1 + percent / 100)).floor();

      test('meleeAccuracyMaxHitPer8Strength: per 8 Strength levels', () {
        // Strength 50 (no hidden levels for Stab) gives 6 steps.
        final relic = stats(const {'meleeAccuracyMaxHitPer8Strength': 1});
        expect(relic.accuracy, boosted(base.accuracy, 6));
        expect(relic.maxHit, boosted(base.maxHit, 6));
      });

      test('max hit from the target: its resistance and HP left', () {
        expect(
          stats(
            const {'maxHitBasedOnTargetResistance': 0.25},
            enemy: CombatType.melee,
            enemyEquipment: const EquipmentStats({'damageReduction': 20}),
          ).maxHit,
          boosted(base.maxHit, 5),
        );
        expect(
          stats(
            const {'maxHitBasedOnTargetCurrentHitpoints': 0.2},
            enemy: CombatType.melee,
            enemyHpPercent: 50,
          ).maxHit,
          boosted(base.maxHit, 10),
        );
      });

      test('max hit from own resistance, in a fight', () {
        const ring = {'maxHitBasedOnResistance': 1, 'flatResistance': 10};
        expect(stats(ring).maxHit, base.maxHit);
        expect(
          stats(ring, enemy: CombatType.melee).maxHit,
          boosted(base.maxHit, 10),
        );
      });

      test('prayer max hit modifiers', () {
        expect(
          stats(const {'maxHitBasedOnPrayerCost': 50}, prayerCost: 10).maxHit,
          boosted(base.maxHit, 5),
        );
        // magicMaxHitWithActivePrayer is for magic only.
        expect(
          stats(const {'magicMaxHitWithActivePrayer': 10}, prayer: true).maxHit,
          base.maxHit,
        );
      });

      test('evasion against the enemy type and with a 2H weapon', () {
        final barrier = stats(const {
          'evasionAgainstRanged': 60,
        }, enemy: CombatType.ranged);
        expect(barrier.meleeEvasion, boosted(base.meleeEvasion, 60));
        expect(
          stats(const {
            'evasionAgainstRanged': 60,
          }, enemy: CombatType.magic).meleeEvasion,
          base.meleeEvasion,
        );
        final heavyStaff = Item.test(
          'Heavy Staff',
          gp: 1,
          occupiesSlots: const [EquipmentSlot.shield],
        );
        final twoHanded = stats(const {
          'evasionWith2HWeapon': 30,
          'meleeAccuracyRatingWith2H': 25,
        }, weapon: heavyStaff);
        final oneHanded = stats(const {
          'evasionWith2HWeapon': 30,
          'meleeAccuracyRatingWith2H': 25,
        });
        expect(oneHanded.magicEvasion, base.magicEvasion);
        expect(twoHanded.magicEvasion, boosted(base.magicEvasion, 30));
        expect(oneHanded.accuracy, base.accuracy);
        expect(twoHanded.accuracy, greaterThan(base.accuracy));
      });

      test('evasionAgainstDamageType: in a fight, the enemy damage type', () {
        // Character.getEvasionModifiers adds evasionAgainstDamageType for
        // the opponent's damage type while fighting (the Vanir pet: +10%
        // against Abyssal).
        const abyssal = DamageTypeDefinition(
          type: DamageType.abyssal,
          name: 'Abyssal',
          resistanceName: 'Abyssal Resistance',
          resistanceCap: 75,
        );
        PlayerCombatStats vanir({
          CombatType? enemy,
          DamageTypeDefinition? damageType,
        }) => PlayerCombatStats.compute(
          levels: _levels,
          attackStyle: AttackStyle.stab,
          bonuses: _OnlyForDamageType(DamageType.abyssal, const {
            'evasionAgainstDamageType': 10,
          }),
          enemyAttackType: enemy,
          enemyDamageType: damageType,
          numberMultiplier: 10,
        );
        expect(
          vanir(enemy: CombatType.melee, damageType: abyssal).meleeEvasion,
          boosted(base.meleeEvasion, 10),
        );
        // A Normal-damage enemy, or out of a fight: no bonus.
        expect(vanir(enemy: CombatType.melee).meleeEvasion, base.meleeEvasion);
        expect(vanir(damageType: abyssal).meleeEvasion, base.meleeEvasion);
      });
    });

    test('attackIntervalScale halves the raid player interval', () {
      // RaidPlayer.modifyAttackInterval halves the interval.
      final stats = PlayerCombatStats.compute(
        levels: _levels,
        attackStyle: AttackStyle.stab,
        bonuses: StubModifierProvider({'equipmentAttackSpeed': 2400}),
        attackIntervalScale: 0.5,
        numberMultiplier: 10,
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
        numberMultiplier: 10,
      );
      expect(magic(bonus: 50).maxHit, greaterThan(magic().maxHit));
    });
  });

  group('MonsterCombatStats.withModifiers', () {
    test('applies every modifier the callback resolves', () {
      final action = _monster();
      final plain = MonsterCombatStats.withModifiers(
        action,
        (_) => 0,
        numberMultiplier: 10,
      );
      expect(
        plain.accuracy,
        MonsterCombatStats.fromAction(action, numberMultiplier: 10).accuracy,
      );

      final halved = MonsterCombatStats.withModifiers(
        action,
        (name) => name == 'halveAttackInterval' ? 1 : 0,
        numberMultiplier: 10,
      );
      expect(halved.attackSpeed, 1.2);

      final accurate = MonsterCombatStats.withModifiers(
        action,
        (name) => name == 'accuracyRating' ? 10 : 0,
        numberMultiplier: 10,
      );
      expect(accurate.accuracy, (plain.accuracy * 1.1).floor());
    });
  });

  test('withModifiers scales stats before modifiers (Golbin)', () {
    final action = _monster();
    final plain = MonsterCombatStats.withModifiers(
      action,
      (_) => 0,
      numberMultiplier: 10,
    );
    final scaled = MonsterCombatStats.withModifiers(
      action,
      (_) => 0,
      scale: const EnemyStatScale(accuracy: 1.1, maxHit: 1.1, evasion: 1.1),
      numberMultiplier: 10,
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
    final noSpell = MonsterCombatStats.withModifiers(
      mage,
      (_) => 0,
      numberMultiplier: 10,
    );
    final standard = MonsterCombatStats.withModifiers(
      mage,
      (_) => 0,
      standardMagicMaxHit: true,
      numberMultiplier: 10,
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
        numberMultiplier: 10,
      );
      expect(
        CombatCalculator.playerHitDamage(
          100,
          triangle: CombatTriangleModifiers.neutral,
          target: target,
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

    // Character.modifyAttackDamage multiplies every factor and floors once;
    // damageDealt is its own factor (Character.modifyDamageDealt).
    test('playerHitDamage floors once, with damageDealt its own factor', () {
      final noResistance = MonsterCombatStats.withModifiers(
        _monster(),
        (_) => 0,
        numberMultiplier: 10,
      );
      final halved = MonsterCombatStats.withModifiers(
        _monster(),
        (name) => name == 'flatResistance' ? 50 : 0,
        numberMultiplier: 10,
      );
      const advantage = CombatTriangleModifiers(
        damageModifier: 1.25,
        damageReductionModifier: 1,
      );
      // 3 * 1.25 * 0.5 = 1.875: 1, where rounding each step gave 2.
      expect(
        CombatCalculator.playerHitDamage(
          3,
          triangle: advantage,
          target: halved,
        ),
        1,
      );
      // 100 * 1.2 * 1.5 = 180, not 100 * 1.7.
      expect(
        CombatCalculator.playerHitDamage(
          100,
          triangle: CombatTriangleModifiers.neutral,
          target: noResistance,
          damageDealtPercent: 20,
          damageModifierPercent: 50,
        ),
        180,
      );
      // Dragonbreath: 100 * 1.5 (the target's dragonBreathDamage) * 0.5.
      expect(
        CombatCalculator.playerHitDamage(
          100,
          triangle: CombatTriangleModifiers.neutral,
          target: halved,
          dragonBreathDamage: 50,
        ),
        75,
      );
    });

    test('enemyHitDamage multiplies dealt %, taken % and resistance', () {
      expect(
        CombatCalculator.enemyHitDamage(
          100,
          damageDealtPercent: 10,
          resistance: 0.5,
          triangle: CombatTriangleModifiers.neutral,
          defender: StubModifierProvider({'damageTaken': -10}),
        ),
        // floor(100 * 1.1 * 0.9 * 0.5) = floor(49.5) = 49.
        49,
      );
    });

    test('reflectDamage sums percent, rolled and flat reflection', () {
      // Melvor's Character.attack: 5 from the percent, 10 x 3 flat, and a
      // roll of 0 to 10 x 10.
      final reflected = CombatCalculator.reflectDamage(
        StubModifierProvider({
          'reflectDamage': 10,
          'rolledReflectDamage': 10,
          'flatReflectDamage': 3,
        }),
        damageTaken: 50,
        triangle: CombatTriangleModifiers.neutral,
        damageDealtPercent: 0,
        damageModifierPercent: 0,
        resistance: 0,
        enemyHp: 1000,
        random: Random(1),
        numberMultiplier: 10,
      );
      expect(reflected, inInclusiveRange(35, 135));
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

/// Answers damage-type-scoped lookups only for [damageType], like entries
/// scoped to it.
class _OnlyForDamageType extends StubModifierProvider {
  _OnlyForDamageType(this.damageType, super.values);

  final DamageType damageType;

  @override
  num damageTypeModifier(String name, DamageType type) =>
      type == damageType ? values[name] ?? 0 : 0;
}
