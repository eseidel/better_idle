import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/skill_progress.dart';

import '../helpers/ui_harness.dart';

/// Realm pickers on skill pages (Melvor's realm buttons, `RealmManager` in
/// realms.js), shown once Into the Abyss opens the Abyssal realm.
void main() {
  Future<Registries> abyss(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.intoTheAbyss},
    ),
  ))!;

  /// A level 99 woodcutter and fisher with the Abyssal realm open.
  GlobalState abyssalPlayer(Registries registries) => GlobalState.test(
    registries,
    skillStates: {
      for (final skill in [Skill.woodcutting, Skill.fishing])
        skill: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
    },
    dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
  );

  final picker = find.byType(SegmentedButton<Realm>);

  testScreen('a base game page has no realm picker', (t) async {
    await t.pumpRoute('/woodcutting', t.state());
    expect(picker, findsNothing);
    expect(find.text('Normal Tree'), findsOneWidget);
  });

  testScreen('no picker until the Abyssal realm opens', (t) async {
    await t.pumpRoute('/woodcutting', GlobalState.test(await abyss(t)));
    expect(picker, findsNothing);
    // Abyssal trees stay off the Melvor page.
    expect(find.text('Abyssia Tree'), findsNothing);
  });

  testScreen('picks the Abyssal realm and remembers it', (t) async {
    await t.pumpRoute('/woodcutting', abyssalPlayer(await abyss(t)));
    expect(find.text('Normal Tree'), findsOneWidget);
    expect(find.text('Abyssia Tree'), findsNothing);

    await t.tap(find.text('Abyssal Realm'));
    expect(find.text('Normal Tree'), findsNothing);
    expect(find.text('Abyssia Tree'), findsOneWidget);
    expect(find.text('Abyssal Level'), findsOneWidget);
    final pool = t.tester.widget<MasteryPoolProgress>(
      find.byType(MasteryPoolProgress),
    );
    expect(pool.realm, Realm.abyssal);
    // Trees past abyssal level 1 name the abyssal level they need.
    expect(find.text('Abyssal Level 5').hitTestable(), findsWidgets);

    await t.goTo('/bank');
    await t.goTo('/woodcutting');
    expect(find.text('Abyssia Tree'), findsOneWidget);
    // Each skill remembers its own realm.
    await t.goTo('/mining');
    final progress = t.tester.widget<SkillProgress>(find.byType(SkillProgress));
    expect(progress.realm, Realm.melvor);
  });

  testScreen('opens on the realm of the running action', (t) async {
    final registries = await abyss(t);
    final abyssia = registries.woodcutting.byId(
      const MelvorId('melvorItA:Abyssia'),
    )!;
    final state = abyssalPlayer(
      registries,
    ).startAction(abyssia, random: Random(0));
    await t.pumpRoute('/woodcutting', state);
    expect(find.text('Abyssia Tree'), findsOneWidget);
    expect(find.text('Normal Tree'), findsNothing);
  });

  testScreen('the pool dialogs follow the chosen realm', (t) async {
    await t.pumpRoute('/woodcutting', abyssalPlayer(await abyss(t)));
    await t.tap(find.text('Abyssal Realm'));

    await t.tap(find.text('Spend XP'));
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(of: dialog, matching: find.text('Abyssia Tree')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('Normal Tree')),
      findsNothing,
    );
  });

  testScreen('fishing shows the chosen realm areas', (t) async {
    final registries = await abyss(t);
    await t.pumpRoute('/fishing', abyssalPlayer(registries));
    String areaName(Realm realm) =>
        registries.fishingAreas.firstWhere((a) => a.realm == realm).name;
    expect(find.text(areaName(Realm.melvor)), findsOneWidget);
    expect(find.text(areaName(Realm.abyssal)), findsNothing);

    await t.tap(find.text('Abyssal Realm'));
    expect(find.text(areaName(Realm.melvor)), findsNothing);
    expect(find.text(areaName(Realm.abyssal)), findsOneWidget);
  });
}
