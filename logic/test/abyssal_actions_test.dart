import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  late Registries abyss;
  late WoodcuttingTree abyssia;
  late WoodcuttingTree normalTree;

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    abyssia = abyss.woodcutting.byId(const MelvorId('melvorItA:Abyssia'))!;
    normalTree = abyss.woodcutting.byId(const MelvorId('melvorD:Normal'))!;
  });

  /// A woodcutter at level 99 with the Abyssal realm open.
  GlobalState abyssalWoodcutter({int abyssalXp = 0}) => GlobalState.test(
    abyss,
    skillStates: {
      Skill.woodcutting: SkillState(
        xp: startXpForLevel(99),
        masteryPoolXp: 0,
        abyssalXp: abyssalXp,
      ),
    },
    dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
  );

  group('realmsForSkill', () {
    test('lists the open realms the skill has actions in', () {
      expect(GlobalState.test(testRegistries).realmsForSkill(Skill.mining), [
        Realm.melvor,
      ]);
      // ItA loaded but the Abyssal realm still locked.
      expect(GlobalState.test(abyss).realmsForSkill(Skill.woodcutting), [
        Realm.melvor,
      ]);
      expect(abyssalWoodcutter().realmsForSkill(Skill.woodcutting), [
        Realm.melvor,
        Realm.abyssal,
      ]);
      // Astrology's abyssal constellations don't load yet.
      expect(abyssalWoodcutter().realmsForSkill(Skill.astrology), [
        Realm.melvor,
      ]);
    });
  });

  group('spending a realm pool', () {
    GlobalState withAbyssalPool(int poolXp) {
      final state = abyssalWoodcutter();
      return state.copyWith(
        skillStates: {
          Skill.woodcutting: state
              .skillState(Skill.woodcutting)
              .withMasteryPoolXpIn(Realm.abyssal, poolXp),
        },
      );
    }

    test('an abyssal action draws on the abyssal pool', () {
      final state = withAbyssalPool(1000);
      final after = state.spendMasteryPoolXp(Skill.woodcutting, abyssia.id)!;
      final skill = after.skillState(Skill.woodcutting);
      expect(skill.masteryPoolXpIn(Realm.abyssal), lessThan(1000));
      expect(skill.masteryPoolXp, 0);
      expect(after.actionState(abyssia.id).masteryLevel, 2);
      // The Melvor pool is empty, so a Melvor tree can't be raised.
      expect(state.spendMasteryPoolXp(Skill.woodcutting, normalTree.id), null);
    });

    test('spreading spends only the chosen realm', () {
      final state = withAbyssalPool(100000);
      expect(state.spreadMasteryPoolXp(Skill.woodcutting), isNull);
      final spread = state.spreadMasteryPoolXp(
        Skill.woodcutting,
        realm: Realm.abyssal,
      )!;
      expect(spread.levelsAdded, greaterThan(0));
      expect(
        spread.state.actionState(normalTree.id).masteryLevel,
        1,
        reason: 'Melvor trees are untouched',
      );
    });

    test('checkpoints crossed are the realm own', () {
      // A full abyssal pool spending half of it crosses an abyssal
      // checkpoint; the empty Melvor pool crosses nothing.
      const full = 12 * 500000;
      final state = withAbyssalPool(full);
      expect(
        state.masteryPoolCheckpointCrossed(
          Skill.woodcutting,
          full ~/ 2,
          realm: Realm.abyssal,
        ),
        isNotNull,
      );
      expect(state.masteryPoolCheckpointCrossed(Skill.woodcutting, 1), isNull);
    });
  });

  group('level requirements', () {
    test('an abyssal tree needs level 99 and its abyssal level', () {
      final state = abyssalWoodcutter();
      expect(state.meetsLevelRequirements(abyssia), isTrue);
      final low = GlobalState.test(abyss);
      expect(low.meetsLevelRequirements(abyssia), isFalse);

      final harder = abyss.woodcutting.actions.firstWhere(
        (t) => t.placement.abyssalLevel > 1,
      );
      expect(state.meetsLevelRequirements(harder), isFalse);
      final trained = abyssalWoodcutter(
        abyssalXp: startXpForAbyssalLevel(harder.placement.abyssalLevel),
      );
      expect(trained.meetsLevelRequirements(harder), isTrue);
    });
  });

  group('mastery by realm', () {
    test('each realm has its own mastery actions and pool size', () {
      final melvor = abyss.masteryActionsForSkill(Skill.woodcutting);
      final abyssal = abyss.masteryActionsForSkill(
        Skill.woodcutting,
        realm: Realm.abyssal,
      );
      expect(
        melvor,
        hasLength(
          testRegistries.masteryActionsForSkill(Skill.woodcutting).length,
        ),
      );
      expect(abyssal, hasLength(12));
      expect(abyssal.every((a) => a.placement.realm == Realm.abyssal), isTrue);
      expect(
        abyss.allMasteryActionsForSkill(Skill.woodcutting),
        hasLength(melvor.length + abyssal.length + 2),
      );
      expect(abyss.masteryRealmsForSkill(Skill.woodcutting), Realm.values);
      expect(
        maxMasteryPoolXpForSkill(
          abyss,
          Skill.woodcutting,
          realm: Realm.abyssal,
        ),
        12 * 500000,
      );
    });

    test('unlocked counts are per realm', () {
      final state = abyssalWoodcutter();
      expect(
        state.unlockedActionsCount(Skill.woodcutting),
        abyss.masteryActionsForSkill(Skill.woodcutting).length,
      );
      final abyssalUnlocked = state.unlockedActionsCount(
        Skill.woodcutting,
        realm: Realm.abyssal,
      );
      expect(abyssalUnlocked, greaterThan(0));
      expect(abyssalUnlocked, lessThan(12));
    });
  });

  group('completing an abyssal action', () {
    GlobalState chop(GlobalState start, SkillAction tree) {
      final random = Random(0);
      final state = start.startAction(tree, random: random);
      final builder = StateUpdateBuilder(state);
      consumeTicks(
        builder,
        ticksFromDuration(tree.maxDuration),
        random: random,
      );
      return builder.build();
    }

    test('grants abyssal XP and fills the abyssal pool only', () {
      final after = chop(abyssalWoodcutter(), abyssia);
      final skill = after.skillState(Skill.woodcutting);
      expect(skill.xp, startXpForLevel(99), reason: 'no normal XP');
      expect(skill.abyssalXp, abyssia.placement.abyssalXp);
      expect(skill.masteryPoolXp, 0);
      expect(skill.masteryPoolXpIn(Realm.abyssal), greaterThan(0));
      expect(after.actionState(abyssia.id).masteryXp, greaterThan(0));
    });

    test('a Melvor tree still fills the Melvor pool only', () {
      final after = chop(abyssalWoodcutter(), normalTree);
      final skill = after.skillState(Skill.woodcutting);
      expect(skill.abyssalXp, 0);
      expect(skill.masteryPoolXp, greaterThan(0));
      expect(skill.masteryPoolXpIn(Realm.abyssal), 0);
    });

    test('the mastery XP formula counts only the action realm', () {
      final state = abyssalWoodcutter();
      final unlocked = state.unlockedActionsCount(
        Skill.woodcutting,
        realm: Realm.abyssal,
      );
      final expected = calculateMasteryXpPerAction(
        registries: abyss,
        action: abyssia,
        unlockedActions: unlocked,
        playerTotalMasteryLevel: state.totalMasteryLevelForSkill(
          Skill.woodcutting,
          realm: Realm.abyssal,
        ),
        itemMasteryLevel: 1,
      );
      expect(state.masteryXpPerAction(abyssia), expected);
      // 12 abyssal trees at level 1 sum to 12.
      expect(
        state.totalMasteryLevelForSkill(
          Skill.woodcutting,
          realm: Realm.abyssal,
        ),
        12,
      );
    });

    test('a skill without abyssal levels earns no abyssal XP', () {
      final state = GlobalState.test(testRegistries);
      expect(state.addSkillAbyssalXp(Skill.woodcutting, 100), same(state));
    });
  });

  group('realm-scoped modifiers', () {
    const abyssalScope = ModifierScope(
      skillId: MelvorId('melvorD:Woodcutting'),
      realmId: MelvorId('melvorItA:Abyssal'),
    );
    const melvorScope = ModifierScope(
      skillId: MelvorId('melvorD:Woodcutting'),
      realmId: MelvorId('melvorD:Melvor'),
    );

    test('apply only in their realm', () {
      const melvorQuery = ModifierQuery(
        skillId: MelvorId('melvorD:Woodcutting'),
      );
      const abyssalQuery = ModifierQuery(
        skillId: MelvorId('melvorD:Woodcutting'),
        realm: Realm.abyssal,
      );
      expect(melvorQuery.matches(abyssalScope), isFalse);
      expect(melvorQuery.matches(melvorScope), isTrue);
      expect(abyssalQuery.matches(abyssalScope), isTrue);
      expect(abyssalQuery.matches(melvorScope), isFalse);
      expect(
        melvorQuery.matchesMastery(abyssalScope, autoScopeToAction: true),
        isFalse,
      );
    });

    test('abyssal pool checkpoints need the abyssal pool', () {
      final bonuses = abyss.masteryPoolBonuses
          .forSkill(Skill.woodcutting.id)!
          .bonuses
          .where((b) => b.realm == Realm.abyssal);
      final first = bonuses.reduce((a, b) => a.percent < b.percent ? a : b);
      final full = abyssalWoodcutter();
      final filled = full.copyWith(
        skillStates: {
          Skill.woodcutting: full
              .skillState(Skill.woodcutting)
              .withMasteryPoolXpIn(Realm.abyssal, 12 * 500000),
        },
      );
      double masteryXpBonus(GlobalState state, SkillAction action) => state
          .createActionModifierProvider(
            action,
            conditionContext: ConditionContext.empty,
            consumesOnType: null,
          )
          .masteryXP(skillId: Skill.woodcutting.id);
      expect(first.percent, greaterThan(0));
      // The abyssal checkpoint raises abyssal mastery XP, not Melvor's.
      expect(
        masteryXpBonus(filled, abyssia),
        greaterThan(masteryXpBonus(full, abyssia)),
      );
      expect(
        masteryXpBonus(filled, normalTree),
        masteryXpBonus(full, normalTree),
      );
    });
  });

  test('abyssal fishing areas catch from the abyssal special table', () {
    final fish = abyss.fishing.actions.firstWhere(
      (f) => f.area.realm == Realm.abyssal && f.area.specialChance > 0,
    );
    final drops = abyss.drops.allDropsForAction(fish, const NoSelectedRecipe());
    final special = drops.whereType<FishingSpecialDrop>().single;
    expect((special.child as DropTable).entries.map((e) => e.itemID), [
      const MelvorId('melvorItA:Abyssal_Fishing_Chest'),
    ]);
  });

  // Skill.rollForRareDrops skips a rare drop whose `realms` doesn't hold
  // the action's realm (isCorrectRealmForRareDrop).
  test('rare drops roll only in their realms', () {
    Set<String> rareDrops(FishingAction fish) => {
      for (final drop
          in abyss.drops
              .allDropsForAction(fish, const NoSelectedRecipe())
              .whereType<RareDrop>())
        drop.itemId.localId,
    };
    final abyssal = abyss.fishing.actions.firstWhere(
      (f) => f.placement.realm == Realm.abyssal,
    );
    final melvor = abyss.fishing.actions.firstWhere(
      (f) => f.placement.realm == Realm.melvor,
    );
    // The Gold Topaz Ring is Melvor-only, the Old Dusty Mitt abyssal-only;
    // the Circlet of Rhaelyx names no realm, so drops in both.
    expect(rareDrops(melvor), contains('Gold_Topaz_Ring'));
    expect(rareDrops(melvor), isNot(contains('Old_Dusty_Mitt')));
    expect(rareDrops(abyssal), contains('Old_Dusty_Mitt'));
    expect(rareDrops(abyssal), isNot(contains('Gold_Topaz_Ring')));
    expect(rareDrops(melvor), contains('Circlet_of_Rhaelyx'));
    expect(rareDrops(abyssal), contains('Circlet_of_Rhaelyx'));
  });

  // Skill.rollForMasteryTokens rolls the tokens of the action's realm;
  // every token in the data is a Melvor one.
  test('only Melvor actions roll mastery tokens', () {
    ItemStack? roll(Realm realm) => rollMasteryToken(
      abyss,
      Skill.woodcutting,
      realm: realm,
      // A certain drop: the chance is unlocked actions over 18500.
      unlockedActions: MasteryTokenDrop.baseDenominator,
      modifiers: GlobalState.test(
        abyss,
      ).createGlobalModifierProvider(conditionContext: ConditionContext.empty),
      random: Random(1),
    );
    expect(
      roll(Realm.melvor)?.item.id,
      const MasteryTokenDrop(skill: Skill.woodcutting).itemId,
    );
    expect(roll(Realm.abyssal), isNull);
    expect(roll(Realm.eternal), isNull);
  });
}
