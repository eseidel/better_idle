import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/thieving_drops_dialog.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen("an NPC's drops open from the list without selecting it", (
    t,
  ) async {
    final [selected, other, ...] = t.registries.thieving.actions;
    final state = t
        .state(
          skillStates: {
            Skill.thieving: SkillState(
              xp: startXpForLevel(99),
              masteryPoolXp: 0,
            ),
          },
        )
        .setSelectedSkillAction(Skill.thieving, selected.id.localId);
    await t.pumpRoute('/thieving', state);

    final drops = find.descendant(
      of: find.widgetWithText(ListTile, other.name),
      matching: find.text('Drops'),
    );
    await t.tester.ensureVisible(drops);
    await t.tap(drops);

    final dialog = t.tester.widget<ThievingDropsDialog>(
      find.byType(ThievingDropsDialog),
    );
    expect(dialog.action.id, other.id);
    expect(
      t.store.state.selectedSkillActions[Skill.thieving],
      selected.id.localId,
    );
  });

  testScreen("each NPC in the list shows the player's mastery of it", (
    t,
  ) async {
    final [selected, other, ...] = t.registries.thieving.actions;
    final state = GlobalState.test(
      t.registries,
      skillStates: {
        Skill.thieving: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
      actionStates: {other.id: ActionState(masteryXp: startXpForLevel(42))},
    ).setSelectedSkillAction(Skill.thieving, selected.id.localId);
    await t.pumpRoute('/thieving', state);

    Finder level(ThievingAction action, String text) => find.descendant(
      of: find.widgetWithText(ListTile, action.name),
      matching: find.text(text),
    );
    expect(level(selected, '1'), findsOneWidget);
    expect(level(other, '42'), findsOneWidget);
  });
}
