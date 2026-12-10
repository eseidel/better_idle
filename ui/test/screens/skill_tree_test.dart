import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/skill_tree_dialog.dart';

import '../helpers/ui_harness.dart';

/// The skill tree dialog (skillTreeMenus.js), reached from a skill page's
/// overflow menu.
void main() {
  Future<Registries> abyss(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.intoTheAbyss},
    ),
  ))!;

  Future<void> openMenu(UiTester t) => t.tap(find.byIcon(Icons.more_vert));

  testScreen('a base game skill has no skill tree', (t) async {
    await t.pumpRoute('/woodcutting', t.state());
    await openMenu(t);
    expect(find.text('Skill Milestones'), findsOneWidget);
    expect(find.text('Skill Tree'), findsNothing);
  });

  testScreen('unlocks a node with the points abyssal levels give', (t) async {
    final registries = await abyss(t);
    final state = GlobalState.test(
      registries,
      skillStates: {
        Skill.woodcutting: SkillState(
          xp: startXpForLevel(99),
          masteryPoolXp: 0,
          abyssalXp: startXpForAbyssalLevel(5),
        ),
      },
    );
    await t.pumpRoute('/woodcutting', state);
    await openMenu(t);
    await t.tap(find.text('Skill Tree'));
    expect(find.text('Abyssal: 4 points to spend'), findsOneWidget);

    await t.tap(find.text('Unlock').first);
    final tree = registries.skillTrees.forSkill(Skill.woodcutting).single;
    final after = t.store.state;
    expect(after.skillTreePointsSpent(tree), greaterThan(0));
    expect(
      find.text('Abyssal: ${after.skillTreePoints(tree)} points to spend'),
      findsOneWidget,
    );
  });

  testScreen('lists every node after its parents', (t) async {
    final registries = await abyss(t);
    for (final skill in Skill.values) {
      for (final tree in registries.skillTrees.forSkill(skill)) {
        final ordered = nodesByTier(tree);
        expect(ordered, hasLength(tree.nodes.length));
        final seen = <MelvorId>{};
        for (final node in ordered) {
          expect(node.parents.every(seen.contains), isTrue);
          seen.add(node.id);
        }
      }
    }
  });

  testScreen('reopens at the scroll position it was closed at', (t) async {
    final registries = await abyss(t);
    final state = GlobalState.test(
      registries,
      skillStates: {
        Skill.woodcutting: SkillState(
          xp: startXpForLevel(99),
          masteryPoolXp: 0,
        ),
      },
    );
    await t.pumpRoute('/woodcutting', state);
    Finder treeScroll() => find.descendant(
      of: find.byType(SkillTreeDialog),
      matching: find.byType(Scrollable),
    );
    Future<void> openTree() async {
      await openMenu(t);
      await t.tap(find.text('Skill Tree'));
    }

    await openTree();
    await t.tester.drag(treeScroll(), const Offset(0, -300));
    await t.settle();
    final offset = t.tester
        .state<ScrollableState>(treeScroll())
        .position
        .pixels;
    expect(offset, greaterThan(0));

    await t.tap(find.text('Close'));
    await openTree();
    expect(
      t.tester.state<ScrollableState>(treeScroll()).position.pixels,
      offset,
    );
  }, size: const Size(800, 600));

  GlobalState town(Registries registries) => GlobalState.test(
    registries,
    skillStates: {
      Skill.town: SkillState(
        xp: 0,
        masteryPoolXp: 0,
        abyssalXp: startXpForAbyssalLevel(4),
      ),
    },
    township: TownshipState(
      registry: registries.township,
      worshipId: registries.township.deities.first.id,
    ),
  );

  testScreen('base game Township has no skill tree button', (t) async {
    await t.pumpRoute('/township', town(t.registries));
    expect(find.byTooltip('Skill Tree'), findsNothing);
  });

  testScreen('Township opens its tree from the app bar', (t) async {
    await t.pumpRoute('/township', town(await abyss(t)));
    await t.tap(find.byTooltip('Skill Tree'));
    expect(find.text('Township Skill Tree'), findsOneWidget);
    expect(find.text('Abyssal: 3 points to spend'), findsOneWidget);
  });
}
