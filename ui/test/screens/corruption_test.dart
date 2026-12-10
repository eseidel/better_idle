import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';

import '../helpers/ui_harness.dart';

/// The Corruption skill page, present with Into the Abyss.
void main() {
  Future<Registries> abyss(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.intoTheAbyss},
    ),
  ))!;

  const intoTheAbyss = MelvorId('melvorItA:Into_The_Abyss');

  testScreen('is locked until Into the Abyss is complete', (t) async {
    await t.pumpRoute('/corruption', GlobalState.test(await abyss(t)));
    expect(find.text('Corruption is locked'), findsOneWidget);
    expect(find.textContaining('Into the Abyss dungeon'), findsOneWidget);
  });

  testScreen('lists the corruptions, locked ones with their monster level', (
    t,
  ) async {
    final registries = await abyss(t);
    await t.pumpRoute(
      '/corruption',
      GlobalState.test(
        registries,
        dungeonCompletions: {intoTheAbyss: 1},
        unlockedCorruptions: {const MelvorId('melvorItA:Corruption1')},
      ),
    );
    // Starts unlocked, and unlocked by a kill.
    expect(find.text('+25% Accuracy Rating'), findsOneWidget);
    expect(find.text('+50% Accuracy Rating'), findsOneWidget);
    // Still locked.
    expect(
      find.textContaining('Unlocks from monsters of combat level'),
      findsWidgets,
    );
  });
}
