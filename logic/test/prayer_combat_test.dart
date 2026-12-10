import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';
import 'test_modifiers.dart';

Item _ring(String name, String modifierName, num value) => Item.test(
  name,
  gp: 0,
  modifiers: ModifierDataSet([
    ModifierData(
      name: modifierName,
      entries: [ModifierEntry(value: value)],
    ),
  ]),
);

Equipment _wearing(Item ring) => Equipment(
  foodSlots: const [null, null, null],
  selectedFoodSlot: 0,
  gearSlots: {EquipmentSlot.ring: ring},
);

GlobalState _run(GlobalState state, int ticks, {int seed = 42}) {
  final builder = StateUpdateBuilder(state);
  consumeTicks(builder, ticks, random: Random(seed));
  return builder.build();
}

const _maxed = SkillState(xp: 13034431, masteryPoolXp: 0);

void main() {
  setUpAll(loadTestRegistries);

  Prayer prayer(String localId) =>
      testRegistries.prayers.byId(MelvorId('melvorF:$localId'));

  GlobalState fighter({
    required int points,
    List<String> prayers = const [],
    Equipment equipment = const Equipment.empty(),
    String monster = 'Plant',
    bool strong = true,
  }) {
    var state = GlobalState.test(
      testRegistries,
      equipment: equipment,
      skillStates: {
        if (strong) Skill.attack: _maxed,
        if (strong) Skill.strength: _maxed,
        Skill.hitpoints: _maxed,
        Skill.prayer: _maxed,
      },
      prayer: PrayerState(points: points),
    );
    for (final id in prayers) {
      state = state.togglePrayer(prayer(id));
    }
    return state.startAction(
      testRegistries.combatAction(monster),
      random: Random(0),
    );
  }

  group('prayer drain in combat', () {
    test('player-attack prayers are paid per attack and train Prayer', () {
      final state = fighter(points: 1000, prayers: ['Thick_Skin']);
      final after = _run(state, 300);
      final spent = 1000 - after.prayerPoints;
      expect(spent, greaterThan(0));
      expect(after.prayer.isActive(prayer('Thick_Skin').id), isTrue);
      expect(after.skillState(Skill.prayer).xp, greaterThan(_maxed.xp));
    });

    test('enemy-attack prayers are paid per enemy attack, without XP', () {
      final state = fighter(points: 1000, prayers: ['Protect_from_Melee']);
      final after = _run(state, 300);
      final spent = 1000 - after.prayerPoints;
      expect(spent, greaterThan(0));
      expect(spent % 10, 0);
      expect(after.skillState(Skill.prayer).xp, _maxed.xp);
    });

    test('prayers turn off when the points run out', () {
      final state = fighter(points: 7, prayers: ['Piety']);
      final after = _run(state, 300);
      expect(after.prayerPoints, 0);
      expect(after.prayer.active, isEmpty);
      expect(after.prayer.lastActive, {prayer('Piety').id});
    });

    test('no prayers, no drain', () {
      final after = _run(fighter(points: 50), 300);
      expect(after.prayerPoints, 50);
    });
  });

  group('protection', () {
    test('full protection blocks every attack of that type', () {
      // Character.rollToHit: protection of 100 never hits.
      final ring = _ring('Warding Ring', 'meleeProtection', 100);
      final unprotected = _run(fighter(points: 0, strong: false), 2000);
      expect(
        unprotected.statistics.generalStat(GeneralStat.damageTaken),
        greaterThan(0),
      );
      final protected = _run(
        fighter(points: 0, equipment: _wearing(ring), strong: false),
        2000,
      );
      expect(protected.statistics.generalStat(GeneralStat.damageTaken), 0);
    });

    test('protection against another type does nothing', () {
      final ring = _ring('Wrong Ring', 'magicProtection', 100);
      final after = _run(
        fighter(points: 0, equipment: _wearing(ring), strong: false),
        2000,
      );
      expect(
        after.statistics.generalStat(GeneralStat.damageTaken),
        greaterThan(0),
      );
    });

    test('protection replaces the evasion roll with a flat chance', () {
      // Character.computeHitchance: hitChance = 100 - protection, used even
      // when the evasion roll would have been lower.
      double chance(Map<String, num> modifiers, {double evasion = 0.5}) =>
          attackHitChance(
            TestModifiers(modifiers).getModifier,
            CombatType.melee,
            evasionHitChance: () => evasion,
          );
      expect(chance({}), 0.5);
      expect(chance({'meleeProtection': 80}), closeTo(0.2, 1e-9));
      expect(chance({'meleeProtection': 80}, evasion: 0.1), closeTo(0.2, 1e-9));
      expect(chance({'rangedProtection': 80}), 0.5);
      // cantEvade beats partial protection but not full protection
      // (Character.rollToHit).
      expect(chance({'meleeProtection': 80, 'cantEvade': 1}), 1);
      expect(chance({'meleeProtection': 100, 'cantEvade': 1}), 0);
      // dodgeChance is rolled before cantEvade or the hit roll.
      expect(chance({'dodgeChance': 20}), closeTo(0.4, 1e-9));
      expect(chance({'dodgeChance': 20, 'cantEvade': 1}), closeTo(0.8, 1e-9));
      expect(
        chance({'dodgeChance': 20, 'meleeProtection': 80}),
        closeTo(0.16, 1e-9),
      );
    });

    test('immunity blocks every attack of the type (isImmuneTo)', () {
      double chance(
        Map<String, num> modifiers, {
        CombatType attack = CombatType.melee,
        int attackRolls = 0,
      }) => attackHitChance(
        TestModifiers(modifiers).getModifier,
        attack,
        defenderType: CombatType.ranged,
        attackRolls: attackRolls,
        evasionHitChance: () => 0.5,
      );
      expect(chance({'meleeImmunity': 1}), 0);
      expect(chance({'meleeImmunity': 1, 'cantEvade': 1}), 0);
      expect(chance({'magicImmunity': 1}), 0.5);
      // otherStyleImmunity: immune to every style but the defender's own.
      expect(chance({'otherStyleImmunity': 1}), 0);
      expect(chance({'otherStyleImmunity': 1}, attack: CombatType.ranged), 0.5);
      // Extra attack rolls retry the hit roll, not the dodge.
      expect(
        chance({'dodgeChance': 50}, attackRolls: 1),
        closeTo(0.5 * 0.75, 1e-9),
      );
    });

    test('a monster immune to melee takes no melee damage', () {
      // Mysterious Figure - Phase 2 has Ranged Proficiency: immune to
      // melee and magic.
      final monster = testRegistries.combatAction(
        'Mysterious Figure - Phase 2',
      );
      final state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.attack: _maxed,
          Skill.strength: _maxed,
          Skill.hitpoints: _maxed,
          Skill.defence: _maxed,
        },
        // Accurate enough that every attack would otherwise hit.
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {
            EquipmentSlot.ring: Item.test(
              'Accuracy Ring',
              gp: 0,
              modifiers: const ModifierDataSet([
                ModifierData(
                  name: 'accuracyRating',
                  entries: [ModifierEntry(value: 100000)],
                ),
              ]),
            ),
          },
        ),
      ).startAction(monster, random: Random(0));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 200, random: Random(1));
      final stats = builder.build().statistics;
      expect(stats.generalStat(GeneralStat.damageDealt), 0);
      expect(stats.generalStat(GeneralStat.attacksMissed), greaterThan(0));
    });

    test('the protection prayers provide 80% protection', () {
      final state = GlobalState.test(
        testRegistries,
        skillStates: const {Skill.prayer: _maxed},
        prayer: const PrayerState(points: 100),
      ).togglePrayer(prayer('Protect_from_Magic'));
      final modifiers = state.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );
      expect(modifiers.magicProtection, 80);
    });
  });

  group('Protect Item', () {
    test('itemProtection keeps every item on death', () {
      final ring = _ring('Keeping Ring', 'itemProtection', 1);
      final state = GlobalState.test(testRegistries, equipment: _wearing(ring));
      final builder = StateUpdateBuilder(state);
      final result = builder.applyDeathPenalty(Random(0));
      expect(result.itemLost, isNull);
      expect(result.slotRolled, isNull);
      expect(builder.state.equipment.gearInSlot(EquipmentSlot.ring), ring);
    });

    test('the Protect Item prayer provides itemProtection', () {
      final state = GlobalState.test(
        testRegistries,
        skillStates: const {Skill.prayer: _maxed},
        prayer: const PrayerState(points: 10),
      ).togglePrayer(prayer('Protect_Item'));
      final modifiers = state.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );
      expect(modifiers.itemProtection, greaterThan(0));
    });
  });

  group('burying', () {
    test('burying modifiers raise the points per bone', () {
      // Bank.getPrayerPointsPerBone: (points + flat) * (1 + percent / 100).
      final bones = testRegistries.items.byId(const MelvorId('melvorD:Bones'));
      final flat = GlobalState.test(
        testRegistries,
        equipment: _wearing(_ring('Flat', 'flatPrayerPointsFromBurying', 2)),
      );
      expect(flat.prayerPointsPerBone(bones), 3);
      final percent = GlobalState.test(
        testRegistries,
        equipment: _wearing(_ring('Pct', 'prayerPointsFromBurying', 100)),
      );
      expect(percent.prayerPointsPerBone(bones), 2);
    });

    test('autoBurying buries dropped bones for bonus points', () {
      final monster = testRegistries.combat.monsters.firstWhere(
        (m) =>
            m.bones != null &&
            testRegistries.items.byId(m.bones!.itemId).isBone &&
            m.maxHp <= 100,
      );
      final ring = _ring('Burying Ring', 'autoBurying', 50);
      final state = fighter(
        points: 0,
        equipment: _wearing(ring),
        monster: monster.name,
      );
      final after = _run(state, 2000);
      final bone = testRegistries.items.byId(monster.bones!.itemId);
      expect(after.loot.stacks.where((s) => s.item == bone), isEmpty);
      final perDrop = state.autoBuryPoints(
        ItemStack(bone, count: monster.bones!.quantity),
        autoBurying: 50,
      );
      expect(after.prayerPoints, greaterThan(0));
      expect(after.prayerPoints % perDrop, 0);
    });
  });

  group('regeneration', () {
    test('regen prayers are paid on each regeneration', () {
      final state = GlobalState.test(
        testRegistries,
        skillStates: const {Skill.prayer: _maxed, Skill.hitpoints: _maxed},
        prayer: const PrayerState(points: 100),
        health: const HealthState(lostHp: 500, hpRegenTicksRemaining: 100),
      ).togglePrayer(prayer('Rapid_Heal'));
      // Two regenerations in 200 ticks, 4 points each.
      final after = _run(state, 200);
      expect(after.prayerPoints, 92);
    });

    test('Rapid Heal adds one displayed HP (10) to each regeneration', () {
      // Player.regen adds numberMultiplier * flatHPRegen.
      final base = GlobalState.test(
        testRegistries,
        skillStates: const {Skill.prayer: _maxed, Skill.hitpoints: _maxed},
        prayer: const PrayerState(points: 100),
        health: const HealthState(lostHp: 500, hpRegenTicksRemaining: 100),
      );
      final healedWithout = 500 - _run(base, 100).health.lostHp;
      final praying = base.togglePrayer(prayer('Rapid_Heal'));
      final healedWith = 500 - _run(praying, 100).health.lostHp;
      expect(healedWith - healedWithout, 10);
    });
  });
}
