import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/township.dart';

import '../helpers/ui_harness.dart';

/// Buildings that only give modifiers still say what they do.
void main() {
  testScreen(
    'building cards show their modifiers',
    size: const Size(800, 9000),
    (t) async {
      final registry = t.registries.township;
      await t.pump(
        const TownshipPage(),
        GlobalState.test(
          t.registries,
          township: TownshipState(
            registry: registry,
            worshipId: registry.deities.first.id,
          ),
        ),
      );
      expect(find.text('-0.25% Township repair costs'), findsWidgets);
      expect(find.textContaining('Potions'), findsWidgets);
      // Prats Hats.
      expect(find.text('Decoration: no effect'), findsWidgets);
      // The Chapel's worship.
      expect(find.text('+10'), findsWidgets);
    },
  );
}
