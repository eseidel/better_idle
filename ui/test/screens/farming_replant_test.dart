import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/disabled_button_tooltip.dart';
import 'package:ui/src/widgets/style.dart';

import '../helpers/ui_harness.dart';

/// Harvest & Replant Same: one tap per category for a whole farming run.
void main() {
  testScreen('Harvest & Replant Same harvests and plants the same crops', (
    t,
  ) async {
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
    final seed = t.registries.items.byId(potatoes.seedId);
    final state = GlobalState.test(
      t.registries,
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(seed, count: 100),
      ]),
      gp: 10000,
      unlockedPlots: farming.initialPlots(),
      plotStates: {
        for (final plot in plots)
          plot.id: PlotState(cropId: potatoes.id, growthTicksRemaining: 0),
      },
    );

    await t.pumpRoute('/farming', state);
    final label = 'Harvest & Replant Same (${plots.length})';
    // The button says what it does, since the label alone is terse.
    final tooltip = find.ancestor(
      of: find.text(label),
      matching: find.byType(Tooltip),
    );
    expect(
      t.tester.widget<Tooltip>(tooltip.first).message,
      'Harvest ready crops, then plant the same seed in each plot again, '
      'with the same compost',
    );
    await t.tap(find.text(label));

    final after = t.store.state;
    for (final plot in plots) {
      expect(after.plotStates[plot.id]?.cropId, potatoes.id);
      expect(after.plotStates[plot.id]?.isGrowing, isTrue);
    }
    expect(
      after.gp,
      10000 - GlobalState.harvestAllGpCost - GlobalState.plantAllGpCost,
    );
  });

  /// One ready plot of potatoes that was filled with Compost, and [held] more
  /// Compost in the bank.
  (GlobalState, MelvorId) compostedPlot(UiTester t, {required int held}) {
    final farming = t.registries.farming;
    final allotments = t.registries.farmingCategories.firstWhere(
      (c) => c.name == 'Allotments',
    );
    final potatoes = farming
        .cropsForCategory(allotments.id)
        .firstWhere((c) => c.unlockLevel == 1);
    final plotId = farming
        .plotsForCategory(allotments.id)
        .firstWhere((p) => farming.initialPlots().contains(p.id))
        .id;
    final compost = t.registries.items.byName('Compost');
    final state = GlobalState.test(
      t.registries,
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(t.registries.items.byId(potatoes.seedId), count: 100),
        if (held > 0) ItemStack(compost, count: held),
      ]),
      gp: 10000,
      unlockedPlots: farming.initialPlots(),
      plotStates: {
        plotId: PlotState(
          cropId: potatoes.id,
          growthTicksRemaining: 0,
          compostItems: List.filled(5, compost),
        ),
      },
    );
    return (state, plotId);
  }

  testScreen('replanting waits for the compost the plots held', (t) async {
    final (state, plotId) = compostedPlot(t, held: 4);
    await t.pumpRoute('/farming', state);
    await t.tap(
      find.ancestor(
        of: find.text('Harvest & Replant Same (1)'),
        matching: find.byType(DisabledButtonTooltip),
      ),
    );
    expect(find.text('Not enough Compost'), findsOneWidget);
    expect(t.store.state.plotStates[plotId]!.isReadyToHarvest, isTrue);
  });

  testScreen('replanting puts back the compost the plots held', (t) async {
    final (state, plotId) = compostedPlot(t, held: 5);
    await t.pumpRoute('/farming', state);
    // Harvest All, Plant All and Compost All.
    expect(find.text('9,000'), findsOneWidget);
    await t.tap(find.text('Harvest & Replant Same (1)'));
    final plot = t.store.state.plotStates[plotId]!;
    expect(plot.isGrowing, isTrue);
    expect(plot.compostApplied, PlotState.maxCompost);
    final compost = t.registries.items.byName('Compost');
    expect(t.store.state.inventory.countOfItem(compost), 0);
  });

  testScreen('the farming buttons say what they cost', (t) async {
    final farming = t.registries.farming;
    await t.pumpRoute(
      '/farming',
      t
          .state(currencies: {Currency.gp: 100})
          .copyWith(unlockedPlots: farming.initialPlots()),
    );
    final buttons = {
      'Harvest All': '2,000',
      'Harvest & Replant Same': '7,000',
      'Plant All': '5,000',
    };
    for (final MapEntry(key: label, value: fee) in buttons.entries) {
      final button = find
          .ancestor(
            of: find.textContaining(label),
            matching: find.byWidgetPredicate((w) => w is FilledButton),
          )
          .first;
      final cost = find.descendant(of: button, matching: find.text(fee));
      expect(cost, findsOneWidget, reason: label);
      // Too dear for 100 GP.
      expect(t.tester.widget<Text>(cost).style?.color, Style.errorColor);
    }
  });
}
