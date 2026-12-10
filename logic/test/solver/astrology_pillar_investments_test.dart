import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/solver/analysis/planned_action.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/strategy/controller.dart';
import 'package:logic/src/solver/strategy/investment.dart';
import 'package:logic/src/solver/strategy/investments.dart';
import 'package:logic/src/solver/strategy/projection.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  late GlobalState fresh;
  late AstrologyAction deedree;

  setUpAll(() async {
    await loadTestRegistries();
    fresh = GlobalState.empty(testRegistries);
    deedree = testRegistries.astrology.actions.firstWhere(
      (a) => a.name == 'Deedree',
    );
  });

  AstrologyInvestment deedreeXp(int level) =>
      AstrologyInvestment(deedree, AstrologyModifierType.standard, 0, level);

  group('astrology investments (#889)', () {
    test('the next level of each unlocked modifier that touches a skill', () {
      final options = astrologyInvestments(fresh, fresh, {Skill.woodcutting});
      // Deedree's first standard modifier (+1% Woodcutting XP) unlocks at
      // mastery 1; its others need mastery the fresh state lacks.
      expect(options, contains(deedreeXp(1)));
      expect(
        options.where((o) => o.constellation == deedree),
        everyElement(
          isA<AstrologyInvestment>().having(
            (o) => o.modifier.unlockMasteryLevel,
            'unlock mastery',
            1,
          ),
        ),
      );
      final bought = deedreeXp(1).apply(fresh);
      expect(
        astrologyInvestments(bought, bought, {Skill.woodcutting}),
        contains(deedreeXp(2)),
      );
    });

    test('costs stardust, no GP, and needs the level before it', () {
      final first = deedreeXp(1);
      expect(first.gpCost(fresh), 0);
      expect(first.itemCost(fresh), {const MelvorId('melvorF:Stardust'): 10});
      expect(first.isEligible(fresh), isTrue);
      expect(deedreeXp(2).isEligible(fresh), isFalse);
      expect(deedreeXp(2).isEligible(first.apply(fresh)), isTrue);
      expect(first.touches(Skill.woodcutting), isTrue);
      expect(first.touches(Skill.fishing), isFalse);
    });

    test('constellations make stardust (ItemSources)', () {
      expect(
        ItemSources.of(
          testRegistries,
        ).producersOf(const MelvorId('melvorF:Stardust')),
        contains(deedree),
      );
    });

    test('the projection studies for the stardust, then buys', () {
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 30);
      final projection = projectGoal(fresh, goal, purchases: [deedreeXp(1)])!;
      final first = projection.stages.first;
      expect(first.end, isA<ItemsMade>());
      expect(first.shares.keys.single, PlannedSkillAction(deedree));
      expect(projection.stages[1].end, isA<PurchaseMade>());
      expect(
        projection.end.astrology
            .stateFor(deedree.id.localId)
            .levelFor(AstrologyModifierType.standard, 0),
        1,
      );
    });

    test('the controller studies and buys it on the engine', () {
      const goal = ReachSkillLevelGoal(Skill.woodcutting, 20);
      final investment = deedreeXp(1);
      final projection = projectGoal(fresh, goal, purchases: [investment])!;
      final run = runStrategy(
        fresh,
        goal,
        random: Random(1),
        given: StrategicPlan(
          goal: goal,
          purchases: [ScoredInvestment(investment, 0)],
          rejected: const [],
          projection: projection,
          baselineTicks: projection.ticks,
        ),
      );
      expect(run.goalReached, isTrue, reason: run.failure);
      expect(run.purchased, [investment]);
      expect(
        run.state.astrology
            .stateFor(deedree.id.localId)
            .levelFor(AstrologyModifierType.standard, 0),
        1,
      );
    });

    test('the planner buys Deedree for a long Woodcutting goal', () {
      final plan = planInvestments(
        fresh,
        const MultiSkillGoal([
          ReachSkillLevelGoal(Skill.woodcutting, 60),
          ReachSkillLevelGoal(Skill.astrology, 30),
        ]),
      )!;
      expect(plan.purchases.map((p) => p.purchase), contains(deedreeXp(1)));
    });
  });

  test('the cheapest investment counts what its items sell for', () {
    final axe = ShopInvestment(
      testRegistries.shop.all.firstWhere((p) => p.name == 'Iron Axe'),
    );
    // Deedree's first level costs no GP but 10 stardust, which sell for
    // 100 GP: the 50 GP axe comes first.
    final next = cheapestEligible(fresh, [deedreeXp(1), axe])!;
    expect(next.purchase, axe);
    expect(next.cost, 50);
    // Alone, it is next, at no GP.
    expect(cheapestEligible(fresh, [deedreeXp(1)])!.cost, 0);
  });

  group('pillar investments (#889)', () {
    late AgilityPillar skilling;

    setUpAll(() {
      skilling = testRegistries.agility.pillars.firstWhere(
        (p) => p.name == 'Pillar of Skilling',
      );
    });

    GlobalState fullCourse(GlobalState state) {
      // The pillar slot's obstacle count (10), from slot 0 on.
      final count = testRegistries.agility
          .pillarSlot(skilling.slot, Realm.melvor)!
          .obstacleCount;
      var agility = state.agility;
      for (var slot = 0; slot < count; slot++) {
        final obstacle = testRegistries.agility.obstacles.firstWhere(
          (o) => o.placement.realm == Realm.melvor && o.category == slot,
        );
        agility = agility.withObstacle(Realm.melvor, slot, obstacle.id);
      }
      return state.copyWith(agility: agility);
    }

    test('is a candidate for the skills its modifiers touch', () {
      final options = pillarInvestments(fresh, {Skill.woodcutting});
      expect(options, contains(PillarInvestment(skilling)));
      // Pillar of Combat's evasion and HP touch no skill.
      expect(options.map((p) => p.name), isNot(contains('Pillar of Combat')));
    });

    test('needs Agility 99 and the obstacles that make it active', () {
      final pillar = PillarInvestment(skilling);
      expect(pillar.levelRequirements(fresh).single.level, 99);
      final at99 = fresh.addSkillXp(Skill.agility, startXpForLevel(99));
      expect(pillar.isEligible(at99), isFalse, reason: 'no obstacles');
      final built = fullCourse(at99);
      expect(pillar.isEligible(built), isTrue);
      expect(pillar.gpCost(built), 50000000);
      expect(pillar.itemCost(built), hasLength(2));
      final applied = pillar.apply(built);
      expect(
        applied.isAgilityPillarActive(skilling.slot, Realm.melvor),
        isTrue,
      );
      expect(pillar.isEligible(applied), isFalse, reason: 'slot is taken');
      expect(pillarInvestments(applied, {Skill.woodcutting}), isEmpty);
    });
  });
}
