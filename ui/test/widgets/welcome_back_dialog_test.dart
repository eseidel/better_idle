import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/welcome_back_dialog.dart';

import '../helpers/ui_harness.dart';

/// The welcome-back dialog says why the action stopped (#841).
void main() {
  testScreen('lists Ancient Relics found while away', (t) async {
    final tree = t.registries
        .actionsForSkill(Skill.woodcutting)
        .firstWhere((a) => a.name == 'Normal Tree');
    final start = t.state().startAction(tree, random: Random(0));
    final (cut, _) = consumeManyTicks(start, 100, random: Random(0));
    const relicId = MelvorId('melvorAoD:WoodcuttingRelic1');
    final timeAway = cut.mergeChanges(
      const Changes.empty().recordingRelicsFound({relicId}),
    );

    final dialogState = WelcomeBackState();
    addTearDown(dialogState.dispose);
    dialogState.result.value = timeAway;
    await t.pump(WelcomeBackDialog(state: dialogState), start);

    final relic = t.registries.ancientRelics.byId(relicId);
    expect(find.text('Found Ancient Relic: ${relic.name}'), findsOneWidget);
  }, expansions: {Expansion.atlasOfDiscovery});

  testScreen('lists gear that ran out of charges while away', (t) async {
    final tree = t.registries
        .actionsForSkill(Skill.woodcutting)
        .firstWhere((a) => a.name == 'Normal Tree');
    final start = t.state().startAction(tree, random: Random(0));
    final (cut, _) = consumeManyTicks(start, 100, random: Random(0));
    final dialogState = WelcomeBackState();
    addTearDown(dialogState.dispose);
    dialogState.result.value = cut.mergeChanges(
      const Changes.empty().copyWith(
        outOfCharges: {t.registries.items.byName('Mining Gloves').id},
      ),
    );
    await t.pump(WelcomeBackDialog(state: dialogState), start);
    expect(find.text('Mining Gloves ran out of charges'), findsOneWidget);
  });

  testScreen('says what the game is doing now', (t) async {
    final tree = t.registries
        .actionsForSkill(Skill.woodcutting)
        .firstWhere((a) => a.name == 'Normal Tree');
    final start = t.state().startAction(tree, random: Random(0));
    final (timeAway, cut) = consumeManyTicks(start, 100, random: Random(0));

    final dialogState = WelcomeBackState();
    addTearDown(dialogState.dispose);
    dialogState
      ..result.value = timeAway
      ..currently.value = cut.activityLabel;
    await t.pump(WelcomeBackDialog(state: dialogState), start);
    expect(find.text('Currently: Woodcutting – Normal Tree'), findsOneWidget);

    dialogState.currently.value = null;
    await t.tester.pump();
    expect(find.text('Currently: Idle'), findsOneWidget);
  });

  testScreen('says the bank filled up and when', (t) async {
    final items = t.registries.items;
    final logs = items.byName('Normal Logs');
    final empty = t.state();
    // Fill every slot with something other than logs.
    final fillers = items.all
        .where((i) => i != logs)
        .take(empty.inventoryCapacity)
        .map((i) => ItemStack(i, count: 1))
        .toList();
    final tree = t.registries
        .actionsForSkill(Skill.woodcutting)
        .firstWhere((a) => a.name == 'Normal Tree');
    final start = t
        .state(inventory: Inventory.fromItems(items, fillers))
        .startAction(tree, random: Random(0));
    final (timeAway, _) = consumeManyTicks(
      start,
      36000, // An hour.
      random: Random(0),
    );
    expect(timeAway.stopReason, ActionStopReason.inventoryFull);

    final dialogState = WelcomeBackState();
    addTearDown(dialogState.dispose);
    dialogState.result.value = timeAway;
    await t.pump(WelcomeBackDialog(state: dialogState), start);

    final message = WelcomeBackDialog.stoppedMessage(timeAway)!;
    expect(message, startsWith('Stopped after '));
    expect(message, endsWith(': the bank was full.'));
    expect(find.text(message), findsOneWidget);

    // Every reason has its own line.
    final lines = {
      for (final reason in ActionStopReason.values)
        if (reason != ActionStopReason.stillRunning)
          WelcomeBackDialog.stoppedMessage(
            timeAway.copyWith(stopReason: reason),
          ),
    };
    expect(lines, hasLength(ActionStopReason.values.length - 1));
    expect(
      WelcomeBackDialog.stoppedMessage(
        timeAway.copyWith(stopReason: ActionStopReason.outOfInputs),
      ),
      endsWith('ran out of materials for Normal Tree.'),
    );
  });

  testScreen('says nothing while the action is still running', (t) async {
    final tree = t.registries
        .actionsForSkill(Skill.woodcutting)
        .firstWhere((a) => a.name == 'Normal Tree');
    final start = t.state().startAction(tree, random: Random(0));
    final (timeAway, _) = consumeManyTicks(start, 600, random: Random(0));
    expect(WelcomeBackDialog.stoppedMessage(timeAway), isNull);

    final dialogState = WelcomeBackState();
    addTearDown(dialogState.dispose);
    dialogState.result.value = timeAway;
    await t.pump(WelcomeBackDialog(state: dialogState), start);
    expect(find.textContaining('Stopped'), findsNothing);
  });
}
