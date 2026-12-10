// cspell:words Abyssium
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/combat_effects/combatants.dart';
import 'package:logic/src/data/data_packages.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A monster dealing [damageType] that hits for 1 and never dies.
CombatAction _monster(
  DamageType damageType, {
  EquipmentStats equipmentStats = const EquipmentStats({
    'stabAttackBonus': 2000,
  }),
}) => CombatAction(
  id: ActionId.test(Skill.combat, 'Brute_${damageType.name}'),
  name: 'Brute',
  levels: const MonsterLevels(
    hitpoints: 10000,
    attack: 99,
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
  equipmentStats: equipmentStats,
  damageType: damageType,
);

Item _weapon(DamageType damageType) => Item(
  id: MelvorId('melvorD:Sword_${damageType.name}'),
  name: 'Sword',
  itemType: 'Weapon',
  sellsFor: 0,
  validSlots: const [EquipmentSlot.weapon],
  attackType: AttackType.melee,
  damageType: damageType,
  equipmentStats: const EquipmentStats({
    'attackSpeed': 2400,
    'stabAttackBonus': 1000,
    'meleeStrengthBonus': 100,
  }),
);

/// A helmet resisting 10% Normal and 30% Abyssal damage.
Item get _helmet => Item(
  id: const MelvorId('melvorD:Mixed_Helmet'),
  name: 'Mixed Helmet',
  itemType: 'Armour',
  sellsFor: 0,
  validSlots: const [EquipmentSlot.helmet],
  equipmentStats: EquipmentStats.fromJson(const [
    {'key': 'damageReduction', 'value': 10},
    {'key': 'resistance', 'value': 30, 'damageType': 'melvorItA:Abyssal'},
  ]),
);

void main() {
  late Registries abyss;

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  group('damage type data', () {
    test('the base game has Normal and Pure damage', () {
      final types = testRegistries.damageTypes;
      expect(types.all.map((d) => d.type), [
        DamageType.normal,
        DamageType.pure,
      ]);
      final normal = types[DamageType.normal];
      expect(normal.name, 'Normal Damage');
      expect(normal.resistanceCap, 95);
      expect(normal.immuneTo, isEmpty);
      expect(types[DamageType.pure].resistanceCap, 0);
    });

    test('Into the Abyss adds Abyssal and Eternal and their immunities', () {
      final types = abyss.damageTypes;
      expect(types[DamageType.abyssal].resistanceCap, 95);
      expect(types[DamageType.abyssal].immuneTo, {DamageType.normal});
      expect(types[DamageType.eternal].resistanceCap, 99);
      expect(types[DamageType.eternal].immuneTo, {
        DamageType.normal,
        DamageType.abyssal,
      });
      // melvorItA's modifications make Normal immune to Abyssal.
      expect(types[DamageType.normal].immuneTo, {DamageType.abyssal});
      expect(
        types.isImmune(
          defender: DamageType.abyssal,
          attacker: DamageType.normal,
        ),
        isTrue,
      );
      expect(
        types.isImmune(
          defender: DamageType.abyssal,
          attacker: DamageType.abyssal,
        ),
        isFalse,
      );
    });

    test('a damageTypes modification patches a damage type', () {
      final files = resolveDataPackages([
        {'namespace': 'melvorD', 'data': <String, dynamic>{}},
        {
          'namespace': 'melvorItA',
          'data': {
            'damageTypes': [
              {
                'id': 'Abyssal',
                'name': 'Abyssal Damage',
                'resistanceName': 'Abyssal Resistance',
                'resistanceCap': 95,
              },
            ],
          },
          'modifications': {
            'damageTypes': [
              {
                'id': 'melvorD:Normal',
                'immuneTo': {
                  'add': ['melvorItA:Abyssal'],
                },
              },
            ],
          },
        },
      ]);
      final types = parseDamageTypes(files);
      expect(types[DamageType.normal].immuneTo, {DamageType.abyssal});
    });

    test('weapons and monsters carry their damage type', () {
      final sword = abyss.items.byId(
        const MelvorId('melvorItA:Abyssium_Sword'),
      );
      expect(sword.damageType, DamageType.abyssal);
      final bronze = abyss.items.byId(const MelvorId('melvorD:Bronze_Sword'));
      expect(bronze.damageType, DamageType.normal);

      final chicken = abyss.combat.monsterById(
        const MelvorId('melvorItA:AbyssalChicken'),
      );
      expect(chicken.damageType, DamageType.abyssal);
      expect(chicken.equipmentStats.resistance(DamageType.abyssal), 5);
      expect(chicken.equipmentStats.resistance(DamageType.normal), 0);
      final plant = abyss.combat.monsterById(const MelvorId('melvorD:Plant'));
      expect(plant.damageType, DamageType.normal);
    });

    test('gear resists each damage type separately', () {
      final helmet = abyss.items.byId(
        const MelvorId('melvorItA:Abyssium_Helmet'),
      );
      expect(helmet.equipmentStats.resistance(DamageType.abyssal), 2);
      expect(helmet.equipmentStats.resistance(DamageType.normal), 0);
      expect(_helmet.equipmentStats.resistances, {
        DamageType.normal: 10,
        DamageType.abyssal: 30,
      });
    });

    test("a familiar's max hit is per damage type", () {
      final imp = abyss.items.byId(
        const MelvorId('melvorItA:Summoning_Familiar_Imp'),
      );
      expect(
        imp.equipmentStats.summoningMaxHitFor(
          DamageType.abyssal,
          numberMultiplier: 10,
        ),
        100,
      );
      expect(
        imp.equipmentStats.summoningMaxHitFor(
          DamageType.normal,
          numberMultiplier: 10,
        ),
        0,
      );
    });
  });

  group('damage-type-scoped modifiers', () {
    const abyssalScope = ModifierScope(
      damageTypeId: MelvorId('melvorItA:Abyssal'),
    );

    test('apply only to queries for their damage type', () {
      expect(const ModifierQuery().matches(abyssalScope), isFalse);
      expect(
        const ModifierQuery(
          damageType: DamageType.abyssal,
        ).matches(abyssalScope),
        isTrue,
      );
      expect(
        const ModifierQuery(damageType: DamageType.abyssal).matches(null),
        isTrue,
      );
    });

    test('gear resistance becomes a flatResistance per damage type', () {
      final state = GlobalState.test(
        abyss,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {EquipmentSlot.helmet: _helmet},
        ),
      );
      final modifiers = state.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );
      expect(modifiers.flatResistance, 10);
      expect(
        modifiers.damageTypeModifier('flatResistance', DamageType.abyssal),
        30,
      );
      expect(
        modifiers.damageTypeModifier('flatResistance', DamageType.eternal),
        0,
      );
    });
  });

  group('resistance in combat', () {
    GlobalState wearing({Item? weapon}) => GlobalState.test(
      abyss,
      equipment: Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {
          EquipmentSlot.helmet: _helmet,
          EquipmentSlot.weapon: ?weapon,
        },
      ),
    );

    PlayerCombatStats statsAgainst(GlobalState state, DamageType enemy) =>
        PlayerCombatStats.fromState(
          state,
          conditionContext: ConditionContext(
            enemyDamageType: enemy,
            playerDamageType: state.playerDamageType,
          ),
        );

    test("the player resists the monster's damage type", () {
      final state = wearing(weapon: _weapon(DamageType.abyssal));
      expect(state.playerDamageType, DamageType.abyssal);
      expect(statsAgainst(state, DamageType.abyssal).damageReduction, 0.30);
      expect(statsAgainst(state, DamageType.eternal).damageReduction, 0);
      // Out of a fight the player's resistance is to Normal damage.
      expect(
        PlayerCombatStats.fromState(
          state,
          conditionContext: ConditionContext.empty,
        ).damageReduction,
        0.10,
      );
    });

    // Character.computeResistance: a character whose damage type is immune
    // to its target's resists all of it.
    test('an Abyssal fighter is immune to Normal damage', () {
      final state = wearing(weapon: _weapon(DamageType.abyssal));
      final stats = statsAgainst(state, DamageType.normal);
      expect(stats.damageReduction, 1);
      expect(stats.resistanceCap, 100);
    });

    test("a monster resists the player's damage type", () {
      final monster = _monster(
        DamageType.abyssal,
        equipmentStats: EquipmentStats.fromJson(const [
          {'key': 'damageReduction', 'value': 20},
          {'key': 'resistance', 'value': 50, 'damageType': 'melvorItA:Abyssal'},
        ]),
      );
      expect(
        MonsterCombatStats.fromAction(
          monster,
          numberMultiplier: 10,
        ).damageReduction,
        0.20,
      );
      expect(
        MonsterCombatStats.fromAction(
          monster,
          against: abyss.damageTypes[DamageType.abyssal],
          numberMultiplier: 10,
        ).damageReduction,
        0.50,
      );
    });

    // DamageType.resistanceCap: Eternal resistance caps at 99, not 95.
    test("resistance caps at the damage type's cap", () {
      final monster = _monster(
        DamageType.eternal,
        equipmentStats: EquipmentStats.fromJson(const [
          {
            'key': 'resistance',
            'value': 120,
            'damageType': 'melvorItA:Eternal',
          },
        ]),
      );
      expect(
        MonsterCombatStats.fromAction(
          monster,
          against: abyss.damageTypes[DamageType.eternal],
          numberMultiplier: 10,
        ).damageReduction,
        0.99,
      );
    });

    test('monster passives scoped to another damage type do not count', () {
      // Mist Boss: +20 Normal resistance.
      final mistBoss = abyss.combatEffects.passive(
        const MelvorId('melvorF:MistBoss'),
      );
      final modifiers = MonsterModifiers([mistBoss]);
      expect(modifiers('flatResistance'), 20);
      expect(modifiers('flatResistance', damageType: DamageType.abyssal), 0);
    });
  });

  group('immunity in the combat loop', () {
    Registries registriesWith(CombatAction monster) => Registries.test(
      actions: [monster],
      combat: CombatRegistry.test([monster]),
      combatEffects: testRegistries.combatEffects,
      damageTypes: abyss.damageTypes,
    );

    /// Fights [monster] holding [weapon]. The fight starts with a weapon
    /// of the monster's own damage type, which it never resists, since an
    /// immune monster can't be picked; [weapon] is swapped in after.
    GlobalState fight(CombatAction monster, {Item? weapon}) {
      Equipment holding(Item? weapon) => Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.weapon: ?weapon},
      );
      final state = GlobalState.test(
        registriesWith(monster),
        skillStates: const {
          Skill.hitpoints: SkillState(xp: 13034431, masteryPoolXp: 0),
        },
        equipment: holding(_weapon(monster.damageType)),
      ).startAction(monster, random: Random(0));
      final builder = StateUpdateBuilder(
        state.copyWith(equipment: holding(weapon)),
      );
      consumeTicks(builder, 600, random: Random(1));
      return builder.build();
    }

    // Character.attack: an attack on a target immune to the attacker's
    // damage type never hits.
    test('a Normal weapon never hits an Abyssal monster', () {
      final builder = fight(_monster(DamageType.abyssal));
      final stats = builder.statistics;
      expect(stats.generalStat(GeneralStat.attacksHit), 0);
      expect(stats.generalStat(GeneralStat.damageDealt), 0);
      expect(stats.generalStat(GeneralStat.attacksMissed), greaterThan(0));
    });

    test('an Abyssal weapon hits an Abyssal monster', () {
      final builder = fight(
        _monster(DamageType.abyssal),
        weapon: _weapon(DamageType.abyssal),
      );
      expect(
        builder.statistics.generalStat(GeneralStat.damageDealt),
        greaterThan(0),
      );
    });

    test('a Normal monster never hurts an Abyssal fighter', () {
      final normal = fight(_monster(DamageType.normal));
      expect(
        normal.statistics.generalStat(GeneralStat.damageTaken),
        greaterThan(0),
      );
      final abyssal = fight(
        _monster(DamageType.normal),
        weapon: _weapon(DamageType.abyssal),
      );
      expect(abyssal.statistics.generalStat(GeneralStat.damageTaken), 0);
    });

    test('a monster immune to the player blocks their effects too', () {
      final monster = _monster(DamageType.abyssal);
      final state = GlobalState.test(registriesWith(monster));
      final view = MonsterCombatant(
        monster,
        MonsterModifiers(monster.passives, damageType: monster.damageType),
        opponentType: state.attackStyle.combatType,
        immuneToOpponentDamage: state.registries.damageTypes.isImmune(
          defender: monster.damageType,
          attacker: state.playerDamageType,
        ),
        numberMultiplier: 10,
      );
      expect(view.isImmuneToOpponent, isTrue);
    });
  });
}
