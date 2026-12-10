import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

const _level99 = SkillState(xp: 13034431, masteryPoolXp: 0);
const Map<Skill, SkillState> _strong = {
  Skill.hitpoints: _level99,
  Skill.attack: _level99,
  Skill.strength: _level99,
  Skill.defence: _level99,
  Skill.slayer: _level99,
};

/// A state mid-fight in [context].
GlobalState _fighting(
  Registries registries,
  CombatContext context, {
  Map<Skill, SkillState> skillStates = _strong,
}) => GlobalState.test(
  registries,
  skillStates: skillStates,
  activeActivity: CombatActivity(
    context: context,
    progress: const CombatProgressState(
      monsterHp: 100,
      playerAttackTicksRemaining: 10,
      monsterAttackTicksRemaining: 10,
    ),
    progressTicks: 0,
    totalTicks: 10,
  ),
);

List<String> _names(List<CombatPassive> passives) => [
  for (final passive in passives) passive.id.localId,
];

/// Area passives (`CombatManager.getPassivesForMonster`,
/// `computeUnsavedPassives` and `BaseManager.addAreaEffect`).
void main() {
  setUpAll(loadTestRegistries);

  group('dungeons', () {
    late Dungeon mist;
    late SequenceCombatContext context;

    setUp(() {
      mist = testRegistries.combat.dungeons.byId(
        const MelvorId('melvorF:Into_the_Mist'),
      );
      context = SequenceCombatContext(
        sequenceType: SequenceType.dungeon,
        sequenceId: mist.id,
        currentMonsterIndex: 0,
        monsterIds: mist.monsterIds,
      );
    });

    test("Into the Mist's non-boss monsters are Afflicted, its bosses not", () {
      expect(mist.nonBossPassiveIds, [const MelvorId('melvorF:Afflicted')]);
      final state = _fighting(testRegistries, context);
      final pool = testRegistries
          .combat
          .randomMonsterPools[CombatRegistry.randomItmMonsterId]!;
      final minion = pool
          .map(testRegistries.combat.monsterById)
          .firstWhere((m) => !m.isBoss);
      final boss = testRegistries.combat.monsterById(mist.monsterIds.last);
      expect(boss.isBoss, isTrue);
      expect(_names(state.enemyAreaPassives(minion)), ['Afflicted']);
      expect(state.enemyAreaPassives(boss), isEmpty);
    });

    test("Afflicted's resistance reaches the monster's stats", () {
      final state = _fighting(testRegistries, context);
      final pool = testRegistries
          .combat
          .randomMonsterPools[CombatRegistry.randomItmMonsterId]!;
      final minion = pool
          .map(testRegistries.combat.monsterById)
          .firstWhere((m) => !m.isBoss);
      final area = state.enemyAreaPassives(minion);
      final plain = MonsterCombatStats.fromAction(minion, numberMultiplier: 10);
      final afflicted = MonsterCombatStats.fromAction(
        minion,
        areaPassives: area,
        numberMultiplier: 10,
      );
      expect(afflicted.damageReduction, greaterThan(plain.damageReduction));
      // Cached per monster and passive set, not per list.
      expect(
        MonsterCombatStats.fromAction(
          minion,
          areaPassives: [...area],
          numberMultiplier: 10,
        ),
        same(afflicted),
      );
    });
  });

  test('stronghold tiers give every monster their passives and the boss '
      'its own', () {
    final stronghold = testRegistries.combat.strongholds.byId(
      const MelvorId('melvorF:StrongholdOfTheUndead'),
    );
    final state = _fighting(
      testRegistries,
      SequenceCombatContext(
        sequenceType: SequenceType.stronghold,
        sequenceId: stronghold.id,
        currentMonsterIndex: 0,
        monsterIds: stronghold.monsterIds,
        strongholdTier: StrongholdTier.augmented,
      ),
    );
    final first = testRegistries.combat.monsterById(
      stronghold.monsterIds.first,
    );
    final boss = testRegistries.combat.monsterById(stronghold.monsterIds.last);
    expect(_names(state.enemyAreaPassives(first)), [
      'UndeadI',
      'AugmentedStrongholdBuff',
      'StrongholdDamageModifier35',
    ]);
    expect(_names(state.enemyAreaPassives(boss)), [
      'StrongholdBossBuff',
      'UndeadI',
      'AugmentedStrongholdBuff',
      'StrongholdDamageModifier35',
    ]);
  });

  test('a single monster fight has no area passives', () {
    final monster = testRegistries.combat.monsters.first;
    final state = _fighting(
      testRegistries,
      MonsterCombatContext(monsterId: monster.id.localId),
    );
    expect(state.enemyAreaPassives(monster), isEmpty);
  });

  group('slayer area effects', () {
    SlayerAreaCombatContext inArea(SlayerArea area) => SlayerAreaCombatContext(
      slayerAreaId: area.id,
      monsterId: area.monsterIds.first,
    );

    test("Toxic Swamps' enemies poison on hit, scaled by magnitude", () {
      final area = testRegistries.slayer.areas.byId(
        const MelvorId('melvorF:ToxicSwamps'),
      )!;
      final monster = testRegistries.combat.monsterById(area.monsterIds.first);
      final state = _fighting(testRegistries, inArea(area));
      final passive = state.enemyAreaPassives(monster).single;
      final applicator = passive.applicators.single;
      expect(applicator.chance, 100); // 1% per point x 100.
      expect(applicator.appliesWhen, ApplicatorTrigger.hitWithAttack);
      // The same passive every time, so monster stats stay cached.
      expect(state.enemyAreaPassives(monster).single, same(passive));
      // The player is not given the enemy's effect.
      final provider = state.createCombatModifierProvider(
        conditionContext: ConditionContext.empty,
      );
      expect(provider.slayerAreaEffect, isNull);
    });

    test('enemies in Toxic Swamps poison the player in a fight', () {
      final area = testRegistries.slayer.areas.byId(
        const MelvorId('melvorF:ToxicSwamps'),
      )!;
      final monster = testRegistries.combat.monsterById(area.monsterIds.first);
      final state = GlobalState.test(
        testRegistries,
        skillStates: _strong,
      ).startSlayerAreaCombat(area: area, monster: monster, random: Random(0));
      final builder = StateUpdateBuilder(state);
      var poisoned = false;
      for (var i = 0; i < 200 && !poisoned; i++) {
        consumeTicks(builder, 5, random: Random(i));
        final effects = builder.state.combatProgress?.effects.player;
        poisoned =
            effects?.effects.any(
              (e) => e.effectId == const MelvorId('melvorD:Poison'),
            ) ??
            false;
      }
      expect(poisoned, isTrue);
    });

    group('Throne of the Herald', () {
      late Registries throne;

      setUpAll(() async {
        throne = await loadCachedRegistries(
          expansions: {Expansion.throneOfTheHerald},
        );
      });

      SlayerArea area(String id) =>
          throne.slayer.areas.byId(MelvorId('melvorTotH:$id'))!;
      CombatAction firstMonster(SlayerArea area) =>
          throne.combat.monsterById(area.monsterIds.first);

      test("Golden Cloud Mountains' enemies lifesteal", () {
        final golden = area('GoldenCloudMountains');
        final state = _fighting(throne, inArea(golden));
        final passive = state.enemyAreaPassives(firstMonster(golden)).single;
        expect(passive.modifiers.byName('lifesteal')!.totalValue, 300);
      });

      test("Jungle Labyrinth's enemies deadly-poison a poisoned player", () {
        final jungle = area('JungleLabyrinth');
        final state = _fighting(throne, inArea(jungle));
        final applicator = state
            .enemyAreaPassives(firstMonster(jungle))
            .single
            .applicators
            .single;
        expect(applicator.chance, 150);
        expect(
          (applicator.condition! as ModifierApplicatorCondition).condition,
          isA<CombatEffectGroupCondition>(),
        );
      });

      test("Foggy Lake's damage taken counts only while asleep", () {
        final foggy = area('FoggyLake');
        final state = _fighting(throne, inArea(foggy));
        final provider = state.createCombatModifierProvider(
          conditionContext: ConditionContext.empty,
        );
        expect(provider.slayerAreaEffect!.magnitude, 150);
        expect(provider.getModifier('damageTaken'), 0);
        expect(
          provider.effectGroupModifier('damageTaken', {
            const MelvorId('melvorD:Sleep'),
          }),
          150,
        );
        expect(state.enemyAreaPassives(firstMonster(foggy)), isEmpty);
      });

      test("Forsaken Tundra slows the player's attacks", () {
        final tundra = area('ForsakenTundra');
        final state = _fighting(throne, inArea(tundra));
        final provider = state.createCombatModifierProvider(
          conditionContext: ConditionContext.empty,
        );
        expect(provider.getModifier('attackInterval'), 150);
      });
    });
  });
}
