import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/item_image.dart';

import '../helpers/ui_harness.dart';

/// Text the player typed and options they picked in dialogs survive leaving
/// the page and coming back. See "Remembering UI state" in CLAUDE.md.
void main() {
  testScreen('bank remembers the search text until it is closed', (t) async {
    final items = t.registries.items;
    final state = GlobalState.test(
      t.registries,
      inventory: Inventory.fromItems(items, [
        ItemStack(items.byName('Normal Logs'), count: 5),
        ItemStack(items.byName('Oak Logs'), count: 5),
      ]),
    );
    await t.pumpRoute('/bank', state);
    expect(find.byType(TextField), findsNothing);

    await t.tap(find.byTooltip('Search'));
    await t.tester.enterText(find.byType(TextField), 'oak');
    await t.tester.pumpAndSettle();

    await t.goTo('/shop');
    await t.goTo('/bank');
    final field = t.tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'oak');
    bool showsItem(String name) => find
        .byWidgetPredicate((w) => w is ItemImage && w.item.name == name)
        .evaluate()
        .isNotEmpty;
    expect(showsItem('Oak Logs'), isTrue);
    expect(showsItem('Normal Logs'), isFalse);

    await t.tap(find.byTooltip('Close search'));
    await t.goTo('/shop');
    await t.goTo('/bank');
    expect(find.byType(TextField), findsNothing);
  });

  testScreen('farming remembers the compost choice', (t) async {
    final items = t.registries.items;
    final farming = t.registries.farming;
    final allotments = t.registries.farmingCategories.firstWhere(
      (c) => c.name == 'Allotments',
    );
    final potatoes = farming
        .cropsForCategory(allotments.id)
        .firstWhere((c) => c.unlockLevel == 1);
    final compost = items.byName('Compost');
    final state = GlobalState.test(
      t.registries,
      inventory: Inventory.fromItems(items, [
        ItemStack(items.byId(potatoes.seedId), count: 10),
        ItemStack(compost, count: 20),
      ]),
      unlockedPlots: farming.initialPlots(),
    );
    await t.pumpRoute('/farming', state);
    await t.tap(find.text('Plant Crop').first);
    expect(find.text('Success chance: 50%'), findsOneWidget);

    await t.tap(
      find.byWidgetPredicate((w) => w is ItemImage && w.item == compost).last,
    );
    expect(find.text('Success chance: 100%'), findsOneWidget);
    await t.tap(find.text('Cancel'));

    await t.goTo('/bank');
    await t.goTo('/farming');
    await t.tap(find.text('Plant Crop').first);
    expect(find.text('Success chance: 100%'), findsOneWidget);
  });
}
