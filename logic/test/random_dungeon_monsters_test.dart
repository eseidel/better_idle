import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

CombatAction _monster(String name) => CombatAction(
  id: ActionId.test(Skill.combat, name),
  name: name,
  levels: const MonsterLevels(
    hitpoints: 1,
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
);

void main() {
  setUpAll(loadTestRegistries);

  group('Into the Mist', () {
    late Dungeon intoTheMist;

    setUp(() {
      intoTheMist = testRegistries.combat.dungeons.all.firstWhere(
        (d) => d.name == 'Into the Mist',
      );
    });

    test('loads the itmMonsters pool for the RandomITM placeholder', () {
      final pool = testRegistries
          .combat
          .randomMonsterPools[CombatRegistry.randomItmMonsterId];
      expect(pool, hasLength(50));
      // Every pool entry is a real monster.
      for (final id in pool!) {
        expect(testRegistries.combat.monsterById(id).name, isNotEmpty);
      }
    });

    test('starting a run fills every random slot from the pool', () {
      final pool = testRegistries
          .combat
          .randomMonsterPools[CombatRegistry.randomItmMonsterId]!;
      final state = GlobalState.test(testRegistries)
          .meetingEntryRequirementsOf(intoTheMist)
          .startDungeon(intoTheMist, random: Random(1));

      final context =
          (state.activeActivity! as CombatActivity).context
              as SequenceCombatContext;
      expect(context.monsterIds, hasLength(intoTheMist.monsterIds.length));
      for (var i = 0; i < context.monsterIds.length; i++) {
        final slot = intoTheMist.monsterIds[i];
        if (slot == CombatRegistry.randomItmMonsterId) {
          expect(pool, contains(context.monsterIds[i]));
        } else {
          // The fixed bosses at the end are kept.
          expect(context.monsterIds[i], slot);
        }
      }
      expect(state.currentActionId!.localId, context.monsterIds.first);
    });
  });

  group('Lair of the Spider Queen', () {
    late Registries throne;
    late Dungeon lair;

    setUpAll(() async {
      throne = await loadCachedRegistries(
        expansions: {Expansion.throneOfTheHerald},
      );
      lair = throne.combat.dungeons.byId(
        const MelvorId('melvorTotH:Lair_of_the_Spider_Queen'),
      );
    });

    test('loads the spiderLairMonsters pool for its placeholder', () {
      final pool = throne
          .combat
          .randomMonsterPools[CombatRegistry.randomSpiderLairMonsterId];
      expect(pool, hasLength(6));
      for (final id in pool!) {
        expect(throne.combat.monsterById(id).name, contains('Spider'));
      }
    });

    test('starting a run draws every spider slot from the pool', () {
      final pool = throne
          .combat
          .randomMonsterPools[CombatRegistry.randomSpiderLairMonsterId]!;
      // The lair opens once the Lightning Region is cleared.
      final state = GlobalState.test(
        throne,
        dungeonCompletions: {const MelvorId('melvorTotH:Lightning_Region'): 1},
      ).startDungeon(lair, random: Random(1));

      final context =
          (state.activeActivity! as CombatActivity).context
              as SequenceCombatContext;
      expect(context.monsterIds.take(19), everyElement(isIn(pool)));
      expect(context.monsterIds.last, const MelvorId('melvorTotH:SpiderQueen'));
    });

    test('the base game has no spider pool', () {
      expect(
        testRegistries.combat.randomMonsterPools.keys,
        isNot(contains(CombatRegistry.randomSpiderLairMonsterId)),
      );
    });
  });

  group('CombatRegistry.rollMonsterIds', () {
    const placeholder = MelvorId('test:Random');
    final a = _monster('A');
    final b = _monster('B');
    final registry = CombatRegistry.test(
      [a, b],
      randomMonsterPools: {
        placeholder: [a.id.localId, b.id.localId],
      },
    );

    test('returns the same list when there are no placeholders', () {
      final ids = [a.id.localId, b.id.localId];
      expect(registry.rollMonsterIds(ids, Random(0)), same(ids));
    });

    test('draws each placeholder independently from its pool', () {
      final rolled = registry.rollMonsterIds(
        List.filled(40, placeholder),
        Random(0),
      );
      expect(rolled.toSet(), {a.id.localId, b.id.localId});
    });
  });

  test('each new run re-rolls the random slots', () {
    const placeholder = MelvorId('test:Random');
    final a = _monster('A');
    final b = _monster('B');
    const dungeon = Dungeon(
      id: MelvorId('test:Mist'),
      name: 'Mist',
      monsterIds: [placeholder],
      dropBones: false,
    );
    final registries = Registries.test(
      actions: [a, b],
      combat: CombatRegistry(
        monsters: [a, b],
        areas: CombatAreaRegistry(const []),
        dungeons: DungeonRegistry(const [dungeon]),
        strongholds: StrongholdRegistry(const []),
        randomMonsterPools: {
          placeholder: [a.id.localId, b.id.localId],
        },
      ),
    );
    const level99 = SkillState(xp: 13034431, masteryPoolXp: 0);
    final state = GlobalState.test(
      registries,
      skillStates: const {
        Skill.hitpoints: level99,
        Skill.attack: level99,
        Skill.strength: level99,
        Skill.defence: level99,
      },
    ).startDungeon(dungeon, random: Random(0));

    final builder = StateUpdateBuilder(state);
    consumeTicks(builder, 3000, random: Random(3));
    final after = builder.build();

    final kills = after.statistics;
    expect(after.dungeonCompletions[dungeon.id], greaterThan(2));
    // Both pool monsters were drawn across the runs.
    expect(kills.monsterKillCount(a.id.localId), greaterThan(0));
    expect(kills.monsterKillCount(b.id.localId), greaterThan(0));
    final context =
        (after.activeActivity! as CombatActivity).context
            as SequenceCombatContext;
    expect(context.monsterIds.single, isNot(placeholder));
  });
}
