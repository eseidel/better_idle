import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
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
      'Harvest ready crops, then plant the same seed in each plot again '
      '(7,000 GP)',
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
