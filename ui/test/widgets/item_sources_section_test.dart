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
    expect(find.text('Pile of Logs'), findsOneWidget);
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

  testScreen('a drop from every Firemaking action names Firemaking once', (
    t,
  ) async {
    final items = t.registries.items;
    await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(items, [
          ItemStack(items.byName('Ash'), count: 5),
        ]),
      ),
    );
    await t.tap(find.byTooltip('Ash'));

    expect(find.text('Firemaking'), findsOneWidget);
    expect(find.text('Every action'), findsOneWidget);
    final firstBurn = t.registries.actionsForSkill(Skill.firemaking).first;
    expect(find.text(firstBurn.name), findsNothing);
    expect(find.textContaining(RegExp(r'^Show \d+ more$')), findsNothing);

    await t.tap(find.text('Firemaking'));
    expect(router.state.uri.path, '/firemaking');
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

  GlobalState withFeathers(UiTester t) {
    final items = t.registries.items;
    return t.state(
      inventory: Inventory.fromItems(items, [
        ItemStack(items.byName('Feathers'), count: 5),
      ]),
    );
  }

  /// Opens the Feathers sheet with every source shown.
  Future<void> openFeathers(UiTester t) async {
    await t.pumpRoute('/bank', withFeathers(t));
    await t.tap(find.byTooltip('Feathers'));
    final more = find.textContaining(RegExp(r'^Show \d+ more$'));
    if (more.evaluate().isNotEmpty) await t.tap(more.first);
  }

  testScreen('a monster source becomes the one-tap fight', (t) async {
    await openFeathers(t);
    await t.tap(find.text('Chicken'));

    expect(router.state.uri.path, '/combat');
    final chicken = t.registries.combat.monsters.firstWhere(
      (m) => m.name == 'Chicken',
    );
    expect(t.store.state.selectedSkillAction(Skill.combat), chicken.id.localId);
    expect(find.text('Fight Chicken'), findsOneWidget);
  });

  testScreen('a shop source opens the shop at that purchase', (t) async {
    final feathers = t.registries.items.byName('Feathers');
    final purchase = ItemSources.of(
      t.registries,
    ).shopPurchasesOf(feathers.id).first;
    await openFeathers(t);
    await t.tap(find.text(purchase.name).last);

    expect(router.state.uri.path, '/shop');
    expect(router.state.uri.queryParameters['purchase'], purchase.id.toJson());
    expect(find.text(purchase.name), findsOneWidget);
  });
}
