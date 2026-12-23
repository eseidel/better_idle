import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/action_image.dart';

import '../helpers/ui_harness.dart';

/// The skill milestones dialog, reached from a skill page's overflow menu.
void main() {
  testScreen(
    'Herblore milestones are roomy on desktop and their rows line up',
    (t) async {
      await t.pumpRoute('/herblore', t.state());
      await t.tap(find.byIcon(Icons.more_vert));
      await t.tap(find.text('Skill Milestones'));

      final levels = find.byKey(const ValueKey('milestoneLevel'));
      expect(levels, findsAtLeastNWidgets(10));
      final levelLefts = {
        for (final e in levels.evaluate())
          (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dx,
      };
      expect(levelLefts, hasLength(1));

      // The long name that used to wrap and skew its row: its icon and
      // level sit on the same line, and its name starts where the others do.
      final potion = find.text('Ranged Assistance Potion');
      final shortName = find.text('Melee Accuracy Potion');
      expect(potion, findsOneWidget);
      expect(t.tester.getTopLeft(potion).dx, t.tester.getTopLeft(shortName).dx);
      final potionRow = find.ancestor(of: potion, matching: find.byType(Row));
      final potionLevel = find.descendant(
        of: potionRow.first,
        matching: levels,
      );
      final potionIcon = find.descendant(
        of: potionRow.first,
        matching: find.byType(ActionImage),
      );
      // The list gets a comfortable width, not the old 400 cap that let
      // names like this one wrap.
      expect(
        t.tester.getSize(potionRow.first).width,
        greaterThanOrEqualTo(480),
      );
      expect(
        t.tester.getTopLeft(potionLevel).dy,
        t.tester.getTopLeft(potionIcon).dy,
      );
    },
    size: UiTester.wide,
    strictLayout: true,
  );
}
