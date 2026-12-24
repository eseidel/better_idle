import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/main.dart';
import 'package:ui/src/logic/game_loop.dart';
import 'package:ui/src/logic/game_store.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/router.dart';

import 'helpers/ui_harness.dart';

void main() {
  // Adding an expansion, switching saves and starting a new game all replace
  // the store while the app runs. On the web saving is instant, so no frame
  // is drawn between the old game and the new one.
  testScreen('the screen follows the new game when the store is replaced', (
    t,
  ) async {
    Future<Store<GlobalState>> show(GlobalState state) async {
      final store = createGameStore(initialState: state);
      final gameLoop = GameLoop(store);
      addTearDown(gameLoop.dispose);
      await t.pumpGame(GameView(store: store, gameLoop: gameLoop));
      return store;
    }

    final farming = t.registries.farming;
    final category = t.registries.farmingCategories.firstWhere(
      (c) => c.name == 'Allotments',
    );
    final crop = farming
        .cropsForCategory(category.id)
        .firstWhere((c) => c.unlockLevel == 1);
    final plot = farming
        .plotsForCategory(category.id)
        .firstWhere((p) => farming.initialPlots().contains(p.id));
    final items = t.registries.items;

    router.go('/settings');
    await show(t.state());
    final store = await show(
      GlobalState.test(
        t.registries,
        inventory: Inventory.fromItems(items, [
          ItemStack(items.byId(crop.seedId), count: 100),
        ]),
        unlockedPlots: {plot.id},
      ),
    );
    await t.goTo('/farming');
    expect(find.text('Plant Crop'), findsOneWidget);

    // Planting shows no toast, whose arrival would redraw the page anyway.
    store.dispatch(
      PlantCropAction(plotId: plot.id, crop: crop, random: Random(0)),
    );
    await t.settle();

    expect(store.state.plotStates[plot.id]!.isGrowing, isTrue);
    expect(find.text('Plant Crop'), findsNothing);
  });
}
