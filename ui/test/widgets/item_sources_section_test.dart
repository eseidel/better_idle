import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/router.dart';

import '../helpers/ui_harness.dart';

/// The item sheet says where an item comes from and what uses it, each
/// action one tap from its page (#896).
void main() {
  GlobalState withOakLogs(UiTester t) {
    final items = t.registries.items;
    return t.state(
      inventory: Inventory.fromItems(items, [
        ItemStack(items.byName('Oak Logs'), count: 5),
      ]),
    );
  }

  testScreen('lists sources and uses of an item', (t) async {
    await t.pumpRoute('/bank', withOakLogs(t));
    await t.tap(find.byTooltip('Oak Logs'));

    expect(find.text('Comes from'), findsOneWidget);
    expect(find.text('Oak Tree'), findsOneWidget);
    expect(find.textContaining('Found in Pile of Logs'), findsOneWidget);
    expect(find.text('Used in'), findsOneWidget);
  });

  testScreen('tapping a source opens its skill with the action selected', (
    t,
  ) async {
    await t.pumpRoute('/bank', withOakLogs(t));
    await t.tap(find.byTooltip('Oak Logs'));
    await t.tap(find.text('Oak Tree'));

    expect(router.state.uri.path, '/woodcutting');
    final oakTree = t.registries
        .actionsForSkill(Skill.woodcutting)
        .firstWhere((a) => a.name == 'Oak Tree');
    expect(
      t.store.state.selectedSkillAction(Skill.woodcutting),
      oakTree.id.localId,
    );
  });

  testScreen('long lists start at four and expand in one tap', (t) async {
    await t.pumpRoute('/bank', withOakLogs(t));
    await t.tap(find.byTooltip('Oak Logs'));

    final oakLogs = t.registries.items.byName('Oak Logs').id;
    final uses = ItemSources.of(t.registries).consumersOf(oakLogs);
    // Oak Logs feed Firemaking, Fletching and more: enough to collapse.
    expect(uses.length, greaterThan(4));
    expect(find.text(uses[4].name), findsNothing);

    await t.tap(find.text('Show ${uses.length - 4} more'));
    expect(find.text(uses[4].name), findsOneWidget);
  });
}
