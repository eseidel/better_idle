import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/skill_progress.dart';

import '../helpers/ui_harness.dart';

/// The Farming page's realm picker: the Abyssal realm lists the categories
/// with abyssal crops and Into the Abyss's Special plots.
void main() {
  Future<Registries> abyss(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.intoTheAbyss},
    ),
  ))!;

  testScreen('the base game shows no realm picker', (t) async {
    await t.pumpRoute('/farming', t.state());
    expect(find.byType(SegmentedButton<Realm>), findsNothing);
    expect(find.text('Special Plots'), findsNothing);
  });

  testScreen('the Abyssal realm shows the Special plots', (t) async {
    final registries = await abyss(t);
    await t.pumpRoute(
      '/farming',
      GlobalState.test(
        registries,
        skillStates: {
          Skill.farming: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
        },
        dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
      ),
    );
    expect(find.text('Special Plots'), findsNothing);

    await t.tap(find.text('Abyssal Realm'));
    expect(
      find.byWidgetPredicate(
        (w) => w is SkillProgress && w.realm == Realm.abyssal,
      ),
      findsOneWidget,
    );
    expect(find.text('Special Plots'), findsOneWidget);
    // The first Special plot is locked behind abyssal level 7.
    expect(find.text('Abyssal Level 7'), findsOneWidget);
  });
}
