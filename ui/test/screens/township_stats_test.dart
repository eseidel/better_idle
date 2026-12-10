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
}
