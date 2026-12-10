import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Abyssal level caps by game mode (Into the Abyss). Adventure starts every
/// skill's abyssal cap at 10, its combat skills' at 60
/// (`defaultInitialAbyssalLevelCap`, `initialAbyssalLevelCaps`), and sells
/// increases of 10 for Abyssal Pieces, gated by the combat skills' abyssal
/// levels (gamemode.js `LevelCapIncreaseCost`,
/// game.js `purchaseAbyssalSkillLevelCaps`).
void main() {
  late Registries abyss;
  late GameMode adventure;

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    adventure = abyss.gameModes.byId(const MelvorId('melvorF:Adventure'));
  });

  const combatSkills = [
    Skill.attack,
    Skill.strength,
    Skill.defence,
    Skill.hitpoints,
    Skill.ranged,
    Skill.magic,
  ];

  /// An Adventure save whose combat skills are at abyssal level
  /// [combatAbyssalLevel], holding [abyssalPieces].
  GlobalState adventurer({
    int combatAbyssalLevel = 1,
    int abyssalPieces = 0,
    Map<Skill, int> bought = const {},
  }) => GlobalState.test(
    abyss,
    gameMode: adventure,
    abyssalLevelCapsBought: bought,
    currencies: {Currency.abyssalPieces: abyssalPieces},
    skillStates: {
      for (final skill in combatSkills)
        skill: SkillState(
          xp: startXpForLevel(99),
          masteryPoolXp: 0,
          abyssalXp: startXpForAbyssalLevel(combatAbyssalLevel),
        ),
      Skill.woodcutting: SkillState(
        xp: startXpForLevel(99),
        masteryPoolXp: 0,
        abyssalXp: startXpForAbyssalLevel(40),
      ),
    },
  );

  test('Into the Abyss gives Adventure its abyssal caps and their cost', () {
    expect(adventure.defaultInitialAbyssalLevelCap, 10);
    expect(adventure.initialAbyssalLevelCap(Skill.attack), 60);
    expect(adventure.initialAbyssalLevelCap(Skill.woodcutting), 10);
    final cost = adventure.abyssalLevelCapCost!;
    expect(cost.increase, 10);
    expect(cost.skillLevelGates, combatSkills);
    expect(cost.baseGateLevel, 10);
    expect(cost.baseCost.currencies.costFor(Currency.abyssalPieces), 25000);
    // Without Into the Abyss the mode sells none.
    expect(
      testRegistries.gameModes
          .byId(const MelvorId('melvorF:Adventure'))
          .abyssalLevelCapCost,
      isNull,
    );
  });

  test('Adventure caps non-combat abyssal levels at 10', () {
    final state = adventurer();
    expect(state.skillState(Skill.woodcutting).abyssalLevelCap, 10);
    expect(state.skillState(Skill.woodcutting).abyssalLevel, 10);
    expect(state.skillState(Skill.attack).abyssalLevelCap, 60);
    // An untrained skill starts at the mode's cap too.
    expect(state.skillState(Skill.fishing).abyssalLevelCap, 10);
    // Standard has no starting cap.
    expect(
      GlobalState.test(abyss).skillState(Skill.fishing).abyssalLevelCap,
      60,
    );
  });

  // getMaxIncreases: floor((lowest gate + 10) / 10) * 10, capped at 60,
  // less the current cap, in steps of 10.
  test('the combat skills gate how far a cap can be bought', () {
    expect(
      adventurer().abyssalLevelCapIncreasesAvailable(Skill.woodcutting),
      0,
    );
    expect(
      adventurer(
        combatAbyssalLevel: 25,
      ).abyssalLevelCapIncreasesAvailable(Skill.woodcutting),
      2,
    );
    expect(
      adventurer(
        combatAbyssalLevel: 60,
      ).abyssalLevelCapIncreasesAvailable(Skill.woodcutting),
      5,
    );
    // Gating skills are not sold caps.
    expect(
      adventurer(
        combatAbyssalLevel: 60,
      ).abyssalLevelCapIncreasesAvailable(Skill.attack),
      0,
    );
    expect(
      GlobalState.test(
        abyss,
      ).abyssalLevelCapIncreasesAvailable(Skill.woodcutting),
      0,
    );
  });

  // getCosts: each increase costs 25000 * min(1.2^n, 40000), n counting
  // every increase bought for any skill.
  test('each increase costs more than the last', () {
    int pieces(ItemCurrencyCosts cost) =>
        cost.currencies.costFor(Currency.abyssalPieces);
    expect(pieces(adventurer().abyssalLevelCapIncreaseCost()), 25000);
    expect(
      pieces(adventurer().abyssalLevelCapIncreaseCost(count: 2)),
      25000 + 30000,
    );
    expect(
      pieces(
        adventurer(bought: {Skill.fishing: 2}).abyssalLevelCapIncreaseCost(),
      ),
      36000,
    );
  });

  test('buying an increase raises the cap and survives a save', () {
    final state = adventurer(combatAbyssalLevel: 25, abyssalPieces: 60000);
    final raised = state.purchaseAbyssalLevelCaps(Skill.woodcutting, count: 2);
    expect(raised.currency(Currency.abyssalPieces), 60000 - 55000);
    final woodcutting = raised.skillState(Skill.woodcutting);
    expect(woodcutting.abyssalLevelCap, 30);
    expect(woodcutting.abyssalLevel, 30);
    expect(raised.abyssalLevelCapIncreasesAvailable(Skill.woodcutting), 0);

    final loaded = GlobalState.fromJson(abyss, raised.toJson());
    expect(loaded.skillState(Skill.woodcutting).abyssalLevelCap, 30);
    expect(loaded.abyssalLevelCapsBought, {Skill.woodcutting: 2});
    expect(loaded.skillState(Skill.fishing).abyssalLevelCap, 10);
  });

  test('a purchase needs the gate and the pieces', () {
    expect(
      () => adventurer(
        abyssalPieces: 100000,
      ).purchaseAbyssalLevelCaps(Skill.woodcutting),
      throwsStateError,
    );
    expect(
      () => adventurer(
        combatAbyssalLevel: 25,
        abyssalPieces: 100,
      ).purchaseAbyssalLevelCaps(Skill.woodcutting),
      throwsStateError,
    );
  });
}
