import 'package:logic/logic.dart';
import 'package:logic/src/data/registries_io.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

late Registries aod;

void main() {
  setUpAll(() async {
    await loadTestRegistries();
    aod = await loadCachedRegistries(expansions: {Expansion.atlasOfDiscovery});
  });

  group('HexCoord', () {
    test('measures steps between hexes', () {
      // hexMap.js HexCoords.distance.
      const origin = HexCoord(0, 0);
      expect(origin.distanceTo(const HexCoord(3, 0)), 3);
      expect(origin.distanceTo(const HexCoord(2, -1)), 2);
      expect(origin.distanceTo(const HexCoord(-2, 3)), 3);
      expect(origin.neighbors.map(origin.distanceTo), everyElement(1));
      expect(origin.neighbors.toSet(), hasLength(6));
    });

    test('survey levels from XP', () {
      // Cartography.SURVEY_XP_PER_LEVEL and Hex.getLevelFromXP.
      expect(surveyLevelForXp(0), 0);
      expect(surveyLevelForXp(23), 0);
      expect(surveyLevelForXp(24), 1);
      expect(surveyLevelForXp(863), 4);
      expect(surveyLevelForXp(10000), 5);
    });
  });

  group('world maps', () {
    WorldMap melvor() =>
        aod.cartography.worldMapById(const MelvorId('melvorAoD:Melvor'))!;

    test('loads Melvor and its hexes', () {
      expect(testRegistries.cartography.worldMaps, isEmpty);
      final map = melvor();
      expect(aod.cartography.worldMaps.first, map);
      expect(map.hexes, hasLength(944));
      expect(map.startingLocation, const HexCoord(15, 9));
      for (final (index, hex) in map.hexes.indexed) {
        expect(hex.index, index);
        expect(map.hexAt(hex.coord), hex);
      }

      final water = map.hexAt(const HexCoord(0, 0))!;
      expect(water.isWater, isTrue);
      expect(water.maxSurveyLevel, 5);
      expect(water.travelCost.currencies.costs.single.amount, 75158);

      // A Cartography level requirement sets the hex's level.
      expect(map.hexAt(const HexCoord(0, 10))!.cartographyLevel, 35);
      expect(map.hexAt(const HexCoord(0, 0))!.cartographyLevel, 1);
    });

    test('points of interest reveal dig sites', () {
      final map = melvor();
      const oldVillage = MelvorId('melvorAoD:OldVillage');
      final poi = map.poiAt(const HexCoord(13, 11))!;
      expect(poi.name, 'Old Village');
      expect(poi.type, PoiType.digSite);
      expect(poi.digSiteId, oldVillage);
      expect(aod.cartography.poiForDigSite(oldVillage), poi);
      // Every dig site has a point of interest.
      for (final site in aod.archaeology.digSites) {
        expect(aod.cartography.poiForDigSite(site.id.localId), isNotNull);
      }

      final market = map.poiById(const MelvorId('melvorAoD:AncientMarket'))!;
      expect(market.hidden?.showMarker, isTrue);
      expect(market.hidden?.requirements, hasLength(1));
    });

    test('portals join Melvor and Lemvor', () {
      final portal = melvor().poiById(
        const MelvorId('melvorAoD:LemvorPortal'),
      )!;
      expect(portal.type, PoiType.portal);
      expect(portal.destinationMapId, const MelvorId('melvorAoD:Lemvor'));
      final lemvor = aod.cartography.worldMapById(portal.destinationMapId!)!;
      expect(lemvor.hexes, hasLength(40));
      expect(
        lemvor
            .poiById(const MelvorId('melvorAoD:MelvorPortal'))!
            .destinationMapId,
        const MelvorId('melvorAoD:Melvor'),
      );
    });

    test('mastery bonuses and travel events', () {
      final bonuses = melvor().masteryBonuses;
      expect(bonuses.map((b) => b.masteredHexes), [
        100,
        200,
        300,
        500,
        750,
        944,
      ]);
      expect(bonuses.last.petIds, [const MelvorId('melvorAoD:MapMasteryPet')]);

      final events = aod.cartography.travelEvents;
      expect(events, hasLength(21));
      final treasure = events.firstWhere(
        (e) => e.id == const MelvorId('melvorAoD:Event6'),
      );
      expect(treasure.itemsRequired, {
        const MelvorId('melvorAoD:Treasure_Map'): 1,
      });
    });
  });
}
