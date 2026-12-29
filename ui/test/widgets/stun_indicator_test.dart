import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/action_grid.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen(
    'a stun shows once in the app bar and leaves actions as they are',
    (t) async {
      final state = t.state();
      await t.pumpRoute('/mining', state);
      Size cell() => t.tester.getSize(find.byType(UnlockedActionCell).first);
      final before = cell();
      expect(find.byTooltip('Stunned'), findsNothing);

      await t.pumpRoute(
        '/mining',
        state.copyWith(stunned: const StunnedState.fresh().stun()),
      );
      expect(find.byTooltip('Stunned'), findsOneWidget);
      expect(find.text('Stunned'), findsNothing);
      expect(cell(), before);
    },
  );
}
