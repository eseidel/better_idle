import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/world_map.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/quick_equip_dialog.dart';
import 'package:ui/src/widgets/world_map_view.dart';

import '../helpers/ui_harness.dart';

/// Cartography's world map tab.
void main() {
  Future<Registries> aod(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.atlasOfDiscovery},
    ),
  ))!;

  const melvorId = MelvorId('melvorAoD:Melvor');
  const start = HexCoord(15, 9);

  /// A player with [surveyed] hexes fully surveyed and [gp].
  GlobalState player(
    Registries registries, {
    List<HexCoord> surveyed = const [],
    int gp = 0,
  }) {
    final map = registries.cartography.worldMapById(melvorId)!;
    var mapState = WorldMapState.empty;
    for (final coord in surveyed) {
      final hex = map.hexAt(coord)!;
      mapState = mapState.withSurveyXp(
        hex.index,
        surveyXpForLevel[hex.maxSurveyLevel],
      );
    }
    return GlobalState.test(
      registries,
      currencies: {Currency.gp: gp},
      cartography: CartographyState(maps: {melvorId: mapState}),
    );
  }

  /// Taps the hex at [coord], which must be on screen. A new view centers
  /// on the player at 1.5 times the map's size.
  Future<void> tapHex(UiTester t, HexCoord coord) async {
    final viewCenter = t.tester.getCenter(find.byType(WorldMapView));
    final offset = (coord.center - start.center) * 1.5;
    await t.tester.tapAt(viewCenter + offset);
    await t.settle();
  }

  const tab = Scaffold(body: WorldMapTab());

  testScreen('tapping a hex selects it; Survey queues it and starts', (
    t,
  ) async {
    final registries = await aod(t);
    final store = await t.pump(tab, player(registries));
    expect(
      find.text('Survey hex after hex, outward from you.'),
      findsOneWidget,
    );
    // Only the starting hex is surveyed.
    expect(find.textContaining('Surveyed 1 / 944 hexes.'), findsOneWidget);

    await tapHex(t, const HexCoord(14, 10));
    expect(find.text('Undiscovered place'), findsOneWidget);
    expect(find.text('Survey 0 / 1'), findsOneWidget);

    await t.tap(find.widgetWithText(OutlinedButton, 'Survey'));
    final survey = registries.cartography.survey!;
    final hex = registries.cartography
        .worldMapById(melvorId)!
        .hexAt(const HexCoord(14, 10))!;
    expect(store.state.cartography.surveyQueue, [hex.index]);
    expect(store.state.isActionActive(survey), isTrue);
    expect(find.text('Dequeue'), findsOneWidget);
    expect(find.text('Stop'), findsOneWidget);
  });

  testScreen('Explore surveys and travels to a far place by itself', (t) async {
    final registries = await aod(t);
    final store = await t.pump(tab, player(registries, gp: 5000));
    await tapHex(t, const HexCoord(13, 11));
    expect(find.text('Undiscovered dig site'), findsOneWidget);
    // Out of reach, so surveying it by hand isn't offered.
    expect(find.widgetWithText(OutlinedButton, 'Survey'), findsNothing);
    expect(find.textContaining(', up to'), findsOneWidget);

    await t.tap(find.widgetWithText(FilledButton, 'Explore'));
    final survey = registries.cartography.survey!;
    expect(store.state.isActionActive(survey), isTrue);
    expect(store.state.cartography.exploration, isNotNull);
    expect(find.text('Exploring to Undiscovered dig site'), findsOneWidget);
    expect(find.textContaining(' left'), findsOneWidget);

    await t.tap(find.text('Pause'));
    expect(
      find.text('Paused exploring to Undiscovered dig site'),
      findsOneWidget,
    );
    await t.tap(find.byTooltip('Stop exploring'));
    expect(store.state.cartography.exploration, isNull);
    expect(
      find.text('Survey hex after hex, outward from you.'),
      findsOneWidget,
    );
  });

  testScreen('Explore says when the way costs more than the player has', (
    t,
  ) async {
    final registries = await aod(t);
    await t.pump(tab, player(registries, gp: 10));
    await tapHex(t, const HexCoord(13, 11));
    final button = t.tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Explore'),
    );
    expect(button.onPressed, isNull);
    expect(find.text('Need 1090 gp'), findsOneWidget);
  });

  testScreen('travel pays the way and tells what was found', (t) async {
    final registries = await aod(t);
    final store = await t.pump(
      tab,
      player(registries, surveyed: [const HexCoord(14, 10)], gp: 1000),
    );
    await tapHex(t, const HexCoord(14, 10));
    expect(find.text('A New Start (undiscovered)'), findsOneWidget);

    await t.tap(find.widgetWithText(FilledButton, 'Travel'));
    expect(
      store.state.worldMapProgress(store.state.activeWorldMap!).position,
      const HexCoord(14, 10),
    );
    expect(find.text('You discovered A New Start.'), findsOneWidget);
    await t.tap(find.text('OK'));
    expect(find.text('A New Start'), findsOneWidget);
    final found = store.state.standingOnPoi!;
    expect(found.description, isNotEmpty);
    expect(find.text(found.description), findsOneWidget);
  });

  testScreen('undiscovered places are marked before they are surveyed', (
    t,
  ) async {
    final registries = await aod(t);
    final map = registries.cartography.worldMapById(melvorId)!;
    await t.pump(tab, player(registries));
    Finder marker(PointOfInterest poi) => find.byKey(ValueKey(poi.id));
    final open = map.pointsOfInterest.firstWhere((p) => p.hidden == null);
    final hidden = map.pointsOfInterest.firstWhere((p) => p.hidden != null);
    expect(marker(open), findsOneWidget);
    expect(marker(hidden), findsNothing);
  });

  testScreen('the painted tiles in view load, and the rest wait', (t) async {
    final registries = await aod(t);
    final art = registries.cartography.worldMapById(melvorId)!.art!;
    await t.pump(tab, player(registries));
    final tiles = {
      for (var i = 0; i < art.columns; i++)
        for (var j = 0; j < art.rows; j++) art.tileMedia(i, j),
    };
    final shown = {
      for (final image in t.tester.widgetList<CachedImage>(
        find.byType(CachedImage),
      ))
        if (tiles.contains(image.assetPath)) image.assetPath,
    };
    expect(shown, isNotEmpty);
    expect(shown.length, lessThan(tiles.length));
  });

  testScreen('Places lists what was discovered and goes to the one tapped', (
    t,
  ) async {
    final registries = await aod(t);
    final map = registries.cartography.worldMapById(melvorId)!;
    final bonus = map.pointsOfInterest.firstWhere(
      (p) => p.activeModifiers.modifiers.isNotEmpty,
    );
    final plain = map.pointsOfInterest.firstWhere(
      (p) =>
          p.activeModifiers.modifiers.isEmpty &&
          p.type == PoiType.other &&
          p.fastTravelGroupId == null,
    );
    await t.pump(
      tab,
      GlobalState.test(
        registries,
        cartography: CartographyState(
          maps: {
            melvorId: WorldMapState(discoveredPoints: {plain.id, bonus.id}),
          },
        ),
      ),
    );
    await t.tap(find.byTooltip('Places'));
    expect(find.text('2 / ${map.pointsOfInterest.length}'), findsOneWidget);
    // The place with a bonus comes first.
    expect(
      t.tester.getTopLeft(find.text(bonus.name)).dy,
      lessThan(t.tester.getTopLeft(find.text(plain.name)).dy),
    );

    await t.tap(find.text(plain.name));
    expect(find.text('Places'), findsNothing);
    // Its panel is open.
    expect(find.text(plain.name), findsOneWidget);
    expect(find.textContaining('Survey 0 /'), findsOneWidget);
  });

  testScreen('Quick Equip is on the map, clear of the survey control', (
    t,
  ) async {
    final registries = await aod(t);
    await t.pumpRoute('/cartography', player(registries));
    expect(find.byType(FloatingActionButton), findsNothing);
    await t.tap(find.widgetWithIcon(IconButton, Icons.shield).last);
    expect(find.byType(QuickEquipDialog), findsOneWidget);
  });

  testScreen('a point of interest shows what it gives', (t) async {
    final registries = await aod(t);
    const ruins = HexCoord(29, -2); // Ragnar Dungeon Ruins.
    final map = registries.cartography.worldMapById(melvorId)!;
    final hex = map.hexAt(ruins)!;
    final poi = map.poiAt(ruins)!;
    await t.pump(
      tab,
      GlobalState.test(
        registries,
        cartography: CartographyState(
          maps: {
            melvorId: WorldMapState(
              position: ruins,
              surveyXp: {hex.index: surveyXpForLevel[hex.maxSurveyLevel]},
              discoveredPoints: {poi.id},
            ),
          },
        ),
      ),
    );
    // The view centers on the player.
    await t.tester.tapAt(t.tester.getCenter(find.byType(WorldMapView)));
    await t.settle();
    expect(find.text('Ragnar Dungeon Ruins'), findsOneWidget);
    expect(find.textContaining('While here: '), findsOneWidget);
  });

  testScreen("markup in a place's description is not shown", (t) async {
    final registries = await aod(t);
    final poi = registries.cartography
        .worldMapById(melvorId)!
        .pointsOfInterest
        .firstWhere((poi) => poi.description.contains('<br>'));
    await t.pump(
      tab,
      GlobalState.test(
        registries,
        cartography: CartographyState(
          maps: {
            melvorId: WorldMapState(
              position: poi.coord,
              discoveredPoints: {poi.id},
            ),
          },
        ),
      ),
    );
    // The view centers on the player.
    await t.tester.tapAt(t.tester.getCenter(find.byType(WorldMapView)));
    await t.settle();
    expect(find.text(poi.description.replaceAll('<br>', '\n')), findsOneWidget);
  });

  testScreen('a discovered portal takes the player to Lemvor', (t) async {
    final registries = await aod(t);
    final map = registries.cartography.worldMapById(melvorId)!;
    final portal = map.poiById(const MelvorId('melvorAoD:LemvorPortal'))!;
    final hex = map.hexAt(portal.coord)!;
    final store = await t.pump(
      tab,
      GlobalState.test(
        registries,
        cartography: CartographyState(
          maps: {
            melvorId: WorldMapState(
              position: portal.coord,
              surveyXp: {hex.index: surveyXpForLevel[hex.maxSurveyLevel]},
              discoveredPoints: {portal.id},
            ),
          },
        ),
      ),
    );
    await t.tester.tapAt(t.tester.getCenter(find.byType(WorldMapView)));
    await t.settle();
    await t.tap(find.widgetWithText(FilledButton, 'Go to Lemvor'));
    expect(store.state.activeWorldMap?.id, const MelvorId('melvorAoD:Lemvor'));
    expect(find.text('You discovered Portal to Melvor.'), findsOneWidget);
  });

  testScreen('remembers where the map was looking', (t) async {
    final registries = await aod(t);
    await t.pump(tab, player(registries));
    final saved = uiPreferences.getString('worldMapView:${melvorId.toJson()}');
    expect(saved, isNotNull);

    // Pan, leave and come back: the view is where it was left.
    await t.tester.drag(find.byType(WorldMapView), const Offset(-200, 0));
    await t.settle();
    final panned = uiPreferences.getString('worldMapView:${melvorId.toJson()}');
    expect(panned, isNot(saved));

    await t.pump(const Scaffold(body: SizedBox()), player(registries));
    await t.pump(tab, player(registries));
    expect(
      uiPreferences.getString('worldMapView:${melvorId.toJson()}'),
      panned,
    );
    // Find me centers on the player again.
    await t.tap(find.byTooltip('Find me'));
    expect(uiPreferences.getString('worldMapView:${melvorId.toJson()}'), saved);
  });

  testScreen('remembers the selected hex', (t) async {
    final registries = await aod(t);
    await t.pump(tab, player(registries));
    await tapHex(t, const HexCoord(14, 10));
    expect(find.text('Undiscovered place'), findsOneWidget);

    await t.pump(const Scaffold(body: SizedBox()), player(registries));
    await t.pump(tab, player(registries));
    expect(find.text('Undiscovered place'), findsOneWidget);

    // Tapping it again clears the selection, and that is remembered too.
    await tapHex(t, const HexCoord(14, 10));
    expect(find.text('Undiscovered place'), findsNothing);
    await t.pump(const Scaffold(body: SizedBox()), player(registries));
    await t.pump(tab, player(registries));
    expect(find.text('Undiscovered place'), findsNothing);
  });
}
