import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/action_display_parts.dart';

import '../helpers/ui_harness.dart';

/// Cooking and Firemaking build their selected-action panels from the same
/// parts as the other skills: Requires beside You Have, and a start button
/// whose tooltip says why it cannot start (#722).
void main() {
  testScreen('firemaking shows its log as an input and says why it waits', (
    t,
  ) async {
    await t.pumpRoute('/firemaking', t.state());
    expect(find.byType(RequiresHaveRow), findsOneWidget);
    expect(find.widgetWithText(ElevatedButton, 'Burn'), findsOneWidget);
    expect(find.byTooltip('Need 1 Normal Logs (have 0)'), findsOneWidget);
  });

  testScreen('firemaking burns from the shared start button', (t) async {
    final logs = t.registries.items.byName('Normal Logs');
    await t.pumpRoute(
      '/firemaking',
      t.state(
        inventory: Inventory.fromItems(t.registries.items, [
          ItemStack(logs, count: 5),
        ]),
      ),
    );
    await t.tap(find.widgetWithText(ElevatedButton, 'Burn'));
    expect(t.store.state.activeActivity, isNotNull);
    expect(find.widgetWithText(ElevatedButton, 'Stop'), findsOneWidget);
  });

  testScreen('cooking uses the shared panel and starts an active cook', (
    t,
  ) async {
    final shrimp = t.registries.items.byName('Raw Shrimp');
    await t.pumpRoute(
      '/cooking',
      t.state(
        inventory: Inventory.fromItems(t.registries.items, [
          ItemStack(shrimp, count: 5),
        ]),
      ),
    );
    await t.tap(find.text('Select Recipe to Cook').first);
    await t.tap(find.text('Select').first);

    expect(find.byType(RequiresHaveRow), findsOneWidget);
    await t.tap(find.widgetWithText(ElevatedButton, 'Active Cook'));
    expect(t.store.state.activeActivity, isNotNull);
    expect(find.widgetWithText(ElevatedButton, 'Stop'), findsOneWidget);
  });
}
