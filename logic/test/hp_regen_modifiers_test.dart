import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';
import 'test_modifiers.dart';

void main() {
  setUpAll(() async {
    await loadTestRegistries();
  });

  // Formulas from Player.regen and Character.hpRegenInterval (player.js,
  // character.js).
  group('HpRegenParams', () {
    HpRegenParams params(
      Map<String, num> values, {
      CombatType attackType = CombatType.melee,
      int maxHit = 0,
      bool enemyHasMoreEvasion = false,
      bool isFightingSlayerTask = false,
    }) => HpRegenParams.fromModifiers(
      TestModifiers(values),
      attackType: attackType,
      maxHit: maxHit,
      enemyHasMoreEvasion: enemyHasMoreEvasion,
      isFightingSlayerTask: isFightingSlayerTask,
    );

    test('base regen is 1% of max HP, floored', () {
      expect(HpRegenParams.none.healAmount(1000), 10);
      // 9.9 floors to 9.
      expect(HpRegenParams.none.healAmount(990), 9);
    });

    test('flatHPRegen is in displayed HP, so heals ten times its value', () {
      // Rapid Heal gives flatHPRegen 1: one displayed HP, 10 internal.
      expect(params({'flatHPRegen': 1}).healAmount(1000), 10 + 10);
    });

    test('hPRegenBasedOnMaxHP adds that percent of max HP', () {
      // 1% + 2% of 1000.
      expect(params({'hPRegenBasedOnMaxHP': 2}).healAmount(1000), 30);
      expect(params({'hPRegenBasedOnMaxHP': -1}).healAmount(1000), 10);
    });

    test('hitpointRegeneration scales the whole regen, flat part too', () {
      // floor((10 + 20) * 1.5) = 45.
      expect(
        params({'flatHPRegen': 2, 'hitpointRegeneration': 50}).healAmount(1000),
        45,
      );
    });

    test('max-hit regen uses only the modifier for the attack type', () {
      final values = {
        'flatHPRegenBasedOnMeleeMaxHit': 10,
        'flatHPRegenBasedOnRangedMaxHit': 15,
        'flatHPRegenBasedOnMagicMaxHit': 20,
      };
      // 10 + 10% of 200.
      expect(params(values, maxHit: 200).healAmount(1000), 30);
      final ranged = params(values, attackType: CombatType.ranged, maxHit: 200);
      expect(ranged.healAmount(1000), 40);
      final magic = params(values, attackType: CombatType.magic, maxHit: 200);
      expect(magic.healAmount(1000), 50);
    });

    test('hpRegenWhenEnemyHasMoreEvasion is a percentage, when it holds', () {
      const values = {'hpRegenWhenEnemyHasMoreEvasion': 30};
      expect(params(values).healAmount(1000), 10);
      expect(params(values, enemyHasMoreEvasion: true).healAmount(1000), 13);
    });

    test('hitpointRegenerationAgainstSlayerTasks applies on task only', () {
      const values = {'hitpointRegenerationAgainstSlayerTasks': 50};
      expect(params(values).healAmount(1000), 10);
      expect(params(values, isFightingSlayerTask: true).healAmount(1000), 15);
    });

    test('interval is 10s plus flatRegenerationInterval, at least 2.5s', () {
      expect(HpRegenParams.none.interval, 100);
      expect(params({'flatRegenerationInterval': -2000}).interval, 80);
      expect(params({'flatRegenerationInterval': -9000}).interval, 25);
    });
  });

  group('applyHpRegenTicks with modifiers', () {
    // We test via consumeTicks since the regen function is private.
    // The background tick path calls applyHpRegenTicks.

    test('base regen heals 1% of max HP every 10 seconds', () {
      // Hitpoints level 10 = 100 maxHP. 1% = 1 HP per regen tick.
      var state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: SkillState(xp: 1154, masteryPoolXp: 0),
        },
        health: const HealthState(lostHp: 5),
      );
      expect(state.maxPlayerHp, 100);
      expect(state.playerHp, 95);

      // 100 ticks = 10 seconds = 1 regen tick
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 100, random: _seededRandom());
      state = builder.build();

      // Should have healed 1 HP (1% of 100).
      expect(state.health.lostHp, 4);
    });

    test('regen does nothing at full health', () {
      var state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: SkillState(xp: 1154, masteryPoolXp: 0),
        },
      );
      expect(state.health.isFullHealth, true);

      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 200, random: _seededRandom());
      state = builder.build();

      expect(state.health.isFullHealth, true);
    });

    test('multiple regen ticks heal multiple times', () {
      var state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: SkillState(xp: 1154, masteryPoolXp: 0),
        },
        health: const HealthState(lostHp: 10),
      );
      expect(state.maxPlayerHp, 100);

      // 300 ticks = 30 seconds = 3 regen ticks, heals 3 HP.
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 300, random: _seededRandom());
      state = builder.build();

      expect(state.health.lostHp, 7);
    });
  });

  group('foodHealingValue modifier', () {
    late Item shrimp;

    setUpAll(() {
      shrimp = testItems.byName('Shrimp');
    });

    test('foodHealingValue adds flat HP to food healing', () {
      final equipment = Equipment(
        foodSlots: [ItemStack(shrimp, count: 10), null, null],
        selectedFoodSlot: 0,
      );
      // Hitpoints level 1 = 10 maxHP. lostHp 9 = 1 HP.
      final state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        health: const HealthState(lostHp: 9),
      );

      final builder = StateUpdateBuilder(state);
      // foodHealingValue of 20 adds 20 to shrimp's base heal (30).
      // Total heal = 50 per food. Efficiency 100%.
      // Auto-eat threshold 50 = eat when HP < 5 (player at 1).
      // HP limit 100 = eat until full (10 HP).
      // Need to heal 9 lost HP. 50 per food = 1 food eaten (heals to full).
      const modifiers = TestModifiers({
        'autoEatThreshold': 50,
        'autoEatEfficiency': 100,
        'autoEatHPLimit': 100,
        'foodHealingValue': 20,
      });
      final consumed = builder.tryAutoEat(modifiers);

      expect(consumed, 1);
      // Healed 50 HP (30 base + 20 bonus), but only 9 lost, so full.
      expect(builder.state.health.lostHp, 0);
    });

    test('foodHealingValue of 0 uses base healing only', () {
      final equipment = Equipment(
        foodSlots: [ItemStack(shrimp, count: 10), null, null],
        selectedFoodSlot: 0,
      );
      final state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        health: const HealthState(lostHp: 9),
      );

      final builder = StateUpdateBuilder(state);
      const modifiers = TestModifiers({
        'autoEatThreshold': 50,
        'autoEatEfficiency': 100,
        'autoEatHPLimit': 100,
      });
      final consumed = builder.tryAutoEat(modifiers);

      expect(consumed, 1);
      // Shrimp heals 30, only lost 9, so fully healed.
      expect(builder.state.health.lostHp, 0);
    });
  });
}

Random _seededRandom() => Random(42);
