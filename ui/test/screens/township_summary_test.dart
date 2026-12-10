import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/township_summary.dart';

import '../helpers/ui_harness.dart';

void main() {
  const grasslands = MelvorId('melvorF:Grasslands');
  const tavern = MelvorId('melvorF:Tavern');

  GlobalState town(UiTester t, {MelvorId? seasonId}) => GlobalState.test(
    t.registries,
    currencies: const {Currency.gp: 1000000},
    township: TownshipState(
      registry: t.registries.township,
      worshipId: t.registries.township.deities.first.id,
      seasonId: seasonId,
      resources: {
        const MelvorId('melvorF:Food'): 10000,
        const MelvorId('melvorF:Wood'): 10000,
      },
      biomes: {
        grasslands: BiomeState(
          buildings: {tavern: const BuildingState(count: 4, efficiency: 50)},
        ),
      },
    ),
  );

  Future<void> openSummary(UiTester t, GlobalState state) async {
    await t.pumpRoute('/township', state);
    await t.tap(find.text('Summary'));
  }

  testScreen('build next suggests a building and builds it in one tap', (
    t,
  ) async {
    await openSummary(t, town(t));
    expect(find.byType(TownshipSummaryView), findsOneWidget);
    final best = TownshipReport.of(t.store.state).suggestions.first;
    final before = t.store.state.township
        .buildingState(best.biomeId, best.building.id)
        .count;

    await t.tap(find.widgetWithText(ElevatedButton, 'Build').first);
    expect(
      t.store.state.township
          .buildingState(best.biomeId, best.building.id)
          .count,
      before + 1,
    );
  });

  testScreen('town stats say what lowers happiness', (t) async {
    await openSummary(t, town(t, seasonId: const MelvorId('melvorF:Winter')));
    expect(find.text('Lowest: Winter'), findsWidgets);
    // The damaged Taverns lose half their 2% of happiness.
    expect(find.textContaining('Damage costs -1%'), findsOneWidget);
  });

  testScreen('a collapsed section stays collapsed', (t) async {
    await openSummary(t, town(t));
    expect(find.text('Citizens'), findsOneWidget);
    await t.tap(find.text('Town stats'));
    expect(find.text('Citizens'), findsNothing);

    await t.goTo('/bank');
    await t.goTo('/township');
    expect(find.text('Town stats'), findsOneWidget);
    expect(find.text('Citizens'), findsNothing);
  });
}
