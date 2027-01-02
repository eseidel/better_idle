import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/bank.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/services/toast_service.dart';
import 'package:ui/src/widgets/flourishes.dart';

import '../helpers/ui_harness.dart';

/// Animations that are only for fun.
void main() {
  /// A farm with every starting allotment ready, its first crop dead when
  /// [firstDied], and what it grows.
  (GlobalState, int plots, Item crop) readyFarm(
    UiTester t, {
    bool firstDied = false,
  }) {
    final farming = t.registries.farming;
    final allotments = t.registries.farmingCategories.firstWhere(
      (c) => c.name == 'Allotments',
    );
    final potatoes = farming
        .cropsForCategory(allotments.id)
        .firstWhere((c) => c.unlockLevel == 1);
    final plots = farming
        .plotsForCategory(allotments.id)
        .where((p) => farming.initialPlots().contains(p.id))
        .toList();
    final state = GlobalState.test(
      t.registries,
      gp: 10000,
      unlockedPlots: farming.initialPlots(),
      plotStates: {
        for (final plot in plots)
          plot.id: PlotState(
            cropId: potatoes.id,
            growthTicksRemaining: 0,
            isDead: firstDied && plot == plots.first,
          ),
      },
    );
    return (state, plots.length, t.registries.items.byId(potatoes.productId));
  }

  List<Item> inFlight(UiTester t) =>
      t.tester.state<FlightLayerState>(find.byType(FlightLayer)).inFlight;

  /// Taps without letting the flight finish.
  Future<void> tapOnce(UiTester t, Finder finder) async {
    await t.tester.ensureVisible(finder);
    await t.tester.tap(finder);
    await t.tester.pump();
  }

  Future<void> land(UiTester t) async {
    await t.tester.pump(const Duration(seconds: 3));
    await t.tester.pump();
  }

  for (final (name, size) in [
    ('phone', UiTester.phone),
    ('desktop', UiTester.wide),
  ]) {
    testScreen('harvested crops fly to the bank ($name)', (t) async {
      final (state, plots, crop) = readyFarm(t);
      await t.pumpRoute('/farming', state);
      await tapOnce(t, find.text('Harvest All ($plots)'));
      expect(inFlight(t), isNotEmpty);
      expect(inFlight(t).toSet(), {crop});
      await land(t);
      expect(inFlight(t), isEmpty);
    }, size: size);
  }

  testScreen('a dead crop does not fly', (t) async {
    final (state, _, _) = readyFarm(t, firstDied: true);
    await t.pumpRoute('/farming', state);
    await tapOnce(t, find.text('Died: tap to clear'));
    expect(inFlight(t), isEmpty);
    await land(t);
  });

  testScreen('nothing flies with playful animations off', (t) async {
    DisplaySetting.flourishes.set(value: false);
    final (state, plots, _) = readyFarm(t);
    await t.pumpRoute('/farming', state);
    await tapOnce(t, find.text('Harvest All ($plots)'));
    expect(inFlight(t), isEmpty);
    await land(t);
  });

  testScreen('nothing flies when the device asks for less motion', (t) async {
    t.tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      t.tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    final (state, plots, _) = readyFarm(t);
    await t.pumpRoute('/farming', state);
    await tapOnce(t, find.text('Harvest All ($plots)'));
    expect(inFlight(t), isEmpty);
    await land(t);
  });

  testScreen('collected combat loot flies to the bank', (t) async {
    final bones = t.registries.items.byName('Bones');
    await t.pumpRoute(
      '/combat',
      t.state().copyWith(loot: LootState(stacks: [ItemStack(bones, count: 3)])),
    );
    await tapOnce(t, find.text('Loot All'));
    expect(inFlight(t).toSet(), {bones});
    await land(t);
  });

  /// Two stacks the other way round from the standard order.
  GlobalState unsortedBank(UiTester t) {
    final items = t.registries.items;
    return t.state(
      inventory: Inventory.fromItems(items, [
        ItemStack(items.byName('Oak Logs'), count: 1),
        ItemStack(items.byName('Normal Logs'), count: 1),
      ]),
    );
  }

  testScreen('sorting the bank slides items to their places', (t) async {
    await t.pumpRoute('/bank', unsortedBank(t));
    final logs = find.byTooltip('Normal Logs');
    final before = t.tester.getCenter(logs);
    await tapOnce(t, find.byIcon(Icons.sort));
    // Still where it was, and on its way.
    expect((t.tester.getCenter(logs) - before).distance, lessThan(1));
    await t.tester.pump(const Duration(seconds: 1));
    expect((t.tester.getCenter(logs) - before).distance, greaterThan(40));
    final cells = [
      for (final element in find.byType(StackCell).evaluate())
        (element.widget as StackCell).stack.item,
    ];
    expect(cells, [
      for (final stack in t.store.state.inventory.items) stack.item,
    ]);
  });

  testScreen('sorting is instant with playful animations off', (t) async {
    DisplaySetting.flourishes.set(value: false);
    await t.pumpRoute('/bank', unsortedBank(t));
    final logs = find.byTooltip('Normal Logs');
    final before = t.tester.getCenter(logs);
    await tapOnce(t, find.byIcon(Icons.sort));
    expect((t.tester.getCenter(logs) - before).distance, greaterThan(40));
  });

  testScreen('finding a pet throws confetti', (t) async {
    await t.pumpRoute('/bank', t.state());
    toastService.showPetUnlocked(t.registries.pets.pets.first.id);
    await t.settle();
    expect(find.byType(Confetti), findsOneWidget);
    // It doesn't get in the way of the button.
    await t.tap(find.text('OK'));
    expect(find.text('Pet Found!'), findsNothing);
  });
}
