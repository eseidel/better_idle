import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/screens/bank.dart';

import '../helpers/ui_harness.dart';

void main() {
  // Melvor: bank2.js `useEightOnClick`; one 8 is used, a roll of 8 on a d8
  // gives eight more.
  testScreen('the 8 can be used from the bank', (t) async {
    final eight = t.registries.items.byId(eightItemId);
    final state = t.state(
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(eight, count: 3),
      ]),
    );
    final store = await t.pumpRoute('/bank', state);

    await t.tap(
      find.byWidgetPredicate((w) => w is StackCell && w.stack.item == eight),
    );
    await t.tap(find.text('Use'));

    expect(store.state.inventory.countById(eightItemId), anyOf(2, 10));
  }, size: UiTester.wide);
}
