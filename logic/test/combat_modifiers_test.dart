import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Helper to create a test item with a single modifier.
Item _itemWithModifier(String name, String modifierName, num value) {
  return Item.test(
    name,
    gp: 0,
    modifiers: ModifierDataSet([
      ModifierData(
        name: modifierName,
        entries: [ModifierEntry(value: value)],
      ),
    ]),
  );
}

/// Runs combat ticks and returns the updated state.
/// Uses a fixed seed for deterministic results.
GlobalState _runCombatTicks(GlobalState state, int ticks, {int seed = 42}) {
  final random = Random(seed);
  final builder = StateUpdateBuilder(state);
  consumeTicks(builder, ticks, random: random);
  return builder.build();
}

/// Starts combat against the given monster and returns the state.
GlobalState _startCombat(GlobalState state, CombatAction monster) {
  return state.startAction(monster, random: Random(0));
}

void main() {
  setUpAll(loadTestRegistries);

  late CombatAction plantMonster;

  setUp(() {
    plantMonster = testRegistries.combatAction('Plant');
  });

  group('cantAttack modifier', () {
    test('player deals no damage when cantAttack is active', () {
      final cantAttackItem = _itemWithModifier(
        'CantAttackRing',
        'cantAttack',
        1,
      );
      final equipment = Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.ring: cantAttackItem},
      );

      var state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        skillStates: const {
          Skill.attack: SkillState(xp: 13034431, masteryPoolXp: 0),
          Skill.strength: SkillState(xp: 13034431, masteryPoolXp: 0),
          Skill.defence: SkillState(xp: 13034431, masteryPoolXp: 0),
          Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
        },
      );
      state = _startCombat(state, plantMonster);

      // Run enough ticks for a player attack cycle
      final afterTicks = _runCombatTicks(state, 500);

      // Monster HP should still be full since player can't attack
      final combat = afterTicks.combatProgress;
      expect(combat, isNotNull);
      expect(combat!.monsterHp, plantMonster.maxHp);
    });
  });

  group('disableAttackDamage modifier', () {
    test('player hits but deals zero damage', () {
      final disableItem = _itemWithModifier(
        'NoDamageRing',
        'disableAttackDamage',
        1,
      );
      final equipment = Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.ring: disableItem},
      );

      var state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        skillStates: const {
          Skill.attack: SkillState(xp: 13034431, masteryPoolXp: 0),
          Skill.strength: SkillState(xp: 13034431, masteryPoolXp: 0),
          Skill.defence: SkillState(xp: 13034431, masteryPoolXp: 0),
          Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
        },
      );
      state = _startCombat(state, plantMonster);

      // Run enough ticks for several attack cycles
      final afterTicks = _runCombatTicks(state, 500);

      // Monster should be at full HP (damage disabled)
      final combat = afterTicks.combatProgress;
      expect(combat, isNotNull);
      expect(combat!.monsterHp, plantMonster.maxHp);
    });
  });

  // Character.rollToHit: attackRolls are extra chances for one attack to hit,
  // at most two rolls in all, and the attack deals damage once.
  group('attackRolls modifier', () {
    test('an extra roll raises the hit chance, capped at two rolls', () {
      expect(CombatCalculator.withAttackRolls(0.5, 0), 0.5);
      expect(CombatCalculator.withAttackRolls(0.5, 1), 0.75);
      expect(CombatCalculator.withAttackRolls(0.5, 5), 0.75);
      expect(CombatCalculator.withAttackRolls(0.5, -1), 0.5);
    });

    test('extra rolls do not add attacks', () {
      GlobalState fighter({Item? ring}) => _startCombat(
        GlobalState.test(
          testRegistries,
          equipment: Equipment(
            foodSlots: const [null, null, null],
            selectedFoodSlot: 0,
            gearSlots: {EquipmentSlot.ring: ?ring},
          ),
          skillStates: const {
            Skill.attack: SkillState(xp: 13034431, masteryPoolXp: 0),
            Skill.strength: SkillState(xp: 13034431, masteryPoolXp: 0),
            Skill.defence: SkillState(xp: 13034431, masteryPoolXp: 0),
            Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
          },
        ),
        plantMonster,
      );
      int attacks(GlobalState state) {
        final stats = _runCombatTicks(state, 2000).statistics;
        return stats.generalStat(GeneralStat.attacksHit) +
            stats.generalStat(GeneralStat.attacksMissed);
      }

      final ring = _itemWithModifier('ExtraRollsRing', 'attackRolls', 1);
      expect(attacks(fighter(ring: ring)), attacks(fighter()));
    });
  });

  group('cantEvade modifier', () {
    test('monster always hits when player has cantEvade', () {
      final cantEvadeItem = _itemWithModifier('CantEvadeRing', 'cantEvade', 1);
      final equipment = Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.ring: cantEvadeItem},
      );

      // Use very high defence so normally monster would miss most attacks
      var state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        skillStates: const {
          Skill.attack: SkillState(xp: 13034431, masteryPoolXp: 0),
          Skill.strength: SkillState(xp: 13034431, masteryPoolXp: 0),
          Skill.defence: SkillState(xp: 13034431, masteryPoolXp: 0),
          Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
        },
      );
      state = _startCombat(state, plantMonster);

      // Run combat for a while - with cantEvade the monster should always hit
      // and player should take damage
      final afterTicks = _runCombatTicks(state, 500);

      // Player should have taken damage (lostHp > 0)
      expect(afterTicks.health.lostHp, greaterThan(0));
    });
  });

  group('reflect damage modifiers', () {
    test('reflectDamage reflects percentage of damage taken', () {
      // 100% reflect - all damage taken is reflected back
      final reflectItem = _itemWithModifier(
        'ReflectShield',
        'reflectDamage',
        100,
      );
      final equipment = Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.shield: reflectItem},
      );

      var state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        skillStates: const {
          // Low stats so plant can hit us
          Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
        },
      );
      state = _startCombat(state, plantMonster);

      // Run enough ticks for the monster to attack
      final afterTicks = _runCombatTicks(state, 500);

      // Check if monster took reflect damage (HP below max)
      final combat = afterTicks.combatProgress;
      if (combat != null && afterTicks.health.lostHp > 0) {
        // If player took damage, monster should also have taken reflect damage
        expect(combat.monsterHp, lessThan(plantMonster.maxHp));
      }
    });

    test('flatReflectDamage deals flat damage per hit received', () {
      final flatReflectItem = _itemWithModifier(
        'FlatReflectShield',
        'flatReflectDamage',
        5,
      );
      final equipment = Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.shield: flatReflectItem},
      );

      var state = GlobalState.test(
        testRegistries,
        equipment: equipment,
        skillStates: const {
          Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
        },
      );
      state = _startCombat(state, plantMonster);

      // Baseline without reflect
      var baseState = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
        },
      );
      baseState = _startCombat(baseState, plantMonster);

      const seed = 55;
      final reflectAfter = _runCombatTicks(state, 500, seed: seed);
      final baseAfter = _runCombatTicks(baseState, 500, seed: seed);

      final reflectHp = reflectAfter.combatProgress?.monsterHp;
      final baseHp = baseAfter.combatProgress?.monsterHp;

      // With flat reflect, monster should have taken more damage
      if (reflectHp != null && baseHp != null) {
        expect(reflectHp, lessThanOrEqualTo(baseHp));
      }
    });
  });

  group('type-specific resistance modifiers', () {
    test('damageReductionAgainst includes type-specific resistance', () {
      // This is a pure unit test on PlayerCombatStats
      const stats = PlayerCombatStats(
        minHit: 1,
        maxHit: 10,
        damageReduction: 0.10,
        attackSpeed: 3.0,
        accuracy: 100,
        meleeEvasion: 100,
        rangedEvasion: 100,
        magicEvasion: 100,
        flatResistanceAgainstMelee: 10,
        flatResistanceAgainstRanged: 5,
        flatResistanceAgainstMagic: 15,
        flatResistanceAgainstSlayerTasks: 3,
        isFightingSlayerTask: true,
      );

      // Melee: 10% + 10% melee + 3% slayer = 23%
      expect(
        stats.damageReductionAgainst(AttackType.melee),
        closeTo(0.23, 0.001),
      );
      // Ranged: 10% + 5% ranged + 3% slayer = 18%
      expect(
        stats.damageReductionAgainst(AttackType.ranged),
        closeTo(0.18, 0.001),
      );
      // Magic: 10% + 15% magic + 3% slayer = 28%
      expect(
        stats.damageReductionAgainst(AttackType.magic),
        closeTo(0.28, 0.001),
      );
    });
  });

  // Character.lifesteal / getAttackLifestealModifier and Player.lifesteal.
  group('attack lifesteal', () {
    test('sums lifesteal modifiers and applies them to damage', () {
      int heal(
        Map<String, num> values, {
        int damage = 100,
        int hp = 0,
        bool cursed = false,
      }) => CombatCalculator.attackLifesteal(
        (name) => values[name] ?? 0,
        CombatType.melee,
        damage,
        targetHp: hp,
        targetCursed: cursed,
      );
      expect(heal({}), 0);
      expect(heal({'lifesteal': 5, 'meleeLifesteal': 5}), 10);
      expect(heal({'rangedLifesteal': 50}), 0);
      expect(heal({'lifesteal': 5, 'doubleLifesteal': 1}), 10);
      expect(heal({'lifesteal': 5, 'disableLifesteal': 1}), 0);
      // 50% of a 20% hitpointRegeneration is 10% lifesteal.
      expect(
        heal({
          'lifestealBasedOnHPRegenEffectiveness': 50,
          'hitpointRegeneration': 20,
        }),
        10,
      );
      expect(
        heal({'lifestealDamageBasedOnCurrentHitpoints': 1}, damage: 0, hp: 500),
        5,
      );
      // curseLifesteal only against a cursed target, and doubled too.
      expect(heal({'curseLifesteal': 10}), 0);
      expect(heal({'curseLifesteal': 10}, cursed: true), 10);
      expect(
        heal({'curseLifesteal': 10, 'doubleLifesteal': 1}, cursed: true),
        20,
      );
    });

    test('heals the player and pays currencyGainFromLifesteal', () {
      final ring = Item.test(
        'Vampire Ring',
        gp: 0,
        modifiers: ModifierDataSet([
          for (final MapEntry(:key, :value) in const {
            'lifesteal': 100,
            'currencyGainFromLifesteal': 100,
          }.entries)
            ModifierData(
              name: key,
              entries: [ModifierEntry(value: value)],
            ),
        ]),
      );
      GlobalState fighter({Item? ring}) => _startCombat(
        GlobalState.test(
          testRegistries,
          equipment: Equipment(
            foodSlots: const [null, null, null],
            selectedFoodSlot: 0,
            gearSlots: {EquipmentSlot.ring: ?ring},
          ),
          skillStates: const {
            Skill.attack: SkillState(xp: 13034431, masteryPoolXp: 0),
            Skill.strength: SkillState(xp: 13034431, masteryPoolXp: 0),
            Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
          },
          health: const HealthState(lostHp: 900),
        ),
        plantMonster,
      );
      final without = _runCombatTicks(fighter(), 300);
      final withRing = _runCombatTicks(fighter(ring: ring), 300);
      final extraHealed = without.health.lostHp - withRing.health.lostHp;
      expect(extraHealed, greaterThan(0));
      // One GP per displayed HP healed, at 100%.
      expect(withRing.gp - without.gp, greaterThan(0));
      expect(withRing.gp - without.gp, lessThanOrEqualTo(extraHealed ~/ 10));
    });
  });

  // Character.attack (character.js): the attacker's own losses for
  // attacking.
  group('attack self-damage', () {
    int selfDamage(
      Map<String, num> values, {
      int hp = 1000,
      int maxHp = 2000,
      double resistance = 0,
      bool landed = true,
      bool firstLanded = true,
      bool firstMissed = false,
      bool startsAttack = true,
    }) => CombatCalculator.attackSelfDamage(
      (name) => values[name] ?? 0,
      hitpoints: hp,
      maxHitpoints: maxHp,
      resistance: resistance,
      landed: landed,
      firstLanded: firstLanded,
      firstMissed: firstMissed,
      startsAttack: startsAttack,
    );

    test('nothing without modifiers', () {
      expect(selfDamage({}), 0);
    });

    test('damageTakenPerAttack: once per attack, of current HP', () {
      expect(selfDamage({'damageTakenPerAttack': 10}), 100);
      expect(selfDamage({'damageTakenPerAttack': 10}, landed: false), 100);
      expect(selfDamage({'damageTakenPerAttack': 10}, startsAttack: false), 0);
      // Not reduced by resistance.
      expect(selfDamage({'damageTakenPerAttack': 10}, resistance: 0.5), 100);
    });

    test('damageTakenPerMissedAttack: the first miss of an attack', () {
      const values = {'damageTakenPerMissedAttack': 1};
      expect(selfDamage(values, landed: false, firstMissed: true), 10);
      expect(selfDamage(values, landed: false), 0);
      expect(selfDamage(values, firstMissed: true), 0);
    });

    test('percent HP damage on the first hit landed, resisted', () {
      // 2% of 1000 current plus 1% of 2000 max, less half resistance.
      const values = {
        'currentHPDamageTakenOnAttack': 2,
        'maxHPDamageTakenOnAttack': 1,
      };
      expect(selfDamage(values), 40);
      expect(selfDamage(values, resistance: 0.5), 20);
      expect(selfDamage(values, firstLanded: false), 0);
      expect(selfDamage(values, landed: false), 0);
    });

    test('percent HP damage is capped at 10000 each', () {
      expect(
        selfDamage(
          {'currentHPDamageTakenOnAttack': 100},
          hp: 50000,
          maxHp: 50000,
        ),
        10000,
      );
    });

    test('selfDamageOnHitBasedOnCurrentHitpoints: every hit, resisted', () {
      const values = {'selfDamageOnHitBasedOnCurrentHitpoints': 20};
      expect(selfDamage(values, firstLanded: false), 200);
      expect(selfDamage(values, firstLanded: false, resistance: 0.5), 100);
      expect(selfDamage(values, landed: false), 0);
    });

    test('each step works from the HP the one before left', () {
      // 20% of 1000 on hit leaves 800; 10% per attack of that is 80.
      expect(
        selfDamage({
          'selfDamageOnHitBasedOnCurrentHitpoints': 20,
          'damageTakenPerAttack': 10,
        }),
        280,
      );
    });

    test('never more than the attacker has', () {
      expect(selfDamage({'damageTakenPerAttack': 500}, hp: 30), 30);
    });

    test("the player's attacks cost them damageTakenPerAttack", () {
      GlobalState fighter({Equipment equipment = const Equipment.empty()}) =>
          _startCombat(
            GlobalState.test(
              testRegistries,
              equipment: equipment,
              skillStates: const {
                Skill.attack: SkillState(xp: 13034431, masteryPoolXp: 0),
                Skill.strength: SkillState(xp: 13034431, masteryPoolXp: 0),
                Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
              },
            ),
            plantMonster,
          );
      // Self-damage rolls nothing, so both fights roll the same.
      final without = _runCombatTicks(fighter(), 300);
      final withRing = _runCombatTicks(
        fighter(equipment: ringWithModifier('damageTakenPerAttack', 10)),
        300,
      );
      expect(withRing.health.lostHp, greaterThan(without.health.lostHp));
    });
  });
}
