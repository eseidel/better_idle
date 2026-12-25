import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/mastery_pool.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('pool just short of a checkpoint does not show as reached', (
    t,
  ) async {
    await t.pump(
      const Scaffold(body: MasteryPoolBar(currentXp: 4999, maxXp: 10000)),
      t.state(),
    );
    expect(find.text('4,999 / 10,000 (49%)'), findsOneWidget);
  });
}
