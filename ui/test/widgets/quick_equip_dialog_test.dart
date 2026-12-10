import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/quick_equip_dialog.dart';

import '../helpers/ui_harness.dart';

void main() {
  // Minibar.toggleCustomItem (minibar.js): the player picks which items a
  // skill's quick-equip bar shows. Here a long-press pins an item first.
  testScreen('a long-pressed item is pinned first for that skill', (t) async {
    final items = t.registries.items;
    // Alike for Woodcutting, so they start in name order.
    final emerald = items.byName('Gold Emerald Ring');
    final wealth = items.byName('Gold Ruby Ring');
    final state = t.state(
      inventory: Inventory.fromItems(items, [
        ItemStack(wealth, count: 1),
        ItemStack(emerald, count: 1),
      ]),
    );
    await t.pump(const QuickEquipDialog(skill: Skill.woodcutting), state);
    // The slot opens by itself when it holds anything relevant.
    if (find.text(emerald.name).evaluate().isEmpty) {
      await t.tap(find.text('Ring'));
    }

    double top(Item item) => t.tester.getTopLeft(find.text(item.name)).dy;
    expect(top(emerald), lessThan(top(wealth)));

    await t.tester.longPress(find.text(wealth.name));
    await t.tester.pumpAndSettle();
    expect(top(wealth), lessThan(top(emerald)));
    expect(QuickEquipPins.of(Skill.woodcutting), {wealth.id});
    expect(QuickEquipPins.of(Skill.fishing), isEmpty);

    // Remembered: a fresh dialog opens the ring slot with the pin first.
    await t.pump(
      const QuickEquipDialog(
        key: ValueKey('reopened'),
        skill: Skill.woodcutting,
      ),
      state,
    );
    expect(top(wealth), lessThan(top(emerald)));

    await t.tester.longPress(find.text(wealth.name));
    await t.tester.pumpAndSettle();
    expect(QuickEquipPins.of(Skill.woodcutting), isEmpty);
  });
}
