// cspell:words asura
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A Random whose nextDouble is always [value].
class _FixedRandom implements Random {
  _FixedRandom(this.value);

  final double value;

  @override
  double nextDouble() => value;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

const _beavis = MelvorId('melvorD:Beavis');
const _ty = MelvorId('melvorD:Ty');
const _larry = MelvorId('melvorD:LarryTheLonelyLizard');
const _snek = MelvorId('melvorF:Snek');
const _townshipPet = MelvorId('melvorF:B');

void main() {
  setUpAll(() async {
    await loadTestRegistries();
  });

  group('Pet.skillChance', () {
    // pets.js rollForSkillPet: percent = seconds * level / 250000.
    test('is proportional to interval and level', () {
      final pet = testRegistries.pets.byId(_beavis);
      // 3s at level 99: 297 / 250000 percent = 0.0011880 percent.
      expect(
        pet.skillChance(intervalSeconds: 3, level: 99),
        closeTo(0.001188 / 100, 1e-12),
      );
      expect(
        pet.skillChance(intervalSeconds: 6, level: 99),
        closeTo(2 * pet.skillChance(intervalSeconds: 3, level: 99), 1e-12),
      );
    });

    test('Larry rolls ten times as often', () {
      final larry = testRegistries.pets.byId(_larry);
      final beavis = testRegistries.pets.byId(_beavis);
      expect(
        larry.skillChance(intervalSeconds: 5, level: 50),
        closeTo(10 * beavis.skillChance(intervalSeconds: 5, level: 50), 1e-12),
      );
    });

    test('location chance modifier scales the chance', () {
      final pet = testRegistries.pets.byId(_beavis);
      final base = pet.skillChance(intervalSeconds: 3, level: 50);
      expect(
        pet.skillChance(
          intervalSeconds: 3,
          level: 50,
          locationChancePercent: 100,
        ),
        closeTo(2 * base, 1e-12),
      );
    });
  });

  group('PetRegistry.petsForSkill', () {
    List<MelvorId> idsFor(Skill skill) => [
      for (final pet in testRegistries.pets.petsForSkill(skill.id)) pet.id,
    ];

    test('lists a skill pet and the shared Ty', () {
      expect(idsFor(Skill.woodcutting), [_beavis, _ty]);
      expect(idsFor(Skill.thieving), contains(_snek));
      expect(idsFor(Skill.thieving), contains(_ty));
    });

    test('every skill with a pet in the data has it registered', () {
      for (final skill in [
        Skill.woodcutting,
        Skill.fishing,
        Skill.firemaking,
        Skill.cooking,
        Skill.mining,
        Skill.smithing,
        Skill.farming,
        Skill.thieving,
        Skill.fletching,
        Skill.crafting,
        Skill.runecrafting,
        Skill.herblore,
        Skill.agility,
        Skill.summoning,
        Skill.astrology,
        Skill.town,
        Skill.magic,
        Skill.ranged,
        Skill.prayer,
        Skill.slayer,
      ]) {
        expect(idsFor(skill), isNotEmpty, reason: '$skill has no pets');
      }
    });
  });

  group('GlobalState.rollSkillPets', () {
    test('finds every locked pet on a lucky roll', () {
      final state = GlobalState.test(
        testRegistries,
        skillStates: const {
          Skill.woodcutting: SkillState(xp: 13034431, masteryPoolXp: 0),
        },
      );
      final found = state.rollSkillPets(
        Skill.woodcutting,
        intervalSeconds: 3,
        random: _FixedRandom(0),
      );
      expect(found, [_beavis, _ty]);
    });

    // pets.js rollForSkillPet: the chance times
    // 1 + skillPetLocationChance / 100.
    test('skillPetLocationChance raises the chance', () {
      const skills = {
        Skill.woodcutting: SkillState(xp: 13034431, masteryPoolXp: 0),
      };
      final beavis = testRegistries.pets.byId(_beavis);
      final base = beavis.skillChance(intervalSeconds: 3, level: 99);
      // A roll half again above the base chance finds nothing without the
      // modifier and Beavis with it doubled.
      final roll = _FixedRandom(base * 1.5);
      final plain = GlobalState.test(testRegistries, skillStates: skills);
      expect(
        plain.rollSkillPets(
          Skill.woodcutting,
          intervalSeconds: 3,
          random: roll,
        ),
        isNot(contains(_beavis)),
      );
      final lucky = GlobalState.test(
        testRegistries,
        skillStates: skills,
        equipment: ringWithModifier('skillPetLocationChance', 100),
      );
      expect(
        lucky.rollSkillPets(
          Skill.woodcutting,
          intervalSeconds: 3,
          random: roll,
        ),
        contains(_beavis),
      );
    });

    test('finds nothing on an unlucky roll', () {
      final state = GlobalState.test(testRegistries);
      expect(
        state.rollSkillPets(
          Skill.woodcutting,
          intervalSeconds: 3,
          random: _FixedRandom(0.999999),
        ),
        isEmpty,
      );
    });

    test('does not roll for pets already found', () {
      final state = GlobalState.test(
        testRegistries,
        unlockedPets: {_beavis, _ty},
      );
      expect(
        state.rollSkillPets(
          Skill.woodcutting,
          intervalSeconds: 3,
          random: _FixedRandom(0),
        ),
        isEmpty,
      );
    });

    test('Ty grows more likely with mastery pool progress', () {
      final ty = testRegistries.pets.byId(_ty);
      expect(ty.scaleChanceWithMasteryPool, isTrue);
      final maxPool = maxMasteryPoolXpForSkill(
        testRegistries,
        Skill.woodcutting,
      );
      const xp = 13034431; // level 99
      final empty = GlobalState.test(
        testRegistries,
        unlockedPets: {_beavis},
        skillStates: const {
          Skill.woodcutting: SkillState(xp: xp, masteryPoolXp: 0),
        },
      );
      final full = GlobalState.test(
        testRegistries,
        unlockedPets: {_beavis},
        skillStates: {
          Skill.woodcutting: SkillState(
            xp: xp,
            masteryPoolXp: maxPool.toDouble(),
          ),
        },
      );
      // pets.js scaleChanceWithMasteryPool: interval *= 1 + progress / 100,
      // so a full pool doubles the chance.
      final base = ty.skillChance(intervalSeconds: 3, level: 99);
      final between = _FixedRandom(base * 1.5);
      expect(
        empty.rollSkillPets(
          Skill.woodcutting,
          intervalSeconds: 3,
          random: between,
        ),
        isEmpty,
      );
      expect(
        full.rollSkillPets(
          Skill.woodcutting,
          intervalSeconds: 3,
          random: between,
        ),
        [_ty],
      );
    });
  });

  group('skill action completion', () {
    test('woodcutting a tree can unlock the woodcutting pet', () {
      final normalTree = testRegistries.woodcuttingAction('Normal Tree');
      var state = GlobalState.empty(testRegistries);
      final random = _FixedRandom(0);
      state = state.startAction(normalTree, random: random);
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 30, random: random);
      expect(builder.state.unlockedPets, containsAll([_beavis, _ty]));
      expect(builder.changes.petsUnlocked, containsAll([_beavis, _ty]));
    });

    test('no pet is found without luck', () {
      final normalTree = testRegistries.woodcuttingAction('Normal Tree');
      var state = GlobalState.empty(testRegistries);
      final random = Random(1);
      state = state.startAction(normalTree, random: random);
      final builder = StateUpdateBuilder(state);
      // One completion at level 1 is a vanishingly small chance.
      consumeTicks(builder, 30, random: random);
      expect(builder.state.unlockedPets, isEmpty);
    });
  });

