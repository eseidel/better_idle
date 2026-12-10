import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/township_resources.dart';

import '../helpers/ui_harness.dart';

void main() {
  const woodId = MelvorId('melvorF:Wood');

  GlobalState town(UiTester t, {int wood = 50000, int cap = 100}) =>
      GlobalState.test(
        t.registries,
        township: TownshipState(
          registry: t.registries.township,
          worshipId: t.registries.township.deities.first.id,
          resources: {woodId: wood},
        ).setResourceCap(woodId, cap),
      );

  testScreen('tapping a resource opens its manager, which discards', (t) async {
    await t.pumpRoute('/township', town(t));
    await t.tap(find.byTooltip('Wood'));
    expect(find.byType(TownshipResourceDialog), findsOneWidget);

    await t.tap(find.widgetWithText(OutlinedButton, '10K'));
    expect(t.store.state.township.resourceAmount(woodId), 40000);

    await t.tap(find.widgetWithText(OutlinedButton, 'All'));
    expect(t.store.state.township.resourceAmount(woodId), 0);
  });

  testScreen('the cap slider sets the cap and the chip shows it', (t) async {
    await t.pumpRoute('/township', town(t, cap: 50));
    expect(find.text('Cap 50%'), findsOneWidget);

    await t.tap(find.byTooltip('Wood'));
    expect(find.textContaining('Storage cap: 50%'), findsOneWidget);

    // Dragging the slider all the way left caps Wood at nothing.
    await t.tester.drag(find.byType(Slider), const Offset(-2000, 0));
    await t.settle();
    expect(t.store.state.township.resourceCap(woodId), 0);
  });
}
