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
}
