import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/shop.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen("markup in a sold item's description is not shown", (t) async {
    await t.pump(
      const Scaffold(
        body: ShopPage(focus: MelvorId('melvorF:Necromancer_Hat')),
      ),
      t.state(),
    );
    // Ends in a highlighted line about the whole outfit.
    expect(
      find.textContaining('Summoning Skill XP\nWhen all Necromancer gear'),
      findsWidgets,
    );
    expect(find.textContaining('<br>'), findsNothing);
    expect(find.textContaining('<span'), findsNothing);
  });
}
