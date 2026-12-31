import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/spend_mastery_dialog.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('dialogs stand out from the page', (t) async {
    await t.pump(const SpendMasteryDialog(skill: Skill.mining), t.state());
    final surface = t.tester.widget<Material>(
      find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first,
    );
    expect(surface.elevation, greaterThan(0));
    expect(surface.shadowColor, Colors.black);
    final shape = surface.shape! as RoundedRectangleBorder;
    expect(shape.side.style, BorderStyle.solid);
  });
}
