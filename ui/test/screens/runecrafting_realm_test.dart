import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/skill_progress.dart';

import '../helpers/ui_harness.dart';

/// The Runecrafting page's realm picker: its tabs are the selected realm's
/// categories (artisanSkill.js shows the selected realm's categories).
void main() {
  Future<Registries> abyss(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.intoTheAbyss},
    ),
  ))!;

  testScreen('the base game shows no realm picker', (t) async {
    await t.pumpRoute('/runecrafting', t.state());
    expect(find.byType(SegmentedButton<Realm>), findsNothing);
    expect(find.text('Abyssal Runes'), findsNothing);
  });

  testScreen('the Abyssal realm shows abyssal tabs and recipes', (t) async {
    final registries = await abyss(t);
    final state = GlobalState.test(
      registries,
      skillStates: {
        Skill.runecrafting: SkillState(
          xp: startXpForLevel(99),
          masteryPoolXp: 0,
        ),
      },
      dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
    );
    await t.pumpRoute('/runecrafting', state);
    expect(find.text('Abyssal Runes'), findsNothing);

    await t.tap(find.text('Abyssal Realm'));
    expect(
      find.byWidgetPredicate(
        (w) => w is SkillProgress && w.realm == Realm.abyssal,
      ),
      findsOneWidget,
    );
    expect(find.text('Abyssal Runes'), findsOneWidget);
    // The Melvor realm's tabs are gone.
    expect(find.text('Standard Runes'), findsNothing);
    // The first abyssal rune is selected; later ones need abyssal levels.
    expect(find.text('Abyss Rune'), findsWidgets);
    expect(find.textContaining('Abyssal Level'), findsWidgets);
  });
}
