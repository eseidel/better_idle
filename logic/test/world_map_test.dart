import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/testing.dart';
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

    test('loads the painted background and the port marker', () {
      final art = melvor().art!;
      expect((art.columns, art.rows), (5, 5));
      expect(art.tileMedia(1, 2), endsWith('/maps/melvor/tile_1_2@1x.png'));
      final port = melvor().pointsOfInterest.firstWhere(
        (p) => p.fastTravelGroupId != null,
      );
      expect(melvor().fastTravelMedia[port.fastTravelGroupId], isNotNull);
    });

    test("leaves out the data's placeholder descriptions", () {
      final texts = melvor().pointsOfInterest.map((p) => p.description);
      expect(texts.where((t) => t.contains('TODO')), isEmpty);
      expect(texts.where((t) => t.isNotEmpty), isNotEmpty);
    });

    test('marks every point but the hidden ones without their clue', () {
      final state = GlobalState.empty(aod);
      final map = melvor();
      final hidden = map.poiById(const MelvorId('melvorAoD:AncientMarket'))!;
      for (final poi in map.pointsOfInterest) {
        expect(
          state.isPoiMarked(map, poi),
          poi.hidden == null,
          reason: poi.name,
        );
      }
      final clue = aod.items.byId(const MelvorId('melvorAoD:Torn_Map'));
      final found = state.copyWith(
        inventory: state.inventory.adding(ItemStack(clue, count: 1)),
      );
      expect(found.isPoiMarked(map, hidden), isTrue);
    });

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
      expect(aod.cartography.digSitePoi(oldVillage)?.poi, poi);
      // Every dig site has a point of interest.
      for (final site in aod.archaeology.digSites) {
        expect(aod.cartography.digSitePoi(site.id.localId), isNotNull);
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

  group('surveying', () {
    WorldMap melvor() => aod.cartography.worldMaps.first;
    MapHex hexAt(int q, int r) => melvor().hexAt(HexCoord(q, r))!;
    final survey = SurveyAction();

    test('rings around a hex, nearest first', () {
      final rings = hexesWithin(
        const HexCoord(15, 9),
        2,
        melvor(),
      ).map((hex) => hex.coord.distanceTo(const HexCoord(15, 9))).toList();
      expect(rings, [0, ...List.filled(6, 1), ...List.filled(12, 2)]);
    });

    test('the starting hex is surveyed; its neighbors can be', () {
      final state = GlobalState.test(aod);
      final progress = state.worldMapProgress(state.activeWorldMap!);
      expect(progress.position, const HexCoord(15, 9));
      expect(progress.isFullySurveyed(hexAt(15, 9)), isTrue);
      expect(state.cannotSurveyReason(progress, hexAt(14, 10)), isNull);
      // Cartography 10 opens this one.
      expect(
        state.cannotSurveyReason(progress, hexAt(16, 9)),
        'Requirements not met',
      );
      expect(
        state.cannotSurveyReason(progress, hexAt(13, 11)),
        'Out of survey range',
      );
      expect(
        state.cannotSurveyReason(progress, hexAt(15, 9)),
        'Fully surveyed',
      );
    });

    test('surveys the nearest hex until it is fully surveyed', () {
      final random = Random(0);
      final state = GlobalState.test(aod).startAction(survey, random: random);
      final builder = StateUpdateBuilder(state);
      // A level 1 hex needs 24 survey XP, one per 5 s action.
      consumeTicks(builder, 24 * 50, random: random);
      final after = builder.state;
      final progress = after.worldMapProgress(melvor());
      final first = hexAt(14, 10);
      expect(progress.isFullySurveyed(first), isTrue);
      expect(after.cartography.map(melvor().id).surveyXp, {first.index: 24});
      // 2.6 XP per action at Cartography level 1, 2.1 times that for the
      // one that finishes the hex, kept fractional
      // (Cartography.getSkillXPForHexSurveyAction, Skill.addXP).
      expect(
        after.skillState(Skill.cartography).xp,
        closeTo(23 * 2.6 + 2.6 * 2.1, 1e-9),
      );
      expect(after.nextSurveyHex(progress), hexAt(15, 10));
    });

    test('a queued hex comes first, and a far one is surveyed toward', () {
      var state = GlobalState.test(aod);
      final progress = state.worldMapProgress(melvor());
      state = state.copyWith(
        cartography: state.togglingSurveyQueue(hexAt(15, 8)),
      );
      expect(state.nextSurveyHex(progress), hexAt(15, 8));
      // Toggling again removes it.
      expect(state.togglingSurveyQueue(hexAt(15, 8)).surveyQueue, isEmpty);

      state = state.copyWith(
        cartography: const CartographyState().withSurveyQueue([
          hexAt(13, 11).index,
        ]),
      );
      expect(state.nextSurveyHex(progress), hexAt(14, 10));
    });

    test('a finished hex leaves the queue, and surveying goes on past '
        'the survey range', () {
      final random = Random(0);
      final last = hexAt(14, 9);
      var mapState = WorldMapState.empty;
      for (final coord in [(14, 10), (15, 10), (16, 8), (15, 8)]) {
        final hex = hexAt(coord.$1, coord.$2);
        mapState = mapState.withSurveyXp(
          hex.index,
          surveyXpForLevel[hex.maxSurveyLevel],
        );
      }
      mapState = mapState.withSurveyXp(last.index, 23);
      final state = GlobalState.test(
        aod,
        cartography: CartographyState(
          maps: {melvor().id: mapState},
          surveyQueue: [last.index],
        ),
      ).startAction(survey, random: random);
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 50, random: random);
      expect(builder.state.cartography.surveyQueue, isEmpty);
      // Only the Cartography 10 hex is left nearby, so auto-survey goes
      // farther out than the player could pick by hand.
      final after = builder.state;
      expect(after.isActionActive(survey), isTrue);
      final progress = after.worldMapProgress(melvor());
      final next = after.nextSurveyHex(progress)!;
      expect(next.coord.distanceTo(progress.position), 2);
      expect(after.cannotSurveyReason(progress, next), 'Out of survey range');
      expect(progress.hasSurveyedNeighbor(next), isTrue);
    });

    test('auto-survey stops once the level allows nothing more', () {
      var mapState = WorldMapState.empty;
      for (final hex in melvor().hexes) {
        if (hex.cartographyLevel > 1) continue;
        mapState = mapState.withSurveyXp(
          hex.index,
          surveyXpForLevel[hex.maxSurveyLevel],
        );
      }
      final state = GlobalState.test(
        aod,
        cartography: CartographyState(maps: {melvor().id: mapState}),
      );
      expect(
        state.cannotStartReason(survey),
        'Nothing left to survey at your level',
      );
    });

    test('a day of auto-survey spreads across the map', () {
      final random = Random(0);
      final builder = StateUpdateBuilder(
        GlobalState.test(aod).startAction(survey, random: random),
      );
      consumeTicks(builder, 24 * 60 * 60 * 10, random: random);
      final progress = builder.state.worldMapProgress(melvor());
      expect(progress.fullySurveyedCount, greaterThan(19));
      expect(builder.state.isActionActive(survey), isTrue);
    });

    test('saves compactly and loads back', () {
      final state = CartographyState(
        activeMapId: melvor().id,
        maps: {
          melvor().id: WorldMapState(
            position: const HexCoord(14, 10),
            surveyXp: const {430: 24, 12: 5},
            discoveredPoints: {const MelvorId('melvorAoD:ANewStart')},
          ),
        },
        surveyQueue: const [460],
      );
      final json = state.toJson();
      expect((json['maps'] as Map)[melvor().id.toJson()], {
        'position': [14, 10],
        'surveyXp': [12, 5, 430, 24],
        'discoveredPoints': ['melvorAoD:ANewStart'],
      });
      expect(CartographyState.fromJson(json), state);
      expect(const CartographyState().toJson(), isEmpty);
      // And with the rest of the save.
      final game = GlobalState.test(aod, cartography: state);
      expect(GlobalState.fromJson(aod, game.toJson()).cartography, state);
      expect(GlobalState.test(aod).toJson(), isNot(contains('cartography')));
    });

    test('a point of interest requirement needs the discovery', () {
      const requirement = PoiDiscoveryRequirement(
        worldMapId: MelvorId('melvorAoD:Melvor'),
        poiIds: [MelvorId('melvorAoD:ANewStart')],
      );
      final state = GlobalState.test(aod);
      expect(requirement.isMet(state), isFalse);
      final found = state.copyWith(
        cartography: state.cartography.withMap(
          melvor().id,
          WorldMapState.empty.discovering(
            const MelvorId('melvorAoD:ANewStart'),
          ),
        ),
      );
      expect(requirement.isMet(found), isTrue);
      // Hexes ask for it too.
      expect(
        hexAt(0, 11).requirements.whereType<PoiDiscoveryRequirement>(),
        hasLength(1),
      );
    });
    test('Cartography gear widens survey range and shortens intervals', () {
      GlobalState wearing(String id, EquipmentSlot slot) => GlobalState.test(
        aod,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {slot: aod.items.byId(MelvorId(id))},
        ),
      );
      final plain = GlobalState.test(aod);
      expect(plain.surveyRange, 1);
      expect(plain.sightRange, 2);
      expect(
        wearing('melvorAoD:Old_Spyglass', EquipmentSlot.weapon).surveyRange,
        2,
      );

      final cape = wearing(
        'melvorAoD:Superior_Cartography_Skillcape',
        EquipmentSlot.cape,
      );
      final upgrade = aod.cartography.mapUpgrades.first;
      expect(plain.meanDurationWithModifiers(survey), 50);
      expect(cape.meanDurationWithModifiers(survey), 35);
      expect(cape.meanDurationWithModifiers(upgrade), 25);
    });
  });

  group('travel', () {
    WorldMap melvor() => aod.cartography.worldMaps.first;
    MapHex hexAt(int q, int r) => melvor().hexAt(HexCoord(q, r))!;

    /// A state with [coords] fully surveyed and [gp] to spend.
    GlobalState surveyed(List<(int, int)> coords, {int gp = 0}) {
      var map = WorldMapState.empty;
      for (final (q, r) in coords) {
        final hex = hexAt(q, r);
        map = map.withSurveyXp(hex.index, surveyXpForLevel[hex.maxSurveyLevel]);
      }
      return GlobalState.test(
        aod,
        currencies: {Currency.gp: gp},
        cartography: CartographyState(maps: {melvor().id: map}),
      );
    }

    test('goes the cheapest way over surveyed hexes', () {
      final state = surveyed([(14, 10), (13, 11), (14, 11)]);
      final progress = state.worldMapProgress(melvor());
      final oldVillage = hexAt(13, 11);
      // (14, 11) is surveyed too, but going through it costs more.
      expect(state.travelPath(progress, oldVillage), [
        hexAt(14, 10),
        oldVillage,
      ]);
      expect(
        state
            .travelCost(progress, [hexAt(14, 10), oldVillage])
            .currencies
            .costs
            .single,
        const CurrencyStack(Currency.gp, 754 + 336),
      );
      expect(state.cannotTravelReason(progress, oldVillage), 'Need 1090 gp');
      expect(
        state.cannotTravelReason(progress, hexAt(15, 10)),
        'Survey it first',
      );
      expect(state.cannotTravelReason(progress, hexAt(15, 9)), 'You are here');
    });

    test('discovered ports fast-travel to each other for free', () {
      // WorldMap.getHexNeighboursAndCosts gives fast travel neighbors cost
      // 0, and Cartography.getTravelCosts skips those steps.
      final map = melvor();
      final nations = map.poiById(const MelvorId('melvorAoD:PortOfNations'))!;
      final friendly = map.poiById(const MelvorId('melvorAoD:FriendlyPort'))!;
      final from = map.hexAt(nations.coord)!;
      final to = map.hexAt(friendly.coord)!;
      final beyond = map
          .neighborsOf(to.coord)
          .firstWhere((hex) => map.poiAt(hex.coord) == null);
      GlobalState at({required Set<MelvorId> discovered}) {
        var mapState = WorldMapState(
          position: from.coord,
          discoveredPoints: discovered,
        );
        for (final hex in [from, to, beyond]) {
          mapState = mapState.withSurveyXp(
            hex.index,
            surveyXpForLevel[hex.maxSurveyLevel],
          );
        }
        return GlobalState.test(
          aod,
          cartography: CartographyState(maps: {map.id: mapState}),
        );
      }

      // Not discovered: the ports are far apart over unsurveyed hexes.
      final strangers = at(discovered: {nations.id});
      expect(strangers.travelPath(strangers.worldMapProgress(map), to), isNull);

      final state = at(discovered: {nations.id, friendly.id});
      final progress = state.worldMapProgress(map);
      expect(state.fastTravelFrom(progress, from), [to]);
      expect(state.travelPath(progress, to), [to]);
      expect(state.travelCost(progress, [to]).isEmpty, isTrue);
      expect(state.cannotTravelReason(progress, to), isNull);
      // Going past the far port pays only for the last step.
      expect(state.travelPath(progress, beyond), [to, beyond]);
      expect(
        state.travelCost(progress, [to, beyond]).currencies.costs.single,
        beyond.travelCost.currencies.costs.single,
      );
    });

    test('a discovered portal leads to the other map and back', () {
      // Cartography.goToWorldMapOnClick: the destination becomes the active
      // map, the player stands on the far end, which is discovered.
      final map = melvor();
      final portal = map.poiById(const MelvorId('melvorAoD:LemvorPortal'))!;
      final state = GlobalState.test(
        aod,
        cartography: CartographyState(
          maps: {
            map.id: WorldMapState(
              position: portal.coord,
              discoveredPoints: {portal.id},
            ),
          },
          surveyQueue: const [1, 2],
        ),
      );
      expect(state.cannotUsePortalReason(map, portal), isNull);
      expect(
        GlobalState.test(aod).cannotUsePortalReason(map, portal),
        'Travel there first',
      );

      final journey = state.usingPortal(map, portal);
      final lemvor = journey.state.activeWorldMap!;
      expect(lemvor.id, const MelvorId('melvorAoD:Lemvor'));
      expect(
        journey.state.worldMapProgress(lemvor).position,
        const HexCoord(1, 1),
      );
      expect(journey.state.cartography.surveyQueue, isEmpty);
      final back = journey.discovered!;
      expect(back.id, const MelvorId('melvorAoD:MelvorPortal'));
      expect(journey.state.isPoiDiscovered(lemvor, back), isTrue);

      final home = journey.state.usingPortal(lemvor, back).state;
      expect(home.activeWorldMap, map);
      expect(home.worldMapProgress(map).position, portal.coord);
    });

    test('arriving discovers what is there, with its rewards', () {
      final state = surveyed([(14, 10)], gp: 1000);
      final journey = state.travelTo(hexAt(14, 10), random: Random(0));
      final after = journey.state;
      expect(journey.discovered?.name, 'A New Start');
      expect(after.worldMapProgress(melvor()).position, const HexCoord(14, 10));
      // 754 to travel, 250 found.
      expect(after.currency(Currency.gp), 1000 - 754 + 250);
      expect(after.inventory.countById(const MelvorId('melvorD:Shrimp')), 50);
      final poi = melvor().poiAt(const HexCoord(14, 10))!;
      expect(after.isPoiDiscovered(melvor(), poi), isTrue);
      expect(
        after.cannotDiscoverReason(after.worldMapProgress(melvor()), poi),
        'Already discovered',
      );
    });

    test('discovering a dig site opens it, with an Excellent map', () {
      final oldVillage = aod.archaeology.byId(
        const MelvorId('melvorAoD:OldVillage'),
      )!;
      final state = surveyed([(14, 10), (13, 11)], gp: 2000);
      expect(state.isDigSiteDiscovered(oldVillage), isFalse);
      final after = state.travelTo(hexAt(13, 11), random: Random(0)).state;
      expect(after.isDigSiteDiscovered(oldVillage), isTrue);
      final map = after.archaeology.digSite(oldVillage.id.localId).selectedMap!;
      expect(map.tier, MapTier.excellent);
      expect(map.charges, 9000);
      expect(map.artefactValues.values, everyElement(69 - 36));
    });

    test('a hidden point of interest waits for its requirement', () {
      final market = melvor().poiById(
        const MelvorId('melvorAoD:AncientMarket'),
      )!;
      final hex = melvor().hexAt(market.coord)!;
      var state = GlobalState.test(
        aod,
        cartography: CartographyState(
          maps: {
            melvor().id: WorldMapState.empty.withSurveyXp(
              hex.index,
              surveyXpForLevel[hex.maxSurveyLevel],
            ),
          },
        ),
      );
      final progress = state.worldMapProgress(melvor());
      expect(
        state.cannotDiscoverReason(progress, market),
        'Something is still hidden here',
      );
      state = state.copyWith(
        inventory: state.inventory.adding(
          ItemStack(
            aod.items.byId(const MelvorId('melvorAoD:Torn_Map')),
            count: 1,
          ),
        ),
      );
      expect(state.cannotDiscoverReason(progress, market), isNull);
    });

    test('water may bring a travel event, drawn from those possible', () {
      final state = GlobalState.test(aod);
      final water = melvor().hexes.where((hex) => hex.isWater).take(3);
      expect(state.rollTravelEvent([hexAt(14, 10)], _ZeroRandom()), isNull);
      final event = state.rollTravelEvent(water.toList(), _ZeroRandom())!;
      // The first event that needs no items.
      expect(event.id, const MelvorId('melvorAoD:Event0'));
      expect(
        state.rollTravelEvent(water.toList(), _ZeroRandom(roll: 0.99)),
        isNull,
      );
    });

    test("the Captain's Logbook doubles the chance of an event", () {
      // Cartography.rollForTravelEvent: BASE_TRAVEL_EVENT_CHANCE times
      // 1 + travelEventChance%.
      final water = [melvor().hexes.firstWhere((hex) => hex.isWater)];
      final plain = GlobalState.test(aod);
      expect(plain.rollTravelEvent(water, _ZeroRandom(roll: 0.03)), isNull);
      final logbook = GlobalState.test(
        aod,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: {
            EquipmentSlot.shield: aod.items.byId(
              const MelvorId('melvorAoD:Captains_Logbook'),
            ),
          },
        ),
      );
      expect(
        logbook.rollTravelEvent(water, _ZeroRandom(roll: 0.03)),
        isNotNull,
      );
    });
  });

  group('journey bonuses', () {
    WorldMap melvor() => aod.cartography.worldMaps.first;
    MapHex hexAt(int q, int r) => melvor().hexAt(HexCoord(q, r))!;
    num cookingInterval(GlobalState state) => state.modifierTable.sum(
      'flatSkillInterval',
      ModifierQuery(skillId: Skill.cooking.id),
    );

    GlobalState standingAt(HexCoord coord, {Set<MelvorId> pets = const {}}) =>
        GlobalState.test(
          aod,
          unlockedPets: pets,
          cartography: CartographyState(
            maps: {melvor().id: WorldMapState(position: coord)},
          ),
        );

    test('a point of interest gives its modifiers while the player stays, '
        'twice with Carthulu', () {
      // Cartography.addProvidedStats: the player's POI's activeStats, with
      // twice over for the Carthulu pet.
      const ruins = HexCoord(29, -2); // Ragnar Dungeon Ruins.
      expect(melvor().poiAt(ruins)!.name, 'Ragnar Dungeon Ruins');
      expect(cookingInterval(GlobalState.test(aod)), 0);
      expect(cookingInterval(standingAt(ruins)), -100);
      expect(cookingInterval(standingAt(ruins, pets: {carthuluPetId})), -200);
      expect(cookingInterval(standingAt(const HexCoord(14, 10))), 0);
    });

    test("Molten Peak's chance to Burn applies while the player stays, "
        'doubled with Carthulu', () {
      // Molten Peak's activeStats.combatEffects: a 5% Burn after each
      // attack. Cartography.addProvidedStats adds them with Carthulu's
      // multiplier, which EffectApplicator.clone puts on the chance.
      const moltenPeak = HexCoord(12, 5);
      final poi = melvor().poiAt(moltenPeak)!;
      expect(poi.id, const MelvorId('melvorAoD:MoltenPeak'));
      final burn = poi.activeCombatEffects.single;
      expect(
        burn.selection,
        isA<SingleEffect>().having(
          (s) => s.effectId,
          'effectId',
          const MelvorId('melvorD:Burn'),
        ),
      );
      expect(burn.appliesWhen, ApplicatorTrigger.postAttack);

      List<num> burnChances(GlobalState state) => [
        for (final merged in state.modifierTable.applicators)
          if (merged.applicator.selection case SingleEffect(
            :final effectId,
          ) when effectId == const MelvorId('melvorD:Burn'))
            for (final chance in merged.chances) chance.chance,
      ];
      expect(burnChances(GlobalState.test(aod)), isEmpty);
      expect(burnChances(standingAt(moltenPeak)), [5]);
      expect(burnChances(standingAt(moltenPeak, pets: {carthuluPetId})), [10]);
    });

    test('discovery modifiers last ten moves', () {
      // Cartography.discoverPOI sets movesLeft = moves; movePlayer counts
      // each move down before discovering what is on arrival.
      final willowshire = melvor().poiById(
        const MelvorId('melvorAoD:Willowshire'),
      )!;
      expect(willowshire.discoveryModifierMoves, 10);
      var state = GlobalState.test(aod).discoveringPoi(melvor(), willowshire);
      expect(state.cartography.bonuses.discoveryMovesLeft, {
        willowshire.id: 10,
      });
      expect(state.travelCostMultiplier, closeTo(0.95, 1e-9));

      var bonuses = state.cartography.bonuses;
      for (var move = 0; move < 9; move++) {
        bonuses = bonuses.afterJourney(null);
      }
      expect(bonuses.discoveryMovesLeft, {willowshire.id: 1});
      expect(bonuses.afterJourney(null).discoveryMovesLeft, isEmpty);

      // A journey counts one move.
      final start = hexAt(14, 10);
      state = state.copyWith(
        currencies: {Currency.gp: 1000},
        cartography: state.cartography.withMap(
          melvor().id,
          state.cartography
              .map(melvor().id)
              .withSurveyXp(
                start.index,
                surveyXpForLevel[start.maxSurveyLevel],
              ),
        ),
      );
      final after = state.travelTo(start, random: Random(0)).state;
      expect(after.cartography.bonuses.discoveryMovesLeft, {willowshire.id: 9});
    });

    test("a travel event's bonuses last until the next journey", () {
      final clearDay = aod.cartography.travelEventById(
        const MelvorId('melvorAoD:Event22'),
      )!;
      expect(clearDay.tempModifiers.modifiers, hasLength(2));
      final state = GlobalState.test(
        aod,
        cartography: CartographyState(
          bonuses: CartographyBonuses(travelEventId: clearDay.id),
        ),
      );
      expect(state.sightRange, 3);
      expect(state.surveyRange, 2);
      expect(
        state.cartography.bonuses.afterJourney(null).travelEventId,
        isNull,
      );
    });

    test('bonuses save and load back', () {
      final state = CartographyState(
        bonuses: CartographyBonuses(
          travelEventId: const MelvorId('melvorAoD:Event22'),
          discoveryMovesLeft: {const MelvorId('melvorAoD:Willowshire'): 4},
          masteryBonusesEarned: {melvorWorldMapId: 2},
        ),
      );
      final json = state.toJson();
      expect(json, {
        'travelEventId': 'melvorAoD:Event22',
        'discoveryMovesLeft': {'melvorAoD:Willowshire': 4},
        'masteryBonusesEarned': {'melvorAoD:Melvor': 2},
      });
      expect(CartographyState.fromJson(json), state);
    });
  });

  group('hex mastery', () {
    WorldMap melvor() => aod.cartography.worldMaps.first;
    final survey = SurveyAction();

    test('bonuses come due as mastered hexes reach their counts', () {
      // Cartography.onHexMastery: in order, from the first not yet earned.
      List<int> due({required int earned, required int mastered}) => [
        for (final bonus in masteryBonusesDue(
          melvor(),
          earned: earned,
          mastered: mastered,
        ))
          bonus.masteredHexes,
      ];
      expect(due(earned: 0, mastered: 99), isEmpty);
      expect(due(earned: 0, mastered: 100), [100]);
      expect(due(earned: 1, mastered: 300), [200, 300]);
      expect(due(earned: 6, mastered: 944), isEmpty);
    });

    /// A player standing on [target], one survey XP short of its top level,
    /// with its neighbors and [others] fully surveyed and [target] queued.
    GlobalState oneShort(MapHex target, Iterable<MapHex> others) {
      final map = melvor();
      var mapState = WorldMapState(position: target.coord);
      for (final hex in [...map.neighborsOf(target.coord), ...others]) {
        mapState = mapState.withSurveyXp(
          hex.index,
          surveyXpForLevel[hex.maxSurveyLevel],
        );
      }
      mapState = mapState.withSurveyXp(
        target.index,
        surveyXpForLevel[target.maxSurveyLevel] - 1,
      );
      return GlobalState.test(
        aod,
        skillStates: {
          Skill.cartography: SkillState(
            xp: startXpForLevel(99),
            masteryPoolXp: 0,
          ),
        },
        cartography: CartographyState(
          maps: {map.id: mapState},
          surveyQueue: [target.index],
        ),
      );
    }

    GlobalState surveyOnce(GlobalState state) {
      final random = Random(0);
      final builder = StateUpdateBuilder(
        state.startAction(survey, random: random),
      );
      completeSurvey(builder, survey, random);
      return builder.state;
    }

    test('the hundredth mastered hex earns bank slots and more XP', () {
      final fiveFive = melvor().hexes
          .where((hex) => hex.maxSurveyLevel == 5 && hex.maxMasteryLevel == 5)
          .toList();
      final target = fiveFive.firstWhere((hex) => hex.requirements.isEmpty);
      final others = fiveFive.where((hex) => hex != target).take(99);
      final before = oneShort(target, others);
      expect(before.worldMapProgress(melvor()).masteredCount, 99);
      expect(before.modifierTable.sum('skillXP', const ModifierQuery()), 0);

      final after = surveyOnce(before);
      expect(after.worldMapProgress(melvor()).masteredCount, 100);
      expect(after.cartography.bonuses.masteryBonusesEarnedOn(melvor().id), 1);
      expect(
        after.inventory.countById(const MelvorId('melvorF:Bank_Slot_Token')),
        5,
      );
      expect(after.modifierTable.sum('skillXP', const ModifierQuery()), 5);
    });

    test("fully surveying Melvor's map finds the Hex pet", () {
      final map = melvor();
      final target = map.hexes.firstWhere(
        (hex) =>
            hex.requirements.isEmpty &&
            hex.maxSurveyLevel == 2 &&
            hex.coord != map.startingLocation,
      );
      final before = oneShort(target, map.hexes.where((hex) => hex != target));
      expect(before.worldMapProgress(map).isMapSurveyed, isFalse);
      final after = surveyOnce(before);
      expect(after.worldMapProgress(map).isMapSurveyed, isTrue);
      expect(after.unlockedPets, contains(hexPetId));
    });
  });
}

/// A [Random] that always rolls the same: [roll] from nextDouble and the
/// lowest value from nextInt.
class _ZeroRandom implements Random {
  _ZeroRandom({this.roll = 0});

  final double roll;

  @override
  double nextDouble() => roll;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}
