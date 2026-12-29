import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Ancient Relics (Atlas of Discovery's Ancient Relics mode): relics found
/// by training skills, and the modifiers they grant.
void main() {
  late Registries aod;

  setUpAll(() async {
    aod = await loadCachedRegistries(expansions: {Expansion.atlasOfDiscovery});
  });

  MelvorId relic(String name) => MelvorId('melvorAoD:$name');
  GameMode ancientRelicsMode() =>
      aod.gameModes.byId(const MelvorId('melvorAoD:AncientRelics'));
  AncientRelicSet woodcuttingSet() =>
      aod.ancientRelics.setFor(Skill.woodcutting, Realm.melvor)!;
  Set<MelvorId> woodcuttingRelics(List<int> numbers) => {
    for (final n in numbers) relic('WoodcuttingRelic$n'),
  };

  GlobalState stateWith({
    GameMode? gameMode,
    Set<MelvorId> foundRelics = const {},
    int woodcuttingLevel = 1,
  }) => GlobalState.test(
    aod,
    gameMode: gameMode ?? ancientRelicsMode(),
    foundRelics: foundRelics,
    // The mode starts every skill capped at 10; these tests level past it.
    levelCaps: const LevelCapState(standard: {Skill.woodcutting: 99}),
    skillStates: {
      Skill.woodcutting: SkillState(
        xp: startXpForLevel(woodcuttingLevel),
        masteryPoolXp: 0,
      ),
    },
  );

  num modifier(GlobalState state, String name, {Skill? skill}) =>
      state.modifierTable.sum(name, ModifierQuery(skillId: skill?.id));

  group('data', () {
    test('every skill has a set of five relics and a master relic', () {
      final set = woodcuttingSet();
      expect(set.drops.map((d) => d.relicId), [
        for (var n = 1; n <= 5; n++) relic('WoodcuttingRelic$n'),
      ]);
      expect(set.masterRelicId, relic('WoodcuttingRelic6'));
      expect(aod.ancientRelics.byId(set.masterRelicId).isMaster, isTrue);
      expect(set.levelUpUnlocks, [20, 99]);
      // Melvor's chance 0.0005 is a percentage.
      expect(set.drops.first.chance.calculate(), closeTo(0.000005, 1e-12));
    });

    test('skills come in the relic menu order', () {
      expect(aod.ancientRelics.skills.first, Skill.attack);
      expect(aod.ancientRelics.skills, contains(Skill.cartography));
    });

    test('the Ancient Relics mode allows relic drops; Standard does not', () {
      expect(ancientRelicsMode().allowAncientRelicDrops, isTrue);
      expect(aod.gameModes.standard.allowAncientRelicDrops, isFalse);
    });
  });

  group('modifiers', () {
    test('a found relic grants its modifiers', () {
      // WoodcuttingRelic1: masteryXP +50 for Woodcutting.
      expect(modifier(stateWith(), 'masteryXP', skill: Skill.woodcutting), 0);
      final found = stateWith(foundRelics: woodcuttingRelics([1]));
      expect(modifier(found, 'masteryXP', skill: Skill.woodcutting), 50);
    });

    test('the master relic applies once the other five are found', () {
      // Skill.addProvidedStats adds completedRelic when the set is complete.
      final four = stateWith(foundRelics: woodcuttingRelics([1, 2, 3, 4]));
      expect(modifier(four, 'treeCutLimit'), 0);
      final five = stateWith(foundRelics: woodcuttingRelics([1, 2, 3, 4, 5]));
      expect(modifier(five, 'treeCutLimit'), 1);
    });
  });

  group('finding by rolling', () {
    final noModifiers = StubModifierProvider();

    test('the first missing relic that rolls is the one found', () {
      // Skill.rollForAncientRelics: one relic per action, in set order.
      final state = stateWith(foundRelics: woodcuttingRelics([1]));
      expect(
        state.rollAncientRelic(
          Skill.woodcutting,
          Realm.melvor,
          level: 1,
          modifiers: noModifiers,
          random: FixedRandom(0),
        ),
        relic('WoodcuttingRelic2'),
      );
    });

    test('a miss finds nothing', () {
      expect(
        stateWith().rollAncientRelic(
          Skill.woodcutting,
          Realm.melvor,
          level: 1,
          modifiers: noModifiers,
          random: FixedRandom(0.000005),
        ),
        isNull,
      );
    });

    test('ancientRelicLocationChance scales the chance', () {
      // Skill.rollForAncientRelic: chance * (1 + modifier / 100).
      expect(
        stateWith().rollAncientRelic(
          Skill.woodcutting,
          Realm.melvor,
          level: 1,
          modifiers: StubModifierProvider({'ancientRelicLocationChance': 100}),
          random: FixedRandom(0.000008),
        ),
        relic('WoodcuttingRelic1'),
      );
    });

    test('Standard mode finds no relics', () {
      expect(
        stateWith(gameMode: aod.gameModes.standard).rollAncientRelic(
          Skill.woodcutting,
          Realm.melvor,
          level: 1,
          modifiers: noModifiers,
          random: FixedRandom(0),
        ),
        isNull,
      );
    });

    test('cutting a tree rolls for a relic', () {
      final tree = aod.woodcuttingAction('Normal Tree');
      final state = stateWith().startAction(tree, random: Random(0));
      final builder = StateUpdateBuilder(state);
      consumeTicks(
        builder,
        ticksFromDuration(tree.maxDuration),
        random: FixedRandom(0),
      );
      expect(builder.state.foundRelics, woodcuttingRelics([1]));
      // Recorded for the toast and the time-away summary.
      expect(builder.changes.relicsFound, woodcuttingRelics([1]));
    });
  });

  // AltMagic.action skips addCommonRewards, which rolls for relics.
  test('Alt. Magic never finds a relic', () {
    final spell = aod.altMagic.byId(const MelvorId('melvorF:JustLearning'))!;
    final base = stateWith().copyWith(
      skillStates: {
        Skill.magic: SkillState(xp: startXpForLevel(10), masteryPoolXp: 0),
      },
      levelCaps: const LevelCapState(standard: {Skill.magic: 99}),
    );
    final state = base
        .copyWith(
          inventory: Inventory.fromItems(aod.items, [
            for (final MapEntry(:key, :value)
                in base.effectiveInputs(spell).entries)
              ItemStack(aod.items.byId(key), count: value * 10),
          ]),
        )
        .startAction(spell, random: Random(0));
    final builder = StateUpdateBuilder(state);
    consumeTicks(
      builder,
      ticksFromDuration(spell.maxDuration),
      random: FixedRandom(0),
    );
    final after = builder.build();
    expect(after.skillState(Skill.magic).xp, greaterThan(startXpForLevel(10)));
    expect(after.foundRelics, isEmpty);
  });

  test('relicsFound merges, counts as a change and survives JSON', () {
    final relics = woodcuttingRelics([1, 2]);
    final first = const Changes.empty().recordingRelicsFound({relics.first});
    expect(first.isEmpty, isFalse);
    final merged = first.merge(
      const Changes.empty().recordingRelicsFound({relics.last}),
    );
    expect(merged.relicsFound, relics);
    expect(Changes.fromJson(merged.toJson()).relicsFound, relics);
  });

  group('finding in Farming and combat', () {
    // Farming.harvestPlot calls rollForAncientRelics(recipe.level,
    // recipe.realm) on every harvest.
    test('a harvest rolls for a Farming relic', () {
      final crop = aod.farming.cropById(
        ActionId(Skill.farming.id, const MelvorId('melvorD:Potatoes')),
      )!;
      final plot = aod.farming
          .plotsForCategory(const MelvorId('melvorD:Allotment'))
          .first;
      final state = GlobalState.test(
        aod,
        gameMode: ancientRelicsMode(),
        unlockedPlots: {plot.id},
        plotStates: {
          plot.id: PlotState(cropId: crop.id, growthTicksRemaining: 0),
        },
      );
      final (harvested, changes) = state.harvestCrop(plot.id, FixedRandom(0));
      expect(harvested.foundRelics, {relic('FarmingRelic1')});
      expect(changes.relicsFound, {relic('FarmingRelic1')});
    });

    // Player.rewardXPAndPetsForDamage rolls each skill's marks and relics
    // in manager.areaRealm: the selected area's realm, or Melvor's with no
    // area (CombatManager.areaRealm). Abyssal areas aren't loaded yet
    // (withoutUnsupportedContent), so this one is made up.
    test('a fight rolls in its area realm', () {
      const abyssalMonster = MelvorId('test:AbyssalMonster');
      final registries = Registries.test(
        combat: CombatRegistry(
          monsters: const [],
          areas: CombatAreaRegistry(const [
            CombatArea(
              id: MelvorId('test:AbyssalArea'),
              name: 'Abyssal Area',
              monsterIds: [abyssalMonster],
              rules: ZoneCombatRules(realm: Realm.abyssal),
            ),
          ]),
          dungeons: DungeonRegistry(const []),
          strongholds: StrongholdRegistry(const []),
        ),
      );
      GlobalState fighting(MelvorId monsterId) => GlobalState.test(
        registries,
        activeActivity: CombatActivity(
          context: MonsterCombatContext(monsterId: monsterId),
          progress: const CombatProgressState(
            monsterHp: 10,
            playerAttackTicksRemaining: 10,
            monsterAttackTicksRemaining: 10,
          ),
          progressTicks: 0,
          totalTicks: 10,
        ),
      );
      expect(fighting(abyssalMonster).fightRealm, Realm.abyssal);
      // A monster fought outside any area, and no fight at all.
      expect(fighting(const MelvorId('test:Loner')).fightRealm, Realm.melvor);
      expect(GlobalState.test(registries).fightRealm, Realm.melvor);
    });
  });

  group('finding by levelling', () {
    test('reaching level 20 hands over one missing relic', () {
      // Skill.unlockAncientRelicsOnLevelUp: one per levelUpUnlocks entry.
      final state = stateWith(
        woodcuttingLevel: 19,
        foundRelics: woodcuttingRelics([1, 2]),
      );
      final levelled = state.addSkillXp(
        Skill.woodcutting,
        startXpForLevel(20) - startXpForLevel(19),
      );
      final gained = levelled.foundRelics.difference(state.foundRelics);
      expect(gained, hasLength(1));
      expect(woodcuttingRelics([3, 4, 5]), containsAll(gained));
    });

    test('the pick is the same every time', () {
      final state = stateWith(woodcuttingLevel: 19);
      List<MelvorId> pick() => state.relicsUnlockedByLevelUp(
        Skill.woodcutting,
        oldLevel: 19,
        newLevel: 20,
      );
      expect(pick(), pick());
    });

    test('crossing both unlock levels hands over two', () {
      expect(
        stateWith().relicsUnlockedByLevelUp(
          Skill.woodcutting,
          oldLevel: 1,
          newLevel: 99,
        ),
        hasLength(2),
      );
    });

    test('Standard mode hands over none', () {
      expect(
        stateWith(gameMode: aod.gameModes.standard).relicsUnlockedByLevelUp(
          Skill.woodcutting,
          oldLevel: 19,
          newLevel: 20,
        ),
        isEmpty,
      );
    });
  });

  test('found relics survive a save and load', () {
    final state = stateWith(foundRelics: woodcuttingRelics([1, 3]));
    final loaded = GlobalState.fromJson(aod, state.toJson());
    expect(loaded.foundRelics, state.foundRelics);
  });
}
