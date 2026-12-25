import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/mastery_pool.dart';

import '../helpers/ui_harness.dart';

/// Crop mastery shows where the player picks a crop, not on every plot.
void main() {
  testScreen('growing plots hide mastery; the crop picker shows it', (t) async {
    final farming = t.registries.farming;
    final allotments = t.registries.farmingCategories.firstWhere(
      (c) => c.name == 'Allotments',
    );
    final potatoes = farming
        .cropsForCategory(allotments.id)
        .firstWhere((c) => c.unlockLevel == 1);
    final plots = farming.plotsForCategory(allotments.id).take(2).toList();
    final seed = t.registries.items.byId(potatoes.seedId);
    final state = GlobalState.test(
      t.registries,
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(seed, count: 10),
      ]),
      unlockedPlots: {...farming.initialPlots(), for (final p in plots) p.id},
      actionStates: {potatoes.id: ActionState(masteryXp: startXpForLevel(5))},
      // One plot growing, the rest empty.
      plotStates: {
        plots.first.id: PlotState(
          cropId: potatoes.id,
          growthTicksRemaining: potatoes.growthTicks,
        ),
      },
    );

    await t.pumpRoute('/farming', state);
    expect(find.textContaining('remaining'), findsOneWidget);
    expect(find.byType(MasteryProgressCell), findsNothing);

    await t.tap(find.text('Plant Crop').first);
    expect(find.byType(MasteryProgressCell), findsWidgets);
    // Ten seeds, in brief: how many plots they plant.
    final plantable = 10 ~/ state.cropSeedCost(potatoes);
    expect(find.textContaining('Plants $plantable · '), findsOneWidget);
  });
}
