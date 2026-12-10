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
      numberMultiplier: 10,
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

  // Character.attack (character.js) buffers floor(damage *
  // regenPerDamageTaken / 100) on the target; Player.regen (player.js) adds
  // it to the next regen before hitpointRegeneration scales it, then clears
  // it.
  group('player regen buffered from damage taken', () {
    test('a hit buffers regenPerDamageTaken percent of its damage', () {
      final health = const HealthState(
        lostHp: 0,
      ).takeDamage(33, regenPerDamageTaken: 50);
      expect(health.lostHp, 33);
      // floor(33 * 50 / 100) = 16.
      expect(health.bufferedRegen, 16);
      expect(
        health.takeDamage(10, regenPerDamageTaken: 50).bufferedRegen,
        16 + 5,
      );
      expect(health.takeDamage(10).bufferedRegen, 16);
    });

    test('the next regen spends the buffer, scaled with the rest', () {
      const health = HealthState(
        lostHp: 500,
        hpRegenTicksRemaining: 100,
        bufferedRegen: 40,
      );
      final params = HpRegenParams.fromModifiers(
        const TestModifiers({'hitpointRegeneration': 50}),
        attackType: CombatType.melee,
        maxHit: 0,
        numberMultiplier: 10,
      );
      final result = applyHpRegenTicks(health, 1000, 200, params: params);
      // First: floor((10 + 40) * 1.5) = 75; second: floor(10 * 1.5) = 15.
      expect(result.heals, 2);
      expect(result.state.lostHp, 500 - 75 - 15);
      expect(result.state.bufferedRegen, 0);
    });

    test('the buffer waits for the regen timer', () {
      const health = HealthState(
        lostHp: 500,
        hpRegenTicksRemaining: 100,
        bufferedRegen: 40,
      );
      final result = applyHpRegenTicks(health, 1000, 50);
      expect(result.state.bufferedRegen, 40);
      expect(result.state.hpRegenTicksRemaining, 50);
    });

    test('full health clears the buffer with the timer', () {
      const health = HealthState(
        lostHp: 5,
        hpRegenTicksRemaining: 100,
        bufferedRegen: 40,
      );
      final healed = health.heal(5);
      expect(healed.isFullHealth, isTrue);
      expect(healed.hpRegenTicksRemaining, 0);
      expect(healed.bufferedRegen, 0);
      expect(health.heal(2).bufferedRegen, 40);
    });

    test('the buffer survives a save', () {
      const health = HealthState(
        lostHp: 5,
        hpRegenTicksRemaining: 100,
        bufferedRegen: 40,
      );
      expect(HealthState.fromJson(health.toJson()).bufferedRegen, 40);
    });
  });

  group('foodHealingValue modifier', () {
    late Item shrimp;

    setUpAll(() {
      shrimp = testItems.byName('Shrimp');
    });

    // Player.getFoodHealing: applyModifier(healsFor * 10, foodHealingValue),
    // a percent; Player.eatFood then floors the auto-eat efficiency.
    test('foodHealingValue is a percent bonus to food healing', () {
      // Shrimp heals 30: +20% is 36, and 50% efficiency halves it to 18.
      const modifiers = TestModifiers({'foodHealingValue': 20});
      final cooking = testRegistries.cooking;
      expect(
        foodHealAmount(shrimp, modifiers, cooking, numberMultiplier: 10),
        36,
      );
      expect(
        foodHealAmount(
          shrimp,
          modifiers,
          cooking,
          efficiency: 50,
          numberMultiplier: 10,
        ),
        18,
      );
      // Never below 1 HP.
      expect(
        foodHealAmount(
          shrimp,
          TestModifiers.empty,
          cooking,
          efficiency: 1,
          numberMultiplier: 10,
        ),
        1,
      );
    });

    // Cooking.getActionForFood: a perfect cook belongs to its recipe, so
    // the recipe's mastery bonus covers it.
    test('a perfect cook heals with its recipe-scoped bonus', () {
      final perfect = testItems.byId(const MelvorId('melvorD:Shrimp_Perfect'));
      final recipe = testRegistries.cooking.actionForFood(perfect.id);
      expect(recipe, isNotNull);
      expect(testRegistries.cooking.actionForFood(shrimp.id), same(recipe));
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
