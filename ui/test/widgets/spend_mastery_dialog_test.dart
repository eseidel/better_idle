import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/spend_mastery_dialog.dart';

import '../helpers/ui_harness.dart';

void main() {
  GlobalState withPool(UiTester t, int poolXp) =>
      t.state().addSkillMasteryXp(Skill.woodcutting, poolXp);

  testScreen('+5 buys the levels the pool covers when it cannot pay for '
      'all five', (t) async {
    final tree = t.registries
        .actionsForSkill(Skill.woodcutting)
        .firstWhere((a) => a.name == 'Normal Tree');
    // Enough for three levels of Normal Tree, not five.
    final store = await t.pump(
      const SpendMasteryDialog(skill: Skill.woodcutting),
      withPool(t, startXpForLevel(4) + 10),
    );
    await t.tap(find.text('+5'));
    // The Normal Tree row offers the three it can afford.
    final buy = find.text('+3').first;
    await t.tap(buy);
    expect(store.state.actionState(tree.id).masteryLevel, 4);
  });

  testScreen('names farming crops as the player knows them', (t) async {
    await t.pump(const SpendMasteryDialog(skill: Skill.farming), t.state());
    expect(find.text('Snape Grass'), findsOneWidget);
    expect(find.text('Oak Tree'), findsOneWidget);
    expect(find.textContaining('_'), findsNothing);
  });

  testScreen('remembers the chosen increment', (t) async {
    await t.pump(
      const SpendMasteryDialog(skill: Skill.woodcutting),
      withPool(t, 100000000),
    );
    await t.tap(find.text('+10'));
    await t.pump(
      const SpendMasteryDialog(skill: Skill.woodcutting),
      withPool(t, 100000000),
    );
    // Every row offers +10 again.
    expect(find.text('+10'), findsWidgets);
    expect(find.text('+1'), findsOneWidget); // only the selector segment
  });

  testScreen('spends held tokens when claiming them is switched on', (t) async {
    final tree = t.registries
        .actionsForSkill(Skill.woodcutting)
        .firstWhere((a) => a.name == 'Normal Tree');
    final token = t.registries.items.byId(
      const MelvorId('melvorD:Mastery_Token_Woodcutting'),
    );
    // An empty pool, and tokens enough for a level or more.
    final state = t.state(
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(token, count: 20),
      ]),
    );
    final store = await t.pump(
      const SpendMasteryDialog(skill: Skill.woodcutting),
      state,
    );
    ElevatedButton buy() => t.tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, '+1').first,
    );
    expect(buy().onPressed, isNull);

    await t.tap(find.text('Claim tokens when spending'));
    expect(buy().onPressed, isNotNull);
    await t.tap(find.widgetWithText(ElevatedButton, '+1').first);

    expect(store.state.actionState(tree.id).masteryLevel, 2);
    expect(store.state.inventory.countOfItem(token), 0);
  });

  testScreen('fits a phone without running under the button', (t) async {
    await t.pump(
      const SpendMasteryDialog(skill: Skill.woodcutting),
      withPool(t, startXpForLevel(90)),
    );
    final cost = t.tester.getRect(find.textContaining(' XP (+').first);
    final button = t.tester.getRect(find.text('+1').last);
    expect(cost.right, lessThan(button.left));
  }, strictLayout: true);
}
