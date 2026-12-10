import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/skill_progress.dart';

import '../helpers/ui_harness.dart';

/// The Firemaking page's realm picker: the Abyssal realm offers abyssal
/// logs, and their bonfires raise abyssal XP (firemakingTicks.js
/// `bonfireBonusAXP`).
void main() {
  Future<Registries> abyss(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.intoTheAbyss},
    ),
  ))!;

  testScreen('the base game shows no realm picker', (t) async {
    await t.pumpRoute('/firemaking', t.state());
    expect(find.byType(SegmentedButton<Realm>), findsNothing);
    expect(find.text('Firemaking Skill XP Bonus: 5%'), findsOneWidget);
  });

  testScreen('the Abyssal realm burns abyssal logs', (t) async {
    final registries = await abyss(t);
    final state = GlobalState.test(
      registries,
      skillStates: {
        Skill.firemaking: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
      dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
    );
    await t.pumpRoute('/firemaking', state);
    await t.tap(find.text('Abyssal Realm'));
    expect(
      find.byWidgetPredicate(
        (w) => w is SkillProgress && w.realm == Realm.abyssal,
      ),
      findsOneWidget,
    );
    // The first abyssal log is selected, with its bonfire's abyssal bonus.
    expect(find.text('Bonfire Status: Abyssia Logs'), findsOneWidget);
    expect(find.text('Firemaking Abyssal XP Bonus: 3%'), findsOneWidget);

    await t.tap(find.text('Select Log').first);
    expect(find.text('5,670 Abyssal XP'), findsOneWidget);
    expect(find.text('+3% Bonfire Abyssal XP'), findsOneWidget);
    expect(find.text(' Abyssal Level 5'), findsOneWidget);
  });
}
