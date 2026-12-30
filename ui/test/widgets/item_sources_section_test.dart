import 'package:async_redux/async_redux.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/widgets/router.dart';

import '../helpers/ui_harness.dart';

/// The item sheet says where an item comes from and what uses it, each
/// action one tap from its page (#896).
void main() {
  /// A bank holding [name], found the way a player finds items.
  Inventory found(UiTester t, String name) => Inventory.empty(
    t.registries.items,
  ).adding(ItemStack(t.registries.items.byName(name), count: 5));

  /// Statistics for a player who has opened [chest].
  Statistics opened(UiTester t, String chest) => Statistics(
    items: {
      t.registries.items.byName(chest).id: const {ItemStat.timesOpened: 1},
    },
  );

  GlobalState withOakLogs(UiTester t) => GlobalState.test(
    t.registries,
    inventory: found(t, 'Oak Logs'),
    statistics: opened(t, 'Pile of Logs'),
  );

  /// Opens the lists of sources and uses, which start as one line each.
  Future<void> openLists(UiTester t) async {
    for (final title in ['Comes from', 'Used in']) {
      final line = find.textContaining(RegExp('^$title '));
      if (line.evaluate().isNotEmpty) await t.tap(line);
    }
  }

  testScreen('the lists start closed, and stay open once opened', (t) async {
    await t.pumpRoute('/bank', withOakLogs(t));
    await t.tap(find.byTooltip('Oak Logs'));
    expect(find.textContaining('Comes from'), findsOneWidget);
    expect(find.text('Oak Tree'), findsNothing);

    await openLists(t);
    expect(find.text('Oak Tree'), findsOneWidget);

    await t.goTo('/woodcutting');
    await t.goTo('/bank');
    await t.tap(find.byTooltip('Oak Logs'));
    expect(find.text('Oak Tree'), findsOneWidget);
  });

  testScreen('lists sources and uses of an item', (t) async {
    await t.pumpRoute('/bank', withOakLogs(t));
    await t.tap(find.byTooltip('Oak Logs'));
    await openLists(t);

    expect(find.textContaining('Comes from'), findsOneWidget);
    expect(find.text('Oak Tree'), findsOneWidget);
    expect(find.text('Pile of Logs'), findsOneWidget);
    expect(find.textContaining('Used in'), findsOneWidget);
  });

  testScreen('undiscovered sources are only counted until found', (t) async {
    final items = t.registries.items;
    final oakLogs = items.byName('Oak Logs').id;
    // In the bank, but the chest that holds them was never opened.
    await t.pumpRoute(
      '/bank',
      GlobalState.test(t.registries, inventory: found(t, 'Oak Logs')),
    );
    await t.tap(find.byTooltip('Oak Logs'));
    await openLists(t);

    final hidden = ItemSources.of(
      t.registries,
    ).knownSourcesOf(t.store.state, oakLogs).hiddenCount;
    expect(hidden, greaterThan(1));
    expect(find.text('Oak Tree'), findsOneWidget);
    expect(find.text('Pile of Logs'), findsNothing);
    expect(find.text('$hidden other sources'), findsOneWidget);

    t.store.dispatch(
      _SetState((s) => s.copyWith(statistics: opened(t, 'Pile of Logs'))),
    );
    await t.tester.pumpAndSettle();
    expect(find.text('Pile of Logs'), findsOneWidget);
    expect(
      find.text(hidden == 2 ? '1 other source' : '${hidden - 1} other sources'),
      findsOneWidget,
    );
  });

  testScreen('tapping a source opens its skill with the action selected', (
    t,
  ) async {
    await t.pumpRoute('/bank', withOakLogs(t));
    await t.tap(find.byTooltip('Oak Logs'));
    await openLists(t);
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
    final firstBurn = t.registries.actionsForSkill(Skill.firemaking).first;
    await t.pumpRoute(
      '/bank',
      GlobalState.test(
        t.registries,
        inventory: found(t, 'Ash'),
        actionStates: {firstBurn.id: ActionState(masteryXp: 10)},
      ),
    );
    await t.tap(find.byTooltip('Ash'));
    await openLists(t);

    expect(find.text('Firemaking'), findsOneWidget);
    expect(find.text('Every action'), findsOneWidget);
    expect(find.text(firstBurn.name), findsNothing);
    expect(find.textContaining(RegExp(r'^Show \d+ more$')), findsNothing);

    await t.tap(find.text('Firemaking'));
    expect(router.state.uri.path, '/firemaking');
  });

  testScreen('long lists start at four and expand in one tap', (t) async {
    await t.pumpRoute('/bank', withOakLogs(t));
    await t.tap(find.byTooltip('Oak Logs'));
    await openLists(t);

    final oakLogs = t.registries.items.byName('Oak Logs').id;
    final uses = ItemSources.of(t.registries).consumersOf(oakLogs);
    // Oak Logs feed Firemaking, Fletching and more: enough to collapse.
    expect(uses.length, greaterThan(4));
    expect(find.text(uses[4].name), findsNothing);

    await t.tap(find.text('Show ${uses.length - 4} more'));
    expect(find.text(uses[4].name), findsOneWidget);
  });

  /// Feathers found, and a Chicken (which drops them) killed.
  GlobalState withFeathers(UiTester t) {
    final chicken = t.registries.combat.monsters.firstWhere(
      (m) => m.name == 'Chicken',
    );
    return GlobalState.test(
      t.registries,
      inventory: found(t, 'Feathers'),
      statistics: Statistics(monsterKills: {chicken.id.localId: 1}),
    );
  }

  /// Opens the Feathers sheet with every source shown.
  Future<void> openFeathers(UiTester t) async {
    await t.pumpRoute('/bank', withFeathers(t));
    await t.tap(find.byTooltip('Feathers'));
    await openLists(t);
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

class _SetState extends ReduxAction<GlobalState> {
  _SetState(this.change);
  final GlobalState Function(GlobalState) change;

  @override
  GlobalState reduce() => change(state);
}
