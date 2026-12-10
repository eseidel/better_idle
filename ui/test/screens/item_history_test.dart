import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/bank.dart';

import '../helpers/ui_harness.dart';

void main() {
  const shrimp = MelvorId('melvorD:Shrimp');

  testScreen('shows only the counters an item has', (t) async {
    final state = GlobalState.test(
      t.registries,
      statistics: const Statistics.empty().adding(
        StatisticsTally()
          ..addItem(shrimp, ItemStat.timesEaten, 1234)
          ..addItem(shrimp, ItemStat.healedFor, 30),
      ),
    );
    await t.pump(const Scaffold(body: ItemHistory(itemId: shrimp)), state);

    expect(find.text('History'), findsOneWidget);
    expect(find.text('Eaten'), findsOneWidget);
    expect(find.text('1,234'), findsOneWidget);
    expect(find.text('HP healed'), findsOneWidget);
    expect(find.text('Sold'), findsNothing);
  });

  testScreen('an item with no history shows nothing', (t) async {
    await t.pump(const Scaffold(body: ItemHistory(itemId: shrimp)), t.state());
    expect(find.text('History'), findsNothing);
  });
}
