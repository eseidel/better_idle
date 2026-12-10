import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

/// Presentation choices (filters, tabs) survive leaving the page and coming
/// back. They live in `UiPreferences`; see "UI state" in CLAUDE.md.
void main() {
  TabBar tabBar(UiTester t) => t.tester.widget<TabBar>(find.byType(TabBar));

  testScreen('shop remembers the affordable-only filter', (t) async {
    await t.pumpRoute('/shop', t.state());
    expect(find.byIcon(Icons.filter_alt), findsNothing);

    await t.tap(find.byTooltip('Show affordable only'));
    expect(find.byIcon(Icons.filter_alt), findsOneWidget);

    await t.goTo('/bank');
    await t.goTo('/shop');
    expect(find.byIcon(Icons.filter_alt), findsOneWidget);

    await t.tap(find.byTooltip('Show affordable only'));
    await t.goTo('/bank');
    await t.goTo('/shop');
    expect(find.byIcon(Icons.filter_alt), findsNothing);
  });

  testScreen('township remembers its tab and building filter', (t) async {
    final township = TownshipState(
      registry: t.registries.township,
      worshipId: t.registries.township.deities.first.id,
    );
    final state = GlobalState.test(t.registries, township: township);
    await t.pumpRoute('/township', state);
    expect(tabBar(t).controller!.index, 0);

    await t.tap(find.text('All'));
    await t.tap(find.text('Affordable').last);
    await t.tap(find.text('Trade'));
    expect(tabBar(t).controller!.index, 2);

    await t.goTo('/bank');
    await t.goTo('/township');
    expect(tabBar(t).controller!.index, 2);

    await t.tap(find.text('Town'));
    expect(find.text('Affordable'), findsOneWidget);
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
