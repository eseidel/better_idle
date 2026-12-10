import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

import '../helpers/ui_harness.dart';

/// Action lists start an action from its row in one tap, and remember it
/// as the selection.
void main() {
  testScreen('a Smithing row starts its recipe in one tap', (t) async {
    final items = t.registries.items;
    final bar = t.registries
        .actionsForSkill(Skill.smithing)
        .firstWhere((a) => a.name == 'Bronze Bar');
    await t.pumpRoute(
      '/smithing',
      t.state(
        inventory: Inventory.fromItems(items, [
          ItemStack(items.byName('Copper Ore'), count: 10),
          ItemStack(items.byName('Tin Ore'), count: 10),
        ]),
      ),
    );
    await t.tap(find.byTooltip('Start Bronze Bar'));
    expect(t.store.state.currentActionId, bar.id);
    expect(t.store.state.selectedSkillActions[Skill.smithing], bar.id.localId);

    // The same button stops it.
    await t.tap(find.byTooltip('Stop Bronze Bar'));
    expect(t.store.state.currentActionId, isNull);
  });

  testScreen('a Fishing row starts its fish in one tap', (t) async {
    final shrimp = t.registries
        .actionsForSkill(Skill.fishing)
        .firstWhere((a) => a.unlockLevel == 1);
    await t.pumpRoute('/fishing', t.state());
    await t.tap(find.byTooltip('Start ${shrimp.name}'));
    expect(t.store.state.currentActionId, shrimp.id);
  });
}
