import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Into the Abyss's abyssal agility course (agility.js): one course per
/// realm, slots gated on an abyssal level, obstacles granting abyssal XP and
/// Abyssal Pieces, and every course's obstacles giving their modifiers.
void main() {
  late Registries abyss;
  late AgilityObstacle tier1;
  late AgilityObstacle tier2;

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    AgilityObstacle obstacle(String id) =>
        abyss.agility.byId(MelvorId('melvorItA:$id'))!;
    tier1 = obstacle('Tier_1_3');
    tier2 = obstacle('Tier_2_3');
  });

  /// A level 99 trainer at [abyssalLevel] holding plenty of what obstacles
  /// cost, with the Abyssal realm open unless [realmOpen] is false.
  GlobalState trainer({int abyssalLevel = 1, bool realmOpen = true}) {
    final costs = [tier1, tier2];
    return GlobalState.test(
      abyss,
      skillStates: {
        Skill.agility: SkillState(
          xp: startXpForLevel(99),
          masteryPoolXp: 0,
          abyssalXp: startXpForAbyssalLevel(abyssalLevel),
        ),
      },
      inventory: Inventory.fromItems(abyss.items, [
        for (final obstacle in costs)
          for (final MapEntry(key: id, value: count)
              in obstacle.itemCosts.entries)
            ItemStack(abyss.items.byId(id), count: count * 10),
      ]),
      currencies: const {Currency.abyssalPieces: 1000000000},
      dungeonCompletions: {
        if (realmOpen) const MelvorId('melvorItA:Into_The_Abyss'): 1,
      },
    );
  }

  test('the abyssal course loads with Into the Abyss only', () {
    expect(testRegistries.agility.courseForRealm(Realm.abyssal), isNull);
    final course = abyss.agility.courseForRealm(Realm.abyssal)!;
    expect(course.obstacleSlots, hasLength(12));
    expect(course.obstacleSlots[1].abyssalLevel, 5);
    expect(course.pillarSlots.single.abyssalLevel, 60);
    expect(
      abyss.agility.obstacles.where((o) => o.placement.realm == Realm.abyssal),
      hasLength(36),
    );
    expect(abyss.agility.pillarsForSlot(0, Realm.abyssal), hasLength(3));
    // The base course's pillars stay the base game's.
    expect(abyss.agility.pillarsForSlot(0, Realm.melvor), hasLength(3));

    // An obstacle reads its levels from its slot.
    expect(tier2.unlockLevel, 99);
    expect(tier2.placement.abyssalLevel, 5);
    expect(tier2.placement.abyssalXp, 1119);
    expect(abyss.agility.obstaclesForSlot(0, Realm.abyssal), contains(tier1));
    expect(trainer().realmsForSkill(Skill.agility), [
      Realm.melvor,
      Realm.abyssal,
    ]);
  });

  test('building needs the realm and the slot abyssal level', () {
    expect(
      () => trainer(realmOpen: false).buildAgilityObstacle(0, tier1.id),
      throwsStateError,
    );
    expect(trainer().unmetAgilityRequirements(tier2), [
      const AbyssalLevelRequirement(skill: Skill.agility, level: 5),
    ]);
    expect(() => trainer().buildAgilityObstacle(1, tier2.id), throwsStateError);

    final built = trainer(
      abyssalLevel: 5,
    ).buildAgilityObstacle(0, tier1.id).buildAgilityObstacle(1, tier2.id);
    expect(built.agility.course(Realm.abyssal).builtObstacles, [
      tier1.id,
      tier2.id,
    ]);
    expect(built.agility.course(Realm.melvor).isEmpty, isTrue);
  });

  test('running the abyssal course grants abyssal XP and Abyssal Pieces', () {
    final built = trainer().buildAgilityObstacle(0, tier1.id);
    // The Melvor course is empty, so it does not start.
    expect(
      built.startAgilityCourse(random: Random(0), realm: Realm.melvor),
      isNull,
    );
    final running = built.startAgilityCourse(
      random: Random(0),
      realm: Realm.abyssal,
    )!;
    final activity = running.activeActivity! as AgilityActivity;
    expect(activity.obstacleIds, [tier1.id]);

    final pieces = running.currency(Currency.abyssalPieces);
    final builder = StateUpdateBuilder(running);
    consumeTicks(builder, activity.totalTicks, random: Random(0));
    final ran = builder.build();
    final agility = ran.skillState(Skill.agility);
    expect(agility.xp, startXpForLevel(99));
    expect(agility.abyssalXp, greaterThanOrEqualTo(tier1.placement.abyssalXp));
    expect(ran.currency(Currency.abyssalPieces), greaterThan(pieces));
  });

  test("an abyssal obstacle's modifiers apply beside the base course's", () {
    num foodHealing(GlobalState state) => state
        .createGlobalModifierProvider(conditionContext: ConditionContext.empty)
        .foodHealingValue(actionId: null);
    final state = trainer();
    expect(foodHealing(state), 0);
    // Tier 1 - 3 gives foodHealingValue 5.
    expect(foodHealing(state.withObstacleBuilt(tier1)), 5);
  });

  test('a modifier scoped to a skill not implemented yet describes it', () {
    final tier12 = abyss.agility.byId(const MelvorId('melvorItA:Tier_1_2'))!;
    expect(
      abyss.modifierMetadata.describeModifiers(
        tier12.modifiers,
        numberMultiplier: 10,
      ),
      contains(contains('Corruption')),
    );
  });

  test('destroying an abyssal obstacle leaves the base course', () {
    final melvorObstacle = abyss.agility
        .obstaclesForSlot(0, Realm.melvor)
        .first;
    final both = trainer()
        .withObstacleBuilt(melvorObstacle)
        .withObstacleBuilt(tier1);
    final destroyed = both.destroyAgilityObstacle(0, realm: Realm.abyssal);
    expect(destroyed.agility.course(Realm.abyssal).isEmpty, isTrue);
    expect(destroyed.agility.course(Realm.melvor).builtObstacles, [
      melvorObstacle.id,
    ]);
  });
}
