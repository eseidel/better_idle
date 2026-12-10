import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/skill_progress.dart';

import '../helpers/ui_harness.dart';

/// The Summoning page's realm picker: the Abyssal realm lists its own
/// familiars, locked by abyssal level (summoning.js shows the selected
/// realm's recipes).
void main() {
  Future<Registries> abyss(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.intoTheAbyss},
    ),
  ))!;

  testScreen('the base game shows no realm picker', (t) async {
    await t.pumpRoute('/summoning', t.state());
    expect(find.byType(SegmentedButton<Realm>), findsNothing);
  });

  testScreen('the Abyssal realm lists abyssal familiars', (t) async {
    final registries = await abyss(t);
    final state = GlobalState.test(
      registries,
      skillStates: {
        Skill.summoning: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
      dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
    );
    await t.pumpRoute('/summoning', state);
    await t.tap(find.text('Tablets'));
    expect(find.textContaining('Abyssal Level'), findsNothing);

    await t.tap(find.text('Abyssal Realm'));
    expect(
      find.byWidgetPredicate(
        (w) => w is SkillProgress && w.realm == Realm.abyssal,
      ),
      findsOneWidget,
    );
    // Abyssal level 1 opens the Imp and Golem; the rest are locked by
    // their abyssal levels.
    expect(find.textContaining('Abyssal Level'), findsWidgets);
  });
}
