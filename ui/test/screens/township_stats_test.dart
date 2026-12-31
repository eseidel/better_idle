import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('town statistics show the Town Hall tax and its GP', (t) async {
    final township = t.registries.township;
    final hall = township.buildingById(const MelvorId('melvorF:Town_Hall'))!;
    await t.pumpRoute(
      '/township',
      GlobalState.test(
        t.registries,
        township: TownshipState(
          registry: township,
          worshipId: township.deities.first.id,
          biomes: {
            hall.validBiomes.single: BiomeState(
              buildings: {hall.id: const BuildingState(count: 2)},
            ),
          },
        ),
      ),
    );
    final stats = t.store.state.townshipStats;
    expect(stats.taxRate, 20);
    expect(find.text('Tax Rate'), findsOneWidget);
    expect(find.text('20%'), findsOneWidget);
    expect(find.text(preciseNumberString(stats.gpPerUpdate)), findsOneWidget);
  });

  testScreen('tapping a town statistic explains it', (t) async {
    final township = t.registries.township;
    await t.pumpRoute(
      '/township',
      GlobalState.test(
        t.registries,
        township: TownshipState(
          registry: township,
          worshipId: township.deities.first.id,
          seasonId: const MelvorId('melvorF:Winter'),
          health: 80,
        ),
      ),
    );
    final stats = t.store.state.townshipStats;
    await t.tap(find.text('Health'));
    expect(
      find.textContaining(
        '${stats.effectivePopulation} of ${stats.population} work now',
      ),
      findsOneWidget,
    );
    for (final (label, says) in [
      ('Population', "doesn't grow by itself"),
      ('Happiness', 'Raises your population'),
      ('Education', 'Raises the resources your buildings make'),
      ('Worship', "deity's bonuses"),
      ('Tax Rate', 'each working citizen pays'),
    ]) {
      await t.tap(find.text(label).first);
      expect(find.textContaining(says), findsOneWidget, reason: label);
    }
    // Winter takes 50 off both.
    await t.tap(find.text('Education').first);
    expect(find.textContaining('-50 of it comes from the season'), findsOne);
  });
}
