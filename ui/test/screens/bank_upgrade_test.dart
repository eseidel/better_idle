import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/screens/bank.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('the upgrade quantity starts at as many as affordable', (t) async {
    final helmet = t.registries.items.byName('Bronze Helmet');
    final silver = t.registries.items.byName('Silver Bar');
    // Each upgrade costs a helmet, 10 Silver Bars and 5,000 GP: 3 affordable.
    final state = t.state(
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(helmet, count: 3),
        ItemStack(silver, count: 40),
      ]),
      currencies: {Currency.gp: 20000},
    );
    final store = await t.pumpRoute('/bank', state);

    await t.tap(
      find.byWidgetPredicate((w) => w is StackCell && w.stack.item == helmet),
    );
    expect(find.text('Quantity: 3'), findsOneWidget);
    await t.tap(find.text('Upgrade x3'));

    expect(store.state.inventory.countById(helmet.id), 0);
    expect(store.state.inventory.countById(silver.id), 10);
  }, size: UiTester.wide);
}
