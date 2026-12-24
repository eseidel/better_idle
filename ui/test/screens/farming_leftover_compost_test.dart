import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/item_image.dart';

import '../helpers/ui_harness.dart';

/// The compost picker says what each kind does, and a harvest can leave its
/// compost in the plot for the next crop.
void main() {
  testScreen('a plot shows the compost left in it, and plants with it', (
    t,
  ) async {
    final items = t.registries.items;
    final farming = t.registries.farming;
    final allotments = t.registries.farmingCategories.firstWhere(
      (c) => c.name == 'Allotments',
    );
    final potatoes = farming
        .cropsForCategory(allotments.id)
        .firstWhere((c) => c.unlockLevel == 1);
    final compost = items.byName('Compost');
    final plot = farming
        .plotsForCategory(allotments.id)
        .firstWhere((p) => farming.initialPlots().contains(p.id));
    await t.pumpRoute(
      '/farming',
      GlobalState.test(
        t.registries,
        inventory: Inventory.fromItems(items, [
          ItemStack(items.byId(potatoes.seedId), count: 100),
          ItemStack(compost, count: 20),
        ]),
        unlockedPlots: {plot.id},
        plotStates: {plot.id: PlotState(compostItems: List.filled(5, compost))},
      ),
    );
    expect(find.text('in plot'), findsOneWidget);

    await t.tap(find.text('Plant Crop'));
    // The plot is a sure harvest before any more compost is chosen.
    expect(find.text('Success chance: 100%'), findsOneWidget);
    await t.tap(
      find
          .descendant(
            of: find.byType(SegmentedButton<int>),
            matching: find.byWidgetPredicate(
              (w) => w is ItemImage && w.item == compost,
            ),
          )
          .first,
    );
    expect(
      find.text('Compost: +10% success chance each, up to 5 per plot'),
      findsOneWidget,
    );
    await t.tap(
      find
          .descendant(
            of: find.byType(SegmentedButton<int>),
            matching: find.byWidgetPredicate(
              (w) => w is ItemImage && w.item == items.byName('Weird Gloop'),
            ),
          )
          .first,
    );
    expect(
      find.text('Weird Gloop: +50% success chance and +20% harvest'),
      findsOneWidget,
    );
    await t.tap(
      find
          .descendant(
            of: find.byType(SegmentedButton<int>),
            matching: find.byWidgetPredicate(
              (w) => w is ItemImage && w.item == compost,
            ),
          )
          .first,
    );
    await t.tap(find.widgetWithText(ListTile, 'Potatoes'));

    expect(find.byType(AlertDialog), findsNothing);
    final planted = t.store.state.plotStates[plot.id]!;
    expect(planted.isGrowing, isTrue);
    expect(planted.compostApplied, 50);
    expect(t.store.state.inventory.countOfItem(compost), 20);
    // The growing crop still says what it was composted with.
    expect(find.text('in plot'), findsOneWidget);
  });
}
