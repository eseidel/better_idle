import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/resume_button.dart';

import '../helpers/ui_harness.dart';

Action _named(Registries registries, String name) =>
    registries.allActions.firstWhere((a) => a.name == name);

void main() {
  // Before: open the menu, pick Woodcutting, tap the tree (3 taps).
  // After: one tap on Resume, from any page.
  testScreen('Resume starts the stopped action again from another page', (
    t,
  ) async {
    final tree = _named(t.registries, 'Normal Tree');
    final stopped = t
        .state()
        .startAction(tree, random: Random(0))
        .clearAction();
    await t.pumpRoute('/bank', stopped);

    await t.tap(find.byTooltip('Resume Normal Tree'));
    expect(t.store.state.currentActionId, tree.id);
    // It is running now, so there is nothing to resume.
    expect(find.byType(ResumeButton), findsWidgets);
    expect(find.byTooltip('Resume Normal Tree'), findsNothing);
  });

  testScreen('Resume swaps back to the activity before the running one', (
    t,
  ) async {
    final tree = _named(t.registries, 'Normal Tree');
    final shrimp = _named(t.registries, 'Raw Shrimp');
    final fishing = t
        .state()
        .startAction(tree, random: Random(0))
        .startAction(shrimp, random: Random(0));
    await t.pumpRoute('/bank', fishing);

    await t.tap(find.byTooltip('Resume Normal Tree'));
    expect(t.store.state.currentActionId, tree.id);
    // And back again.
    await t.tap(find.byTooltip('Resume Raw Shrimp'));
    expect(t.store.state.currentActionId, shrimp.id);
  });

  testScreen('no Resume button before anything has run', (t) async {
    await t.pumpRoute('/bank', t.state());
    expect(find.byTooltip('Resume Normal Tree'), findsNothing);
    expect(ResumeTarget.forState(t.store.state), isNull);
  });

  testScreen('Resume re-enters the last dungeon', (t) async {
    final dungeon = t.registries.dungeons.byId(
      const MelvorId('melvorD:Chicken_Coop'),
    );
    final left = t
        .state()
        .startDungeon(dungeon, random: Random(0))
        .clearAction();
    final target = ResumeTarget.forState(left)!;
    expect(target.name, dungeon.name);
    expect(target.skill, Skill.attack);

    await t.pumpRoute('/bank', left);
    await t.tap(find.byTooltip('Resume ${dungeon.name}'));
    expect(t.store.state.combatProgress, isNotNull);
    expect(
      ResumeTarget.of(t.registries, t.store.state.activeActivity)!.key,
      target.key,
    );
  });
}
