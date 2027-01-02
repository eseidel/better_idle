import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/item_purchase_dialog.dart';
import 'package:ui/src/widgets/production_action_display.dart';

import '../helpers/ui_harness.dart';

/// An action's inputs that the shop sells can be bought from wherever the
/// action shows them.
void main() {
  GlobalState stateFor(
    UiTester t,
    Skill skill, {
    SummoningState summoning = const SummoningState.empty(),
  }) => GlobalState.test(
    t.registries,
    skillStates: {skill: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0)},
    summoning: summoning,
    gp: 1000000,
  );

  Future<void> buyOne(UiTester t, Item item) async {
    await t.tap(find.byTooltip('Buy ${item.name}').first);
    expect(find.byType(ItemPurchaseDialog), findsOneWidget);
    await t.tap(find.widgetWithText(ElevatedButton, '1').first);
    await t.tap(find.text('Confirm'));
    expect(find.byType(ItemPurchaseDialog), findsNothing);
  }

  testScreen('herblore buys Compost from the Lucky Herb Potion inputs', (
    t,
  ) async {
    final compost = t.registries.items.byName('Compost');
    await t.pumpRoute('/herblore', stateFor(t, Skill.herblore));
    await t.tap(find.text('Lucky Herb Potion').first);

    final action = t.registries.herblore.actions.firstWhere(
      (a) => a.name == 'Lucky Herb Potion',
    );
    expect(action.recipe.inputs.keys, contains(compost.id));

    final gpBefore = t.store.state.gp;
    await buyOne(t, compost);
    expect(t.store.state.inventory.countOfItem(compost), greaterThan(0));
    expect(t.store.state.gp, lessThan(gpBefore));

    // An input the shop does not sell is not offered.
    final unsold = action.recipe.inputs.keys
        .map(t.registries.items.byId)
        .firstWhere((item) => !t.store.state.canBuyInShop(item.id));
    expect(find.byTooltip('Buy ${unsold.name}'), findsNothing);
    expect(find.byTooltip(unsold.name), findsWidgets);
  });

  testScreen('summoning buys shards from the selected tablet inputs', (
    t,
  ) async {
    // Marks for every familiar, so the selected one can be crafted.
    var summoning = const SummoningState.empty();
    for (final action in t.registries.summoning.actions) {
      summoning = summoning.withMarks(action.productId, 1);
    }
    await t.pumpRoute(
      '/summoning',
      stateFor(t, Skill.summoning, summoning: summoning),
    );
    await t.tap(find.text('Tablets'));
    final shown = t.tester
        .widget<ProductionActionDisplay>(find.byType(ProductionActionDisplay))
        .action;
    final shard = shown.recipe.inputs.keys
        .map(t.registries.items.byId)
        .firstWhere((item) => t.store.state.canBuyInShop(item.id));
    await buyOne(t, shard);
    expect(t.store.state.inventory.countOfItem(shard), greaterThan(0));

    // In the list, a tap on a shard picks its row instead.
    final other = t.registries.summoning.actions.firstWhere(
      (a) => a.id != shown.id && a.recipe.inputs.containsKey(shard.id),
    );
    final inRow = find.descendant(
      of: find.widgetWithText(
        ListTile,
        t.registries.items.byId(other.productId).name,
      ),
      matching: find.byWidgetPredicate(
        (w) => w is ItemImage && w.item.id == shard.id,
      ),
    );
    await t.tester.ensureVisible(inRow);
    await t.tap(inRow);
    expect(find.byType(ItemPurchaseDialog), findsNothing);
    expect(
      t.tester
          .widget<ProductionActionDisplay>(find.byType(ProductionActionDisplay))
          .action
          .id,
      other.id,
    );
  });

  testScreen('farming buys Compost from the compost indicators', (t) async {
    final compost = t.registries.items.byName('Compost');
    await t.pumpRoute('/farming', stateFor(t, Skill.farming));
    final gpBefore = t.store.state.gp;
    await buyOne(t, compost);
    expect(t.store.state.inventory.countOfItem(compost), greaterThan(0));
    expect(t.store.state.gp, lessThan(gpBefore));
  });
}
