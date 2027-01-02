import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/bank.dart';
import 'package:ui/src/screens/shop.dart';

import '../helpers/ui_harness.dart';

/// Scroll position and collapsed sections survive leaving the page and
/// coming back (#413). They live in `UiPreferences`; see "Remembering UI
/// state" in CLAUDE.md.
void main() {
  /// The vertical scroll position inside [scrollView].
  ScrollPosition positionIn(UiTester t, Finder scrollView) => t.tester
      .state<ScrollableState>(
        find
            .descendant(of: scrollView, matching: find.byType(Scrollable))
            .first,
      )
      .position;

  Future<double> scrollDown(UiTester t, Finder scrollView) async {
    await t.tester.drag(scrollView.first, const Offset(0, -400));
    await t.settle();
    final offset = positionIn(t, scrollView).pixels;
    expect(offset, greaterThan(0));
    return offset;
  }

  GlobalState maxLevel(UiTester t, Skill skill) => t.state(
    skillStates: {skill: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0)},
  );

  testScreen('smithing remembers collapsed categories and scroll', (t) async {
    await t.pumpRoute('/smithing', maxLevel(t, Skill.smithing));
    final category = t.registries.smithing.categories.first;
    final firstAction = t.registries.smithing.actions.firstWhere(
      (a) => a.categoryId == category.id,
    );
    final scrollView = find.byType(SingleChildScrollView);

    // Collapsing the first category hides its recipes.
    expect(find.text(firstAction.name), findsWidgets);
    await t.tap(find.text(category.name));
    final shownWhenCollapsed = find.text(firstAction.name).evaluate().length;

    final offset = await scrollDown(t, scrollView);

    await t.goTo('/bank');
    await t.goTo('/smithing');
    expect(positionIn(t, scrollView).pixels, offset);
    expect(find.text(firstAction.name).evaluate().length, shownWhenCollapsed);

    // Expanding it again is remembered too.
    await t.tap(find.text(category.name));
    await t.goTo('/bank');
    await t.goTo('/smithing');
    expect(
      find.text(firstAction.name).evaluate().length,
      greaterThan(shownWhenCollapsed),
    );
  });

  testScreen('fishing remembers collapsed areas', (t) async {
    await t.pumpRoute('/fishing', maxLevel(t, Skill.fishing));
    final area = t.registries.fishing.areas.first;
    final action = t.registries.fishing.actions.firstWhere(
      (a) => area.fishIDs.contains(a.id.localId),
    );
    final before = find.text(action.name).evaluate().length;

    await t.tap(find.text(area.name));
    final collapsed = find.text(action.name).evaluate().length;
    expect(collapsed, lessThan(before));

    await t.goTo('/bank');
    await t.goTo('/fishing');
    expect(find.text(action.name).evaluate().length, collapsed);
  });

  testScreen('shop remembers collapsed categories and scroll', (t) async {
    final state = t.state();
    await t.pumpRoute('/shop', state);
    final MapEntry(key: category, value: purchases) = ShopViewModel(
      state,
    ).purchasesByCategory.entries.first;
    final purchase = purchases.first;
    final scrollView = find.byType(ListView);
    expect(find.text(purchase.name), findsOneWidget);

    await t.tap(find.text(category.name));
    expect(find.text(purchase.name), findsNothing);
    final offset = await scrollDown(t, scrollView);

    await t.goTo('/bank');
    await t.goTo('/shop');
    expect(find.text(purchase.name), findsNothing);
    expect(positionIn(t, scrollView).pixels, offset);
  });

  testScreen('bank remembers its scroll position', (t) async {
    final items = t.registries.items.all.take(300);
    final state = t.state(
      inventory: Inventory.fromItems(t.registries.items, [
        for (final item in items) ItemStack(item, count: 1),
      ]),
    );
    await t.pumpRoute('/bank', state);
    final grid = find.byType(ItemGrid);
    final offset = await scrollDown(t, grid);

    await t.goTo('/shop');
    await t.goTo('/bank');
    expect(positionIn(t, grid).pixels, offset);
  });

  testScreen('statistics remembers its scroll position', (t) async {
    await t.pumpRoute('/statistics', t.state());
    final list = find.byType(ListView).last;
    final offset = await scrollDown(t, list);

    await t.goTo('/bank');
    await t.goTo('/statistics');
    expect(positionIn(t, find.byType(ListView).last).pixels, offset);
  }, size: const Size(500, 400));

  testScreen('woodcutting remembers its scroll position', (t) async {
    await t.pumpRoute('/woodcutting', maxLevel(t, Skill.woodcutting));
    final scrollView = find.byType(SingleChildScrollView);
    final offset = await scrollDown(t, scrollView);

    await t.goTo('/bank');
    await t.goTo('/woodcutting');
    expect(positionIn(t, scrollView).pixels, offset);
  });

  testScreen('golbin raid lobby remembers its scroll position', (t) async {
    await t.pumpRoute('/golbin_raid', t.state());
    final list = find.byType(ListView).last;
    final offset = await scrollDown(t, list);

    await t.goTo('/bank');
    await t.goTo('/golbin_raid');
    expect(positionIn(t, find.byType(ListView).last).pixels, offset);
  }, size: const Size(800, 500));

  testScreen('the combat area picker reopens where it was scrolled', (t) async {
    await t.pumpRoute('/combat', t.state());
    Finder dialogScroll() => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(SingleChildScrollView),
    );

    await t.tap(find.text('Combat Area'));
    final offset = await scrollDown(t, dialogScroll());
    await t.tester.tapAt(const Offset(5, 5)); // Dismiss the dialog.
    await t.settle();
    expect(find.byType(AlertDialog), findsNothing);

    await t.goTo('/bank');
    await t.goTo('/combat');
    await t.tap(find.text('Combat Area'));
    expect(positionIn(t, dialogScroll()).pixels, offset);
  }, size: const Size(800, 500));

  for (final (route, expansion) in [
    ('/corruption', Expansion.intoTheAbyss),
    ('/ancient_relics', Expansion.atlasOfDiscovery),
  ]) {
    testScreen(
      '$route remembers its scroll',
      (t) async {
        await t.pumpRoute(
          route,
          GlobalState.test(
            t.registries,
            // Unlocks Corruption.
            dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
          ),
        );
        final offset = await scrollDown(t, find.byType(ListView));
        await t.goTo('/bank');
        await t.goTo(route);
        expect(positionIn(t, find.byType(ListView)).pixels, offset);
      },
      size: const Size(800, 500),
      expansions: {expansion},
    );
  }
}
