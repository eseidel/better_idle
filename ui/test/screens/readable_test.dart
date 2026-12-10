import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('reading a message shows its text and can be repeated', (t) async {
    final bottle = t.registries.items.byName('Message in a Bottle');
    final state = GlobalState.test(
      t.registries,
      inventory: Inventory.empty(
        t.registries.items,
      ).adding(ItemStack(bottle, count: 1)),
    );
    await t.pumpRoute('/bank', state);
    await t.tap(find.byTooltip('Message in a Bottle'));

    await t.tap(find.widgetWithText(ElevatedButton, 'Read'));
    expect(find.text('A Forgotten Past'), findsOneWidget);
    expect(find.textContaining('Jealousy'), findsOneWidget);
    expect(find.text('Secret Fishing Area Unlocked'), findsOneWidget);
    expect(t.store.state.hasReadItem(bottle.id), isTrue);

    await t.tap(find.text('Close'));
    expect(find.text('A Forgotten Past'), findsNothing);

    // Melvor lets a book be read as often as the player likes.
    await t.tap(find.widgetWithText(ElevatedButton, 'Read again'));
    expect(find.text('A Forgotten Past'), findsOneWidget);
  }, size: UiTester.wide);
}
