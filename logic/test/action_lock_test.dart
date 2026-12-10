import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  late Registries abyss;

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  WoodcuttingTree tree(Registries registries, String id) =>
      registries.woodcutting.byId(MelvorId(id))!;

  test('an action the player can do has no lock', () {
    final state = GlobalState.test(testRegistries);
    final normal = tree(testRegistries, 'melvorD:Normal');
    expect(state.actionLock(normal), isNull);
    expect(state.unmetLevelRequirement(normal), isNull);
  });

  test('a skill level too low locks with that level', () {
    final state = GlobalState.test(testRegistries);
    final magic = tree(testRegistries, 'melvorD:Magic');
    final lock = state.actionLock(magic);
    expect(
      lock,
      isA<SkillLevelLock>()
          .having((l) => l.skill, 'skill', Skill.woodcutting)
          .having((l) => l.level, 'level', magic.unlockLevel),
    );
    expect(lock!.reason, 'Need Woodcutting level ${magic.unlockLevel}');
  });

  test('a closed realm locks an abyssal action the levels allow', () {
    final abyssia = tree(abyss, 'melvorItA:Abyssia');
    final state = GlobalState.test(
      abyss,
      skillStates: {
        Skill.woodcutting: SkillState(
          xp: startXpForLevel(99),
          masteryPoolXp: 0,
        ),
      },
    );
    final lock = state.actionLock(abyssia);
    // Abyssia needs only abyssal level 1, so the realm is what locks it.
    expect(abyssia.placement.abyssalLevel, 1);
    expect(
      lock,
      isA<RealmLock>().having((l) => l.realm, 'realm', Realm.abyssal),
    );
    expect(lock!.reason, 'The abyssal realm is locked');
  });

  test('an abyssal level too low locks with that level', () {
    final highest = abyss.woodcutting.actions
        .where((t) => t.placement.realm == Realm.abyssal)
        .reduce(
          (a, b) =>
              a.placement.abyssalLevel >= b.placement.abyssalLevel ? a : b,
        );
    final state = GlobalState.test(
      abyss,
      skillStates: {
        Skill.woodcutting: SkillState(
          xp: startXpForLevel(99),
          masteryPoolXp: 0,
        ),
      },
      dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
    );
    expect(
      state.actionLock(highest),
      isA<AbyssalLevelLock>().having(
        (l) => l.level,
        'level',
        highest.placement.abyssalLevel,
      ),
    );
  });

  test('Dragonite locks on total Mining mastery once the level is met', () {
    final dragonite = testRegistries.miningAction('Dragonite');
    final state = GlobalState.test(
      testRegistries,
      skillStates: const {
        Skill.mining: SkillState(xp: 13034431, masteryPoolXp: 0),
      },
    );
    final lock = state.actionLock(dragonite);
    expect(
      lock,
      isA<TotalMasteryLock>()
          .having((l) => l.skill, 'skill', Skill.mining)
          .having((l) => l.level, 'level', 270),
    );
    expect(lock!.reason, 'Need 270 total Mining mastery');
  });
}
