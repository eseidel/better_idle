import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  GameMode adventure() =>
      testRegistries.gameModes.byId(const MelvorId('melvorF:Adventure'));

  GlobalState adventureState({
    int gp = 0,
    Set<Skill> purchasedSkills = const {},
    Map<Skill, SkillState> skillStates = const {},
  }) => GlobalState.test(
    testRegistries,
    gameMode: adventure(),
    gp: gp,
    purchasedSkills: purchasedSkills,
    skillStates: skillStates,
  );

  group('skill locks', () {
    test('Standard has every skill unlocked', () {
      final state = GlobalState.test(testRegistries);
      for (final skill in testRegistries.skills) {
        expect(state.isSkillUnlocked(skill), isTrue, reason: skill.name);
      }
      expect(state.nextSkillUnlockCost, isNull);
    });

    test("an expansion's skills stay locked without it", () {
      final state = GlobalState.test(testRegistries);
      expect(state.isSkillUnlocked(Skill.archaeology), isFalse);
      expect(state.isSkillUnlocked(Skill.cartography), isFalse);
    });

    test('Adventure starts with only the melee skills', () {
      final state = adventureState();
      expect(state.isSkillUnlocked(Skill.attack), isTrue);
      expect(state.isSkillUnlocked(Skill.hitpoints), isTrue);
      expect(state.isSkillUnlocked(Skill.combat), isTrue);
      expect(state.isSkillUnlocked(Skill.woodcutting), isFalse);
      expect(state.isSkillUnlocked(Skill.ranged), isFalse);
      // Alt. Magic follows Magic.
      expect(state.isSkillUnlocked(Skill.altMagic), isFalse);
      expect(
        adventureState(
          purchasedSkills: {Skill.magic},
        ).isSkillUnlocked(Skill.altMagic),
        isTrue,
      );
    });

    test('a locked skill cannot start actions', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      expect(
        () => adventureState().startAction(tree, random: Random(0)),
        throwsStateError,
      );
      final unlocked = adventureState(purchasedSkills: {Skill.woodcutting});
      expect(
        unlocked.startAction(tree, random: Random(0)).currentActionId,
        tree.id,
      );
    });

    test('locked skills gate Farming, Agility and Township too', () {
      final state = adventureState();
      final crop = testRegistries.farming.crops.first;
      expect(
        () => state.plantCrop(state.unlockedPlots.first, crop, Random(0)),
        throwsStateError,
      );
      expect(
        () => state.buildAgilityObstacle(
          0,
          testRegistries.agility.obstacles.first.id,
        ),
        throwsStateError,
      );
      final building = testRegistries.township.buildings.first;
      expect(
        state.cannotBuildTownshipBuildingReason(
          testRegistries.township.biomes.first.id,
          building.id,
        ),
        'Township is locked',
      );
    });

    test('burying bones needs Prayer unlocked', () {
      final bones = testRegistries.items.byName('Bones');
      final inventory = Inventory.fromItems(testRegistries.items, [
        ItemStack(bones, count: 2),
      ]);
      final locked = GlobalState.test(
        testRegistries,
        gameMode: adventure(),
        inventory: inventory,
      );
      expect(() => locked.buryBones(bones, 1), throwsStateError);
      final unlocked = GlobalState.test(
        testRegistries,
        gameMode: adventure(),
        inventory: inventory,
        purchasedSkills: const {Skill.prayer},
      );
      expect(unlocked.buryBones(bones, 1).inventory.countOfItem(bones), 1);
    });

    test('locked skills earn no XP (Skill.addXP)', () {
      final builder = StateUpdateBuilder(adventureState())
        ..addSkillXp(Skill.woodcutting, 100)
        ..addSkillXp(Skill.attack, 100);
      final state = builder.build();
      expect(state.skillState(Skill.woodcutting).xp, 0);
      expect(state.skillState(Skill.attack).xp, 100);
      expect(builder.changes.skillXpChanges.counts, {Skill.attack: 100});
    });
  });

  group('buying skills', () {
    // Costs from the Adventure gamemode's skillUnlockCost.
    test('each unlock costs more than the last', () {
      expect(adventureState().nextSkillUnlockCost, 10000);
      expect(
        adventureState(purchasedSkills: {Skill.fishing}).nextSkillUnlockCost,
        25000,
      );
    });

    test('the last cost repeats once the list runs out', () {
      final many = testRegistries.leveledSkills
          .where((s) => !adventure().startingSkills!.contains(s))
          .toSet();
      expect(many.length, greaterThan(adventure().skillUnlockCosts.length));
      expect(
        adventureState(purchasedSkills: many).nextSkillUnlockCost,
        adventure().skillUnlockCosts.last,
      );
    });

    test('unlockSkill spends GP and unlocks the skill', () {
      final state = adventureState(gp: 15000).unlockSkill(Skill.fishing);
      expect(state.isSkillUnlocked(Skill.fishing), isTrue);
      expect(state.currency(Currency.gp), 5000);
      expect(state.nextSkillUnlockCost, 25000);
      final loaded = GlobalState.fromJson(testRegistries, state.toJson());
      expect(loaded.purchasedSkills, {Skill.fishing});
    });

    test('unlockSkill refuses what it cannot sell', () {
      expect(
        () => adventureState(gp: 5000).unlockSkill(Skill.fishing),
        throwsStateError,
      );
      expect(
        () => adventureState(gp: 50000).unlockSkill(Skill.attack),
        throwsStateError,
      );
      expect(
        () => adventureState(gp: 50000).unlockSkill(Skill.altMagic),
        throwsStateError,
      );
      expect(
        () => GlobalState.test(
          testRegistries,
          gp: 50000,
        ).unlockSkill(Skill.fishing),
        throwsStateError,
      );
    });
  });

  group('non-combat level cap (Skill.capXPForGamemode)', () {
    test('non-combat XP stops at the combat level', () {
      final state = adventureState(purchasedSkills: {Skill.woodcutting});
      final combatLevel = state.combatLevel;
      final cap = startXpForLevel(combatLevel + 1) - 1;
      expect(state.xpCapFor(Skill.woodcutting), cap);
      expect(state.xpCapFor(Skill.attack), isNull);

      final capped = state.addSkillXp(Skill.woodcutting, 1000000);
      expect(capped.skillState(Skill.woodcutting).xp, cap);
      expect(capped.skillState(Skill.woodcutting).skillLevel, combatLevel);

      final combat = state.addSkillXp(Skill.attack, 1000000);
      expect(combat.skillState(Skill.attack).xp, 1000000);
    });

    test('the cap never takes XP away', () {
      final state = adventureState(
        purchasedSkills: {Skill.woodcutting},
        skillStates: const {
          Skill.woodcutting: SkillState(xp: 1000000, masteryPoolXp: 0),
        },
      ).addSkillXp(Skill.woodcutting, 10);
      expect(state.skillState(Skill.woodcutting).xp, 1000000);
    });

    test('Standard has no cap', () {
      expect(
        GlobalState.test(testRegistries).xpCapFor(Skill.woodcutting),
        isNull,
      );
    });
  });
}
