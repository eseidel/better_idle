import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/navigation_drawer.dart';

import '../helpers/ui_harness.dart';

/// Archaeology and Cartography pages, present with Atlas of Discovery.
void main() {
  Future<Registries> aod(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.atlasOfDiscovery},
    ),
  ))!;

  const oldVillageId = MelvorId('melvorAoD:OldVillage');
  const paperId = MelvorId('melvorAoD:Paper');

  GlobalState player(
    Registries registries, {
    List<ItemStack> items = const [],
    int archaeologyLevel = 1,
    ArchaeologyState archaeology = const ArchaeologyState.empty(),
  }) => GlobalState.test(
    registries,
    inventory: Inventory.fromItems(registries.items, items),
    archaeology: archaeology,
    skillStates: {
      Skill.archaeology: SkillState(
        xp: startXpForLevel(archaeologyLevel),
        masteryPoolXp: 0,
      ),
    },
  ).discoveringAllDigSites();

  /// Scrolls the sidebar to its last entry, past the skills.
  Future<void> scrollSidebarToEnd(UiTester t) => t.tester.scrollUntilVisible(
    find.text('Debug'),
    300,
    scrollable: find
        .descendant(
          of: find.byType(NavigationContent),
          matching: find.byType(Scrollable),
        )
        .first,
  );

  testScreen('the sidebar has no expansion skills in a base game', (t) async {
    await t.pumpRoute('/bank', t.state());
    await scrollSidebarToEnd(t);
    expect(find.text('Alt. Magic'), findsOneWidget);
    expect(find.text('Archaeology'), findsNothing);
    expect(find.text('Cartography'), findsNothing);
  }, size: UiTester.wide);

  testScreen('the sidebar lists Archaeology and Cartography with the '
      'expansion', (t) async {
    await t.pumpRoute('/bank', GlobalState.test(await aod(t)));
    await scrollSidebarToEnd(t);
    expect(find.text('Archaeology'), findsOneWidget);
    expect(find.text('Cartography'), findsOneWidget);
  }, size: UiTester.wide);

  testScreen('makes a map and excavates with every tool by default', (t) async {
    final registries = await aod(t);
    final paper = registries.items.byId(paperId);
    await t.pumpRoute(
      '/archaeology',
      player(registries, items: [ItemStack(paper, count: 150)]),
    );
    expect(find.text('Old Village'), findsWidgets);

    await t.tap(find.text('Make Map'));
    final site = t.store.state.archaeology.digSite(oldVillageId);
    expect(site.maps, hasLength(1));
    expect(t.store.state.inventory.countOfItem(paper), 50);
    // One map is all the site holds until mastery adds a slot.
    expect(find.text('Make Map'), findsNothing);

    await t.tap(find.text('Excavate'));
    final state = t.store.state;
    expect(state.currentActionId?.localId, oldVillageId);
    expect(
      state.archaeology.digSite(oldVillageId).selectedTools,
      ArtefactSize.values.toSet(),
    );

    // Turning a tool off is remembered with the site.
    await t.tap(
      find
          .ancestor(
            of: find.textContaining('Sieve'),
            matching: find.byType(FilterChip),
          )
          .first,
    );
    expect(
      t.store.state.archaeology.digSite(oldVillageId).selectedTools,
      isNot(contains(ArtefactSize.tiny)),
    );
  });

  testScreen('remembers the chosen dig site', (t) async {
    final registries = await aod(t);
    await t.pumpRoute('/archaeology', player(registries, archaeologyLevel: 10));
    await t.tap(find.text('Ancient Market'));
    expect(t.store.state.selectedSkillAction(Skill.archaeology), isNotNull);

    await t.goTo('/bank');
    await t.goTo('/archaeology');
    // The chosen site is named twice: on the detail card and in the list.
    expect(find.text('Ancient Market'), findsNWidgets(2));
    expect(find.text('Old Village'), findsOneWidget);
  });

  testScreen('donates new artefacts and generic ones in the museum', (t) async {
    final registries = await aod(t);
    final data = registries.archaeology;
    final unique = data.artefactIds
        .where((id) => !data.genericArtefactIds.contains(id))
        .take(2)
        .toList();
    final generic = data.genericArtefactIds.first;
    await t.pumpRoute(
      '/archaeology',
      player(
        registries,
        items: [
          for (final id in unique)
            ItemStack(registries.items.byId(id), count: 1),
          ItemStack(registries.items.byId(generic), count: 3),
        ],
      ),
    );
    await t.tap(find.text('Museum'));
    expect(find.text('Donated 0 / ${data.artefactIds.length}'), findsOneWidget);

    await t.tap(find.text('Donate all 2'));
    expect(t.store.state.archaeology.donatedArtefacts, unique.toSet());
    expect(find.text('No new artefacts in the bank'), findsOneWidget);

    // Three generic artefacts, one a new kind: two tokens.
    await t.tap(find.text('Donate 3 for 2 Museum Tokens'));
    expect(t.store.state.inventory.countById(museumTokenId), 2);
    expect(t.store.state.archaeology.donatedArtefacts, contains(generic));
  });

  testScreen('the museum remembers which collections are open', (t) async {
    final registries = await aod(t);
    await t.pumpRoute('/archaeology', player(registries));
    await t.tap(find.text('Museum'));
    final site = registries.archaeology.digSites.first;
    final artefact = registries.items.byId(site.artefactIds.first);
    bool showsArtefact() => find
        .byWidgetPredicate((w) => w is Tooltip && w.message == artefact.name)
        .evaluate()
        .isNotEmpty;
    expect(showsArtefact(), isFalse);

    await t.tap(find.text(site.name).last);
    expect(showsArtefact(), isTrue);

    await t.goTo('/bank');
    await t.goTo('/archaeology');
    await t.tap(find.text('Museum'));
    expect(showsArtefact(), isTrue);
  });

  testScreen('Cartography makes paper from logs', (t) async {
    final registries = await aod(t);
    final logs = registries.items.byName('Normal Logs');
    await t.pumpRoute(
      '/cartography',
      GlobalState.test(
        registries,
        inventory: Inventory.fromItems(registries.items, [
          ItemStack(logs, count: 10),
        ]),
      ),
    );
    // The world map comes first.
    expect(
      find.text('Survey hex after hex, outward from you.'),
      findsOneWidget,
    );
    await t.tap(find.text('Paper'));
    await t.tap(find.text('Make'));
    expect(
      t.store.state.currentActionId?.localId,
      const MelvorId('melvorAoD:Paper_Normal_Logs'),
    );
  });

  testScreen('Cartography upgrades and refines a dig site map', (t) async {
    final registries = await aod(t);
    final paper = registries.items.byId(paperId);
    final base = player(
      registries,
      items: [ItemStack(paper, count: 10)],
      archaeology: ArchaeologyState(
        digSites: {
          oldVillageId: DigSiteState(
            maps: [DigSiteMap.average(MapTier.poor)],
            selectedMapIndex: 0,
          ),
        },
      ),
    );
    await t.pumpRoute(
      '/cartography',
      base.copyWith(currencies: {Currency.gp: 1000}),
    );
    await t.tap(find.text('Maps'));
    expect(find.text('Upgrade to Fine'), findsOneWidget);

    await t.tap(find.widgetWithText(FilledButton, 'Upgrade'));
    expect(
      t.store.state.currentActionId,
      registries.cartography.mapUpgradeFor(oldVillageId)!.id,
    );

    // The first slot's first choice lowers tiny artefact values.
    await t.tap(find.byType(OutlinedButton).first);
    final map = t.store.state.archaeology.digSite(oldVillageId).maps.single;
    expect(map.refinements, [0]);
    expect(t.store.state.currency(Currency.gp), 0);
    expect(find.text('Refinements 1 / 1'), findsOneWidget);
  });

  const sieveMap = DigSiteMap(
    charges: 3000,
    artefactValues: {
      ArtefactSize.tiny: 69,
      ArtefactSize.small: 69,
      ArtefactSize.medium: 69,
      ArtefactSize.large: 69,
    },
  );

  testScreen('Finds lists what each tool finds and how rarely', (t) async {
    final registries = await aod(t);
    await t.pumpRoute(
      '/archaeology',
      player(
        registries,
        archaeology: ArchaeologyState(
          digSites: {
            oldVillageId: const DigSiteState(
              maps: [sieveMap],
              selectedMapIndex: 0,
              selectedTools: {ArtefactSize.tiny},
            ),
          },
          donatedArtefacts: {const MelvorId('melvorAoD:Broken_Trowel')},
        ),
      ),
    );
    expect(find.text('Museum 1 / 16'), findsOneWidget);
    await t.tap(find.text('Finds'));
    expect(find.text('Ancient Wildberry Seeds'), findsOneWidget);
    // Only the Sieve is on, so only its finds have a chance.
    expect(find.textContaining('digs'), findsNWidgets(4));
    expect(find.text('Trowel (off)'), findsOneWidget);
    expect(find.bySemanticsLabel('In the museum'), findsOneWidget);
  });

  testScreen('undiscovered dig sites point to the world map', (t) async {
    final registries = await aod(t);
    final map = registries.cartography.worldMaps.first;
    final oldVillage = map.pointsOfInterest.firstWhere(
      (poi) => poi.digSiteId == oldVillageId,
    );
    await t.pumpRoute(
      '/archaeology',
      GlobalState.test(
        registries,
        cartography: CartographyState(
          maps: {
            map.id: WorldMapState(discoveredPoints: {oldVillage.id}),
          },
        ),
      ),
    );
    await t.tester.ensureVisible(find.text('17 more to discover'));
    await t.tap(find.text('17 more to discover'));
    expect(
      find.text('Survey hex after hex, outward from you.'),
      findsOneWidget,
    );
  });

  testScreen('a map refinement says what it does to the odds', (t) async {
    final registries = await aod(t);
    await t.pumpRoute(
      '/cartography',
      player(
        registries,
        archaeology: ArchaeologyState(
          digSites: {
            oldVillageId: const DigSiteState(
              maps: [sieveMap],
              selectedMapIndex: 0,
            ),
          },
        ),
      ),
    );
    await t.tap(find.text('Maps'));
    expect(find.textContaining('More tiny artefacts: '), findsOneWidget);
    expect(find.textContaining(' → '), findsNWidgets(4));
  });
}
