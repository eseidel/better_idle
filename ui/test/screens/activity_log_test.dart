import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/logic/redux_actions.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('an empty log says so and shows idle', (t) async {
    await t.pumpRoute('/activity_log', t.state());
    expect(find.text('Currently'), findsOneWidget);
    expect(find.text('Idle'), findsOneWidget);
    expect(find.text('No activity yet'), findsOneWidget);
  });

  testScreen('starting and stopping are listed newest first', (t) async {
    await t.pumpRoute('/woodcutting', t.state());
    await t.tap(find.text('Normal Tree'));

    await t.goTo('/activity_log');
    expect(find.text('Woodcutting – Normal Tree'), findsOneWidget);
    expect(find.text('Started Woodcutting – Normal Tree'), findsOneWidget);
    expect(find.text('Just now'), findsOneWidget);

    await t.goTo('/woodcutting');
    await t.tap(find.text('Normal Tree'));
    await t.goTo('/activity_log');
    expect(find.text('Idle'), findsOneWidget);
    final stopped = find.text('Stopped Woodcutting – Normal Tree');
    final started = find.text('Started Woodcutting – Normal Tree');
    expect(
      t.tester.getTopLeft(stopped).dy,
      lessThan(t.tester.getTopLeft(started).dy),
    );
  });

  testScreen('shows why the game stopped, with how long ago', (t) async {
    final ago = DateTime.timestamp().subtract(const Duration(hours: 2));
    final state = t.state().logActivity(
      'Stopped Runecrafting – Air Rune: out of inputs',
      at: ago,
    );
    await t.pumpRoute('/activity_log', state);
    expect(
      find.text('Stopped Runecrafting – Air Rune: out of inputs'),
      findsOneWidget,
    );
    expect(find.text('2 hours ago'), findsOneWidget);
  });

  testScreen('selling and equipping are logged', (t) async {
    final items = t.registries.items;
    final logs = items.byName('Normal Logs');
    final sword = items.byName('Bronze Sword');
    await t.pumpRoute(
      '/activity_log',
      t.state(
        inventory: Inventory.fromItems(items, [
          ItemStack(logs, count: 10),
          ItemStack(sword, count: 1),
        ]),
      ),
    );
    t.store
      ..dispatch(SellItemAction(item: logs, count: 10))
      ..dispatch(EquipGearAction(item: sword, slot: EquipmentSlot.weapon));
    await t.tester.pumpAndSettle();
    expect(find.text('Sold 10 Normal Logs'), findsOneWidget);
    expect(find.text('Equipped Bronze Sword'), findsOneWidget);
  });
}
