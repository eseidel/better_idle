import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/screens/constellation_detail.dart';

import '../helpers/ui_harness.dart';

/// The Astrology page: a constellation studies in one tap, and its
/// modifier shop is one tap away.
void main() {
  const deedree = MelvorId('melvorF:Deedree');

  testScreen('tapping a constellation starts studying it', (t) async {
    await t.pumpRoute('/astrology', t.state());
    await t.tap(find.text('Deedree'));
    expect(
      t.store.state.currentActionId,
      ActionId(Skill.astrology.id, deedree),
    );
  });

  testScreen('the Modifiers button opens the constellation page', (t) async {
    await t.pumpRoute('/astrology', t.state());
    await t.tap(find.byTooltip('Modifiers').first);
    final page = t.tester.widget<ConstellationDetailPage>(
      find.byType(ConstellationDetailPage),
    );
    expect(page.constellationId, deedree);
    expect(find.text('Constellation not found'), findsNothing);
    // Opening the shop does not start studying.
    expect(t.store.state.currentActionId, isNull);
  });
}
