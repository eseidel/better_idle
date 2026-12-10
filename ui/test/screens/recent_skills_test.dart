import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/recent_skills.dart';

import '../helpers/ui_harness.dart';

/// Players bounce between a few skills; switching back to one is one tap.
void main() {
  String currentPath() => RecentSkills.currentPath;

  testScreen('the app bar goes back to the previous skill in one tap', (
    t,
  ) async {
    await t.pumpRoute('/woodcutting', t.state());
    expect(find.byTooltip('Back to Woodcutting'), findsNothing);

    await t.goTo('/fishing');
    await t.tap(find.byTooltip('Back to Woodcutting'));
    expect(currentPath(), '/woodcutting');

    // And back again: the two skills swap.
    await t.tap(find.byTooltip('Back to Fishing'));
    expect(currentPath(), '/fishing');

    // Non-skill pages offer the last skill too.
    await t.goTo('/bank');
    await t.tap(find.byTooltip('Back to Fishing'));
    expect(currentPath(), '/fishing');
  });

  testScreen('the drawer lists recent skills, most recent first', (t) async {
    await t.pumpRoute('/woodcutting', t.state());
    await t.goTo('/combat');
    await t.goTo('/cooking');
    await t.goTo('/woodcutting');
    expect(RecentSkills.load().map(RecentSkills.label), [
      'Woodcutting',
      'Cooking',
      'Combat',
    ]);

    await t.tap(find.byTooltip('Open navigation menu'));
    await t.tap(find.byTooltip('Combat'));
    expect(currentPath(), '/combat');
    expect(find.byType(Drawer), findsNothing);
  });

  testScreen('the sidebar shows recent skills on wide screens', (t) async {
    await t.pumpRoute('/woodcutting', t.state());
    await t.goTo('/fishing');
    // The sidebar is always visible, so the app bar does not repeat it.
    expect(find.byTooltip('Back to Woodcutting'), findsNothing);

    await t.tap(find.byTooltip('Woodcutting'));
    expect(currentPath(), '/woodcutting');
  }, size: UiTester.wide);

  test('a visit moves the skill to the front and caps the list', () {
    final skills = RecentSkills.withVisit([
      for (final path in ['/fishing', '/cooking', '/mining', '/smithing'])
        RecentSkills.forPath(path)!,
    ], RecentSkills.forPath('/combat'));
    expect(skills.map(RecentSkills.label), [
      'Combat',
      'Fishing',
      'Cooking',
      'Mining',
      'Smithing',
    ]);
    expect(
      RecentSkills.withVisit(skills, RecentSkills.forPath('/mining')).first,
      RecentSkills.forPath('/mining'),
    );
    expect(RecentSkills.forPath('/bank'), isNull);
    expect(
      RecentSkills.forPath('/astrology/melvorF:Deedree'),
      RecentSkills.forPath('/astrology'),
    );
  });
}
