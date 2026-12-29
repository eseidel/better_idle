import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/screens/bank.dart';

import '../helpers/ui_harness.dart';

void main() {
  // Melvor: bank2.js `claimItemOnClick`; each Bank Slot Token is +1 slot.
  testScreen('claims every Bank Slot Token for bank space', (t) async {
    final token = t.registries.items.byName('Bank Slot Token');
    final state = t.state(
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(token, count: 3),
      ]),
    );
    final store = await t.pumpRoute('/bank', state);
    final capacity = store.state.inventoryCapacity;

    await t.tap(
      find.byWidgetPredicate((w) => w is StackCell && w.stack.item == token),
    );
    expect(
      find.text('Claimed tokens keep their bonus. Claimed so far: 0.'),
      findsOneWidget,
    );
    await t.tap(find.text('Claim 3'));

    expect(store.state.inventory.countById(token.id), 0);
    expect(store.state.claimedTokens, {token.id: 3});
    expect(store.state.inventoryCapacity, capacity + 3);
  }, size: UiTester.wide);
}
