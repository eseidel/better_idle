import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('the crop picker shows growth time with mastery applied', (
    t,
  ) async {
    final farming = t.registries.farming;
    final allotments = t.registries.farmingCategories.firstWhere(
      (c) => c.name == 'Allotments',
    );
    final potatoes = farming
        .cropsForCategory(allotments.id)
        .firstWhere((c) => c.unlockLevel == 1);
    final seed = t.registries.items.byId(potatoes.seedId);
    final state = GlobalState.test(
      t.registries,
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(seed, count: 10),
      ]),
      unlockedPlots: farming.initialPlots(),
      actionStates: {
        // Mastery 99 takes 10% off: 2h becomes 1h 48m.
        potatoes.id: ActionState(masteryXp: startXpForLevel(99)),
      },
    );
    expect(
      state.cropGrowthTicks(potatoes),
      (potatoes.growthTicks * 0.9).round(),
    );

    await t.pumpRoute('/farming', state);
    await t.tap(find.text('Plant Crop').first);
    expect(find.textContaining('1h 48m'), findsOneWidget);
  });
}
