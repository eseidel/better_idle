import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

void main() {
  const grasslands = MelvorId('melvorF:Grasslands');
  const shelter = MelvorId('melvorF:Basic_Shelter');

  GlobalState town(UiTester t, {double efficiency = 100}) => GlobalState.test(
    t.registries,
    currencies: const {Currency.gp: 1000000},
    township: TownshipState(
      registry: t.registries.township,
      worshipId: t.registries.township.deities.first.id,
      resources: {
        const MelvorId('melvorF:Food'): 10000,
        const MelvorId('melvorF:Wood'): 10000,
      },
      biomes: {
        grasslands: BiomeState(
          buildings: {shelter: BuildingState(count: 1, efficiency: efficiency)},
        ),
      },
    ),
  );

  Finder quantity(String label) => find.descendant(
    of: find.byWidgetPredicate((w) => w is SegmentedButton),
    matching: find.text(label),
  );

  int shelters(UiTester t) =>
      t.store.state.township.buildingState(grasslands, shelter).count;

  testScreen('the chosen build quantity builds that many in one tap', (
    t,
  ) async {
    await t.pumpRoute('/township', town(t));
    await t.tap(quantity('10'));
    await t.tap(find.widgetWithText(ElevatedButton, 'Build 10').first);
    expect(shelters(t), 11);

    // Max is held to the room left: 20 at most. Building scrolled the
    // quantity picker out of the list.
    await t.tester.dragUntilVisible(
      quantity('Max'),
      find.byType(ListView).first,
      const Offset(0, 300),
    );
    await t.tap(quantity('Max'));
    await t.tap(find.widgetWithText(ElevatedButton, 'Build 9').first);
    expect(shelters(t), 20);
  });

  testScreen('the build quantity is remembered', (t) async {
    await t.pumpRoute('/township', town(t));
    await t.tap(quantity('100'));
    await t.goTo('/bank');
    await t.goTo('/township');
    final selected = t.tester.widget<SegmentedButton<Object?>>(
      find.byWidgetPredicate((w) => w is SegmentedButton),
    );
    expect(selected.selected.single.toString(), contains('hundred'));
  });

  testScreen('a damaged biome has its own repair button', (t) async {
    await t.pumpRoute('/township', town(t, efficiency: 50));
    await t.tap(find.widgetWithText(ElevatedButton, 'Repair Grasslands'));
    expect(
      t.store.state.township.buildingState(grasslands, shelter).efficiency,
      100,
    );
  });

  const mountains = MelvorId('melvorF:Mountains');
  const quarry = MelvorId('melvorF:Miners_Quarry');
  const pit = MelvorId('melvorF:Miners_Pit');
  const field = MelvorId('melvorF:Miners_Field');

  /// A town with every resource. With [minesMaxed], the Mountains' next
  /// mine is the Quarry.
  GlobalState rich(
    UiTester t, {
    int level = 52,
    int stone = 100000,
    bool minesMaxed = false,
  }) => GlobalState.test(
    t.registries,
    currencies: const {Currency.gp: 1000000},
    skillStates: {
      Skill.town: SkillState(xp: startXpForLevel(level), masteryPoolXp: 0),
    },
    township: TownshipState(
      registry: t.registries.township,
      worshipId: t.registries.township.deities.first.id,
      resources: {
        for (final r in t.registries.township.resources)
          r.id: r.id == const MelvorId('melvorF:Stone') ? stone : 100000,
      },
      biomes: {
        if (minesMaxed)
          mountains: BiomeState(
            buildings: {
              for (final id in [pit, field])
                id: BuildingState(
                  count: t.registries.township.buildingById(id)!.maxUpgrades,
                ),
            },
          ),
      },
    ),
  );

  Finder card(UiTester t, MelvorId building) => find
      .ancestor(
        of: find.text(t.registries.township.buildingById(building)!.name),
        matching: find.byType(Card),
      )
      .first;

  Finder inCard(UiTester t, MelvorId building, String text) =>
      find.descendant(of: card(t, building), matching: find.text(text));

  Future<void> show(UiTester t, Finder finder) => t.tester.dragUntilVisible(
    finder,
    find.byType(ListView).first,
    const Offset(0, -300),
    maxIteration: 200,
  );

  testScreen('a locked building says everything it still needs', (t) async {
    await t.pumpRoute('/township', rich(t, minesMaxed: true));
    await show(t, find.text('Miners Quarry'));
    expect(
      inCard(t, quarry, 'Requires Township level 60 (now 52)'),
      findsOneWidget,
    );
    expect(
      inCard(t, quarry, 'Requires 15,000 population (now 0)'),
      findsOneWidget,
    );
    expect(inCard(t, quarry, 'Locked'), findsOneWidget);
    expect(
      t.store.state.cannotBuildTownshipBuildingReason(mountains, quarry),
      isNotNull,
    );
  });

  testScreen('a building short of resources says how many more', (t) async {
    await t.pumpRoute('/township', rich(t, stone: 100));
    await show(t, find.text('Miners Pit'));
    expect(inCard(t, pit, 'Need 13 more Stone'), findsOneWidget);
    expect(inCard(t, pit, 'Build'), findsOneWidget);
  });

  testScreen('Affordable leaves out locked buildings', (t) async {
    await t.pumpRoute('/township', rich(t, minesMaxed: true));
    await t.tap(find.text('Affordable'));
    await show(t, find.text('School').first);
    expect(find.text('Miners Quarry', skipOffstage: false), findsNothing);
    expect(find.text('Locked', skipOffstage: false), findsNothing);
  });

  testScreen('buildings can be filtered by what they give', (t) async {
    await t.pumpRoute('/township', rich(t));
    Finder named(String name) => find.text(name, skipOffstage: false);
    final population = find.byTooltip('Buildings that give population');
    await t.tap(population);
    expect(named('Basic Shelter'), findsWidgets);
    expect(named('School'), findsNothing);
    expect(named('Farmland'), findsNothing);

    await t.tap(find.byTooltip('Buildings that give stone'));
    expect(named('Basic Shelter'), findsNothing);
    expect(named('Miners Pit'), findsWidgets);

    // Buildings that only change the town's rates.
    await t.tap(find.byTooltip('Buildings with other effects'));
    expect(named('Town Hall'), findsWidgets);
    expect(named('Miners Pit'), findsNothing);

    // A second tap shows everything again.
    await t.tap(find.byTooltip('Buildings with other effects'));
    expect(named('Grasslands'), findsOneWidget);
    expect(named('Basic Shelter'), findsWidgets);
  });

  testScreen('small bonuses are not rounded away', (t) async {
    await t.pumpRoute('/township', rich(t));
    await show(t, find.text('School').first);
    expect(
      inCard(t, const MelvorId('melvorF:School'), '+0.1%'),
      findsOneWidget,
    );
  });
}
