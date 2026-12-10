import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

void main() {
  /// Hurt, with the selected food slot empty and shrimp in the next one.
  GlobalState emptySelectedSlot(UiTester t, {required bool autoSwap}) {
    final shrimp = t.registries.items.byName('Shrimp');
    return GlobalState.test(
      t.registries,
      equipment: Equipment(
        foodSlots: [null, ItemStack(shrimp, count: 5), null],
        selectedFoodSlot: 0,
      ),
      health: const HealthState(lostHp: 50),
      shop: autoSwap
          ? const ShopState.empty().withPurchase(
              const MelvorId('melvorD:AutoSwapFood'),
            )
          : const ShopState.empty(),
    );
  }

  ElevatedButton eatButton(UiTester t) => t.tester.widget<ElevatedButton>(
    find.widgetWithText(ElevatedButton, 'Eat'),
  );

  testScreen('with Auto Swap Food, Eat on an empty slot eats the next food', (
    t,
  ) async {
    await t.pumpRoute('/combat', emptySelectedSlot(t, autoSwap: true));
    expect(eatButton(t).onPressed, isNotNull);

    await t.tap(find.widgetWithText(ElevatedButton, 'Eat'));
    expect(t.store.state.equipment.selectedFoodSlot, 1);
    expect(t.store.state.equipment.foodSlots[1]?.count, 4);
    expect(t.store.state.health.lostHp, lessThan(50));
  });

  testScreen('without Auto Swap Food, Eat on an empty slot is disabled', (
    t,
  ) async {
    await t.pumpRoute('/combat', emptySelectedSlot(t, autoSwap: false));
    expect(eatButton(t).onPressed, isNull);
  });
}
