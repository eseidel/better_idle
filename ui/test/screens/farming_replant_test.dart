import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

import '../helpers/ui_harness.dart';

/// Harvest & Replant: one tap per category for a whole farming run.
void main() {
  testScreen('Harvest & Replant harvests and plants the same crops', (t) async {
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
    await t.tap(find.text('Harvest & Replant (${plots.length})'));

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
}
