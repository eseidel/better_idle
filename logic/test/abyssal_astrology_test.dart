// cspell:words Celestis
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Into the Abyss's abyssal constellations (astrology.js): realm-scoped,
/// gated on level 99 and an abyssal level, granting abyssal XP, finding
/// Abyssal Stardust and selling abyssal modifiers for it.
void main() {
  late Registries abyss;
  late AstrologyAction deedree;
  late AstrologyAction corruptedDeedree;
  late Item abyssalStardust;

  const abyssalStardustId = MelvorId('melvorItA:Abyssal_Stardust');

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    deedree = abyss.astrology.byId(const MelvorId('melvorF:Deedree'))!;
    corruptedDeedree = abyss.astrology.byId(
      const MelvorId('melvorItA:CorruptedDeedree'),
    )!;
    abyssalStardust = abyss.items.byId(abyssalStardustId);
  });

  /// A level 99, abyssal level 5 Astrologer with the Abyssal realm open,
  /// holding [stardust] Abyssal Stardust, with [mastery] in Corrupted
  /// Deedree and [woodcuttingAbyssalLevel] in Woodcutting.
  GlobalState astrologer({
    int stardust = 0,
    int mastery = 1,
    int woodcuttingAbyssalLevel = 1,
  }) => GlobalState.test(
    abyss,
    skillStates: {
      Skill.astrology: SkillState(
        xp: startXpForLevel(99),
        masteryPoolXp: 0,
        abyssalXp: startXpForAbyssalLevel(5),
      ),
      Skill.woodcutting: SkillState(
        xp: startXpForLevel(99),
        masteryPoolXp: 0,
        abyssalXp: startXpForAbyssalLevel(woodcuttingAbyssalLevel),
      ),
    },
    actionStates: {
      corruptedDeedree.id: ActionState(masteryXp: startXpForLevel(mastery)),
    },
    inventory: Inventory.fromItems(abyss.items, [
      if (stardust > 0) ItemStack(abyssalStardust, count: stardust),
    ]),
    dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
  );

  test('abyssal constellations load with Into the Abyss only', () {
    expect(
      testRegistries.astrology.actions.where(
        (a) => a.placement.realm != Realm.melvor,
      ),
      isEmpty,
    );
    final byRealm = <Realm, int>{};
    for (final a in abyss.astrology.actions) {
      byRealm.update(a.placement.realm, (n) => n + 1, ifAbsent: () => 1);
    }
    expect(byRealm[Realm.abyssal], 12);
    expect(byRealm[Realm.eternal], 1);
    expect(corruptedDeedree.placement.abyssalLevel, 5);
    expect(corruptedDeedree.placement.abyssalXp, greaterThan(0));
    expect(corruptedDeedree.unlockLevel, 99);
    expect(corruptedDeedree.xp, 0);
    expect(
      abyss.astrology
          .byId(const MelvorId('melvorItA:Celestis'))!
          .placement
          .realm,
      Realm.eternal,
    );
    expect(astrologer().realmsForSkill(Skill.astrology), [
      Realm.melvor,
      Realm.abyssal,
    ]);
  });

  test('abyssal modifiers cost Abyssal Stardust and need abyssal levels', () {
    expect(corruptedDeedree.standardModifiers, isEmpty);
    expect(corruptedDeedree.uniqueModifiers, isEmpty);
    final modifiers = corruptedDeedree.abyssalModifiers;
    expect(modifiers, hasLength(4));
    expect(modifiers.map((m) => m.type).toSet(), {
      AstrologyModifierType.abyssal,
    });
    expect(AstrologyModifierType.abyssal.currencyItemId, abyssalStardustId);
    expect(modifiers[1].unlockMasteryLevel, 40);
    expect(modifiers[1].otherRequirements, [
      const AbyssalLevelRequirement(skill: Skill.woodcutting, level: 15),
    ]);
    expect(corruptedDeedree.stardustIds, {abyssalStardustId});
  });

  test('a constellation with only conditional modifiers parses', () {
    final harvesting = abyss.astrology.byId(
      const MelvorId('melvorItA:Harvesting'),
    )!;
    final conditional = harvesting.abyssalModifiers[2];
    expect(conditional.modifiers.modifiers, isEmpty);
    expect(conditional.conditionalModifiers, hasLength(1));
    expect(conditional.targetsEnemy, isFalse);
    // Harvesting is not a skill here yet, so its abyssal level requirement
    // can't be met and the modifier stays locked.
    expect(
      harvesting.abyssalModifiers[1].otherRequirements.single,
      isA<UnsupportedRequirement>(),
    );
  });

  // Astrology.computeProvidedStats adds each modifier's stat object, its
  // conditional modifiers too, times the levels bought.
  test("a bought modifier's conditional modifiers join the table", () {
    final harvesting = abyss.astrology.byId(
      const MelvorId('melvorItA:Harvesting'),
    )!;
    final conditional = harvesting.abyssalModifiers[2];
    final state = astrologer().copyWith(
      astrology: AstrologyState(
        constellationStates: {
          harvesting.id.localId: const ConstellationModifierState(
            abyssalLevels: [0, 0, 3],
          ),
        },
      ),
    );
    final scaled = state.modifierTable.gearConditionalModifiers.single;
    expect(scaled.condition, conditional.conditionalModifiers.single.condition);
    expect(
      scaled.modifiers.byName('abyssalCombatSkillXP')?.totalValue,
      3 *
          conditional.conditionalModifiers.single.modifiers
              .byName('abyssalCombatSkillXP')!
              .totalValue,
    );
  });

  // Astrology.actionRewards rolls only the constellation's randomItems.
  test('each constellation finds only its own stardust', () {
    Set<MelvorId> found(AstrologyAction a) => {
      for (final drop in abyss.drops.astrologyDrops(a)) drop.itemId,
    };
    expect(found(deedree), {
      const MelvorId('melvorF:Stardust'),
      const MelvorId('melvorF:Golden_Stardust'),
    });
    expect(found(corruptedDeedree), {abyssalStardustId});
    final abyssalDrop = abyss.drops.astrologyDrops(corruptedDeedree).single;
    expect(abyssalDrop.rate, closeTo(0.08, 1e-9));
    // Melvor's constellations used to find Abyssal Stardust as a skill-wide
    // drop; it is no longer one.
    expect(
      abyss.drops
          .allDropsForAction(deedree, const NoSelectedRecipe())
          .whereType<Drop>()
          .map((d) => d.itemId),
      isNot(contains(abyssalStardustId)),
    );
  });

  test('studying an abyssal constellation grants abyssal XP', () {
    final builder = StateUpdateBuilder(
      astrologer().startAction(corruptedDeedree, random: Random(1)),
    );
    consumeTicks(
      builder,
      corruptedDeedree.maxDuration.inMilliseconds ~/ 100,
      random: Random(1),
    );
    final skill = builder.state.skillState(Skill.astrology);
    expect(skill.xp, startXpForLevel(99));
    expect(skill.abyssalXp, greaterThan(0));
  });

  group('buying an abyssal modifier', () {
    test('spends Abyssal Stardust and applies its modifiers', () {
      final state = astrologer(stardust: 50);
      expect(
        state.canPurchaseAstrologyModifier(
          constellationId: corruptedDeedree.id.localId,
          modifierType: AstrologyModifierType.abyssal,
          modifierIndex: 0,
        ),
        isTrue,
      );
      final bought = state.purchaseAstrologyModifier(
        constellationId: corruptedDeedree.id.localId,
        modifierType: AstrologyModifierType.abyssal,
        modifierIndex: 0,
      );
      expect(bought.inventory.countOfItem(abyssalStardust), 0);
      final levels = bought.astrology.stateFor(corruptedDeedree.id.localId);
      expect(levels.levelFor(AstrologyModifierType.abyssal, 0), 1);
      expect(levels.levelFor(AstrologyModifierType.standard, 0), 0);
      expect(
        bought.modifierTable.sum(
          'abyssalSkillXP',
          ModifierQuery(skillId: Skill.woodcutting.id),
        ),
        1,
      );
    });

    test('is refused until its abyssal level requirement is met', () {
      bool canBuy(GlobalState s) => s.canPurchaseAstrologyModifier(
        constellationId: corruptedDeedree.id.localId,
        modifierType: AstrologyModifierType.abyssal,
        modifierIndex: 1,
      );
      final locked = astrologer(stardust: 50, mastery: 40);
      expect(canBuy(locked), isFalse);
      expect(
        () => locked.purchaseAstrologyModifier(
          constellationId: corruptedDeedree.id.localId,
          modifierType: AstrologyModifierType.abyssal,
          modifierIndex: 1,
        ),
        throwsStateError,
      );
      expect(
        canBuy(
          astrologer(stardust: 50, mastery: 40, woodcuttingAbyssalLevel: 15),
        ),
        isTrue,
      );
      // The constellation's mastery still gates it.
      expect(
        canBuy(astrologer(stardust: 50, woodcuttingAbyssalLevel: 15)),
        isFalse,
      );
    });

    test('levels survive a save', () {
      final bought = astrologer(stardust: 50).purchaseAstrologyModifier(
        constellationId: corruptedDeedree.id.localId,
        modifierType: AstrologyModifierType.abyssal,
        modifierIndex: 0,
      );
      final restored = AstrologyState.fromJson(bought.astrology.toJson());
      expect(
        restored
            .stateFor(corruptedDeedree.id.localId)
            .levelFor(AstrologyModifierType.abyssal, 0),
        1,
      );
      // A constellation without abyssal purchases saves as before.
      expect(const ConstellationModifierState(standardLevels: [1]).toJson(), {
        'standardLevels': [1],
        'uniqueLevels': <int>[],
      });
    });
  });
}
