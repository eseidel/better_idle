import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/skill_progress.dart';

import '../helpers/ui_harness.dart';

/// Adventure's abyssal level cap purchases (Into the Abyss), shown under a
/// skill's abyssal progress.
void main() {
  Future<Registries> abyss(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.intoTheAbyss},
    ),
  ))!;

  Widget progress(Skill skill) => Scaffold(
    body: Builder(
      builder: (context) => SkillProgress(
        skillState: context.state.skillState(skill),
        realm: Realm.abyssal,
        skill: skill,
      ),
    ),
  );

  GlobalState adventurer(Registries registries, {required int combatLevel}) =>
      GlobalState.test(
        registries,
        gameMode: registries.gameModes.byId(
          const MelvorId('melvorF:Adventure'),
        ),
        currencies: const {Currency.abyssalPieces: 30000},
        skillStates: {
          for (final skill in const [
            Skill.attack,
            Skill.strength,
            Skill.defence,
            Skill.hitpoints,
            Skill.ranged,
            Skill.magic,
          ])
            skill: SkillState(
              xp: startXpForLevel(99),
              masteryPoolXp: 0,
              abyssalXp: startXpForAbyssalLevel(combatLevel),
            ),
        },
      );

  testScreen('Standard sells no abyssal caps', (t) async {
    final registries = await abyss(t);
    await t.pump(progress(Skill.fishing), GlobalState.test(registries));
    expect(find.textContaining('Raise cap'), findsNothing);
  });

  testScreen('the combat skills gate a purchase', (t) async {
    final registries = await abyss(t);
    await t.pump(
      progress(Skill.fishing),
      adventurer(registries, combatLevel: 1),
    );
    expect(
      find.text('Needs combat skills at abyssal level 10'),
      findsOneWidget,
    );
    // The combat skills themselves start at 60 and are not sold caps.
    await t.pump(
      progress(Skill.attack),
      adventurer(registries, combatLevel: 1),
    );
    expect(find.textContaining('Raise cap'), findsNothing);
  });

  testScreen('raising a cap spends Abyssal Pieces', (t) async {
    final registries = await abyss(t);
    await t.pump(
      progress(Skill.fishing),
      adventurer(registries, combatLevel: 15),
    );
    await t.tap(find.text('Raise cap to 20 (25,000 AP)'));
    final state = t.store.state;
    expect(state.abyssalLevelCapFor(Skill.fishing), 20);
    expect(state.currency(Currency.abyssalPieces), 5000);
    // The next increase is out of reach until the combat skills rise.
    expect(
      find.text('Needs combat skills at abyssal level 20'),
      findsOneWidget,
    );
  });
}
