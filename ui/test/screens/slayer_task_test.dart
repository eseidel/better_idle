import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

void main() {
  const slayerXp = SkillState(xp: 1000000, masteryPoolXp: 0);

  GlobalState slayerState(UiTester t, {SlayerTask? task, int coins = 50000}) =>
      GlobalState.test(
        t.registries,
        skillStates: const {Skill.slayer: slayerXp},
        currencies: {Currency.slayerCoins: coins},
        slayerTask: task,
      );

  SlayerTask taskFor(UiTester t, String category) {
    final cat = t.registries.slayer.taskCategories.all.firstWhere(
      (c) => c.name == category,
    );
    final selection = cat.monsterSelection as CombatLevelSelection;
    final monster = t.registries.combat.monsters.firstWhere(
      (m) => m.canSlayer && selection.contains(m.combatLevel),
    );
    return SlayerTask(
      categoryId: cat.id,
      monsterId: monster.id.localId,
      killsRequired: 30,
      killsCompleted: 5,
    );
  }

  testScreen('Extend adds kills once and then disappears', (t) async {
    final task = taskFor(t, 'Normal');
    await t.pumpRoute('/combat', slayerState(t, task: task));

    await t.tap(find.widgetWithText(OutlinedButton, 'Extend'));

    final extended = t.store.state.slayerTask!;
    expect(extended.extended, isTrue);
    expect(extended.killsRequired, greaterThan(30));
    expect(find.widgetWithText(OutlinedButton, 'Extend'), findsNothing);
    expect(find.text('Extended'), findsOneWidget);
  });

  testScreen('Extend is disabled when it cannot be afforded', (t) async {
    final task = taskFor(t, 'Normal');
    await t.pumpRoute('/combat', slayerState(t, task: task, coins: 5));

    final button = t.tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Extend'),
    );
    expect(button.onPressed, isNull);
  });

  testScreen('Reroll replaces the task in the same category', (t) async {
    final task = taskFor(t, 'Normal');
    await t.pumpRoute('/combat', slayerState(t, task: task));

    await t.tap(find.widgetWithText(OutlinedButton, 'Reroll'));

    final rolled = t.store.state.slayerTask!;
    expect(rolled.categoryId, task.categoryId);
    expect(rolled.monsterId, isNot(task.monsterId));
    expect(rolled.killsCompleted, 0);
    expect(rolled.extended, isFalse);
    expect(t.store.state.currency(Currency.slayerCoins), lessThan(50000));
  });

  testScreen('Reroll while fighting the task moves the fight to the new one', (
    t,
  ) async {
    final task = taskFor(t, 'Normal');
    final monster = t.registries.combat.monsterById(task.monsterId);
    await t.pumpRoute(
      '/combat',
      slayerState(t, task: task).startAction(monster, random: Random(0)),
    );

    await t.tap(find.widgetWithText(OutlinedButton, 'Reroll'));

    final rolled = t.store.state.slayerTask!;
    expect(rolled.monsterId, isNot(task.monsterId));
    expect(
      t.store.state.currentActionId,
      ActionId(Skill.combat.id, rolled.monsterId),
    );
  });

  testScreen('Reroll while idle stays idle', (t) async {
    await t.pumpRoute('/combat', slayerState(t, task: taskFor(t, 'Normal')));
    await t.tap(find.widgetWithText(OutlinedButton, 'Reroll'));
    expect(t.store.state.isActive, isFalse);
  });

  // Before: New Task, the category, then Fight (3 taps). After: 1 tap.
  testScreen('the last category rolled is one tap from a fight next time', (
    t,
  ) async {
    final normal = t.registries.slayer.taskCategories.all.firstWhere(
      (c) => c.name == 'Normal',
    );
    await t.pumpRoute('/combat', slayerState(t));
    expect(find.textContaining('Roll Normal'), findsNothing);

    await t.tap(find.text('New Task'));
    await t.tap(find.text('Normal'));
    expect(t.store.state.slayerTask!.categoryId, normal.id);

    // Finish the task, as the game does when the last kill lands.
    await t.pumpRoute('/combat', t.store.state.copyWith(clearSlayerTask: true));
    final quickRoll = find.widgetWithText(
      OutlinedButton,
      'Roll Normal & fight',
    );
    expect(quickRoll, findsOneWidget);

    await t.tap(quickRoll);
    final rolled = t.store.state.slayerTask!;
    expect(rolled.categoryId, normal.id);
    expect(
      t.store.state.currentActionId,
      ActionId(Skill.combat.id, rolled.monsterId),
    );
  });
}
