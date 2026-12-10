import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

/// A weapon dealing [damageType], identical otherwise.
Item _weapon(DamageType damageType, {AttackType? attackType}) => Item(
  id: MelvorId('melvorD:Weapon_${damageType.name}'),
  name: 'Weapon',
  itemType: 'Weapon',
  sellsFor: 0,
  validSlots: const [EquipmentSlot.weapon],
  attackType: attackType ?? AttackType.melee,
  damageType: damageType,
  equipmentStats: const EquipmentStats({
    'attackSpeed': 2400,
    'stabAttackBonus': 1000,
    'meleeStrengthBonus': 100,
    'magicDamageBonus': 10,
  }),
);

Equipment _holding(Item? weapon) => Equipment(
  foodSlots: const [null, null, null],
  selectedFoodSlot: 0,
  gearSlots: {EquipmentSlot.weapon: ?weapon},
);

/// [level] and [abyssalLevel] in a skill, with Into the Abyss's cap.
SkillState _skill(int level, int abyssalLevel) => SkillState(
  xp: startXpForLevel(level),
  masteryPoolXp: 0,
  abyssalXp: startXpForAbyssalLevel(abyssalLevel),
  abyssalLevelCap: 60,
);

void main() {
  late Registries abyss;

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  const combatSkills = [
    Skill.hitpoints,
    Skill.attack,
    Skill.strength,
    Skill.defence,
    Skill.ranged,
    Skill.magic,
  ];

  GlobalState fighter(
    DamageType damageType, {
    int level = 99,
    int abyssalLevel = 20,
    AttackType? attackType,
    AttackStyle attackStyle = AttackStyle.stab,
    SpellSelection spellSelection = const SpellSelection.empty(),
  }) => GlobalState.test(
    abyss,
    attackStyle: attackStyle,
    spellSelection: spellSelection,
    skillStates: {
      for (final skill in combatSkills) skill: _skill(level, abyssalLevel),
    },
    equipment: _holding(_weapon(damageType, attackType: attackType)),
  );

  PlayerCombatStats stats(GlobalState state) => PlayerCombatStats.fromState(
    state,
    conditionContext: ConditionContext.empty,
  );

  group('levels (Player.computeAbyssalLevels)', () {
    test('Abyssal and Eternal damage add abyssal levels', () {
      for (final type in [DamageType.abyssal, DamageType.eternal]) {
        final levels = fighter(type).playerAbyssalCombatLevels!;
        expect(levels.attack, 20, reason: '$type');
        expect(levels.strength, 20);
        expect(levels.defense, 20);
        expect(levels.ranged, 20);
        expect(levels.magic, 20);
        // Hitpoints counts through max HP instead.
        expect(levels.hitpoints, 0);
      }
    });

    test('Normal damage fights with the plain levels', () {
      expect(fighter(DamageType.normal).playerAbyssalCombatLevels, isNull);
    });

    test('more abyssal Attack, Strength and Defence raise accuracy, '
        'max hit and evasion', () {
      final low = stats(fighter(DamageType.abyssal, abyssalLevel: 1));
      final high = stats(fighter(DamageType.abyssal));
      expect(high.accuracy, greaterThan(low.accuracy));
      expect(high.maxHit, greaterThan(low.maxHit));
      expect(high.meleeEvasion, greaterThan(low.meleeEvasion));
    });
  });

  group('max HP (Player.computeMaxHP)', () {
    test('Abyssal damage: 10 per level to 99 plus 200 per abyssal level, '
        'times 10', () {
      expect(fighter(DamageType.normal).maxPlayerHp, 990);
      expect(fighter(DamageType.abyssal).maxPlayerHp, (990 + 4000) * 10);
      expect(
        fighter(DamageType.eternal, level: 50, abyssalLevel: 1).maxPlayerHp,
        (500 + 200) * 10,
      );
    });

    test('dying and losing the Abyssal weapon revives within the new max '
        'HP (Player.processDeath, computeMaxHP)', () {
      final state = fighter(DamageType.abyssal);
      // The death penalty rolls a slot; find a seed that takes the weapon.
      for (var seed = 0; seed < 200; seed++) {
        final builder = StateUpdateBuilder(state)
          ..killPlayer(Random(seed), killedBy: 'test');
        final after = builder.build();
        if (after.equipment.gearSlots.isNotEmpty) continue;
        expect(after.maxPlayerHp, 990);
        // A fifth of the old 49,900 is past the new max: capped at it.
        expect(after.playerHp, 990);
        expect(after.health.lostHp, 0);
        return;
      }
      fail('never rolled the weapon slot');
    });
  });

  group('magic max hit (Player.computeMagicMaxHit)', () {
    // Abyssal Blast: the Abyssal spellbook casts with Abyssal and
    // Eternal damage (AttackSpellbook.canUseWithDamageType).
    int magicMaxHit(DamageType type, {int abyssalLevel = 20}) => stats(
      fighter(
        type,
        abyssalLevel: abyssalLevel,
        attackType: AttackType.magic,
        attackStyle: AttackStyle.standard,
        spellSelection: const SpellSelection(
          attackSpellId: MelvorId('melvorItA:AbyssalBlast'),
        ),
      ),
    ).maxHit;

    test('adds abyssal Magic for Abyssal damage, not for Eternal', () {
      expect(
        magicMaxHit(DamageType.abyssal),
        greaterThan(magicMaxHit(DamageType.abyssal, abyssalLevel: 1)),
      );
      expect(
        magicMaxHit(DamageType.eternal),
        magicMaxHit(DamageType.eternal, abyssalLevel: 1),
      );
    });
  });

  group('combat XP (Player.rewardXPAndPetsForDamage)', () {
    /// A monster dealing [damageType] that never hits back and never dies.
    CombatAction monster(DamageType damageType) => CombatAction(
      id: ActionId.test(Skill.combat, 'Dummy_${damageType.name}'),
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
      attackSpeed: 100,
      lootChance: 0,
      minGpDrop: 0,
      maxGpDrop: 0,
      damageType: damageType,
    );

    /// Fights a monster of [damageType]'s own type holding a weapon of it,
    /// with [prayer] on, and returns the state after.
    GlobalState fight(DamageType damageType, {Prayer? prayer}) {
      final dummy = monster(damageType);
      final registries = Registries.test(
        actions: [dummy],
        combat: CombatRegistry.test([dummy]),
        damageTypes: abyss.damageTypes,
        realms: abyss.realms,
        prayers: abyss.prayers,
      );
      var state = GlobalState.test(
        registries,
        skillStates: {
          for (final skill in [...combatSkills, Skill.prayer])
            skill: _skill(99, 1),
        },
        equipment: _holding(_weapon(damageType)),
        prayer: const PrayerState(points: 10000, soulPoints: 10000),
      );
      if (prayer != null) state = state.togglePrayer(prayer);
      state = state.startAction(dummy, random: Random(0));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 600, random: Random(1));
      return builder.build();
    }

    test('Normal damage trains XP', () {
      final state = fight(DamageType.normal);
      expect(state.skillState(Skill.attack).xp, greaterThan(_skill(99, 1).xp));
      expect(state.skillState(Skill.attack).abyssalXp, _skill(99, 1).abyssalXp);
    });

    test('Abyssal damage trains abyssal XP instead', () {
      final state = fight(DamageType.abyssal);
      for (final skill in [Skill.attack, Skill.hitpoints]) {
        expect(state.skillState(skill).xp, _skill(99, 1).xp);
        expect(
          state.skillState(skill).abyssalXp,
          greaterThan(_skill(99, 1).abyssalXp),
        );
      }
    });

    test('abyssal prayers train abyssal Prayer with Abyssal damage', () {
      final savagery = abyss.prayers.byId(const MelvorId('melvorItA:Savagery'));
      final state = fight(DamageType.abyssal, prayer: savagery);
      final prayer = state.skillState(Skill.prayer);
      expect(prayer.xp, _skill(99, 1).xp);
      expect(prayer.abyssalXp, greaterThan(_skill(99, 1).abyssalXp));
    });

    test('standard prayers train Prayer with Normal damage', () {
      final thickSkin = abyss.prayers.byId(
        const MelvorId('melvorF:Thick_Skin'),
      );
      final state = fight(DamageType.normal, prayer: thickSkin);
      final prayer = state.skillState(Skill.prayer);
      expect(prayer.xp, greaterThan(_skill(99, 1).xp));
      expect(prayer.abyssalXp, _skill(99, 1).abyssalXp);
    });

    test('Eternal damage trains neither', () {
      final state = fight(DamageType.eternal);
      expect(state.skillState(Skill.attack).xp, _skill(99, 1).xp);
      expect(state.skillState(Skill.attack).abyssalXp, _skill(99, 1).abyssalXp);
    });
  });
}
