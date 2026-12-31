import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/action_display_parts.dart';
import 'package:ui/src/widgets/cached_image.dart';

import '../helpers/ui_harness.dart';

/// Cooking and Firemaking build their selected-action panels from the same
/// parts as the other skills: Requires beside You Have, and a start button
/// whose tooltip says why it cannot start (#722).
void main() {
  testScreen('firemaking shows its log as an input and says why it waits', (
    t,
  ) async {
    await t.pumpRoute('/firemaking', t.state());
    expect(find.byType(RequiresHaveRow), findsOneWidget);
    expect(find.widgetWithText(ElevatedButton, 'Burn'), findsOneWidget);
    expect(find.byTooltip('Need 1 Normal Logs (have 0)'), findsOneWidget);
  });

  testScreen('firemaking burns from the shared start button', (t) async {
    final logs = t.registries.items.byName('Normal Logs');
    await t.pumpRoute(
      '/firemaking',
      t.state(
        inventory: Inventory.fromItems(t.registries.items, [
          ItemStack(logs, count: 5),
        ]),
      ),
    );
    await t.tap(find.widgetWithText(ElevatedButton, 'Burn'));
    expect(t.store.state.activeActivity, isNotNull);
    expect(find.widgetWithText(ElevatedButton, 'Stop'), findsOneWidget);
  });

  testScreen('cooking uses the shared panel and starts an active cook', (
    t,
  ) async {
    final shrimp = t.registries.items.byName('Raw Shrimp');
    await t.pumpRoute(
      '/cooking',
      t.state(
        inventory: Inventory.fromItems(t.registries.items, [
          ItemStack(shrimp, count: 5),
        ]),
      ),
    );
    await t.tap(find.byTooltip('Change recipe').first);
    await t.tap(find.text('Select').first);

    expect(find.byType(RequiresHaveRow), findsOneWidget);
    await t.tap(find.widgetWithText(ElevatedButton, 'Active Cook'));
    expect(t.store.state.activeActivity, isNotNull);
    expect(find.widgetWithText(ElevatedButton, 'Stop'), findsOneWidget);
  });

  testScreen('each cooking area shows its best upgrade', (t) async {
    final shop = t.registries.shop;
    final best = [
      shop.cookingFireChain[1],
      shop.cookingFurnaceChain.first,
      shop.cookingPotChain.first,
    ];
    await t.pumpRoute(
      '/cooking',
      t.state().copyWith(
        shop: ShopState(
          purchaseCounts: {
            // Better fires are bought one after another.
            for (final id in [shop.cookingFireChain.first, ...best]) id: 1,
          },
        ),
      ),
    );
    final shown = t.tester
        .widgetList<CachedImage>(find.byType(CachedImage, skipOffstage: false))
        .map((image) => image.assetPath);
    for (final id in best) {
      expect(shown, contains(shop.byId(id)!.media), reason: '$id');
    }
  }, size: UiTester.wide);

  testScreen('selecting another recipe stops the cook', (t) async {
    final shrimp = t.registries.items.byName('Raw Shrimp');
    final fire = t.registries.cooking.actions
        .where((a) => a.categoryId == CookingArea.fire.categoryId)
        .toList();
    final cooked = fire.firstWhere((a) => a.name == 'Shrimp');
    final other = fire.firstWhere((a) => a.name == 'Sardine');
    final cooking = t
        .state(
          inventory: Inventory.fromItems(t.registries.items, [
            ItemStack(shrimp, count: 5),
          ]),
          skillStates: {
            Skill.cooking: SkillState(
              xp: startXpForLevel(20),
              masteryPoolXp: 0,
            ),
          },
        )
        .startAction(cooked, random: Random(0));
    await t.pumpRoute('/cooking', cooking);
    await t.tap(find.byTooltip('Change recipe').first);
    await t.tap(find.text('Select').at(1));

    expect(t.store.state.activeActivity, isNull);
    expect(t.store.state.cooking.fireArea.recipeId, isNot(cooked.id));

    // A save from before that fix: cooking one recipe with another selected.
    final stuck = cooking.copyWith(
      cooking: cooking.cooking.withAreaState(
        CookingArea.fire,
        CookingAreaState(recipeId: other.id),
      ),
    );
    await t.pumpRoute('/cooking', stuck);
    await t.tap(find.widgetWithText(ElevatedButton, 'Stop'));
    expect(t.store.state.activeActivity, isNull);
  });
}
