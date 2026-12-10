import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/navigation_drawer.dart';

import '../helpers/ui_harness.dart';

/// The Harvesting page (harvestingMenu.js).
void main() {
  Future<Registries> abyss(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.intoTheAbyss},
    ),
  ))!;

  GlobalState harvester(Registries registries) => GlobalState.test(
    registries,
    dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
  );

  testScreen('the base game has no Harvesting', (t) async {
    await t.pumpRoute('/bank', t.state());
    expect(find.text('Harvesting'), findsNothing);
  }, size: UiTester.wide);

  testScreen('Into the Abyss lists Harvesting by abyssal level', (t) async {
    await t.pumpRoute('/bank', harvester(await abyss(t)));
    final sidebar = find.descendant(
      of: find.byType(NavigationContent),
      matching: find.byType(Scrollable),
    );
    await t.tester.scrollUntilVisible(
      find.text('Harvesting'),
      200,
      scrollable: sidebar.first,
    );
    expect(find.text('Harvesting'), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Harvesting'),
        matching: find.text('1 / 60'),
      ),
      findsOneWidget,
    );
  }, size: UiTester.wide);

  testScreen('waits for the Abyssal Realm', (t) async {
    await t.pumpRoute('/harvesting', GlobalState.test(await abyss(t)));
    expect(
      find.text('Harvesting opens with the Abyssal Realm'),
      findsOneWidget,
    );
  });

  testScreen('opens on the Abyssal Realm and starts a vein', (t) async {
    final registries = await abyss(t);
    await t.pumpRoute('/harvesting', harvester(registries));
    expect(find.text('Abyssal Level'), findsOneWidget);
    expect(find.text('Abyssal Vein'), findsOneWidget);

    await t.tap(find.text('Abyssal Vein'));
    final vein = registries.harvesting.byId(
      const MelvorId('melvorItA:Abyssal_Vein'),
    )!;
    expect(t.store.state.isActionActive(vein), isTrue);
  });

  testScreen('shows intensity and its quantity multiplier', (t) async {
    final registries = await abyss(t);
    final vein = registries.harvesting.byId(
      const MelvorId('melvorItA:Abyssal_Vein'),
    )!;
    final state = harvester(registries);
    final half = state.veinMaxIntensity(vein) ~/ 2;
    await t.pumpRoute(
      '/harvesting',
      state.copyWith(
        harvesting: HarvestingState(intensities: {vein.id.localId: half}),
      ),
    );
    expect(find.textContaining('· ×2'), findsOneWidget);
  });

  // #862: the page keeps its place across leaving it.
  testScreen('remembers the scroll position in the vein list', (t) async {
    await t.pumpRoute('/harvesting', harvester(await abyss(t)));
    ScrollPosition position() => t.tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(SingleChildScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    await t.tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, -300),
    );
    await t.settle();
    final offset = position().pixels;
    expect(offset, greaterThan(0));

    await t.goTo('/bank');
    await t.goTo('/harvesting');
    expect(position().pixels, offset);
  }, size: const Size(400, 700));
}
