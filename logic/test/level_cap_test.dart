import 'package:logic/logic.dart';
import 'package:logic/src/data/registries_io.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Skill level caps: 99 in the base game, 120 with Throne of the Herald
/// (`Skill.maxLevelCap` in skill.js).
void main() {
  late Registries throneData;

  setUpAll(() async {
    await loadTestRegistries();
    throneData = await loadCachedRegistries(
      expansions: {Expansion.throneOfTheHerald},
    );
  });

  final xpFor110 = startXpForLevel(110);

  test('registries know their expansions and level cap', () {
    expect(testRegistries.expansions, isEmpty);
    expect(testRegistries.skillLevelCap, 99);
    expect(throneData.expansions, {Expansion.throneOfTheHerald});
    expect(throneData.skillLevelCap, 120);
  });

  test('the base game caps levels at 99 however much XP there is', () {
    final state = GlobalState.test(
      testRegistries,
      skillStates: {
        Skill.woodcutting: SkillState(xp: xpFor110, masteryPoolXp: 0),
      },
    );
    final woodcutting = state.skillState(Skill.woodcutting);
    expect(woodcutting.skillLevel, 99);
    expect(woodcutting.progress.nextLevelXp, isNull);
  });

  test('Throne of the Herald raises the cap to 120', () {
    final state = GlobalState.test(
      throneData,
      skillStates: {
        Skill.woodcutting: SkillState(xp: xpFor110, masteryPoolXp: 0),
      },
    );
    expect(state.skillState(Skill.woodcutting).skillLevel, 110);
    // An untrained skill shares the raised cap.
    expect(state.skillState(Skill.fishing).levelCap, 120);
    // Gaining XP keeps the cap.
    final trained = state.addSkillXp(Skill.fishing, startXpForLevel(105));
    expect(trained.skillState(Skill.fishing).skillLevel, 105);
  });

  test('untrained skills share one empty state per cap', () {
    final base = GlobalState.test(testRegistries);
    final throne = GlobalState.test(throneData);
    expect(
      identical(base.skillState(Skill.fishing), base.skillState(Skill.mining)),
      isTrue,
    );
    expect(base.skillState(Skill.fishing).levelCap, 99);
    expect(throne.skillState(Skill.fishing).levelCap, 120);
    // Read again after the other cap, each keeps its own.
    expect(base.skillState(Skill.fishing).levelCap, 99);
    expect(base.skillState(Skill.fishing).xp, 0);
  });

  test('XP past the cap counts once the cap rises', () {
    final base = GlobalState.test(
      testRegistries,
      skillStates: {
        Skill.woodcutting: SkillState(xp: xpFor110, masteryPoolXp: 0),
      },
    );
    final loaded = GlobalState.fromJson(throneData, base.toJson());
    expect(loaded.skillState(Skill.woodcutting).skillLevel, 110);
  });

  test('a new game starts with the cap of its data', () {
    final state = GlobalState.empty(throneData);
    expect(state.skillState(Skill.hitpoints).levelCap, 120);
    expect(state.skillState(Skill.hitpoints).skillLevel, 10);
  });

  test('level 100+ actions unlock only above the base cap', () {
    final above99 = throneData
        .masteryActionsForSkill(Skill.woodcutting)
        .where((a) => a.unlockLevel > 99)
        .length;
    expect(above99, greaterThan(0));

    GlobalState at(Registries registries) => GlobalState.test(
      registries,
      skillStates: {
        Skill.woodcutting: SkillState(
          xp: startXpForLevel(120),
          masteryPoolXp: 0,
        ),
      },
    );
    final all = throneData.masteryActionsForSkill(Skill.woodcutting).length;
    expect(at(throneData).unlockedActionsCount(Skill.woodcutting), all);
    // The same data and XP under the base cap (SkillState's default) keeps
    // them locked.
    final capped = at(throneData).copyWith(
      skillStates: {
        Skill.woodcutting: SkillState(
          xp: startXpForLevel(120),
          masteryPoolXp: 0,
        ),
      },
    );
    expect(capped.unlockedActionsCount(Skill.woodcutting), all - above99);
  });

  test('mastery stays capped at 99 with Throne of the Herald', () {
    expect(masteryLevelCap, 99);
    expect(masteryProgressForXp(startXpForLevel(110)).level, 99);
  });

  group('superior skillcapes', () {
    GlobalState withEverySkillAt(int level) => GlobalState.test(
      throneData,
      skillStates: {
        for (final skill in throneData.leveledSkills)
          skill: SkillState(xp: startXpForLevel(level), masteryPoolXp: 0),
      },
    );

    bool canBuy(GlobalState state, String id) => throneData.shop
        .byId(MelvorId('melvorTotH:$id'))!
        .purchaseRequirements
        .every((r) => r.isMet(state));

    test('a skill at 120 can buy its superior skillcape', () {
      final at99 = withEverySkillAt(99);
      final at120 = withEverySkillAt(120);
      expect(canBuy(at99, 'Superior_Woodcutting_Skillcape'), isFalse);
      expect(canBuy(at120, 'Superior_Woodcutting_Skillcape'), isTrue);
    });

    test('every skill at 120 can buy the Superior Max Skillcape', () {
      expect(canBuy(withEverySkillAt(119), 'Superior_Max_Skillcape'), isFalse);
      expect(canBuy(withEverySkillAt(120), 'Superior_Max_Skillcape'), isTrue);
    });
  });
}