  // Player.rewardXPAndPetsForDamage rolls the pets of the skills a damaging
  // attack trains, with the player's attack interval.
  group('combat attacks', () {
    const bruce = MelvorId('melvorD:Bruce');
    const lilRon = MelvorId('melvorD:LilRon');
    const finn = MelvorId('melvorD:FinnTheCat');
    const monkey = MelvorId('melvorF:Monkey');
    const asura = MelvorId('melvorF:Asura');

    Set<MelvorId> petsAfterFight(Random random) {
      final state = GlobalState.test(
        testRegistries,
        attackStyle: AttackStyle.stab,
      ).startAction(testRegistries.combatAction('Plant'), random: Random(0));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 300, random: random);
      return builder.state.unlockedPets;
    }

    test('a stab attack can find the Attack and Hitpoints pets', () {
      // A fixed random of 0 hits every attack and wins every roll.
      final pets = petsAfterFight(_FixedRandom(0));
      expect(pets, containsAll([bruce, finn]));
      // Not trained by stab, no prayer active, no slayer task.
      expect(pets, isNot(contains(lilRon)));
      expect(pets, isNot(contains(monkey)));
      expect(pets, isNot(contains(asura)));
    });

    test('no combat pet is found without luck', () {
      expect(petsAfterFight(Random(1)), isEmpty);
    });
  });

  group('farming harvest', () {
    test('can find the farming pet', () {
      final crop = testRegistries.farming.crops.first;
      final plotId = testRegistries.farming.initialPlots().first;
      final seed = testRegistries.items.byId(crop.seedId);
      var state = GlobalState.empty(testRegistries).copyWith(
        inventory: Inventory.fromItems(testItems, [
          ItemStack(seed, count: crop.seedCost),
        ]),
      );
      state = state.plantCrop(plotId, crop, Random(0));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, crop.growthTicks + 10, random: _FixedRandom(0));
      final (harvested, changes) = builder.state.harvestCrop(
        plotId,
        _FixedRandom(0),
      );
      expect(harvested.unlockedPets, containsAll([_larry, _ty]));
      expect(changes.petsUnlocked, containsAll([_larry, _ty]));
    });
  });

  group('township', () {
    test('rolls 1 in 120 per hourly update', () {
      final state = GlobalState.empty(testRegistries);
      expect(state.rollTownshipPets(_FixedRandom(0.0083)), [_townshipPet]);
      expect(state.rollTownshipPets(_FixedRandom(0.0084)), isEmpty);
    });
  });

  group('Into the Abyss pets', () {
    late Registries abyss;

    setUpAll(() async {
      abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    });

    // Skill.rollForPets rolls a pet only if
    // pet.isCorrectRealmForPetDrop(action.realm): Esme lists only the
    // Abyssal realm.
    test('Esme is found only by abyssal Herblore', () {
      const esme = MelvorId('melvorItA:Esme');
      expect(abyss.pets.byId(esme).realms, {Realm.abyssal});
      expect(abyss.pets.byId(const MelvorId('melvorD:Beavis')).realms, isEmpty);

      final state = GlobalState.test(abyss);
      List<MelvorId> petsIn(Realm? realm) => [
        for (final (id, _) in state.skillPetChances(
          Skill.herblore,
          intervalSeconds: 3,
          realm: realm,
        ))
          id,
      ];
      expect(petsIn(Realm.melvor), isNot(contains(esme)));
      expect(petsIn(Realm.abyssal), contains(esme));
      expect(petsIn(null), contains(esme), reason: 'no action: any realm');
    });

    // PetManager.rollForSkillPet: Harvesting's chance uses its abyssal level.
    test("Harvesting's pet chance uses the abyssal level", () {
      final state = GlobalState.test(
        abyss,
        skillStates: {
          Skill.harvesting: SkillState(
            xp: 0,
            masteryPoolXp: 0,
            abyssalXp: startXpForAbyssalLevel(40),
          ),
        },
      );
      final (_, chance) = state
          .skillPetChances(
            Skill.harvesting,
            intervalSeconds: 3,
            realm: Realm.abyssal,
          )
          .single;
      final pet = abyss.pets.byId(const MelvorId('melvorItA:Harvesting'));
      expect(chance, pet.skillChance(intervalSeconds: 3, level: 40));
    });
  });
}
