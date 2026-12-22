import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/township_resources.dart';

import '../helpers/ui_harness.dart';

void main() {
  const woodId = MelvorId('melvorF:Wood');

  const stoneId = MelvorId('melvorF:Stone');

  GlobalState town(UiTester t, {int wood = 50000, int cap = 100}) =>
      GlobalState.test(
        t.registries,
        township: TownshipState(
          registry: t.registries.township,
          worshipId: t.registries.township.deities.first.id,
          resources: {woodId: wood, stoneId: 20000},
        ).setResourceCap(woodId, cap),
      );

  testScreen('tapping a resource opens its manager, which discards', (t) async {
    await t.pumpRoute('/township', town(t));
    await t.tap(find.byTooltip('Manage Wood'));
    expect(find.byType(TownshipResourceDialog), findsOneWidget);

    await t.tap(find.widgetWithText(OutlinedButton, '10K'));
    expect(t.store.state.township.resourceAmount(woodId), 40000);
  });

  testScreen('discarding all asks first', (t) async {
    await t.pumpRoute('/township', town(t));
    await t.tap(find.byTooltip('Manage Wood'));

    await t.tap(find.widgetWithText(OutlinedButton, 'All'));
    expect(find.text('Discard all Wood?'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    expect(t.store.state.township.resourceAmount(woodId), 50000);

    await t.tap(find.widgetWithText(OutlinedButton, 'All'));
    await t.tap(find.text('Discard all'));
    expect(t.store.state.township.resourceAmount(woodId), 0);
    expect(find.byType(TownshipResourceDialog), findsOneWidget);
  });

  testScreen('Manage storage switches resources and remembers the last', (
    t,
  ) async {
    await t.pumpRoute('/township', town(t));
    await t.tap(find.text('Manage storage'));
    expect(find.byType(TownshipResourceDialog), findsOneWidget);

    await t.tap(find.widgetWithText(ChoiceChip, 'Stone'));
    await t.tap(find.widgetWithText(OutlinedButton, '10K'));
    expect(t.store.state.township.resourceAmount(stoneId), 10000);
    expect(t.store.state.township.resourceAmount(woodId), 50000);

    await t.tap(find.text('Close'));
    await t.goTo('/bank');
    await t.goTo('/township');
    await t.tap(find.text('Manage storage'));
    final stone = t.tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Stone'),
    );
    expect(stone.selected, isTrue);
  });

  testScreen('Summary tab resources open the manager', (t) async {
    await t.pumpRoute('/township', town(t));
    await t.tap(find.text('Summary'));
    await t.tap(find.byTooltip('Manage Wood'));
    expect(find.byType(TownshipResourceDialog), findsOneWidget);
    await t.tap(find.widgetWithText(OutlinedButton, '10K'));
    expect(t.store.state.township.resourceAmount(woodId), 40000);
  });

  testScreen('the cap slider sets the cap and the chip shows it', (t) async {
    await t.pumpRoute('/township', town(t, cap: 50));
    expect(find.text('Cap 50%'), findsOneWidget);

    await t.tap(find.byTooltip('Manage Wood'));
    expect(find.textContaining('Storage cap: 50%'), findsOneWidget);

    // Dragging the slider all the way left caps Wood at nothing.
    await t.tester.drag(find.byType(Slider), const Offset(-2000, 0));
    await t.settle();
    expect(t.store.state.township.resourceCap(woodId), 0);
  });

  testScreen('bank items convert into the resource, remembering quantity', (
    t,
  ) async {
    // Only Throne of the Herald has conversions.
    final registries = (await t.tester.runAsync(
      () => loadCachedRegistries(
        cacheDir: Directory('.cache'),
        expansions: {Expansion.throneOfTheHerald},
      ),
    ))!;
    const food = MelvorId('melvorF:Food');
    final fish = registries.items.byId(const MelvorId('melvorTotH:Lava_Fish'));
    final tradingPost = registries.township.buildingById(
      const MelvorId('melvorF:Trading_Post'),
    )!;
    final state = GlobalState.test(
      registries,
      inventory: Inventory.fromItems(registries.items, [
        ItemStack(fish, count: 500),
      ]),
      township: TownshipState(
        registry: registries.township,
        worshipId: registries.township.deities.first.id,
        biomes: {
          tradingPost.validBiomes.first: BiomeState(
            buildings: {tradingPost.id: const BuildingState(count: 1)},
          ),
        },
      ),
    );
    await t.pump(const TownshipResourceDialog(resourceId: food), state);
    expect(find.text('Lava Fish'), findsOneWidget);

    await t.tap(find.widgetWithText(ChoiceChip, '10'));
    final rate = state.townshipConversionRate(
      registries.township.conversion(fish.id, food)!,
    );
    await t.tap(find.widgetWithText(OutlinedButton, '+${rate * 10}'));
    expect(t.store.state.inventory.countOfItem(fish), 490);
    expect(t.store.state.township.resourceAmount(food), rate * 10);

    // The chosen quantity comes back with the dialog.
    await t.pump(const TownshipResourceDialog(resourceId: food), state);
    final ten = t.tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, '10'),
    );
    expect(ten.selected, isTrue);
  });
}
