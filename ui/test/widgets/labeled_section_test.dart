import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/labeled_section.dart';
import 'package:ui/src/widgets/monster_drops_dialog.dart';
import 'package:ui/src/widgets/openable_contents_dialog.dart';
import 'package:ui/src/widgets/thieving_drops_dialog.dart';

import '../helpers/ui_harness.dart';

/// Labelled blocks share [LabeledSection] rather than hand-written headings.
void main() {
  Finder section(String label) =>
      find.widgetWithText(LabeledSection, '$label:');

  T action<T>(UiTester t, String name) => t.registries.allActions
      .whereType<T>()
      .firstWhere((a) => (a as Action).name == name);

  testScreen('thieving drops use sections and hide uniques not yet found', (
    t,
  ) async {
    final man = action<ThievingAction>(t, 'Man');
    await t.pump(ThievingDropsDialog(action: man), t.state());
    for (final label in [
      'Currency',
      'Common Drops',
      'Rare Drops',
      'Area Unique Drops',
    ]) {
      expect(section(label), findsOneWidget, reason: label);
    }
    // Nothing found yet, so every unique drop is a mystery.
    expect(find.text('???'), findsWidgets);
  });

  testScreen('monster drops use sections', (t) async {
    final chicken = action<CombatAction>(t, 'Chicken');
    await t.pump(MonsterDropsDialog(monster: chicken), t.state());
    expect(section('Always Drops'), findsOneWidget);
    expect(section('Possible Extra Drops'), findsOneWidget);
  });

  testScreen('openable contents use a section', (t) async {
    final nest = t.registries.items.byName('Bird Nest');
    await t.pump(OpenableContentsDialog(item: nest), t.state());
    expect(section('Possible contents'), findsOneWidget);
  });

  testScreen('the firemaking card uses sections', (t) async {
    await t.pumpRoute('/firemaking', t.state());
    expect(section('Produces'), findsOneWidget);
    expect(section('Grants'), findsWidgets);
  });
}
