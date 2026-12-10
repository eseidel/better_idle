import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/skill_progress.dart';

import '../helpers/ui_harness.dart';

/// The Thieving page's realm picker: the Abyssal realm lists its areas and
/// NPCs, which pay Abyssal Pieces and need abyssal damage (thieving2.js).
void main() {
  Future<Registries> abyss(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.intoTheAbyss},
    ),
  ))!;

  testScreen('the base game shows no realm picker', (t) async {
    await t.pumpRoute('/thieving', t.state());
    expect(find.byType(SegmentedButton<Realm>), findsNothing);
    expect(find.text('Max GP'), findsOneWidget);
    expect(find.text('Crimson Village'), findsNothing);
  });

  testScreen('the Abyssal realm lists abyssal NPCs and their needs', (t) async {
    final registries = await abyss(t);
    final state = GlobalState.test(
      registries,
      skillStates: {
        Skill.thieving: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
      dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
    );
    await t.pumpRoute('/thieving', state);
    expect(find.text('Crimson Village'), findsNothing);

    await t.tap(find.text('Abyssal Realm'));
    expect(
      find.byWidgetPredicate(
        (w) => w is SkillProgress && w.realm == Realm.abyssal,
      ),
      findsOneWidget,
    );
    expect(find.text('Crimson Village'), findsOneWidget);
    // The first abyssal NPC is selected: it pays Abyssal Pieces and needs
    // an abyssal weapon.
    expect(find.text('Turned Man'), findsWidgets);
    expect(find.text('Max AP'), findsOneWidget);
    expect(find.text('Needs Abyssal Damage'), findsOneWidget);
    // Later NPCs need abyssal levels.
    expect(find.textContaining('Abyssal Level'), findsWidgets);
  });
}
