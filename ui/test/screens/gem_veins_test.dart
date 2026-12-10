import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';

import '../helpers/ui_harness.dart';

void main() {
  // Melvor: rocks with fixedMaxHP (Onyx and the other gem rocks) show only
  // the HP that gem veins found (Mining.rollForRandomGemVein).
  testScreen('a vein rock shows the HP its veins hold', (t) async {
    final registries = (await t.tester.runAsync(
      () => loadCachedRegistries(
        cacheDir: Directory('.cache'),
        expansions: {Expansion.throneOfTheHerald},
      ),
    ))!;
    final onyx = registries.mining.actions.firstWhere((a) => a.name == 'Onyx');
    final state = GlobalState.test(
      registries,
      skillStates: {
        Skill.mining: SkillState(xp: startXpForLevel(120), masteryPoolXp: 0),
      },
      miningState: MiningPersistentState(veinHp: {onyx.id.localId: 7}),
    );
    await t.pumpRoute('/mining', state);
    await t.tester.scrollUntilVisible(
      find.text('7 HP'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('7 HP'), findsOneWidget);
  }, size: UiTester.wide);
}
