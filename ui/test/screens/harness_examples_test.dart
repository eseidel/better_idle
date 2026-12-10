// Examples of the ui test harness (test/helpers/ui_harness.dart): one per
// common shape of screen test. Copy the closest one.
import 'package:flutter/material.dart' hide Action;
import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:ui/src/screens/combat.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('tapping a tree in Woodcutting starts it, tapping again stops', (
    t,
  ) async {
    await t.pumpRoute('/woodcutting', t.state());
    expect(t.store.state.isActive, isFalse);

    await t.tap(find.text('Normal Tree'));
    expect(
      t.store.state.currentActionId,
      t.registries.allActions.firstWhere((a) => a.name == 'Normal Tree').id,
    );

    await t.tap(find.text('Normal Tree'));
    expect(t.store.state.isActive, isFalse);
  });

  testScreen('bank sells a stack from the item details', (t) async {
    final logs = t.registries.items.byName('Normal Logs');
    await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(t.registries.items, [
          ItemStack(logs, count: 10),
        ]),
      ),
    );

    // On wide screens the item details are a side panel.
    await t.tap(find.byTooltip('Normal Logs'));
    await t.tap(find.widgetWithText(ElevatedButton, 'Sell'));
    await t.tap(find.text('Confirm Sell'));

    expect(t.store.state.inventory.countOfItem(logs), 0);
    expect(t.store.state.gp, greaterThan(0));
  }, size: UiTester.wide);

  testScreen('combat page opens the combat area picker', (t) async {
    await t.pumpRoute('/combat', t.state());
    expect(find.byType(CombatAreaSelectionDialog), findsNothing);

    await t.tap(find.text('Combat Area'));
    expect(find.byType(CombatAreaSelectionDialog), findsOneWidget);
  });

  testScreen('wide layout shows the item details panel beside the bank', (
    t,
  ) async {
    await t.pumpRoute('/bank', t.state());
    expect(find.text('Select an item to view details'), findsOneWidget);
  }, size: UiTester.wide);

  testScreen('township remembers the task sort across navigation', (t) async {
    final township = t.registries.township;
    await t.pumpRoute(
      '/township',
      GlobalState.test(
        t.registries,
        township: TownshipState(
          registry: township,
          worshipId: township.deities.first.id,
          activeCasualTasks: const [MelvorId('melvorF:CasualTask0')],
          casualTaskTicksRemaining: ticksPerHour,
        ),
      ),
    );
    await t.tap(find.text('Tasks'));
    await t.tap(find.text('Difficulty'));
    await t.tap(find.text('Completion').last);
    expect(find.text('Completion'), findsOneWidget);

    // Leave and come back: the choice survives, without any store state.
    await t.goTo('/bank');
    await t.goTo('/township');
    await t.tap(find.text('Tasks'));
    expect(find.text('Completion'), findsOneWidget);
    expect(find.text('Difficulty'), findsNothing);
  });
}
