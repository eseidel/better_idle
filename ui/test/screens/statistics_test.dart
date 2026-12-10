import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/statistics.dart';

import '../helpers/ui_harness.dart';

GlobalState _withStats(UiTester t, StatisticsTally tally) => GlobalState.test(
  t.registries,
  statistics: const Statistics.empty().adding(tally),
);

void main() {
  testScreen('opens on General with economy counters', (t) async {
    final state = _withStats(
      t,
      StatisticsTally()
        ..addGeneral(GeneralStat.itemsSold, 1234)
        ..addGeneral(GeneralStat.shopPurchases, 7),
    );
    await t.pumpRoute('/statistics', state);

    expect(find.text('Items sold'), findsOneWidget);
    expect(find.text('1,234'), findsOneWidget);
    expect(find.text('Shop purchases'), findsOneWidget);
  });

  testScreen('shows a skill page with its own labels', (t) async {
    final state = _withStats(
      t,
      StatisticsTally()
        ..addSkill(Skill.cooking, SkillStat.actions, 40)
        ..addSkill(Skill.cooking, SkillStat.failures, 9),
    );
    await t.pumpRoute('/statistics', state);
    await t.tap(find.widgetWithText(ChoiceChip, 'Cooking'));

    expect(find.text('Food burnt'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
    expect(find.text('40'), findsOneWidget);
    expect(find.text('Failed pickpockets'), findsNothing);
  });

  testScreen('Mining counts the veins it located', (t) async {
    final state = _withStats(
      t,
      StatisticsTally()
        ..addSkill(Skill.mining, SkillStat.veinsFound, 3)
        ..addSkill(Skill.mining, SkillStat.veinHpFound, 87),
    );
    await t.pumpRoute('/statistics', state);
    await t.tap(find.widgetWithText(ChoiceChip, 'Mining'));

    expect(find.text('Veins located'), findsOneWidget);
    expect(find.text('Vein HP located'), findsOneWidget);
    expect(find.text('87'), findsOneWidget);
  });

  testScreen('combat page shows kills and accuracy', (t) async {
    final state = _withStats(
      t,
      StatisticsTally()
        ..recordMonsterKill(const MelvorId('melvorD:Chicken'))
        ..recordMonsterKill(const MelvorId('melvorD:Cow'))
        ..addGeneral(GeneralStat.attacksHit, 3)
        ..addGeneral(GeneralStat.attacksMissed, 1),
    );
    await t.pumpRoute('/statistics', state);
    await t.tap(find.widgetWithText(ChoiceChip, 'Combat'));

    expect(find.text('Monsters killed'), findsOneWidget);
    expect(find.text('75.0%'), findsOneWidget);
  });

  testScreen('Golbin Raid page shows raid counters', (t) async {
    final state = GlobalState.test(
      t.registries,
      statistics: const Statistics.empty().recordingRaid(
        kills: 321,
        waves: 17,
        ticks: 600,
        coins: 456,
        died: true,
      ),
    );
    await t.pumpRoute('/statistics', state);
    await t.tap(find.widgetWithText(ChoiceChip, 'Golbin Raid'));

    expect(find.text('Golbins killed'), findsOneWidget);
    expect(find.text('321'), findsOneWidget);
    expect(find.text('Raid Coins earned'), findsOneWidget);
    expect(find.text('456'), findsOneWidget);
    expect(find.text('Most waves in a raid'), findsOneWidget);
  });

  test('skill pages show their skill-specific counters', () {
    final state = GlobalState.test(
      Registries.test(),
      statistics: const Statistics.empty().adding(
        StatisticsTally()
          ..addGeneral(GeneralStat.slayerCoinsEarned, 321)
          ..addGeneral(GeneralStat.agilityCoursesCompleted, 4)
          ..addGeneral(GeneralStat.mapRefinementsPurchased, 2)
          ..addGeneral(GeneralStat.herbsHarvested, 7)
          ..addGeneral(GeneralStat.ticksWaitingForCrops, 36000),
      ),
    );
    expect(
      statLinesFor(state, Skill.farming),
      contains(const StatLine('Herbs harvested', '7')),
    );
    // Crop wait time shows as a duration: 36000 ticks is an hour.
    expect(
      statLinesFor(state, Skill.farming),
      contains(
        StatLine('Time waiting for crops', compactDurationFromTicks(36000)),
      ),
    );
    expect(
      statLinesFor(state, Skill.slayer),
      contains(const StatLine('Slayer Coins earned', '321')),
    );
    expect(
      statLinesFor(state, Skill.agility),
      contains(const StatLine('Courses completed', '4')),
    );
    expect(
      statLinesFor(state, Skill.cartography),
      contains(const StatLine('Map refinements bought', '2')),
    );
    expect(
      statLinesFor(state, Skill.woodcutting).map((l) => l.label),
      isNot(contains('Courses completed')),
    );
  });

  test('passive and spending counters have their own lines', () {
    final state = GlobalState.test(
      Registries.test(),
      statistics: const Statistics.empty().adding(
        StatisticsTally()
          ..addSkill(Skill.cooking, SkillStat.passiveActions, 7)
          ..addSkill(Skill.firemaking, SkillStat.passiveActions, 3)
          ..addGeneral(GeneralStat.gpSpent, 999),
      ),
    );
    expect(
      statLinesFor(state, Skill.cooking),
      contains(const StatLine('Passive cooks', '7')),
    );
    expect(
      statLinesFor(state, Skill.firemaking),
      contains(const StatLine('Bonfires lit', '3')),
    );
    expect(
      statLinesFor(state, Skill.woodcutting).map((l) => l.label),
      isNot(contains('Passive cooks')),
    );
    expect(
      statLinesFor(state, StatisticsOverview.general),
      contains(const StatLine('GP spent in all', '999')),
    );
  });

  testScreen('remembers the selected page across navigation', (t) async {
    await t.pumpRoute('/statistics', t.state());
    await t.tap(find.widgetWithText(ChoiceChip, 'Thieving'));

    await t.goTo('/bank');
    await t.goTo('/statistics');

    final chip = t.tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Thieving'),
    );
    expect(chip.selected, isTrue);
    expect(find.text('Failed pickpockets'), findsOneWidget);
  });

  test('every category has lines and General leads', () {
    expect(statisticsCategories.first, StatisticsOverview.general);
    expect(statisticsCategories[1], Skill.combat);
    expect(statisticsCategories.toSet().length, statisticsCategories.length);
    final names = statisticsCategories.map((c) => c.name).toSet();
    expect(names.length, statisticsCategories.length);
  });

  test('expansion skills are listed only with their expansion', () {
    final base = Registries.test();
    expect(statisticsCategoriesFor(base), isNot(contains(Skill.archaeology)));
    expect(statisticsCategoriesFor(base), contains(Skill.woodcutting));
    final aod = Registries.test(expansions: const {Expansion.atlasOfDiscovery});
    expect(statisticsCategoriesFor(aod), contains(Skill.archaeology));
  });
}
