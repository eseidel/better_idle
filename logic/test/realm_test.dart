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

  group('abyssal XP curve', () {
    test('the formula reproduces the static XP table', () {
      // ExperienceCalculator.levelToXP in utils.js.
      for (var level = 1; level <= maxLevel; level++) {
        expect(
          formulaXpForLevel(level),
          startXpForLevel(level),
          reason: '$level',
        );
      }
    });

    test('abyssal level 2 costs what normal 99 to 100 costs', () {
      // AbyssalExperienceCalculator in utils.js offsets the normal curve by
      // 98 levels, starting at level 99's XP.
      expect(startXpForAbyssalLevel(1), 0);
      expect(
        startXpForAbyssalLevel(2),
        startXpForLevel(100) - startXpForLevel(99),
      );
      expect(
        startXpForAbyssalLevel(22),
        startXpForLevel(120) - startXpForLevel(99),
      );
    });

    test('abyssalLevelForXp inverts startXpForAbyssalLevel', () {
      for (var level = 1; level <= intoTheAbyssAbyssalLevelCap; level++) {
        final start = startXpForAbyssalLevel(level);
        expect(abyssalLevelForXp(start), level);
        if (level > 1) expect(abyssalLevelForXp(start - 1), level - 1);
      }
      expect(abyssalLevelForXp(1 << 40), intoTheAbyssAbyssalLevelCap);
    });

    // Fractional abyssal XP summed one grant at a time can land a float
    // rounding short of a level, as with skill XP.
    test('abyssal levels count XP within levelXpTolerance', () {
      final start = startXpForAbyssalLevel(2);
      expect(abyssalLevelForXp(start - 1e-9), 2);
      expect(virtualAbyssalLevelForXp(start - 1e-9), 2);
      expect(abyssalLevelForXp(start - 0.5), 1);
      expect(abyssalLevelForXp(start + 0.4), 2);
    });

    // Skill.virtualLevel / virtualAbyssalLevel (skill.js): the level the XP
    // has earned with no cap, shown with the showVirtualLevels setting.
    test('virtual levels follow the curve past the caps', () {
      for (var level = 1; level <= maxLevel; level++) {
        final start = startXpForLevel(level);
        expect(virtualLevelForXp(start), level, reason: '$level');
        if (level > 1) expect(virtualLevelForXp(start - 1), level - 1);
      }
      expect(virtualLevelForXp(formulaXpForLevel(150)), 150);
      expect(virtualLevelForXp(formulaXpForLevel(150) - 1), 149);
      expect(virtualLevelForXp(1 << 50), maxVirtualLevel);

      for (var level = 1; level <= intoTheAbyssAbyssalLevelCap; level++) {
        final start = startXpForAbyssalLevel(level);
        expect(virtualAbyssalLevelForXp(start), level, reason: '$level');
      }
      const past = 100;
      final pastXp = formulaXpForLevel(past + 98) - formulaXpForLevel(99);
      expect(virtualAbyssalLevelForXp(pastXp), past);
      expect(virtualAbyssalLevelForXp(pastXp - 1), past - 1);

      final state = SkillState(xp: startXpForLevel(110), masteryPoolXp: 0);
      expect(state.skillLevel, 99);
      expect(state.virtualLevel, 110);
    });

    test('progress stops at the cap', () {
      final xp = startXpForAbyssalLevel(10);
      expect(abyssalProgressForXp(xp, levelCap: 60).level, 10);
      final capped = abyssalProgressForXp(xp, levelCap: 1);
      expect(capped.level, 1);
      expect(capped.progress, 1);
      expect(capped.nextLevelXp, isNull);
    });
  });

  group('SkillState abyssal track', () {
    test('a base save round-trips without new keys', () {
      const state = SkillState(xp: 500, masteryPoolXp: 20);
      expect(state.toJson(), {'xp': 500, 'masteryPoolXp': 20});
      final loaded = SkillState.fromJson(state.toJson());
      expect(loaded.abyssalXp, 0);
      expect(loaded.masteryPoolXpIn(Realm.abyssal), 0);
    });

    test('abyssal XP and realm pools round-trip', () {
      final state = const SkillState(
        xp: 500,
        masteryPoolXp: 20,
        abyssalXp: 1234,
      ).withMasteryPoolXpIn(Realm.abyssal, 77);
      final json = state.toJson();
      expect(json['abyssalXp'], 1234);
      expect(json['realmMasteryPoolXp'], {'melvorItA:Abyssal': 77});
      final loaded = SkillState.fromJson(json, abyssalLevelCap: 60);
      expect(loaded.abyssalXp, 1234);
      expect(loaded.masteryPoolXpIn(Realm.abyssal), 77);
      expect(loaded.masteryPoolXpIn(Realm.melvor), 20);
    });

    test('the Melvor pool is the original masteryPoolXp', () {
      final state = const SkillState(
        xp: 0,
        masteryPoolXp: 5,
      ).withMasteryPoolXpIn(Realm.melvor, 9);
      expect(state.masteryPoolXp, 9);
      expect(state.otherRealmPoolXp, isEmpty);
    });

    test('abyssal level is capped at 1 without Into the Abyss', () {
      final xp = startXpForAbyssalLevel(5);
      expect(
        SkillState(xp: 0, masteryPoolXp: 0, abyssalXp: xp).abyssalLevel,
        1,
      );
      expect(
        SkillState(
          xp: 0,
          masteryPoolXp: 0,
          abyssalXp: xp,
          abyssalLevelCap: 60,
        ).abyssalLevel,
        5,
      );
    });

    test('loaded states take the abyssal cap from the registries', () {
      expect(testRegistries.abyssalLevelCap, 1);
      expect(abyss.abyssalLevelCap, intoTheAbyssAbyssalLevelCap);
      final state = GlobalState.test(
        abyss,
        skillStates: {
          Skill.woodcutting: SkillState(
            xp: 0,
            masteryPoolXp: 0,
            abyssalXp: startXpForAbyssalLevel(3),
          ),
        },
      );
      expect(state.skillState(Skill.woodcutting).abyssalLevel, 3);
      expect(state.skillState(Skill.fishing).abyssalLevelCap, 60);
    });
  });

  group('realms', () {
    test('the base game has only the Melvor realm', () {
      expect(testRegistries.realms.all.map((r) => r.realm), [Realm.melvor]);
      final state = GlobalState.test(testRegistries);
      expect(state.isRealmUnlocked(Realm.melvor), isTrue);
      expect(state.isRealmUnlocked(Realm.abyssal), isFalse);
      expect(state.hasAbyssalProgress(Skill.woodcutting), isFalse);
    });

    test('Into the Abyss defines the Abyssal and Eternal realms', () {
      final abyssal = abyss.realms[Realm.abyssal]!;
      expect(abyssal.name, 'Abyssal Realm');
      expect(abyssal.unlockRequirements, [
        const DungeonCompletionRequirement(
          dungeonId: MelvorId('melvorItA:Into_The_Abyss'),
          count: 1,
        ),
      ]);
      final eternal = abyss.realms[Realm.eternal]!;
      expect(eternal.showIfLocked, isFalse);
      expect(eternal.unlockRequirements, [
        const ItemFoundRequirement(itemId: MelvorId('melvorItA:Eternity_Mitt')),
      ]);
    });

    test('the Abyssal realm opens on clearing Into the Abyss', () {
      final locked = GlobalState.test(abyss);
      expect(locked.isRealmUnlocked(Realm.abyssal), isFalse);
      expect(locked.hasAbyssalProgress(Skill.woodcutting), isFalse);

      final open = GlobalState.test(
        abyss,
        dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
      );
      expect(open.isRealmUnlocked(Realm.abyssal), isTrue);
      expect(open.hasAbyssalProgress(Skill.woodcutting), isTrue);
    });

    test('skills with abyssal levels come from the data', () {
      expect(testRegistries.realms.skillsWithAbyssalLevels, isEmpty);
      final skills = abyss.realms.skillsWithAbyssalLevels;
      expect(skills, containsAll([Skill.woodcutting, Skill.attack]));
      expect(skills, isNot(contains(Skill.altMagic)));
    });

    test('Realm.fromJsonField defaults to Melvor', () {
      expect(Realm.fromJsonField(null, namespace: 'melvorD'), Realm.melvor);
      expect(
        Realm.fromJsonField('melvorItA:Abyssal', namespace: 'melvorD'),
        Realm.abyssal,
      );
      expect(
        () => Realm.fromJsonField('melvorX:Nowhere', namespace: 'melvorD'),
        throwsArgumentError,
      );
    });
  });

  group('AbyssalLevelRequirement', () {
    test('parses and checks the abyssal level', () {
      final req = ShopRequirement.fromJson({
        'type': 'AbyssalLevel',
        'skillID': 'melvorD:Woodcutting',
        'level': 2,
      }, namespace: 'melvorItA');
      expect(
        req,
        const AbyssalLevelRequirement(skill: Skill.woodcutting, level: 2),
      );
      final low = GlobalState.test(abyss);
      expect(req.isMet(low), isFalse);
      final high = GlobalState.test(
        abyss,
        skillStates: {
          Skill.woodcutting: SkillState(
            xp: 0,
            masteryPoolXp: 0,
            abyssalXp: startXpForAbyssalLevel(2),
          ),
        },
      );
      expect(req.isMet(high), isTrue);
    });

    test('a skill this game lacks stays locked', () {
      final req = ShopRequirement.fromJson({
        'type': 'AbyssalLevel',
        'skillID': 'melvorItA:Not_A_Skill',
        'level': 1,
      }, namespace: 'melvorItA');
      expect(req, isA<UnsupportedRequirement>());
    });

    test('abyssal gear asks for an abyssal level to equip', () {
      final gear = abyss.items.all.where(
        (item) =>
            item.equipRequirements.any((req) => req is AbyssalLevelRequirement),
      );
      expect(gear, isNotEmpty);
    });
  });
}
