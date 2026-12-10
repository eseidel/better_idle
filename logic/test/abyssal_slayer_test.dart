import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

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

  SlayerTaskCategory category(String id) =>
      abyss.slayer.taskCategories.byId(MelvorId(id));

  SlayerTaskCategory woe() => category('melvorItA:Woe');

  /// A player at 99 in every combat skill and Slayer, with [abyssalLevel]
  /// in each, holding an Abyssal weapon, with the Abyssal realm open and
  /// every abyssal area's entry requirements met.
  GlobalState abyssalPlayer({int abyssalLevel = 20}) {
    final sword = abyss.items.byId(const MelvorId('melvorItA:Abyssium_Sword'));
    var state = GlobalState.test(
      abyss,
      skillStates: {
        for (final skill in [
          Skill.hitpoints,
          Skill.attack,
          Skill.strength,
          Skill.defence,
          Skill.ranged,
          Skill.magic,
          Skill.slayer,
        ])
          skill: _skill(99, abyssalLevel),
      },
      equipment: const Equipment.empty()
          .equipGear(sword, EquipmentSlot.weapon)
          .$1,
      dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
    );
    for (final zone in <CombatZone>[
      ...abyss.combat.areas.all,
      ...abyss.slayer.areas.all,
    ]) {
      if (zone.rules.realm == Realm.abyssal) {
        state = state.meetingEntryRequirementsOf(zone);
      }
    }
    // Meeting the areas' requirements raised abyssal Slayer; put it back.
    return state.copyWith(
      skillStates: {
        ...state.skillStates,
        Skill.slayer: _skill(99, abyssalLevel),
      },
    );
  }

  group('data', () {
    test('loads the seven abyssal task categories', () {
      final abyssal = abyss.slayer.taskCategories.all
          .where((c) => c.realm == Realm.abyssal)
          .toList();
      expect(abyssal, hasLength(7));
      expect(abyssal.every((c) => c.isAbyssal), isTrue);
      expect(woe().abyssalLevel, 1);
      expect(woe().level, 99);
      expect(
        woe().monsterSelection,
        isA<AbyssSelection>().having(
          (s) => s.areaId,
          'areaId',
          const MelvorId('melvorItA:Depth1'),
        ),
      );
      expect(
        woe().currencyRewards.single.currency,
        Currency.abyssalSlayerCoins,
      );
    });

    test('base-game categories are not abyssal', () {
      final easy = category('melvorF:Easy');
      expect(easy.isAbyssal, isFalse);
      expect(easy.realm, Realm.melvor);
    });
  });

  group('canRollSlayerCategory (SlayerTaskMenuElement)', () {
    test('needs the realm open and both Slayer levels', () {
      final ready = abyssalPlayer(abyssalLevel: 1);
      expect(ready.canRollSlayerCategory(woe()), isTrue);
      // Decay needs abyssal Slayer 10.
      expect(ready.canRollSlayerCategory(category('melvorItA:Decay')), isFalse);

      final closed = ready.copyWith(dungeonCompletions: const {});
      expect(closed.canRollSlayerCategory(woe()), isFalse);

      // Woe also needs Slayer 99.
      final low = ready.copyWith(
        skillStates: {...ready.skillStates, Skill.slayer: _skill(98, 1)},
      );
      expect(low.canRollSlayerCategory(woe()), isFalse);
      expect(
        () => low.startSlayerTask(category: woe(), random: Random(0)),
        throwsArgumentError,
      );
    });
  });

  group('rolling (getMonsterSelection)', () {
    test('an Abyss task picks from its depth', () {
      final state = abyssalPlayer();
      final depth = abyss.combat.dungeons.byId(
        const MelvorId('melvorItA:Depth1'),
      );
      final monsters = state.slayerTaskMonsters(woe());
      expect(monsters, isNotEmpty);
      for (final monster in monsters) {
        expect(
          depth.monsterIds,
          contains(monster.id.localId),
          reason: monster.name,
        );
        expect(monster.canSlayer, isTrue);
      }
      final task = state.startSlayerTask(category: woe(), random: Random(1));
      expect(depth.monsterIds, contains(task.slayerTask!.monsterId));
    });

    test('a base-game task never asks for an abyssal monster', () {
      final state = abyssalPlayer();
      for (final c in abyss.slayer.taskCategories.all) {
        if (c.isAbyssal) continue;
        for (final monster in state.slayerTaskMonsters(c)) {
          final area = abyss.monsterArea(monster.id.localId);
          expect(area?.rules.realm ?? Realm.melvor, Realm.melvor);
        }
      }
    });

    test('only monsters whose area lets the player in', () {
      final locked = GlobalState.test(
        abyss,
        skillStates: {Skill.slayer: _skill(99, 1)},
        dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
      );
      final monsters = locked.slayerTaskMonsters(woe());
      for (final monster in monsters) {
        final area = abyss.monsterArea(monster.id.localId)!;
        expect(locked.meetsEntryRequirements(area), isTrue);
      }
    });
  });

  group('slayerTaskLength (getTaskLength)', () {
    test('an abyssal task is half to all its base plus 4 per level roll', () {
      final c = woe();
      final base = c.baseTaskLength;
      final lengths = {
        for (var seed = 0; seed < 200; seed++)
          rollSlayerTaskLength(
            c,
            level: 10,
            lengthModifier: 0,
            random: Random(seed),
          ),
      };
      expect(lengths.reduce(min), greaterThanOrEqualTo(base ~/ 2 + 4));
      expect(lengths.reduce(max), lessThanOrEqualTo(base + 40));
      // The spread is wider than the level roll alone.
      expect(lengths.reduce(max) - lengths.reduce(min), greaterThan(36));
    });

    test('a base-game task is its base plus 4 per level roll', () {
      final c = category('melvorF:Easy');
      for (var seed = 0; seed < 50; seed++) {
        final length = rollSlayerTaskLength(
          c,
          level: 10,
          lengthModifier: 0,
          random: Random(seed),
        );
        expect(
          length - c.baseTaskLength,
          isIn([4, 8, 12, 16, 20, 24, 28, 32, 36, 40]),
        );
      }
    });

    test('slayerTaskLength scales and floors (applyModifier)', () {
      final c = category('melvorF:Easy');
      final plain = rollSlayerTaskLength(
        c,
        level: 1,
        lengthModifier: 0,
        random: Random(0),
      );
      final longer = rollSlayerTaskLength(
        c,
        level: 1,
        lengthModifier: 25,
        random: Random(0),
      );
      expect(longer, (plain * 1.25).floor());
    });
  });

  test('an abyssal task extends by its abyssal Slayer level (extendTask)', () {
    final state = abyssalPlayer().copyWith(
      slayerTask: const SlayerTask(
        categoryId: MelvorId('melvorItA:Woe'),
        monsterId: MelvorId('melvorItA:AbyssalChicken'),
        killsRequired: 40,
        killsCompleted: 0,
      ),
      currencies: const {Currency.abyssalSlayerCoins: 2000},
    );
    final extended = state.extendSlayerTask();
    // extensionMultiplier 1 * (10 + 20 / 5).
    expect(extended.slayerTask!.killsRequired, 40 + 14);
  });

  group('SlayerKillXp (CombatManager.onEnemyDeath)', () {
    SlayerKillXp xp({
      bool inSlayerArea = false,
      bool inAbyssalArea = false,
      SlayerTaskCategory? task,
      DamageType damageType = DamageType.normal,
    }) => SlayerKillXp.of(
      maxHitpoints: 1000,
      numberMultiplier: 10,
      inSlayerArea: inSlayerArea,
      inAbyssalArea: inAbyssalArea,
      taskCategory: task,
      damageType: damageType,
    );

    test('a base task and slayer area pay Slayer XP', () {
      final easy = category('melvorF:Easy');
      expect(xp(task: easy).xp, 100);
      expect(xp(inSlayerArea: true).xp, 50);
      expect(xp(inSlayerArea: true, task: easy).xp, 150);
      expect(xp(inSlayerArea: true, task: easy).abyssalXp, 0);
      expect(xp().xp, 0);
    });

    test('an abyssal task and abyssal slayer area pay abyssal XP', () {
      final both = xp(
        inSlayerArea: true,
        inAbyssalArea: true,
        task: woe(),
        damageType: DamageType.abyssal,
      );
      expect(both.xp, 0);
      expect(both.abyssalXp, 200);
    });

    test('Eternal damage earns no slayer area XP, but task XP', () {
      final eternal = xp(
        inSlayerArea: true,
        inAbyssalArea: true,
        task: woe(),
        damageType: DamageType.eternal,
      );
      expect(eternal.abyssalXp, 100);
    });
  });

  test('a kill on an abyssal task trains abyssal Slayer', () {
    final chicken = abyss.combat.monsterById(
      const MelvorId('melvorItA:AbyssalChicken'),
    );
    final start = abyssalPlayer(abyssalLevel: 40)
        .copyWith(
          slayerTask: const SlayerTask(
            categoryId: MelvorId('melvorItA:Woe'),
            monsterId: MelvorId('melvorItA:AbyssalChicken'),
            killsRequired: 1000,
            killsCompleted: 0,
          ),
        )
        .startAction(chicken, random: Random(0));
    final builder = StateUpdateBuilder(start);
    consumeTicks(builder, 3000, random: Random(1));
    final end = builder.build();
    expect(end.slayerTask!.killsCompleted, greaterThan(0));
    final slayer = end.skillState(Skill.slayer);
    expect(
      slayer.abyssalXp,
      greaterThan(start.skillState(Skill.slayer).abyssalXp),
    );
    expect(slayer.xp, start.skillState(Skill.slayer).xp);
  });
}
