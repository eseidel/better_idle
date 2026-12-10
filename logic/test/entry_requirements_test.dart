import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Entry requirements gate every place the player fights (Melvor:
/// `CombatManager.checkAreaEntryRequirements`, called from `selectMonster`,
/// `selectDungeon` and `selectStronghold`).
void main() {
  setUpAll(loadTestRegistries);

  MelvorId id(String raw) => MelvorId.fromJson(raw);
  Dungeon dungeon(String raw) => testRegistries.dungeons.byId(id(raw));
  SlayerArea slayerArea(String raw) =>
      testRegistries.slayer.areas.byId(id(raw))!;

  group('strongholds', () {
    late Stronghold undead;
    setUpAll(() {
      undead = testRegistries.strongholds.byId(
        id('melvorF:StrongholdOfTheUndead'),
      );
    });

    test('parse a Slayer level and dungeon completions', () {
      expect(undead.entryRequirements, [
        const SkillLevelRequirement(skill: Skill.slayer, level: 10),
        DungeonCompletionRequirement(
          dungeonId: id('melvorD:Undead_Graveyard'),
          count: 25,
        ),
      ]);
    });

    test('refuse to start until every requirement is met', () {
      final fresh = GlobalState.test(testRegistries);
      expect(fresh.unmetEntryRequirements(undead), hasLength(2));
      expect(
        () => fresh.startStronghold(undead, random: Random(0)),
        throwsStateError,
      );

      // One short of the 25 clears is still locked.
      final almost = fresh
          .meetingEntryRequirementsOf(undead)
          .copyWith(dungeonCompletions: {id('melvorD:Undead_Graveyard'): 24});
      expect(almost.unmetEntryRequirements(undead), [
        undead.entryRequirements.last,
      ]);

      final ready = fresh.meetingEntryRequirementsOf(undead);
      expect(ready.meetsEntryRequirements(undead), isTrue);
      expect(
        ready.startStronghold(undead, random: Random(0)).activeActivity,
        isA<CombatActivity>(),
      );
    });
  });

  group('dungeons', () {
    test('without requirements start right away', () {
      final coop = dungeon('melvorD:Chicken_Coop');
      expect(coop.entryRequirements, isEmpty);
      expect(
        GlobalState.test(
          testRegistries,
        ).startDungeon(coop, random: Random(0)).activeActivity,
        isA<CombatActivity>(),
      );
    });

    test('fold the unlock requirement in, without repeats', () {
      // Air God: unlock and entry both ask for one Volcanic Cave clear.
      expect(dungeon('melvorF:Air_God_Dungeon').entryRequirements, [
        DungeonCompletionRequirement(
          dungeonId: id('melvorD:Volcanic_Cave'),
          count: 1,
        ),
      ]);
      // Into the Mist: unlocked by the Fire God Dungeon, entered at Slayer 90.
      expect(dungeon('melvorF:Into_the_Mist').entryRequirements, [
        DungeonCompletionRequirement(
          dungeonId: id('melvorF:Fire_God_Dungeon'),
          count: 1,
        ),
        const SkillLevelRequirement(skill: Skill.slayer, level: 90),
      ]);
    });

    test('refuse to start when locked', () {
      final mist = dungeon('melvorF:Into_the_Mist');
      final fresh = GlobalState.test(testRegistries);
      expect(
        () => fresh.startDungeon(mist, random: Random(0)),
        throwsStateError,
      );
      expect(
        fresh
            .meetingEntryRequirementsOf(mist)
            .startDungeon(mist, random: Random(0))
            .activeActivity,
        isA<CombatActivity>(),
      );
    });
  });

  group('monsters', () {
    test('in a locked slayer area cannot be fought directly', () {
      final cave = slayerArea('melvorF:Strange_Cave');
      final monster = testRegistries.combat.monsterById(cave.monsterIds.first);
      expect(testRegistries.monsterArea(monster.id.localId), same(cave));
      expect(
        () => GlobalState.test(
          testRegistries,
        ).startAction(monster, random: Random(0)),
        throwsStateError,
      );
    });

    test('in an open combat area can be fought', () {
      final area = testRegistries.combatAreas.all.first;
      expect(area.entryRequirements, isEmpty);
      final monster = testRegistries.combat.monsterById(area.monsterIds.first);
      expect(
        GlobalState.test(
          testRegistries,
        ).startAction(monster, random: Random(0)).activeActivity,
        isA<CombatActivity>(),
      );
    });

    test('dungeon-only monsters have no area', () {
      final coop = dungeon('melvorD:Chicken_Coop');
      final bossId = coop.monsterIds.last;
      expect(testRegistries.monsterArea(bossId), isNull);
    });
  });

  test('slayer tasks never roll a monster behind a locked area '
      '(slayer.js getMonsterSelection)', () {
    final state = GlobalState.test(testRegistries);
    final easy = testRegistries.slayer.taskCategories.all.first;
    final rolled = <MelvorId>{
      for (var seed = 0; seed < 300; seed++)
        state.rollSlayerTask(category: easy, random: Random(seed))!.monsterId,
    };
    expect(rolled, isNotEmpty);
    for (final monsterId in rolled) {
      final area = testRegistries.monsterArea(monsterId);
      if (area == null) continue;
      expect(
        state.meetsEntryRequirements(area),
        isTrue,
        reason: '$monsterId is in ${area.name}',
      );
    }
    // Strange Cave (Slayer 10 and a Mirror Shield) has easy monsters, so
    // the filter is doing work here.
    final cave = slayerArea('melvorF:Strange_Cave');
    expect(rolled.intersection(cave.monsterIds.toSet()), isEmpty);
  });

  group('SlayerItemRequirement', () {
    Item itemWithModifier(String name) => testRegistries.items.all.firstWhere(
      (item) => item.modifiers.modifiers.any((m) => m.name == name),
    );

    GlobalState wearing(Item item) => GlobalState.test(
      testRegistries,
      equipment: Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {item.validSlots.first: item},
      ),
    );

    test('learns its area Slayer level', () {
      final cave = slayerArea('melvorF:Strange_Cave');
      final req = cave.entryRequirements
          .whereType<SlayerItemRequirement>()
          .single;
      expect(req.areaSlayerLevel, 10);
    });

    test('bypassSlayerItems waives it only below Slayer level 100 '
        '(SlayerItemRequirement.isMet)', () {
      final cape = itemWithModifier('bypassSlayerItems');
      final state = wearing(cape);
      final shield = id('melvorF:Mirror_Shield');
      expect(
        SlayerItemRequirement(itemId: shield, areaSlayerLevel: 99).isMet(state),
        isTrue,
      );
      expect(
        SlayerItemRequirement(
          itemId: shield,
          areaSlayerLevel: 100,
        ).isMet(state),
        isFalse,
      );
    });

    test('is met by wearing the item', () {
      final shield = testRegistries.items.byId(id('melvorF:Mirror_Shield'));
      expect(
        SlayerItemRequirement(itemId: shield.id).isMet(wearing(shield)),
        isTrue,
      );
      expect(
        SlayerItemRequirement(
          itemId: shield.id,
        ).isMet(GlobalState.test(testRegistries)),
        isFalse,
      );
    });
  });

  // Melvor: CombatManager.isCurrentDamageTypeDisallowed, checked by
  // selectMonster, selectDungeon, selectStronghold and selectEventArea.
  group('allowed damage types', () {
    final abyssalSword = Item(
      id: id('melvorD:Test_Abyssal_Sword'),
      name: 'Abyssal Sword',
      itemType: 'Weapon',
      sellsFor: 0,
      validSlots: const [EquipmentSlot.weapon],
      attackType: AttackType.melee,
      damageType: DamageType.abyssal,
      equipmentStats: const EquipmentStats({'attackSpeed': 2400}),
    );

    GlobalState dealingAbyssal(CombatZone zone) => GlobalState.test(
      testRegistries,
      equipment: Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {EquipmentSlot.weapon: abyssalSword},
      ),
    ).meetingEntryRequirementsOf(zone);

    test('parse from allowedDamageTypeIDs', () {
      expect(dungeon('melvorD:Chicken_Coop').rules.allowedDamageTypes, {
        DamageType.normal,
      });
      expect(
        testRegistries.strongholds
            .byId(id('melvorF:StrongholdOfTheUndead'))
            .rules
            .allowedDamageTypes,
        {DamageType.normal},
      );
      expect(
        slayerArea('melvorF:Perilous_Peaks').rules.allowedDamageTypes,
        isNull,
      );
    });

    test('a dungeon refuses a disallowed damage type', () {
      final coop = dungeon('melvorD:Chicken_Coop');
      final state = dealingAbyssal(coop);
      expect(state.playerDamageType, DamageType.abyssal);
      expect(state.allowsPlayerDamageType(coop), isFalse);
      expect(
        () => state.startDungeon(coop, random: Random(0)),
        throwsStateError,
      );

      final unarmed = GlobalState.test(
        testRegistries,
      ).meetingEntryRequirementsOf(coop);
      expect(unarmed.allowsPlayerDamageType(coop), isTrue);
      expect(
        unarmed.startDungeon(coop, random: Random(0)).activeActivity,
        isA<CombatActivity>(),
      );
    });

    test('the Impending Darkness event needs Normal damage to start', () {
      final eventDungeon = dungeon('melvorF:Impending_Darkness');
      expect(
        () => dealingAbyssal(
          eventDungeon,
        ).startDungeon(eventDungeon, random: Random(0)),
        throwsStateError,
      );
    });

    test('a stronghold refuses a disallowed damage type', () {
      final undead = testRegistries.strongholds.byId(
        id('melvorF:StrongholdOfTheUndead'),
      );
      expect(
        () => dealingAbyssal(undead).startStronghold(undead, random: Random(0)),
        throwsStateError,
      );
    });

    test('an area allowing any damage type lets every type in', () {
      final coop = dungeon('melvorD:Chicken_Coop');
      final peaks = slayerArea('melvorF:Perilous_Peaks');
      expect(dealingAbyssal(coop).allowsPlayerDamageType(peaks), isTrue);
    });
  });

  test('unknown requirement types keep the place locked', () {
    final reqs = ShopRequirement.parseEntryRequirements(const [
      {
        'type': 'AbyssDepthCompletion',
        'depthID': 'melvorItA:Depth1',
        'count': 1,
      },
    ], namespace: 'melvorItA');
    expect(reqs.single, isA<UnsupportedRequirement>());
    expect(reqs.single.isMet(GlobalState.test(testRegistries)), isFalse);
  });
}
