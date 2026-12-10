import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/skill_progress.dart';

import '../helpers/ui_harness.dart';

/// The Cooking page's realm picker (cooking.js `onRecipeSelectionOpenClick`
/// offers a category's recipes of the selected realm).
void main() {
  Future<Registries> abyss(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.intoTheAbyss},
    ),
  ))!;

  testScreen('the base game shows no realm picker', (t) async {
    await t.pumpRoute('/cooking', t.state());
    expect(find.byType(SegmentedButton<Realm>), findsNothing);
  });

  testScreen('the Abyssal realm lists abyssal recipes', (t) async {
    final registries = await abyss(t);
    final state = GlobalState.test(
      registries,
      skillStates: {
        Skill.cooking: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
      dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
    );
    await t.pumpRoute('/cooking', state);
    expect(find.byType(SegmentedButton<Realm>), findsOneWidget);

    await t.tap(find.text('Abyssal Realm'));
    expect(
      find.byWidgetPredicate(
        (w) => w is SkillProgress && w.realm == Realm.abyssal,
      ),
      findsOneWidget,
    );
    // The Fire recipe list offers the abyssal recipes, the first open to a
    // level 99 cook and the rest locked by abyssal level.
    await t.tap(find.text('Select Recipe to Cook').first);
    expect(find.text('1 x Crimson Biter'), findsOneWidget);
    expect(
      find.textContaining(RegExp(r'^[\d,.]+ Abyssal XP$')),
      findsOneWidget,
    );
    expect(find.text(' Abyssal Level 5'), findsOneWidget);
  });
}
