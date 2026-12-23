import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/navigation_drawer.dart';

import '../helpers/ui_harness.dart';

/// The navigation list marks the skill whose action is running, both in the
/// phone drawer and in the wide layout's permanent sidebar.
void main() {
  Finder markerOn(Skill skill) => find.descendant(
    of: find.byWidgetPredicate((w) => w is SkillTile && w.skill == skill),
    matching: find.byType(RunningSkillMarker),
  );

  testScreen('the drawer marks the running skill', (t) async {
    await t.pumpRoute('/woodcutting', t.state());
    await t.tap(find.text('Normal Tree'));
    await t.tap(find.byTooltip('Open navigation menu'));

    expect(markerOn(Skill.woodcutting), findsOneWidget);
    expect(find.byType(RunningSkillMarker), findsOneWidget);
  });

  testScreen('the wide sidebar marks the running skill', (t) async {
    await t.pumpRoute('/woodcutting', t.state());
    expect(find.byType(RunningSkillMarker), findsNothing);

    await t.tap(find.text('Normal Tree'));
    expect(markerOn(Skill.woodcutting), findsOneWidget);
    expect(find.byType(RunningSkillMarker), findsOneWidget);

    // The marker follows the running skill, not the page shown.
    await t.goTo('/bank');
    expect(markerOn(Skill.woodcutting), findsOneWidget);
  }, size: UiTester.wide);
}
