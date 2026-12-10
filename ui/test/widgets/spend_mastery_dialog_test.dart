import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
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
}
