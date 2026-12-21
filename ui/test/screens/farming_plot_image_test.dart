import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/item_image.dart';

import '../helpers/ui_harness.dart';

/// A growing plot shows its seed and a grown one its crop, as Melvor's do.
void main() {
  testScreen('a plot shows the seed while growing, the crop once grown', (
    t,
  ) async {
    final farming = t.registries.farming;
    final allotments = t.registries.farmingCategories.firstWhere(
      (c) => c.name == 'Allotments',
    );
    final potatoes = farming
        .cropsForCategory(allotments.id)
        .firstWhere((c) => c.unlockLevel == 1);
    final [growing, grown] = farming
        .plotsForCategory(allotments.id)
        .take(2)
        .toList();
    final seed = t.registries.items.byId(potatoes.seedId);
    final product = t.registries.items.byId(potatoes.productId);
    Finder image(Item item) =>
        find.byWidgetPredicate((w) => w is ItemImage && w.item == item);

    await t.pumpRoute(
      '/farming',
      GlobalState.test(
        t.registries,
        unlockedPlots: {...farming.initialPlots(), growing.id, grown.id},
        plotStates: {
          growing.id: PlotState(
            cropId: potatoes.id,
            growthTicksRemaining: potatoes.growthTicks,
          ),
        },
      ),
    );
    expect(image(seed), findsOneWidget);
    expect(image(product), findsNothing);

    await t.pumpRoute(
      '/farming',
      GlobalState.test(
        t.registries,
        unlockedPlots: {...farming.initialPlots(), growing.id, grown.id},
        plotStates: {
          grown.id: PlotState(cropId: potatoes.id, growthTicksRemaining: 0),
        },
      ),
    );
    expect(image(product), findsOneWidget);
    expect(image(seed), findsNothing);
  });

  testScreen('success shows only while below 100%', (t) async {
    final farming = t.registries.farming;
    final allotments = t.registries.farmingCategories.firstWhere(
      (c) => c.name == 'Allotments',
    );
    final potatoes = farming
        .cropsForCategory(allotments.id)
        .firstWhere((c) => c.unlockLevel == 1);
    final [plain, composted] = farming
        .plotsForCategory(allotments.id)
        .take(2)
        .toList();
    // Enough compost to make the harvest certain.
    final compost = t.registries.items.all.firstWhere(
      (i) => (i.compostValue ?? 0) > 0 && 50 % i.compostValue! == 0,
    );
    await t.pumpRoute(
      '/farming',
      GlobalState.test(
        t.registries,
        unlockedPlots: {...farming.initialPlots(), plain.id, composted.id},
        plotStates: {
          plain.id: PlotState(
            cropId: potatoes.id,
            growthTicksRemaining: potatoes.growthTicks,
          ),
          composted.id: PlotState(
            cropId: potatoes.id,
            growthTicksRemaining: potatoes.growthTicks,
            compostItems: [
              for (var i = 0; i < 50 ~/ compost.compostValue!; i++) compost,
            ],
          ),
        },
      ),
    );
    expect(find.text('Success: 50%'), findsOneWidget);
    expect(find.textContaining('Success: 100'), findsNothing);
  });
}
