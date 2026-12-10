import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/skill_progress.dart';
import 'package:ui/src/widgets/xp_badge_cell.dart';

import '../helpers/ui_harness.dart';

/// The realm picker on the categorized artisan pages (Smithing, Fletching,
/// Crafting, Herblore): the Abyssal realm lists its own categories
/// (artisanSkill.js shows the selected realm's categories).
void main() {
  Future<Registries> abyss(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.intoTheAbyss},
    ),
  ))!;

  /// Each page's route and its first abyssal category.
  const pages = {
    Skill.smithing: ('/smithing', 'Abyssal Bars'),
    Skill.fletching: ('/fletching', 'Abyssal Arrows'),
    Skill.crafting: ('/crafting', 'Abyssal Armour'),
    Skill.herblore: ('/herblore', 'Abyssal Combat Potions'),
  };

  GlobalState abyssalArtisan(Registries registries, Skill skill) =>
      GlobalState.test(
        registries,
        skillStates: {
          skill: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
        },
        dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
      );

  testScreen('the base game shows no realm picker', (t) async {
    await t.pumpRoute('/smithing', t.state());
    expect(find.byType(SegmentedButton<Realm>), findsNothing);
    expect(find.text('Abyssal Bars'), findsNothing);
  });

  for (final MapEntry(key: skill, value: (route, category)) in pages.entries) {
    testScreen('$skill lists abyssal categories in the Abyssal realm', (
      t,
    ) async {
      final registries = await abyss(t);
      await t.pumpRoute(route, abyssalArtisan(registries, skill));
      expect(find.text(category), findsNothing);

      await t.tap(find.text('Abyssal Realm'));
      expect(
        find.byWidgetPredicate(
          (w) => w is SkillProgress && w.realm == Realm.abyssal,
        ),
        findsOneWidget,
      );
      expect(find.text(category), findsOneWidget);
    });
  }

  testScreen('an abyssal recipe shows its abyssal XP and abyssal level', (
    t,
  ) async {
    final registries = await abyss(t);
    await t.pumpRoute('/smithing', abyssalArtisan(registries, Skill.smithing));
    await t.tap(find.text('Abyssal Realm'));
    // The first recipe a level 99 smith can make is selected.
    expect(find.text('Abyssium Bar'), findsWidgets);
    final badge = t.tester.widget<XpBadgeCell>(find.byType(XpBadgeCell));
    expect(badge.abyssal, isTrue);
    expect(badge.xp, greaterThan(0));
    // Recipes past abyssal level 1 are locked by it.
    expect(find.textContaining('Abyssal Level'), findsWidgets);
  });
}
