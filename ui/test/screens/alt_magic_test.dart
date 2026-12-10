import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

void main() {
  // Melvor's AltMagicItemMenuElement: a spell that converts an item has the
  // player pick it from the bank.
  testScreen('Item Alchemy picks the item it converts', (t) async {
    final alchemy = t.registries.altMagic.byId(
      const MelvorId('melvorF:ItemAlchemyI'),
    )!;
    final logs = t.registries.items.byName('Oak Logs');
    final state = GlobalState.test(
      t.registries,
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(logs, count: 5),
      ]),
      skillStates: const {
        Skill.altMagic: SkillState(xp: 13034432, masteryPoolXp: 0),
      },
    ).setSelectedSkillAction(Skill.altMagic, alchemy.id.localId);

    await t.pumpRoute('/alt_magic', state);
    await t.tap(find.text('Select Item'));
    await t.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Oak Logs'),
      ),
    );
    expect(t.store.state.altMagicSelection(alchemy), logs.id);
  });
}
