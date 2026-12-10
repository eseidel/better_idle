import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

/// Ancient Relics' level caps: where they start, how dungeons raise them,
/// and the player's picks among random increases (gamemode.js
/// `SkillLevelCapIncrease`, game.js `Game.increaseSkillLevelCaps`).
void main() {
  late Registries aod;

  setUpAll(() async {
    aod = await loadCachedRegistries(expansions: {Expansion.atlasOfDiscovery});
  });

  GameMode ancientRelics() =>
      aod.gameModes.byId(const MelvorId('melvorAoD:AncientRelics'));
  const pre99 = MelvorId('melvorAoD:Pre99Dungeons');

  GlobalState complete(GlobalState state, String dungeon) {
    final builder = StateUpdateBuilder(state)
      ..incrementSequenceCompletion(SequenceType.dungeon, MelvorId(dungeon));
    return builder.state;
  }

  GlobalState afterChickenCoop() => complete(
    GlobalState.empty(aod, gameMode: ancientRelics()),
    'melvorD:Chicken_Coop',
  );

  test('the mode can be chosen', () {
    expect(ancientRelics().isSelectable, isTrue);
    expect(ancientRelics().allowXPOverLevelCap, isFalse);
  });

  test('every skill starts capped at 10', () {
    // Gamemode.defaultInitialLevelCap: 10.
    final state = GlobalState.empty(aod, gameMode: ancientRelics());
    expect(state.levelCapFor(Skill.woodcutting), 10);
    expect(state.skillState(Skill.woodcutting).levelCap, 10);
    expect(state.skillState(Skill.hitpoints).levelCap, 10);
    final standard = GlobalState.empty(aod);
    expect(standard.skillState(Skill.woodcutting).levelCap, 99);
  });

  test('XP stops at the level cap', () {
    // Skill.capXPForGamemode: allowXPOverLevelCap is false.
    final state = GlobalState.empty(
      aod,
      gameMode: ancientRelics(),
    ).addSkillXp(Skill.woodcutting, startXpForLevel(50));
    final woodcutting = state.skillState(Skill.woodcutting);
    expect(woodcutting.xp, startXpForLevel(11) - 1);
    expect(woodcutting.skillLevel, 10);
  });

  test('a dungeon raises the fixed caps and offers random picks', () {
    // Pre99Dungeons set 0: Chicken Coop gives combat skills +5 and five
    // picks of +15 among the others.
    final state = afterChickenCoop();
    expect(state.levelCapFor(Skill.attack), 15);
    expect(state.skillState(Skill.hitpoints).levelCap, 15);
    expect(state.levelCapFor(Skill.woodcutting), 10);
    final next = state.nextLevelCapChoice!;
    expect(next.increase.id, pre99);
    expect(next.choice.left, 5);
    expect(next.choice.options, hasLength(2));
    for (final skill in next.choice.options) {
      expect(next.increase.randomIncreaseFor(skill), isNotNull);
    }
    // Completing it again gives nothing more.
    final again = complete(state, 'melvorD:Chicken_Coop');
    expect(again.levelCapFor(Skill.attack), 15);
    expect(again.nextLevelCapChoice!.choice.left, 5);
  });

  test('the options are the same every time', () {
    expect(
      afterChickenCoop().nextLevelCapChoice!.choice.options,
      afterChickenCoop().nextLevelCapChoice!.choice.options,
    );
  });

  test('picking raises that skill and offers the next pick', () {
    // Game.selectRandomLevelCapIncrease.
    final state = afterChickenCoop();
    final skill = state.nextLevelCapChoice!.choice.options.first;
    final increase = aod.levelCapIncreases.byId(pre99)!;
    expect(state.levelCapChoicePreview(increase, skill), (
      current: 10,
      next: skill == Skill.cartography || skill == Skill.archaeology ? 30 : 25,
    ));
    final picked = state.choosingLevelCapIncrease(pre99, skill);
    expect(picked.levelCapFor(skill), greaterThan(10));
    expect(picked.skillState(skill).levelCap, picked.levelCapFor(skill));
    final next = picked.nextLevelCapChoice!.choice;
    expect(next.left, 4);
    expect(next.options, hasLength(2));
  });

  test('a skill that is not offered cannot be picked', () {
    final state = afterChickenCoop();
    final offered = state.nextLevelCapChoice!.choice.options;
    final other = aod.levelCapIncreases
        .byId(pre99)!
        .randomIncreases
        .map((r) => r.skill)
        .firstWhere((s) => !offered.contains(s));
    expect(
      () => state.choosingLevelCapIncrease(pre99, other),
      throwsStateError,
    );
  });

  test('the last pick clears the choice', () {
    var state = afterChickenCoop();
    for (var i = 0; i < 5; i++) {
      final skill = state.nextLevelCapChoice!.choice.options.first;
      state = state.choosingLevelCapIncrease(pre99, skill);
    }
    expect(state.nextLevelCapChoice, isNull);
  });

  test('Impending Darkness lifts every cap to 100', () {
    // ImpendingDarknessSet100's setIncreases; without Throne of the Herald
    // the game's own cap of 99 still applies (Skill.currentLevelCap).
    final state = complete(
      GlobalState.empty(aod, gameMode: ancientRelics()),
      'melvorF:Impending_Darkness',
    );
    expect(state.levelCaps.standard[Skill.woodcutting], 100);
    expect(state.levelCapFor(Skill.woodcutting), 99);
    // Impending Darkness also unlocks Fishing.
    expect(state.isSkillUnlocked(Skill.fishing), isTrue);
  });

  group('abyssal increases', () {
    // Game.increaseSkillLevelCaps and selectRandomLevelCapIncrease switch
    // on levelType: an Abyssal increase raises _currentAbyssalLevelCap
    // (Skill.increaseAbyssalLevelCap, applySetAbyssalLevelCap).
    const abyss = MelvorId('test:Abyss');
    const depth = MelvorId('test:Depth');
    const increase = SkillLevelCapIncrease(
      id: abyss,
      levelType: LevelCapType.abyssal,
      requirementSets: [
        LevelCapRequirementSet(
          id: 0,
          requirements: [
            DungeonCompletionRequirement(dungeonId: depth, count: 1),
          ],
        ),
      ],
      fixedIncreases: [
        SkillCapIncrease(skill: Skill.attack, increase: 10, maximum: 60),
      ],
      randomIncreases: [
        SkillCapIncrease(skill: Skill.woodcutting, increase: 15, maximum: 60),
        SkillCapIncrease(skill: Skill.fishing, increase: 15, maximum: 60),
      ],
      randomCount: 1,
      setIncreases: {Skill.mining: 40},
    );
    const mode = GameMode(
      id: MelvorId('test:Mode'),
      name: 'Test Mode',
      description: '',
      rules: [],
      isPermadeath: false,
      isEvent: false,
      combatTriangle: CombatTriangleType.standard,
      hitpointMultiplier: 10,
      hasRegen: true,
      capNonCombatSkillLevels: false,
      startingItems: [],
      startingSkills: null,
      skillUnlockCosts: [],
      defaultInitialLevelCap: 99,
      defaultInitialAbyssalLevelCap: 10,
      levelCapIncreases: [abyss],
    );
    final registries = Registries.test(
      expansions: const {Expansion.intoTheAbyss},
      gameModes: GameModeRegistry(const [mode]),
      levelCapIncreases: SkillLevelCapIncreaseRegistry(const [increase]),
    );

    GlobalState explored() => GlobalState.test(
      registries,
      gameMode: mode,
      dungeonCompletions: {depth: 1},
    ).grantingLevelCapIncreases();

    test('raise abyssal caps, not standard ones', () {
      final before = GlobalState.test(registries, gameMode: mode);
      expect(before.abyssalLevelCapFor(Skill.attack), 10);
      final state = explored();
      expect(state.abyssalLevelCapFor(Skill.attack), 20);
      expect(state.skillState(Skill.attack).abyssalLevelCap, 20);
      expect(state.abyssalLevelCapFor(Skill.mining), 40);
      expect(state.levelCapFor(Skill.attack), 99);
      expect(state.levelCaps.standard, isEmpty);
    });

    test('random picks raise the picked abyssal cap', () {
      final state = explored();
      final next = state.nextLevelCapChoice!;
      expect(next.increase.levelType, LevelCapType.abyssal);
      final skill = next.choice.options.first;
      expect(state.levelCapChoicePreview(increase, skill), (
        current: 10,
        next: 25,
      ));
      final picked = state.choosingLevelCapIncrease(abyss, skill);
      expect(picked.abyssalLevelCapFor(skill), 25);
      expect(picked.levelCapFor(skill), 99);
      expect(picked.nextLevelCapChoice, isNull);
    });

    test('raised abyssal caps survive a save and load', () {
      final state = explored();
      final loaded = GlobalState.fromJson(registries, state.toJson());
      expect(loaded.abyssalLevelCapFor(Skill.attack), 20);
      expect(loaded.skillState(Skill.attack).abyssalLevelCap, 20);
    });
  });

  test('with Into the Abyss, Ancient Relics raises abyssal caps', () async {
    // melvorItA's dependentData on melvorAoD adds TheAbyss and
    // FinalDepthSetAbyssal60 to the mode's levelCapIncreases.
    final both = await loadCachedRegistries(
      expansions: {Expansion.atlasOfDiscovery, Expansion.intoTheAbyss},
    );
    final mode = both.gameModes.byId(const MelvorId('melvorAoD:AncientRelics'));
    expect(
      mode.levelCapIncreases,
      containsAll(const [
        MelvorId('melvorItA:TheAbyss'),
        MelvorId('melvorItA:FinalDepthSetAbyssal60'),
      ]),
    );
    expect(
      both.levelCapIncreases
          .byId(const MelvorId('melvorItA:TheAbyss'))!
          .levelType,
      LevelCapType.abyssal,
    );
  });

  test('caps and pending picks survive a save and load', () {
    final state = afterChickenCoop();
    final loaded = GlobalState.fromJson(aod, state.toJson());
    expect(loaded.levelCapFor(Skill.attack), 15);
    expect(loaded.skillState(Skill.attack).levelCap, 15);
    expect(
      loaded.nextLevelCapChoice!.choice.options,
      state.nextLevelCapChoice!.choice.options,
    );
    expect(loaded.levelCaps.givenSets, state.levelCaps.givenSets);
  });
}
