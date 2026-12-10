import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/skill_progress.dart';

import '../helpers/ui_harness.dart';

/// The Agility page's realm picker: the Abyssal realm shows the abyssal
/// course, whose slots need an abyssal level.
void main() {
  Future<Registries> abyss(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.intoTheAbyss},
    ),
  ))!;

  testScreen('the base game shows no realm picker', (t) async {
    await t.pumpRoute('/agility', t.state());
    expect(find.byType(SegmentedButton<Realm>), findsNothing);
  });

  testScreen('the Abyssal realm shows the abyssal course', (t) async {
    final registries = await abyss(t);
    final tier1 = registries.agility.byId(
      const MelvorId('melvorItA:Tier_1_3'),
    )!;
    final state = GlobalState.test(
      registries,
      skillStates: {
        Skill.agility: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
      dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
    );
    await t.pumpRoute(
      '/agility',
      state.copyWith(
        agility: state.agility.withObstacle(Realm.abyssal, 0, tier1.id),
      ),
    );
    // The Melvor course is empty.
    expect(find.text('Slot 1: ${tier1.name}'), findsNothing);

    await t.tap(find.text('Abyssal Realm'));
    expect(
      find.byWidgetPredicate(
        (w) => w is SkillProgress && w.realm == Realm.abyssal,
      ),
      findsOneWidget,
    );
    expect(find.text('Slot 1: ${tier1.name}'), findsOneWidget);
    expect(find.text('${tier1.placement.abyssalXp} Abyssal XP'), findsOne);
    // The next slot needs abyssal level 5.
    expect(find.text('Requires Abyssal Level 5'), findsOneWidget);
  });
}
