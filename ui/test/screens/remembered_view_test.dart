import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

/// Presentation choices (filters, tabs) survive leaving the page and coming
/// back. They live in `UiPreferences`; see "UI state" in CLAUDE.md.
void main() {
  TabBar tabBar(UiTester t) => t.tester.widget<TabBar>(find.byType(TabBar));

  testScreen('shop remembers the affordable-only filter', (t) async {
    final chip = find.widgetWithText(FilterChip, 'Affordable');
    bool selected() => t.tester.widget<FilterChip>(chip).selected;
    await t.pumpRoute('/shop', t.state());
    expect(selected(), isFalse);

    await t.tap(chip);
    expect(selected(), isTrue);

    await t.goTo('/bank');
    await t.goTo('/shop');
    expect(selected(), isTrue);

    await t.tap(chip);
    await t.goTo('/bank');
    await t.goTo('/shop');
    expect(selected(), isFalse);
  });

  testScreen('township remembers its tab and building filter', (t) async {
    final township = TownshipState(
      registry: t.registries.township,
      worshipId: t.registries.township.deities.first.id,
    );
    final state = GlobalState.test(t.registries, township: township);
    await t.pumpRoute('/township', state);
    expect(tabBar(t).controller!.index, 0);

    await t.tap(find.widgetWithText(FilterChip, 'Affordable'));
    await t.tap(find.byTooltip('Buildings that give population'));
    await t.tap(find.text('Trade'));
    expect(tabBar(t).controller!.index, 2);

    await t.goTo('/bank');
    await t.goTo('/township');
    expect(tabBar(t).controller!.index, 2);

    await t.tap(find.text('Town'));
    bool selected(String label) => t.tester
        .widget<FilterChip>(find.widgetWithText(FilterChip, label))
        .selected;
    expect(selected('Affordable'), isTrue);
    expect(selected('Population'), isTrue);
  });

  testScreen('summoning remembers its tab', (t) async {
    await t.pumpRoute('/summoning', t.state());
    expect(tabBar(t).controller!.index, 0);

    await t.tap(find.text('Tablets'));
    expect(tabBar(t).controller!.index, 1);

    await t.goTo('/bank');
    await t.goTo('/summoning');
    expect(tabBar(t).controller!.index, 1);
  });

  testScreen('runecrafting remembers its category tab', (t) async {
    await t.pumpRoute('/runecrafting', t.state());
    expect(tabBar(t).controller!.index, 0);

    final lastName = t.registries.runecrafting.categories.last.name;
    await t.tap(find.text(lastName));
    final last = t.registries.runecrafting.categories.length - 1;
    expect(tabBar(t).controller!.index, last);

    await t.goTo('/bank');
    await t.goTo('/runecrafting');
    expect(tabBar(t).controller!.index, last);
  });
}
