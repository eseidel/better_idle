import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Shorthand for [PlayerCombatStats.fromState] with empty condition context.
PlayerCombatStats testCombatStats(GlobalState state) =>
    PlayerCombatStats.fromState(
      state,
      conditionContext: ConditionContext.empty,
    );

void main() {
  setUpAll(loadTestRegistries);

  group('CombatCalculator', () {
    test('calculateHitChance returns 50% when accuracy equals evasion', () {
      final hitChance = CombatCalculator.calculateHitChance(100, 100);
      expect(hitChance, closeTo(0.5, 0.001));
    });

    test('calculateHitChance returns > 50% when accuracy > evasion', () {
      final hitChance = CombatCalculator.calculateHitChance(200, 100);
      expect(hitChance, greaterThan(0.5));
      expect(hitChance, lessThan(1.0));
    });

    test('calculateHitChance returns < 50% when accuracy < evasion', () {
      final hitChance = CombatCalculator.calculateHitChance(50, 100);
      expect(hitChance, lessThan(0.5));
      expect(hitChance, greaterThan(0.0));
    });

    test('calculateHitChance returns 0 when accuracy is 0', () {
      final hitChance = CombatCalculator.calculateHitChance(0, 100);
      expect(hitChance, equals(0.0));
    });

    test('calculateHitChance returns 1 when evasion is 0', () {
      final hitChance = CombatCalculator.calculateHitChance(100, 0);
      expect(hitChance, equals(1.0));
    });

    test('calculateHitChance follows Melvor formula', () {
      // When accuracy > evasion: 0.5 + (acc - eva) / (2 * acc)
      // acc=200, eva=100: 0.5 + (200-100)/(2*200) = 0.5 + 100/400 = 0.75
      expect(
        CombatCalculator.calculateHitChance(200, 100),
        closeTo(0.75, 0.001),
      );

      // When accuracy <= evasion: 0.5 * acc / eva
      // acc=50, eva=100: 0.5 * 50/100 = 0.25
      expect(
        CombatCalculator.calculateHitChance(50, 100),
        closeTo(0.25, 0.001),
      );
    });
  });

  group('CombatCalculator.reflectDamage', () {
    // Melvor: the reflect step of Character.attack (character.js).
    int reflect(
      Map<String, num> modifiers, {
      int damageTaken = 100,
      CombatTriangleModifiers triangle = CombatTriangleModifiers.neutral,
      num damageDealtPercent = 0,
      num damageModifierPercent = 0,
      double resistance = 0,
      int enemyHp = 10000,
      Random? random,
    }) => CombatCalculator.reflectDamage(
      StubModifierProvider(modifiers),
      damageTaken: damageTaken,
      triangle: triangle,
      damageDealtPercent: damageDealtPercent,
      damageModifierPercent: damageModifierPercent,
      resistance: resistance,
      enemyHp: enemyHp,
      random: random ?? Random(0),
      numberMultiplier: 10,
    );

    test('reflectDamage is a percent of the damage taken', () {
      expect(reflect({'reflectDamage': 25}, damageTaken: 80), 20);
    });

    test('flatReflectDamage is in displayed HP, so times 10', () {
      expect(reflect({'flatReflectDamage': 3}), 30);
    });

    test('rolledReflectDamage rolls 0 to 10 times the value', () {
      final rolls = {
        for (var seed = 0; seed < 300; seed++)
          reflect({'rolledReflectDamage': 2}, random: Random(seed)),
      };
      expect(rolls, containsAll(<int>[0, 20]));
      expect(rolls.every((r) => r >= 0 && r <= 20), isTrue);
    });

    test('applies damage modifiers, then resistance, then floors', () {
      // 30 * 1.1 (triangle) * 1.5 (damage dealt) * 0.8 = 39.6
      expect(
        reflect(
          {'flatReflectDamage': 3},
          triangle: const CombatTriangleModifiers(
            damageModifier: 1.1,
            damageReductionModifier: 1,
          ),
          damageDealtPercent: 50,
          resistance: 0.2,
        ),
        39,
      );
    });

    test('never kills: capped at enemy HP - 1', () {
      expect(reflect({'flatReflectDamage': 100}, enemyHp: 50), 49);
      expect(reflect({'flatReflectDamage': 100}, enemyHp: 1), 0);
    });

    test('nothing to reflect uses no randomness', () {
      expect(reflect(const {}), 0);
    });
  });

  group('PlayerCombatStats', () {
    test('fromState computes stats from skill levels', () {
      // Player with level 10 attack and strength
      final state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.attack: SkillState(xp: 1154, masteryPoolXp: 0), // Level 10
          Skill.strength: SkillState(xp: 1154, masteryPoolXp: 0), // Level 10
          Skill.defence: SkillState(xp: 1154, masteryPoolXp: 0), // Level 10
          Skill.hitpoints: SkillState(xp: 1154, masteryPoolXp: 0), // Level 10
        },
      );

      final stats = testCombatStats(state);

      // With no equipment, should have base stats
      expect(stats.maxHit, greaterThan(0));
      expect(stats.minHit, equals(1));
      expect(stats.attackSpeed, equals(4.0)); // Base 4 seconds
      expect(stats.damageReduction, equals(0.0)); // No armor
      expect(stats.accuracy, greaterThan(0));
      expect(stats.meleeEvasion, greaterThan(0));
    });

    test('maxHit increases with strength level', () {
      final lowStrength = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.strength: SkillState(xp: 0, masteryPoolXp: 0), // Level 1
        },
      );

      final highStrength = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.strength: SkillState(xp: 13034431, masteryPoolXp: 0), // Lvl 99
        },
      );

      final lowStats = testCombatStats(lowStrength);
      final highStats = testCombatStats(highStrength);

      expect(highStats.maxHit, greaterThan(lowStats.maxHit));
    });

    test('accuracy increases with attack level', () {
      final lowAttack = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.attack: SkillState(xp: 0, masteryPoolXp: 0), // Level 1
        },
      );

      final highAttack = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.attack: SkillState(xp: 13034431, masteryPoolXp: 0), // Level 99
        },
      );

      final lowStats = testCombatStats(lowAttack);
      final highStats = testCombatStats(highAttack);

      expect(highStats.accuracy, greaterThan(lowStats.accuracy));
    });

    test('evasion increases with defence level', () {
      final lowDefence = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.defence: SkillState(xp: 0, masteryPoolXp: 0), // Level 1
        },
      );

      final highDefence = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.defence: SkillState(xp: 13034431, masteryPoolXp: 0), // Lvl 99
        },
      );

      final lowStats = testCombatStats(lowDefence);
      final highStats = testCombatStats(highDefence);

      expect(highStats.meleeEvasion, greaterThan(lowStats.meleeEvasion));
      expect(highStats.rangedEvasion, greaterThan(lowStats.rangedEvasion));
      expect(highStats.magicEvasion, greaterThan(lowStats.magicEvasion));
    });

    // Player.getMeleeDefenceBonus and getRangedDefenceBonus (player.js):
    // the Obsidian Cape adds the Defence level to the melee defence bonus
    // and the Ranged level to the ranged one.
    test('the Obsidian Cape adds Defence and Ranged levels to defence', () {
      final obsidianCape = testRegistries.items.byId(
        const MelvorId('melvorD:Obsidian_Cape'),
      );
      GlobalState wearing({required bool cape}) => GlobalState.test(
        testRegistries,
        skillStates: {
          Skill.defence: SkillState(xp: startXpForLevel(85), masteryPoolXp: 0),
          Skill.ranged: SkillState(xp: startXpForLevel(40), masteryPoolXp: 0),
        },
        equipment: cape
            ? const Equipment.empty()
                  .equipGear(obsidianCape, EquipmentSlot.cape)
                  .$1
            : const Equipment.empty(),
      );
      final bare = testCombatStats(wearing(cape: false));
      final caped = testCombatStats(wearing(cape: true));
      // (85 + 9) * 64 without; (85 + 9) * (64 + 85) with.
      expect(bare.meleeEvasion, 94 * 64);
      expect(caped.meleeEvasion, 94 * (64 + 85));
      expect(caped.rangedEvasion, 94 * (64 + 40));
      expect(caped.magicEvasion, bare.magicEvasion);
    });
  });

  group('MonsterCombatStats', () {
    test('Stone Snake uses its real levels, equipment and spell', () {
      final monster = testRegistries.combatAction('Stone Snake');
      final stats = MonsterCombatStats.fromAction(
        monster,
        numberMultiplier: 10,
      );

      // Magic 75, Fire Strike (maxHit 9.5), magicDamageBonus -9:
      // floor(10 * 9.5 * 0.91 * (1 + 76/200)) = floor(119.30) = 119
      expect(stats.maxHit, 119);
      // (Magic 75 + 9) * (magicAttackBonus 30 + 64)
      expect(stats.accuracy, 84 * 94);
      // (Defence 60 + 9) * 64
      expect(stats.meleeEvasion, 69 * 64);
      // floor(60 * 0.3 + 75 * 0.7) = 70; (70 + 9) * (magicDefenceBonus 40 + 64)
      expect(stats.magicEvasion, 79 * 104);
      expect(stats.attackSpeed, 3.0);
    });

    test('monster damageReduction comes from its equipment stats', () {
      final armored = testRegistries.combat.monsters.firstWhere(
        (m) =>
            m.equipmentStats.valueOf(EquipmentStatModifier.flatResistance) > 0,
      );
      final resistance = armored.equipmentStats.valueOf(
        EquipmentStatModifier.flatResistance,
      );
      expect(
        MonsterCombatStats.fromAction(
          armored,
          numberMultiplier: 10,
        ).damageReduction,
        closeTo(resistance / 100, 1e-9),
      );
    });
  });

  group('monster damage reduction in combat', () {
    int damageDealtTo(Map<String, int> monsterEquipment) {
      final monster = CombatAction(
        id: ActionId.test(Skill.combat, 'Dummy'),
        name: 'Dummy',
        levels: const MonsterLevels(
          hitpoints: 10000,
          attack: 1,
          strength: 1,
          defense: 1,
          ranged: 1,
          magic: 1,
        ),
        attackType: AttackType.melee,
        attackSpeed: 2.4,
        lootChance: 0,
        minGpDrop: 0,
        maxGpDrop: 0,
        equipmentStats: EquipmentStats(monsterEquipment),
      );
      final registries = Registries.test(
        actions: [monster],
        combat: CombatRegistry.test([monster]),
      );
      final state = GlobalState.test(
        registries,
        skillStates: const {
          Skill.attack: SkillState(xp: 13034431, masteryPoolXp: 0),
          Skill.strength: SkillState(xp: 13034431, masteryPoolXp: 0),
          Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
        },
      ).startAction(monster, random: Random(0));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 300, random: Random(7));
      final hp = builder.state.combatProgress!.monsterHp;
      return monster.maxHp(10) - hp;
    }

    test("player hits are reduced by the monster's damage reduction", () {
      final unarmored = damageDealtTo(const {});
      final armored = damageDealtTo(const {'damageReduction': 50});
      expect(unarmored, greaterThan(0));
      expect(armored, greaterThan(0));
      // Same seed, so the same hits land; each is floor(damage * 0.5).
      expect(armored, lessThanOrEqualTo(unarmored ~/ 2));
    });
  });

  group('createModifierProvider for combat', () {
    test('returns zero modifiers with no equipment or shop purchases', () {
      final state = GlobalState.test(testRegistries);
      final modifiers = state.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );

      // With no equipment or purchases, should have zero for combat modifiers
      expect(modifiers.lifesteal, 0);
      expect(modifiers.flatMeleeStrengthBonus, 0);
    });
  });

  group('equipment combat effects', () {
    late Item bronzeSword;
    late Item bronzeHelmet;

    setUpAll(() {
      bronzeSword = testItems.byName('Bronze Sword');
      bronzeHelmet = testItems.byName('Bronze Helmet');
    });

    test('weapon attack speed affects player attack speed', () {
      // Bronze Sword has 2400ms attack speed
      expect(
        bronzeSword.equipmentStats.getAsModifier(
          EquipmentStatModifier.equipmentAttackSpeed,
        ),
        2400,
      );

      final equipment = Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.weapon: bronzeSword},
      );
      final stateWithWeapon = GlobalState.test(
        testRegistries,
        equipment: equipment,
      );
      final stateUnarmed = GlobalState.test(testRegistries);

      final statsWithWeapon = testCombatStats(stateWithWeapon);
      final statsUnarmed = testCombatStats(stateUnarmed);

      // Unarmed = 4 seconds, Bronze Sword = 2.4 seconds
      expect(statsUnarmed.attackSpeed, 4.0);
      expect(statsWithWeapon.attackSpeed, 2.4);
    });

    test('weapon strength bonus affects max hit', () {
      // Bronze Sword has meleeStrengthBonus in equipmentStats
      expect(
        bronzeSword.equipmentStats.getAsModifier(
          EquipmentStatModifier.flatMeleeStrengthBonus,
        ),
        greaterThan(0),
      );

      final equipment = Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.weapon: bronzeSword},
      );
      final stateWithWeapon = GlobalState.test(
        testRegistries,
        equipment: equipment,
      );
      final stateUnarmed = GlobalState.test(testRegistries);

      final statsWithWeapon = testCombatStats(stateWithWeapon);
      final statsUnarmed = testCombatStats(stateUnarmed);

      // Max hit should be higher with weapon strength bonus
      expect(statsWithWeapon.maxHit, greaterThan(statsUnarmed.maxHit));
    });

    test('weapon attack bonus affects accuracy', () {
      // Bronze Sword has stabAttackBonus in equipmentStats
      expect(
        bronzeSword.equipmentStats.getAsModifier(
          EquipmentStatModifier.flatStabAttackBonus,
        ),
        greaterThan(0),
      );

      final equipment = Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.weapon: bronzeSword},
      );
      final stateWithWeapon = GlobalState.test(
        testRegistries,
        equipment: equipment,
      );
      final stateUnarmed = GlobalState.test(testRegistries);

      final statsWithWeapon = testCombatStats(stateWithWeapon);
      final statsUnarmed = testCombatStats(stateUnarmed);

      // Accuracy should be higher with attack bonus
      expect(statsWithWeapon.accuracy, greaterThan(statsUnarmed.accuracy));
    });

    test('armor defence bonus affects evasion', () {
      // Bronze Helmet has meleeDefenceBonus in equipmentStats
      expect(
        bronzeHelmet.equipmentStats.getAsModifier(
          EquipmentStatModifier.flatMeleeDefenceBonus,
        ),
        greaterThan(0),
      );

      final equipment = Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.helmet: bronzeHelmet},
      );
      final stateWithArmor = GlobalState.test(
        testRegistries,
        equipment: equipment,
      );
      final stateNaked = GlobalState.test(testRegistries);

      final statsWithArmor = testCombatStats(stateWithArmor);
      final statsNaked = testCombatStats(stateNaked);

      // Evasion should be higher with defence bonus
      expect(statsWithArmor.meleeEvasion, greaterThan(statsNaked.meleeEvasion));
    });

    test('multiple equipment pieces stack bonuses', () {
      // Equip both weapon and helmet
      final equipment = Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {
          EquipmentSlot.weapon: bronzeSword,
          EquipmentSlot.helmet: bronzeHelmet,
        },
      );
      final stateFullGear = GlobalState.test(
        testRegistries,
        equipment: equipment,
      );
      final weaponOnly = Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.weapon: bronzeSword},
      );
      final stateWeaponOnly = GlobalState.test(
        testRegistries,
        equipment: weaponOnly,
      );

      final statsFullGear = testCombatStats(stateFullGear);
      final statsWeaponOnly = testCombatStats(stateWeaponOnly);

      // With helmet, should have higher evasion
      expect(
        statsFullGear.meleeEvasion,
        greaterThan(statsWeaponOnly.meleeEvasion),
      );
      // Attack speed should be same (determined by weapon)
      expect(statsFullGear.attackSpeed, statsWeaponOnly.attackSpeed);
    });
  });

  group('CombatXpGrant', () {
    test('stab style grants Attack XP and Hitpoints XP', () {
      // Use 100 damage for clearer numbers
      final grant = CombatXpGrant.fromDamage(
        100,
        AttackStyle.stab,
        numberMultiplier: 10,
      );

      // Hitpoints: 100 / 10 * 1.33 = 13.3
      expect(grant.xpGrants[Skill.hitpoints], closeTo(13.3, 1e-9));
      // Attack: 100 / 10 * 4 = 40
      expect(grant.xpGrants[Skill.attack], closeTo(40, 1e-9));
      // No Strength or Defence XP
      expect(grant.xpGrants[Skill.strength], isNull);
      expect(grant.xpGrants[Skill.defence], isNull);
    });

    test('slash style grants Strength XP and Hitpoints XP', () {
      final grant = CombatXpGrant.fromDamage(
        100,
        AttackStyle.slash,
        numberMultiplier: 10,
      );

      // Hitpoints: 100 / 10 * 1.33 = 13.3
      expect(grant.xpGrants[Skill.hitpoints], closeTo(13.3, 1e-9));
      // Strength: 100 / 10 * 4 = 40
      expect(grant.xpGrants[Skill.strength], closeTo(40, 1e-9));
      // No Attack or Defence XP
      expect(grant.xpGrants[Skill.attack], isNull);
      expect(grant.xpGrants[Skill.defence], isNull);
    });

    test('block style grants Defence XP and Hitpoints XP', () {
      final grant = CombatXpGrant.fromDamage(
        100,
        AttackStyle.block,
        numberMultiplier: 10,
      );

      // Hitpoints: 100 / 10 * 1.33 = 13.3
      expect(grant.xpGrants[Skill.hitpoints], closeTo(13.3, 1e-9));
      // Defence: 100 / 10 * 4 = 40
      expect(grant.xpGrants[Skill.defence], closeTo(40, 1e-9));
      // No Attack or Strength XP
      expect(grant.xpGrants[Skill.attack], isNull);
      expect(grant.xpGrants[Skill.strength], isNull);
    });

    test('isEmpty returns false when XP is granted', () {
      final grant = CombatXpGrant.fromDamage(
        100,
        AttackStyle.stab,
        numberMultiplier: 10,
      );
      expect(grant.isEmpty, isFalse);
    });

    test('zero damage grants no XP', () {
      final grant = CombatXpGrant.fromDamage(
        0,
        AttackStyle.stab,
        numberMultiplier: 10,
      );
      expect(grant.xpGrants, isEmpty);
    });

    test('low damage grants fractional XP, not a minimum of 1', () {
      // Player.rewardXPAndPetsForDamage passes the fractional amount on.
      final grant = CombatXpGrant.fromDamage(
        1,
        AttackStyle.stab,
        numberMultiplier: 10,
      );
      expect(grant.xpGrants[Skill.hitpoints], closeTo(0.133, 1e-9));
      expect(grant.xpGrants[Skill.attack], closeTo(0.4, 1e-9));
    });

    test('matches live Melvor: 10 damage → 4 attack XP, 1 HP XP', () {
      // Verified against live Melvor Idle (level 1 attack, stab style).
      final grant = CombatXpGrant.fromDamage(
        10,
        AttackStyle.stab,
        numberMultiplier: 10,
      );
      expect(grant.xpGrants[Skill.attack], closeTo(4, 1e-9));
      expect(grant.xpGrants[Skill.hitpoints], closeTo(1.33, 1e-9));
    });
  });

  // Melvor: Player.rewardXPAndPetsForDamage passes each amount through
  // Skill.addXP, whose modifyXP applies Skill.getXPModifier.
  group('combat XP modifiers', () {
    test('skillXpModifierPercent adds nonCombatSkillXP outside combat', () {
      final modifiers = StubModifierProvider({
        'skillXP': 10,
        'nonCombatSkillXP': 5,
      });
      expect(skillXpModifierPercent(modifiers, Skill.attack), 10);
      expect(skillXpModifierPercent(modifiers, Skill.slayer), 10);
      expect(skillXpModifierPercent(modifiers, Skill.woodcutting), 15);
    });

    test('addModifiedSkillXp scales and keeps the fraction', () {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries))
        ..addModifiedSkillXp(
          Skill.hitpoints,
          13.3,
          StubModifierProvider({'skillXP': 50}),
        );
      // 13.3 * 1.5 = 19.95 (Skill.modifyXP, no rounding).
      expect(
        builder.state.skillState(Skill.hitpoints).xp,
        closeTo(19.95, 1e-9),
      );
    });

    test('skillXP raises the XP earned in a fight', () {
      double attackXp({required bool withBonus}) {
        final ring = Item.test(
          'XP Ring',
          gp: 0,
          modifiers: ModifierDataSet([
            if (withBonus)
              const ModifierData(
                name: 'skillXP',
                entries: [ModifierEntry(value: 100)],
              ),
          ]),
        );
        final state = GlobalState.test(
          testRegistries,
          equipment: Equipment(
            foodSlots: const [null, null, null],
            selectedFoodSlot: 0,
            gearSlots: {EquipmentSlot.ring: ring},
          ),
        ).startAction(testRegistries.combatAction('Plant'), random: Random(3));
        final builder = StateUpdateBuilder(state);
        consumeTicks(builder, 3000, random: Random(3));
        return builder.state.skillState(Skill.attack).xp;
      }

      final base = attackXp(withBonus: false);
      expect(base, greaterThan(0));
      expect(attackXp(withBonus: true), closeTo(2 * base, base * 0.1));
    });
  });

  group('melee accuracy', () {
    // Bronze Sword: stab 9, slash 2, block 1.
    int accuracyWith(AttackStyle style) {
      final sword = testItems.byName('Bronze Sword');
      final state = GlobalState.test(
        testRegistries,
        attackStyle: style,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {EquipmentSlot.weapon: sword},
        ),
      );
      return testCombatStats(state).accuracy;
    }

    // Player.getAccuracyValues uses only the bonus for the style in use:
    // (Attack 1 + 9) * (bonus + 64).
    test('stab uses the stab attack bonus', () {
      // Stab's +6 hidden Attack levels: (1 + 6 + 9) * (9 + 64).
      expect(accuracyWith(AttackStyle.stab), 16 * (9 + 64));
    });

    test('slash uses the slash attack bonus', () {
      expect(accuracyWith(AttackStyle.slash), 10 * (2 + 64));
    });

    test('block uses the block attack bonus', () {
      expect(accuracyWith(AttackStyle.block), 10 * (1 + 64));
    });
  });

  // Player.getAccuracyValues (player.js): the attack-interval bonuses,
  // slashAttackBonus and Stormsnap.
  group('accuracy bonus modifiers', () {
    Item ring(Map<String, num> modifiers) => Item.test(
      'Accuracy Ring',
      gp: 0,
      modifiers: ModifierDataSet([
        for (final entry in modifiers.entries)
          ModifierData(
            name: entry.key,
            entries: [ModifierEntry(value: entry.value)],
          ),
      ]),
    );

    PlayerCombatStats statsWith(
      String weaponName,
      AttackStyle style, {
      Map<String, num> modifiers = const {},
      ConditionContext context = ConditionContext.empty,
    }) {
      final state = GlobalState.test(
        testRegistries,
        attackStyle: style,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {
            EquipmentSlot.weapon: testItems.byName(weaponName),
            if (modifiers.isNotEmpty) EquipmentSlot.ring: ring(modifiers),
          },
        ),
      );
      return PlayerCombatStats.fromState(state, conditionContext: context);
    }

    test('melee accuracy per attack interval counts each 100ms', () {
      // Bronze Sword: stab 9.
      final stats = statsWith(
        'Bronze Sword',
        AttackStyle.stab,
        modifiers: {'flatMeleeAccuracyBonusPerAttackInterval': 1},
      );
      final steps = (stats.attackSpeed * 1000).round() ~/ 100;
      // Attack 1 plus Stab's 6 hidden levels.
      expect(stats.accuracy, 16 * (9 + steps + 64));
    });

    test('the interval bonus doubles for a two-handed weapon', () {
      // Bronze 2H Sword: stab -4, 3600ms.
      final stats = statsWith(
        'Bronze 2H Sword',
        AttackStyle.stab,
        modifiers: {'flatMeleeAccuracyBonusPerAttackInterval': 1},
      );
      expect(stats.accuracy, 16 * (-4 + 36 * 2 + 64));
    });

    test('slashAttackBonus scales the bonus with the Slash style only', () {
      const modifiers = {'slashAttackBonus': 100};
      // Bronze Sword: slash 2, doubled.
      expect(
        statsWith(
          'Bronze Sword',
          AttackStyle.slash,
          modifiers: modifiers,
        ).accuracy,
        10 * (4 + 64),
      );
      expect(
        statsWith(
          'Bronze Sword',
          AttackStyle.stab,
          modifiers: modifiers,
        ).accuracy,
        16 * (9 + 64),
      );
    });

    test("Stormsnap's accuracy grows with the target's Magic level", () {
      final outOfFight = statsWith('Stormsnap', AttackStyle.rapid).accuracy;
      final inFight = statsWith(
        'Stormsnap',
        AttackStyle.rapid,
        context: const ConditionContext(enemyMagicLevel: 100),
      ).accuracy;
      // floor(124 * (1 + 100 * 6 / 5500)) = 137 bonus; Ranged 1 is (1 + 9).
      expect(inFight - outOfFight, 10 * 137);
    });

    // Player.computeRangedMaxHit (player.js): in a fight, Stormsnap adds
    // floor(129 + (1 + targetMagic * 6 / 33)) ranged strength, and the
    // Slayer Crossbow +33% ranged strength on a slayer task or in a
    // slayer area. Max hit at Ranged 1 (effective level 10) is
    // floor(10 * (1.3 + 10/10 + bonus/80 + 10 * bonus/640)).
    test("Stormsnap's strength grows with the target's Magic level", () {
      expect(statsWith('Stormsnap', AttackStyle.rapid).maxHit, 23);
      // floor(129 + 1 + 600 / 33) = 148.
      final inFight = statsWith(
        'Stormsnap',
        AttackStyle.rapid,
        context: const ConditionContext(enemyMagicLevel: 100),
      );
      expect(inFight.maxHit, 64);
    });

    test('the Slayer Crossbow adds 33% strength on a slayer task', () {
      const fight = ConditionContext(enemyMagicLevel: 1);
      // Ranged strength 102.
      expect(
        statsWith(
          "Slayer's Crossbow",
          AttackStyle.rapid,
          context: fight,
        ).maxHit,
        51,
      );
      // floor(102 * 1.33) = 135.
      expect(
        statsWith(
          "Slayer's Crossbow",
          AttackStyle.rapid,
          context: const ConditionContext(
            enemyMagicLevel: 1,
            isFightingSlayerTask: true,
          ),
        ).maxHit,
        60,
      );
      final inSlayerArea = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.rapid,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {
            EquipmentSlot.weapon: testItems.byName("Slayer's Crossbow"),
          },
        ),
        activeActivity: const CombatActivity(
          context: SlayerAreaCombatContext(
            slayerAreaId: MelvorId('melvorF:Penumbra'),
            monsterId: MelvorId('melvorF:Mummy'),
          ),
          progress: CombatProgressState(
            monsterHp: 10,
            playerAttackTicksRemaining: 10,
            monsterAttackTicksRemaining: 10,
          ),
          progressTicks: 0,
          totalTicks: 10,
        ),
      );
      expect(
        PlayerCombatStats.fromState(
          inSlayerArea,
          conditionContext: fight,
        ).maxHit,
        60,
      );
    });
    // Character.modifyEvasion.
    test('globalEvasionHPScaling scales evasion by current HP', () {
      PlayerCombatStats stats({required int lostHp, num scaling = 0}) {
        final state = GlobalState.test(
          testRegistries,
          skillStates: const {
            Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
          },
          health: HealthState(lostHp: lostHp),
          equipment: Equipment(
            foodSlots: const [null, null, null],
            selectedFoodSlot: 0,
            gearSlots: {
              if (scaling != 0)
                EquipmentSlot.ring: ring({'globalEvasionHPScaling': scaling}),
            },
          ),
        );
        return PlayerCombatStats.fromState(
          state,
          conditionContext: ConditionContext.empty,
        );
      }

      final base = stats(lostHp: 0);
      // 990 max HP: full HP is 1.75x, half HP (495 lost) is 0.875x.
      final full = stats(lostHp: 0, scaling: 1.75);
      final half = stats(lostHp: 495, scaling: 1.75);
      expect(full.meleeEvasion, (base.meleeEvasion * 1.75).floor());
      expect(full.magicEvasion, (base.magicEvasion * 1.75).floor());
      expect(half.rangedEvasion, (base.rangedEvasion * 0.875).floor());
      expect(stats(lostHp: 495).meleeEvasion, base.meleeEvasion);
    });

    // Character/Player.getMinHitFromMaxHitPercent.
    test('min hit counts the attack type and its slayer-task variant', () {
      const mods = {
        'meleeMinHitBasedOnMaxHit': 10,
        'meleeMinHitBasedOnMaxHitSlayerTask': 10,
        'rangedMinHitBasedOnMaxHit': 50,
      };
      final off = statsWith('Bronze Sword', AttackStyle.stab, modifiers: mods);
      final on = statsWith(
        'Bronze Sword',
        AttackStyle.stab,
        modifiers: mods,
        context: const ConditionContext(isFightingSlayerTask: true),
      );
      expect(off.minHit, 1 + (off.maxHit * 10 / 100).floor());
      expect(on.minHit, 1 + (on.maxHit * 20 / 100).floor());
    });

    // Player.getMeleeDefenceBonus / getRangedDefenceBonus.
    test('defence bonus per point of resistance', () {
      final base = statsWith(
        'Bronze Sword',
        AttackStyle.stab,
        modifiers: {'flatResistance': 10},
      );
      final boosted = statsWith(
        'Bronze Sword',
        AttackStyle.stab,
        modifiers: {
          'flatResistance': 10,
          'flatMeleeDefenceBonusBasedOnResistance': 1,
          'flatRangedDefenceBonusBasedOnResistance': 2,
        },
      );
      // Evasion is (level + 9) * (bonus + 64): 10 and 20 more bonus.
      expect(boosted.meleeEvasion - base.meleeEvasion, 10 * 10);
      expect(boosted.rangedEvasion - base.rangedEvasion, 10 * 20);
      expect(boosted.magicEvasion, base.magicEvasion);
    });
  });

  group('AttackStyle', () {
    test('can be serialized and deserialized', () {
      for (final style in AttackStyle.values) {
        final json = style.toJson();
        final restored = AttackStyle.fromJson(json);
        expect(restored, equals(style));
      }
    });

    test('GlobalState stores and retrieves attackStyle', () {
      final state = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.slash,
      );

      expect(state.attackStyle, equals(AttackStyle.slash));

      final updated = state.setAttackStyle(AttackStyle.block);
      expect(updated.attackStyle, equals(AttackStyle.block));
    });

    test('attackStyle persists through JSON serialization', () {
      final state = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.block,
      );

      final json = state.toJson();
      final restored = GlobalState.fromJson(testRegistries, json);

      expect(restored.attackStyle, equals(AttackStyle.block));
    });

    test('attackStyle defaults to stab when not in JSON', () {
      final state = GlobalState.test(testRegistries);
      final json = state.toJson()
        // Remove attackStyle from JSON to simulate old save data
        ..remove('attackStyle');

      final restored = GlobalState.fromJson(testRegistries, json);
      expect(restored.attackStyle, equals(AttackStyle.stab));
    });

    test('combatType returns correct type for each style', () {
      // Melee styles
      expect(AttackStyle.stab.combatType, equals(CombatType.melee));
      expect(AttackStyle.slash.combatType, equals(CombatType.melee));
      expect(AttackStyle.block.combatType, equals(CombatType.melee));

      // Ranged styles
      expect(AttackStyle.accurate.combatType, equals(CombatType.ranged));
      expect(AttackStyle.rapid.combatType, equals(CombatType.ranged));
      expect(AttackStyle.longRange.combatType, equals(CombatType.ranged));
    });
  });

  group('Ranged Combat XP', () {
    test('accurate style grants Ranged XP and Hitpoints XP', () {
      final grant = CombatXpGrant.fromDamage(
        100,
        AttackStyle.accurate,
        numberMultiplier: 10,
      );

      // Hitpoints: 100 / 10 * 1.33 = 13.3
      expect(grant.xpGrants[Skill.hitpoints], closeTo(13.3, 1e-9));
      // Ranged: 100 / 10 * 4 = 40
      expect(grant.xpGrants[Skill.ranged], closeTo(40, 1e-9));
      // No melee XP
      expect(grant.xpGrants[Skill.attack], isNull);
      expect(grant.xpGrants[Skill.strength], isNull);
      expect(grant.xpGrants[Skill.defence], isNull);
    });

    test('rapid style grants Ranged XP and Hitpoints XP', () {
      final grant = CombatXpGrant.fromDamage(
        100,
        AttackStyle.rapid,
        numberMultiplier: 10,
      );

      expect(grant.xpGrants[Skill.hitpoints], closeTo(13.3, 1e-9));
      expect(grant.xpGrants[Skill.ranged], closeTo(40, 1e-9));
    });

    test('longRange style splits XP between Ranged and Defence', () {
      final grant = CombatXpGrant.fromDamage(
        100,
        AttackStyle.longRange,
        numberMultiplier: 10,
      );

      // Hitpoints: 100 / 10 * 1.33 = 13.3
      expect(grant.xpGrants[Skill.hitpoints], closeTo(13.3, 1e-9));
      // Each skill: 100 / 10 * 2 = 20
      expect(grant.xpGrants[Skill.ranged], closeTo(20, 1e-9));
      expect(grant.xpGrants[Skill.defence], closeTo(20, 1e-9));
      // No attack/strength XP
      expect(grant.xpGrants[Skill.attack], isNull);
      expect(grant.xpGrants[Skill.strength], isNull);
    });
  });

  group('Ranged PlayerCombatStats', () {
    test('ranged style uses Ranged level for max hit', () {
      final lowRanged = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.accurate,
        equipment: armedFor(AttackStyle.accurate),
        skillStates: const {
          Skill.ranged: SkillState(xp: 0, masteryPoolXp: 0), // Level 1
        },
      );

      final highRanged = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.accurate,
        equipment: armedFor(AttackStyle.accurate),
        skillStates: const {
          Skill.ranged: SkillState(xp: 13034431, masteryPoolXp: 0), // Level 99
        },
      );

      final lowStats = testCombatStats(lowRanged);
      final highStats = testCombatStats(highRanged);

      expect(highStats.maxHit, greaterThan(lowStats.maxHit));
    });

    test('ranged style uses Ranged level for accuracy', () {
      final lowRanged = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.accurate,
        equipment: armedFor(AttackStyle.accurate),
        skillStates: const {
          Skill.ranged: SkillState(xp: 0, masteryPoolXp: 0), // Level 1
        },
      );

      final highRanged = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.accurate,
        equipment: armedFor(AttackStyle.accurate),
        skillStates: const {
          Skill.ranged: SkillState(xp: 13034431, masteryPoolXp: 0), // Level 99
        },
      );

      final lowStats = testCombatStats(lowRanged);
      final highStats = testCombatStats(highRanged);

      expect(highStats.accuracy, greaterThan(lowStats.accuracy));
    });

    test('rapid style has faster attack speed', () {
      final accurateState = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.accurate,
        equipment: armedFor(AttackStyle.accurate),
      );
      final rapidState = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.rapid,
        equipment: armedFor(AttackStyle.rapid),
      );

      final accurateStats = testCombatStats(accurateState);
      final rapidStats = testCombatStats(rapidState);

      // Rapid's style data: flatAttackInterval -400 (not a 20% cut).
      expect(
        rapidStats.attackSpeed,
        closeTo(accurateStats.attackSpeed - 0.4, 0.001),
      );
    });

    test('accurate style gives +6 hidden ranged levels', () {
      // Both have same ranged level, but accurate should have better stats
      // due to its hidden levels
      final rapidState = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.rapid,
        equipment: armedFor(AttackStyle.rapid),
        skillStates: const {
          Skill.ranged: SkillState(xp: 1154, masteryPoolXp: 0), // Level 10
        },
      );
      final accurateState = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.accurate,
        equipment: armedFor(AttackStyle.accurate),
        skillStates: const {
          Skill.ranged: SkillState(xp: 1154, masteryPoolXp: 0), // Level 10
        },
      );

      final rapidStats = testCombatStats(rapidState);
      final accurateStats = testCombatStats(accurateState);

      // Accurate should have higher accuracy and max hit from Ranged 16.
      expect(accurateStats.accuracy, greaterThan(rapidStats.accuracy));
      expect(accurateStats.maxHit, greaterThan(rapidStats.maxHit));
    });

    // Melvor: Player.computeLevels adds getHiddenSkillLevels, which counts
    // each style's flatHiddenSkillLevel (attackStyles data).
    group('attack style hidden levels', () {
      PlayerCombatStats statsFor(AttackStyle style) => testCombatStats(
        GlobalState.test(
          testRegistries,
          attackStyle: style,
          equipment: armedFor(style),
        ),
      );
      // All levels 1, no gear: accuracy and evasion are (level + 9) * 64.
      int rating(int level) => (level + 9) * 64;

      test('Stab adds 6 Attack levels to accuracy', () {
        expect(statsFor(AttackStyle.stab).accuracy, rating(7));
        expect(statsFor(AttackStyle.slash).accuracy, rating(1));
      });

      test('Slash adds 6 Strength levels to max hit', () {
        expect(
          statsFor(AttackStyle.slash).maxHit,
          greaterThan(statsFor(AttackStyle.stab).maxHit),
        );
      });

      test('Block, Long Range and Defensive add Defence for evasion', () {
        expect(statsFor(AttackStyle.block).meleeEvasion, rating(7));
        expect(statsFor(AttackStyle.longRange).meleeEvasion, rating(4));
        expect(statsFor(AttackStyle.defensive).meleeEvasion, rating(4));
        expect(statsFor(AttackStyle.stab).meleeEvasion, rating(1));
      });

      test('Long Range adds 3 Ranged levels, Accurate 6', () {
        expect(statsFor(AttackStyle.longRange).accuracy, rating(4));
        expect(statsFor(AttackStyle.accurate).accuracy, rating(7));
        expect(statsFor(AttackStyle.rapid).accuracy, rating(1));
      });
    });
  });

  group('Magic Combat XP', () {
    test('standard style grants Magic XP and Hitpoints XP', () {
      final grant = CombatXpGrant.fromDamage(
        100,
        AttackStyle.standard,
        numberMultiplier: 10,
      );

      // Hitpoints: 100 / 10 * 1.33 = 13.3
      expect(grant.xpGrants[Skill.hitpoints], closeTo(13.3, 1e-9));
      // Magic: 100 / 10 * 4 = 40
      expect(grant.xpGrants[Skill.magic], closeTo(40, 1e-9));
      // No melee or ranged XP
      expect(grant.xpGrants[Skill.attack], isNull);
      expect(grant.xpGrants[Skill.strength], isNull);
      expect(grant.xpGrants[Skill.defence], isNull);
      expect(grant.xpGrants[Skill.ranged], isNull);
    });

    test('defensive style splits XP between Magic and Defence', () {
      final grant = CombatXpGrant.fromDamage(
        100,
        AttackStyle.defensive,
        numberMultiplier: 10,
      );

      // Hitpoints: 100 / 10 * 1.33 = 13.3
      expect(grant.xpGrants[Skill.hitpoints], closeTo(13.3, 1e-9));
      // Each skill: 100 / 10 * 2 = 20
      expect(grant.xpGrants[Skill.magic], closeTo(20, 1e-9));
      expect(grant.xpGrants[Skill.defence], closeTo(20, 1e-9));
      // No attack/strength/ranged XP
      expect(grant.xpGrants[Skill.attack], isNull);
      expect(grant.xpGrants[Skill.strength], isNull);
      expect(grant.xpGrants[Skill.ranged], isNull);
    });
  });

  group('Magic PlayerCombatStats', () {
    test('magic style uses Magic level for max hit', () {
      final lowMagic = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.standard,
        equipment: armedFor(AttackStyle.standard),
        skillStates: const {
          Skill.magic: SkillState(xp: 0, masteryPoolXp: 0), // Level 1
        },
      );

      final highMagic = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.standard,
        equipment: armedFor(AttackStyle.standard),
        skillStates: const {
          Skill.magic: SkillState(xp: 13034431, masteryPoolXp: 0), // Level 99
        },
      );

      final lowStats = testCombatStats(lowMagic);
      final highStats = testCombatStats(highMagic);

      expect(highStats.maxHit, greaterThan(lowStats.maxHit));
    });

    test('magic style uses Magic level for accuracy', () {
      final lowMagic = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.standard,
        equipment: armedFor(AttackStyle.standard),
        skillStates: const {
          Skill.magic: SkillState(xp: 0, masteryPoolXp: 0), // Level 1
        },
      );

      final highMagic = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.standard,
        equipment: armedFor(AttackStyle.standard),
        skillStates: const {
          Skill.magic: SkillState(xp: 13034431, masteryPoolXp: 0), // Level 99
        },
      );

      final lowStats = testCombatStats(lowMagic);
      final highStats = testCombatStats(highMagic);

      expect(highStats.accuracy, greaterThan(lowStats.accuracy));
    });

    test('magic evasion uses Magic level (70%) and Defence level (30%)', () {
      // Player with high magic but low defence
      final highMagicLowDefence = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.magic: SkillState(xp: 13034431, masteryPoolXp: 0), // Level 99
          Skill.defence: SkillState(xp: 0, masteryPoolXp: 0), // Level 1
        },
      );

      // Player with low magic but high defence
      final lowMagicHighDefence = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.magic: SkillState(xp: 0, masteryPoolXp: 0), // Level 1
          Skill.defence: SkillState(xp: 13034431, masteryPoolXp: 0), // Level 99
        },
      );

      // Player with both high
      final highBoth = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.magic: SkillState(xp: 13034431, masteryPoolXp: 0), // Level 99
          Skill.defence: SkillState(xp: 13034431, masteryPoolXp: 0), // Level 99
        },
      );

      final statsHighMagic = testCombatStats(highMagicLowDefence);
      final statsHighDefence = testCombatStats(lowMagicHighDefence);
      final statsBoth = testCombatStats(highBoth);

      // Since magic is 70% weighted, high magic should give better magic
      // evasion than high defence alone
      expect(
        statsHighMagic.magicEvasion,
        greaterThan(statsHighDefence.magicEvasion),
      );
      // Both high should be best
      expect(statsBoth.magicEvasion, greaterThan(statsHighMagic.magicEvasion));
    });
  });

  group('Magic AttackStyle', () {
    test('combatType returns magic for magic styles', () {
      expect(AttackStyle.standard.combatType, equals(CombatType.magic));
      expect(AttackStyle.defensive.combatType, equals(CombatType.magic));
    });

    test('magic styles can be serialized and deserialized', () {
      for (final style in [AttackStyle.standard, AttackStyle.defensive]) {
        final json = style.toJson();
        final restored = AttackStyle.fromJson(json);
        expect(restored, equals(style));
      }
    });
  });

  group('Min Hit Modifiers', () {
    test('flatMinHit increases minHit for all styles', () {
      // flatMinHit is in displayed hit points: 2 adds 20
      // (Character.modifyMinHit: numberMultiplier * flatMinHit).
      const itemWithFlatMinHit = Item(
        id: MelvorId('test:flatMinHitItem'),
        name: 'Test Flat Min Hit',
        itemType: 'Equipment',
        sellsFor: 1000,
        validSlots: [EquipmentSlot.ring],
        modifiers: ModifierDataSet([
          // Value of 20 means +20 min hit (already scaled)
          ModifierData(name: 'flatMinHit', entries: [ModifierEntry(value: 2)]),
        ]),
      );

      const equipment = Equipment(
        foodSlots: [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.ring: itemWithFlatMinHit},
      );
      final stateWithItem = GlobalState.test(
        testRegistries,
        equipment: equipment,
      );
      final stateWithout = GlobalState.test(testRegistries);

      final statsWithItem = testCombatStats(stateWithItem);
      final statsWithout = testCombatStats(stateWithout);

      // flatMinHit=2 means +20 min hit
      expect(statsWithItem.minHit, equals(statsWithout.minHit + 20));
    });

    test('flatMagicMinHit increases minHit for magic style only', () {
      // flatMagicMinHit is in displayed hit points: 1.5 adds 15.
      const itemWithFlatMagicMinHit = Item(
        id: MelvorId('test:flatMagicMinHitItem'),
        name: 'Test Flat Magic Min Hit',
        itemType: 'Equipment',
        sellsFor: 1000,
        validSlots: [EquipmentSlot.ring],
        modifiers: ModifierDataSet([
          // 1.5 displayed hit points, +15 min hit for magic
          ModifierData(
            name: 'flatMagicMinHit',
            entries: [ModifierEntry(value: 1.5)],
          ),
        ]),
      );

      const equipment = Equipment(
        foodSlots: [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.ring: itemWithFlatMagicMinHit},
      );

      // Magic style should benefit from flatMagicMinHit
      final magicStateWithItem = GlobalState.test(
        testRegistries,
        equipment: armedFor(AttackStyle.standard, equipment),
        attackStyle: AttackStyle.standard,
      );
      final magicStateWithout = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.standard,
        equipment: armedFor(AttackStyle.standard),
      );

      final magicStatsWithItem = testCombatStats(magicStateWithItem);
      final magicStatsWithout = testCombatStats(magicStateWithout);

      // flatMagicMinHit=1.5 means +15 min hit for magic
      expect(magicStatsWithItem.minHit, equals(magicStatsWithout.minHit + 15));

      // Melee style should NOT benefit from flatMagicMinHit
      final meleeStateWithItem = GlobalState.test(
        testRegistries,
        equipment: equipment,
      );
      final meleeStateWithout = GlobalState.test(testRegistries);

      final meleeStatsWithItem = testCombatStats(meleeStateWithItem);
      final meleeStatsWithout = testCombatStats(meleeStateWithout);

      // Melee should have same minHit with or without the magic-specific
      // modifier
      expect(meleeStatsWithItem.minHit, equals(meleeStatsWithout.minHit));
    });

    test('minHitBasedOnMaxHit adds percentage of maxHit to minHit', () {
      const itemWithMinHitPercent = Item(
        id: MelvorId('test:minHitBasedOnMaxHitItem'),
        name: 'Test Min Hit Based On Max',
        itemType: 'Equipment',
        sellsFor: 1000,
        validSlots: [EquipmentSlot.ring],
        modifiers: ModifierDataSet([
          ModifierData(
            name: 'minHitBasedOnMaxHit',
            entries: [ModifierEntry(value: 10)],
          ),
        ]),
      );

      const equipment = Equipment(
        foodSlots: [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.ring: itemWithMinHitPercent},
      );
      final stateWithItem = GlobalState.test(
        testRegistries,
        equipment: equipment,
      );
      final stateWithout = GlobalState.test(testRegistries);

      final statsWithItem = testCombatStats(stateWithItem);
      final statsWithout = testCombatStats(stateWithout);

      // minHitBasedOnMaxHit=10 means +10% of maxHit added to minHit
      // minHit should be base + 10% of maxHit
      final expectedMinHit = 1 + (statsWithItem.maxHit * 10 / 100).floor();
      expect(statsWithItem.minHit, equals(expectedMinHit));
      // Without the modifier, minHit should just be base (1)
      expect(statsWithout.minHit, equals(1));
    });

    test('magicMinHitBasedOnMaxHit adds percentage only for magic style', () {
      const itemWithMagicMinHitPercent = Item(
        id: MelvorId('test:magicMinHitBasedOnMaxHitItem'),
        name: 'Test Magic Min Hit Based On Max',
        itemType: 'Equipment',
        sellsFor: 1000,
        validSlots: [EquipmentSlot.ring],
        modifiers: ModifierDataSet([
          ModifierData(
            name: 'magicMinHitBasedOnMaxHit',
            entries: [ModifierEntry(value: 15)],
          ),
        ]),
      );

      const equipment = Equipment(
        foodSlots: [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.ring: itemWithMagicMinHitPercent},
      );

      // Magic style should benefit
      final magicStateWithItem = GlobalState.test(
        testRegistries,
        equipment: armedFor(AttackStyle.standard, equipment),
        attackStyle: AttackStyle.standard,
      );

      final magicStats = testCombatStats(magicStateWithItem);

      // minHit should be base + 15% of maxHit
      final expectedMagicMinHit = 1 + (magicStats.maxHit * 15 / 100).floor();
      expect(magicStats.minHit, equals(expectedMagicMinHit));

      // Melee style should NOT benefit
      final meleeStateWithItem = GlobalState.test(
        testRegistries,
        equipment: equipment,
      );

      final meleeStats = testCombatStats(meleeStateWithItem);

      // minHit should just be base (1) for melee
      expect(meleeStats.minHit, equals(1));
    });

    test('minHit modifiers stack correctly', () {
      // Item with multiple min hit modifiers.
      // flatMinHit and flatMagicMinHit are in displayed hit points.
      const itemWithMultipleMinHitMods = Item(
        id: MelvorId('test:multiMinHitItem'),
        name: 'Test Multi Min Hit',
        itemType: 'Equipment',
        sellsFor: 1000,
        validSlots: [EquipmentSlot.ring],
        modifiers: ModifierDataSet([
          // +10
          ModifierData(name: 'flatMinHit', entries: [ModifierEntry(value: 1)]),
          // +5 for magic
          ModifierData(
            name: 'flatMagicMinHit',
            entries: [ModifierEntry(value: 0.5)],
          ),
          // +5% of maxHit
          ModifierData(
            name: 'minHitBasedOnMaxHit',
            entries: [ModifierEntry(value: 5)],
          ),
          // +5% of maxHit for magic
          ModifierData(
            name: 'magicMinHitBasedOnMaxHit',
            entries: [ModifierEntry(value: 5)],
          ),
        ]),
      );

      const equipment = Equipment(
        foodSlots: [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.ring: itemWithMultipleMinHitMods},
      );

      // Magic style: gets all modifiers
      final magicState = GlobalState.test(
        testRegistries,
        equipment: armedFor(AttackStyle.standard, equipment),
        attackStyle: AttackStyle.standard,
      );
      final magicStats = testCombatStats(magicState);

      // Expected: 1 + 10 (flatMinHit) + 5 (flatMagicMinHit) + 10% of maxHit
      // (5% minHitBasedOnMaxHit + 5% magicMinHitBasedOnMaxHit = 10%)
      final expectedMagicMinHit =
          1 + 10 + 5 + (magicStats.maxHit * 10 / 100).floor();
      expect(magicStats.minHit, equals(expectedMagicMinHit));

      // Melee style: only gets generic modifiers
      final meleeState = GlobalState.test(testRegistries, equipment: equipment);
      final meleeStats = testCombatStats(meleeState);

      // Expected: 1 + 10 (flatMinHit) + 5% of maxHit (only generic)
      final expectedMeleeMinHit =
          1 + 10 + (meleeStats.maxHit * 5 / 100).floor();
      expect(meleeStats.minHit, equals(expectedMeleeMinHit));
    });

    test('minHit is clamped to maxHit', () {
      // Item with very high minHit modifiers that would exceed maxHit
      const itemWithHighMinHit = Item(
        id: MelvorId('test:highMinHitItem'),
        name: 'Test High Min Hit',
        itemType: 'Equipment',
        sellsFor: 1000,
        validSlots: [EquipmentSlot.ring],
        modifiers: ModifierDataSet([
          // 200% of maxHit!
          ModifierData(
            name: 'minHitBasedOnMaxHit',
            entries: [ModifierEntry(value: 200)],
          ),
        ]),
      );

      const equipment = Equipment(
        foodSlots: [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.ring: itemWithHighMinHit},
      );

      final state = GlobalState.test(testRegistries, equipment: equipment);
      final stats = testCombatStats(state);

      // minHit should be clamped to maxHit
      expect(stats.minHit, equals(stats.maxHit));
    });
  });

  group('CombatTriangle', () {
    group('getModifiers', () {
      test('returns neutral modifiers for same combat type', () {
        // Melee vs Melee
        var mods = CombatTriangle.getModifiers(
          CombatType.melee,
          AttackType.melee,
        );
        expect(mods.damageModifier, equals(1.0));
        expect(mods.damageReductionModifier, equals(1.0));

        // Ranged vs Ranged
        mods = CombatTriangle.getModifiers(
          CombatType.ranged,
          AttackType.ranged,
        );
        expect(mods.damageModifier, equals(1.0));
        expect(mods.damageReductionModifier, equals(1.0));

        // Magic vs Magic
        mods = CombatTriangle.getModifiers(CombatType.magic, AttackType.magic);
        expect(mods.damageModifier, equals(1.0));
        expect(mods.damageReductionModifier, equals(1.0));
      });

      test('melee beats ranged (player advantage)', () {
        final mods = CombatTriangle.getModifiers(
          CombatType.melee,
          AttackType.ranged,
        );
        // Player deals 10% more damage
        expect(mods.damageModifier, equals(1.10));
        // Player's damage reduction is 25% more effective
        expect(mods.damageReductionModifier, equals(1.25));
      });

      test('ranged beats magic (player advantage)', () {
        final mods = CombatTriangle.getModifiers(
          CombatType.ranged,
          AttackType.magic,
        );
        expect(mods.damageModifier, equals(1.10));
        expect(mods.damageReductionModifier, equals(1.25));
      });

      test('magic beats melee (player advantage)', () {
        final mods = CombatTriangle.getModifiers(
          CombatType.magic,
          AttackType.melee,
        );
        expect(mods.damageModifier, equals(1.10));
        expect(mods.damageReductionModifier, equals(1.25));
      });

      test('melee vs magic (player disadvantage)', () {
        final mods = CombatTriangle.getModifiers(
          CombatType.melee,
          AttackType.magic,
        );
        // Player deals 15% less damage
        expect(mods.damageModifier, equals(0.85));
        // Player's damage reduction is 25% less effective
        expect(mods.damageReductionModifier, equals(0.75));
      });

      test('ranged vs melee (player disadvantage)', () {
        final mods = CombatTriangle.getModifiers(
          CombatType.ranged,
          AttackType.melee,
        );
        expect(mods.damageModifier, equals(0.85));
        // Ranged vs Melee has less severe DR penalty (0.95)
        expect(mods.damageReductionModifier, equals(0.95));
      });

      test('magic vs ranged (player disadvantage)', () {
        final mods = CombatTriangle.getModifiers(
          CombatType.magic,
          AttackType.ranged,
        );
        expect(mods.damageModifier, equals(0.85));
        expect(mods.damageReductionModifier, equals(0.85));
      });

      test('random attack type converts to melee for triangle', () {
        // Random attack type converts to melee in AttackType.combatType
        final mods = CombatTriangle.getModifiers(
          CombatType.magic,
          AttackType.random,
        );
        // Magic vs Melee (random -> melee) = advantage
        expect(mods.damageModifier, equals(1.10));
        expect(mods.damageReductionModifier, equals(1.25));
      });
    });

    group('applyDamageModifier', () {
      test('applies neutral modifier correctly', () {
        final damage = CombatTriangle.applyDamageModifier(
          100,
          CombatTriangleModifiers.neutral,
        );
        expect(damage, equals(100));
      });

      test('applies advantage damage modifier (1.10x)', () {
        const advantageMods = CombatTriangleModifiers(
          damageModifier: 1.10,
          damageReductionModifier: 1.25,
        );
        final damage = CombatTriangle.applyDamageModifier(100, advantageMods);
        expect(damage, equals(110));
      });

      test('applies disadvantage damage modifier (0.85x)', () {
        const disadvantageMods = CombatTriangleModifiers(
          damageModifier: 0.85,
          damageReductionModifier: 0.75,
        );
        final damage = CombatTriangle.applyDamageModifier(
          100,
          disadvantageMods,
        );
        expect(damage, equals(85));
      });

      test('rounds correctly for non-integer results', () {
        const mods = CombatTriangleModifiers(
          damageModifier: 1.10,
          damageReductionModifier: 1,
        );
        // 77 * 1.10 = 84.7, should round to 85
        expect(CombatTriangle.applyDamageModifier(77, mods), equals(85));
        // 73 * 1.10 = 80.3, should round to 80
        expect(CombatTriangle.applyDamageModifier(73, mods), equals(80));
      });
    });

    group('applyDamageReduction', () {
      test('applies damage reduction with neutral modifier', () {
        // 100 damage, 20% DR, neutral modifier
        // Result = 100 * (1 - 0.20 * 1.0) = 100 * 0.80 = 80
        final result = CombatTriangle.applyDamageReduction(
          100,
          0.20,
          CombatTriangleModifiers.neutral,
        );
        expect(result, equals(80));
      });

      test('advantage makes damage reduction more effective', () {
        const advantageMods = CombatTriangleModifiers(
          damageModifier: 1.10,
          damageReductionModifier: 1.25,
        );
        // 100 damage, 20% DR, advantage modifier
        // Effective DR = 0.20 * 1.25 = 0.25
        // Result = 100 * (1 - 0.25) = 75
        final result = CombatTriangle.applyDamageReduction(
          100,
          0.20,
          advantageMods,
        );
        expect(result, equals(75));
      });

      test('disadvantage makes damage reduction less effective', () {
        const disadvantageMods = CombatTriangleModifiers(
          damageModifier: 0.85,
          damageReductionModifier: 0.75,
        );
        // 100 damage, 20% DR, disadvantage modifier
        // Effective DR = 0.20 * 0.75 = 0.15
        // Result = 100 * (1 - 0.15) = 85
        final result = CombatTriangle.applyDamageReduction(
          100,
          0.20,
          disadvantageMods,
        );
        expect(result, equals(85));
      });

      test('caps effective damage reduction at 95%', () {
        const advantageMods = CombatTriangleModifiers(
          damageModifier: 1.10,
          damageReductionModifier: 1.25,
        );
        // 100 damage, 90% DR, advantage modifier
        // Without cap: effective DR = 0.90 * 1.25 = 1.125 (>100%!)
        // With cap: effective DR = 0.95
        // Result = 100 * (1 - 0.95) = 5
        final result = CombatTriangle.applyDamageReduction(
          100,
          0.90,
          advantageMods,
        );
        expect(result, equals(5));
      });

      test('does not go below 0% damage reduction', () {
        const badMods = CombatTriangleModifiers(
          damageModifier: 0.85,
          damageReductionModifier: -1, // Hypothetical negative modifier
        );
        // Should clamp to 0% DR, meaning full damage taken
        final result = CombatTriangle.applyDamageReduction(100, 0.20, badMods);
        expect(result, equals(100));
      });
    });

    group('integration with AttackStyle', () {
      test('melee style against ranged monster has advantage', () {
        final mods = CombatTriangle.getModifiers(
          AttackStyle.stab.combatType, // Melee
          AttackType.ranged,
        );
        expect(mods.damageModifier, greaterThan(1.0));
        expect(mods.damageReductionModifier, greaterThan(1.0));
      });

      test('ranged style against melee monster has disadvantage', () {
        final mods = CombatTriangle.getModifiers(
          AttackStyle.accurate.combatType, // Ranged
          AttackType.melee,
        );
        expect(mods.damageModifier, lessThan(1.0));
        expect(mods.damageReductionModifier, lessThan(1.0));
      });

      test('magic style against melee monster has advantage', () {
        final mods = CombatTriangle.getModifiers(
          AttackStyle.standard.combatType, // Magic
          AttackType.melee,
        );
        expect(mods.damageModifier, greaterThan(1.0));
        expect(mods.damageReductionModifier, greaterThan(1.0));
      });
    });
  });

  group('buildCombatConditionContext', () {
    test('populates player and enemy fields', () {
      final monster = testRegistries.combatAction('Plant');
      final state = GlobalState.test(
        testRegistries,
      ).startAction(monster, random: Random(42));

      final context = state.buildCombatConditionContext(
        enemyAction: monster,
        enemyCurrentHp: monster.maxHp(10),
      );

      expect(context.playerAttackType, state.attackStyle.combatType);
      expect(context.enemyAttackType, monster.attackType.combatType);
      expect(context.playerHpPercent, 100);
      expect(context.enemyHpPercent, 100);
      expect(context.isFightingSlayerTask, false);
    });

    test('enemy HP percentage reflects partial HP', () {
      final monster = testRegistries.combatAction('Plant');
      final state = GlobalState.test(testRegistries);

      final context = state.buildCombatConditionContext(
        enemyAction: monster,
        enemyCurrentHp: monster.maxHp(10) ~/ 2,
      );

      expect(context.enemyHpPercent, closeTo(50, 1));
    });

    test('isFightingSlayerTask true when fighting slayer task monster', () {
      final monster = testRegistries.combatAction('Plant');
      final state = GlobalState.test(
        testRegistries,
        slayerTask: SlayerTask(
          categoryId: const MelvorId('melvorD:Easy'),
          monsterId: monster.id.localId,
          killsRequired: 10,
          killsCompleted: 0,
        ),
        activeActivity: CombatActivity(
          context: MonsterCombatContext(monsterId: monster.id.localId),
          progress: CombatProgressState(
            monsterHp: monster.maxHp(10),
            playerAttackTicksRemaining: 24,
            monsterAttackTicksRemaining: 24,
          ),
          progressTicks: 0,
          totalTicks: 24,
        ),
      );

      final context = state.buildCombatConditionContext(
        enemyAction: monster,
        enemyCurrentHp: monster.maxHp(10),
      );

      expect(context.isFightingSlayerTask, true);
    });

    test('PlayerCombatStats.fromState accepts conditionContext', () {
      final state = GlobalState.test(testRegistries);
      // Should not throw with either empty or populated context.
      final statsEmpty = testCombatStats(state);
      final statsWithContext = PlayerCombatStats.fromState(
        state,
        conditionContext: const ConditionContext(
          playerAttackType: CombatType.melee,
          enemyAttackType: CombatType.melee,
          playerHpPercent: 100,
          enemyHpPercent: 50,
        ),
      );
      // Without conditional modifier items, stats should be the same.
      expect(statsWithContext.maxHit, statsEmpty.maxHit);
    });
  });

  group('damageReductionAgainst', () {
    test('returns base DR when no type-specific resistance', () {
      const stats = PlayerCombatStats(
        minHit: 1,
        maxHit: 10,
        damageReduction: 0.20,
        attackSpeed: 3.0,
        accuracy: 100,
        meleeEvasion: 100,
        rangedEvasion: 100,
        magicEvasion: 100,
        flatResistanceAgainstMelee: 0,
        flatResistanceAgainstRanged: 0,
        flatResistanceAgainstMagic: 0,
        flatResistanceAgainstSlayerTasks: 0,
        isFightingSlayerTask: false,
      );

      expect(stats.damageReductionAgainst(AttackType.melee), 0.20);
      expect(stats.damageReductionAgainst(AttackType.ranged), 0.20);
      expect(stats.damageReductionAgainst(AttackType.magic), 0.20);
    });

    test('adds melee-specific resistance against melee attacks', () {
      const stats = PlayerCombatStats(
        minHit: 1,
        maxHit: 10,
        damageReduction: 0.20,
        attackSpeed: 3.0,
        accuracy: 100,
        meleeEvasion: 100,
        rangedEvasion: 100,
        magicEvasion: 100,
        flatResistanceAgainstMelee: 10, // +10% DR vs melee
        flatResistanceAgainstRanged: 0,
        flatResistanceAgainstMagic: 0,
        flatResistanceAgainstSlayerTasks: 0,
        isFightingSlayerTask: false,
      );

      expect(
        stats.damageReductionAgainst(AttackType.melee),
        closeTo(0.30, 0.001),
      );
      // Other types unaffected
      expect(stats.damageReductionAgainst(AttackType.ranged), 0.20);
      expect(stats.damageReductionAgainst(AttackType.magic), 0.20);
    });

    test('adds ranged-specific resistance against ranged attacks', () {
      const stats = PlayerCombatStats(
        minHit: 1,
        maxHit: 10,
        damageReduction: 0.10,
        attackSpeed: 3.0,
        accuracy: 100,
        meleeEvasion: 100,
        rangedEvasion: 100,
        magicEvasion: 100,
        flatResistanceAgainstMelee: 0,
        flatResistanceAgainstRanged: 15,
        flatResistanceAgainstMagic: 0,
        flatResistanceAgainstSlayerTasks: 0,
        isFightingSlayerTask: false,
      );

      expect(
        stats.damageReductionAgainst(AttackType.ranged),
        closeTo(0.25, 0.001),
      );
      expect(stats.damageReductionAgainst(AttackType.melee), 0.10);
    });

    test('adds magic-specific resistance against magic attacks', () {
      const stats = PlayerCombatStats(
        minHit: 1,
        maxHit: 10,
        damageReduction: 0.10,
        attackSpeed: 3.0,
        accuracy: 100,
        meleeEvasion: 100,
        rangedEvasion: 100,
        magicEvasion: 100,
        flatResistanceAgainstMelee: 0,
        flatResistanceAgainstRanged: 0,
        flatResistanceAgainstMagic: 20,
        flatResistanceAgainstSlayerTasks: 0,
        isFightingSlayerTask: false,
      );

      expect(
        stats.damageReductionAgainst(AttackType.magic),
        closeTo(0.30, 0.001),
      );
      expect(stats.damageReductionAgainst(AttackType.melee), 0.10);
    });

    test('adds slayer task resistance when fighting slayer task', () {
      const stats = PlayerCombatStats(
        minHit: 1,
        maxHit: 10,
        damageReduction: 0.20,
        attackSpeed: 3.0,
        accuracy: 100,
        meleeEvasion: 100,
        rangedEvasion: 100,
        magicEvasion: 100,
        flatResistanceAgainstMelee: 0,
        flatResistanceAgainstRanged: 0,
        flatResistanceAgainstMagic: 0,
        flatResistanceAgainstSlayerTasks: 5, // +5% DR on slayer tasks
        isFightingSlayerTask: true,
      );

      // All attack types get the bonus during slayer tasks
      expect(
        stats.damageReductionAgainst(AttackType.melee),
        closeTo(0.25, 0.001),
      );
      expect(
        stats.damageReductionAgainst(AttackType.ranged),
        closeTo(0.25, 0.001),
      );
      expect(
        stats.damageReductionAgainst(AttackType.magic),
        closeTo(0.25, 0.001),
      );
    });

    test('slayer task resistance not applied when not on task', () {
      const stats = PlayerCombatStats(
        minHit: 1,
        maxHit: 10,
        damageReduction: 0.20,
        attackSpeed: 3.0,
        accuracy: 100,
        meleeEvasion: 100,
        rangedEvasion: 100,
        magicEvasion: 100,
        flatResistanceAgainstMelee: 0,
        flatResistanceAgainstRanged: 0,
        flatResistanceAgainstMagic: 0,
        flatResistanceAgainstSlayerTasks: 5,
        isFightingSlayerTask: false,
      );

      expect(stats.damageReductionAgainst(AttackType.melee), 0.20);
    });

    test('stacks type-specific and slayer task resistance', () {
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
        flatResistanceAgainstRanged: 0,
        flatResistanceAgainstMagic: 0,
        flatResistanceAgainstSlayerTasks: 5,
        isFightingSlayerTask: true,
      );

      // Melee: 10% base + 10% melee + 5% slayer = 25%
      expect(
        stats.damageReductionAgainst(AttackType.melee),
        closeTo(0.25, 0.001),
      );
      // Ranged: 10% base + 5% slayer = 15%
      expect(
        stats.damageReductionAgainst(AttackType.ranged),
        closeTo(0.15, 0.001),
      );
    });

    test('clamps total DR to 95%', () {
      const stats = PlayerCombatStats(
        minHit: 1,
        maxHit: 10,
        damageReduction: 0.90,
        attackSpeed: 3.0,
        accuracy: 100,
        meleeEvasion: 100,
        rangedEvasion: 100,
        magicEvasion: 100,
        flatResistanceAgainstMelee: 20,
        flatResistanceAgainstRanged: 0,
        flatResistanceAgainstMagic: 0,
        flatResistanceAgainstSlayerTasks: 0,
        isFightingSlayerTask: false,
      );

      // 90% + 20% = 110%, clamped to 95%
      expect(stats.damageReductionAgainst(AttackType.melee), 0.95);
    });

    test('random attack type returns base DR only', () {
      const stats = PlayerCombatStats(
        minHit: 1,
        maxHit: 10,
        damageReduction: 0.20,
        attackSpeed: 3.0,
        accuracy: 100,
        meleeEvasion: 100,
        rangedEvasion: 100,
        magicEvasion: 100,
        flatResistanceAgainstMelee: 10,
        flatResistanceAgainstRanged: 10,
        flatResistanceAgainstMagic: 10,
        flatResistanceAgainstSlayerTasks: 0,
        isFightingSlayerTask: false,
      );

      // Random attack type doesn't get any type-specific bonus
      expect(stats.damageReductionAgainst(AttackType.random), 0.20);
    });
  });

  group('CombatModifierHelpers', () {
    // Player.getDamageModifiers: what the player adds against a monster on
    // top of damageDealt, which is its own factor.
    group('targetDamageModifier', () {
      num modifier(
        Map<String, num> modifiers, {
        bool isBoss = false,
        bool isFightingSlayerTask = false,
      }) => StubModifierProvider(modifiers).targetDamageModifier(
        isBoss: isBoss,
        isFightingSlayerTask: isFightingSlayerTask,
        areaCategoryId: null,
      );

      test('leaves out damageDealt', () {
        expect(modifier({'damageDealt': 10, 'damageDealtToAllMonsters': 5}), 5);
      });

      test('includes damageDealtToBosses only against a boss', () {
        const mods = {'damageDealtToBosses': 20};
        expect(modifier(mods, isBoss: true), 20);
        expect(modifier(mods), 0);
      });

      test('includes damageDealtToSlayerTasks only on a slayer task', () {
        const mods = {'damageDealtToSlayerTasks': 15};
        expect(modifier(mods, isFightingSlayerTask: true), 15);
        expect(modifier(mods), 0);
      });

      test('sums all of them for a boss slayer task', () {
        expect(
          modifier(
            {
              'damageDealtToAllMonsters': 3,
              'damageDealtToBosses': 10,
              'damageDealtToSlayerTasks': 7,
            },
            isBoss: true,
            isFightingSlayerTask: true,
          ),
          20,
        );
      });
    });
  });

  group('applyMaxHpModifiers', () {
    test('returns base HP when no modifiers are active', () {
      final state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.hitpoints: SkillState(xp: 1154, masteryPoolXp: 0), // Level 10
        },
      );
      final mods = StubModifierProvider();
      // 10 per level, with no equipment providing modifiers.
      expect(state.maxPlayerHp, equals(100));
      expect(applyMaxHpModifiers(100, mods, numberMultiplier: 10), equals(100));
    });

    test('maxHitpoints percentage modifier increases HP', () {
      final mods = StubModifierProvider({'maxHitpoints': 20});
      // 100 * (1 + 20/100) = 120
      expect(applyMaxHpModifiers(100, mods, numberMultiplier: 10), equals(120));
    });

    // Character.modifyMaxHP (character.js): numberMultiplier x
    // flatMaxHitpoints, then the maxHitpoints percent, at least 10.
    test(
      'flatMaxHitpoints is in displayed HP, so adds ten times its value',
      () {
        // Dragonfire Shield: +3, so +30 internal HP.
        final mods = StubModifierProvider({'flatMaxHitpoints': 3});
        expect(
          applyMaxHpModifiers(800, mods, numberMultiplier: 10),
          equals(830),
        );
      },
    );

    test('the flat bonus applies before the percentage', () {
      final mods = StubModifierProvider({
        'maxHitpoints': 20,
        'flatMaxHitpoints': 5,
      });
      // (100 + 50) * 1.2 = 180.
      expect(applyMaxHpModifiers(100, mods, numberMultiplier: 10), equals(180));
    });

    test('never below one displayed HP', () {
      final mods = StubModifierProvider({
        'maxHitpoints': -100,
        'flatMaxHitpoints': -100,
      });
      expect(applyMaxHpModifiers(100, mods, numberMultiplier: 10), equals(10));
      expect(
        applyMaxHpModifiers(
          100,
          StubModifierProvider({'flatMaxHitpoints': -500}),
          numberMultiplier: 10,
        ),
        10,
      );
    });
  });
}
