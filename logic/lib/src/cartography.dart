import 'dart:math';

import 'package:collection/collection.dart';
import 'package:logic/src/archaeology_state.dart';
import 'package:logic/src/cartography_state.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/item_costs.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/exploration.dart';
import 'package:logic/src/item_currency_payments.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/modifier_provider.dart';
import 'package:meta/meta.dart';

/// How far the player sees before modifiers (`WorldMap.baseSightRange`).
const baseSightRange = 2;

/// How far the player can survey before modifiers
/// (`WorldMap.baseSurveyRange`).
const baseSurveyRange = 1;

/// Survey XP one survey action gives a hex (`Cartography.BASE_SURVEY_XP`).
const baseHexSurveyXp = 1;

/// A world map seen through the player's progress on it: each hex's survey
/// level, and whether the whole map is surveyed (which lets hexes go on to
/// mastery).
///
/// Build one per question, not per hex: it counts the surveyed hexes once.
@immutable
class WorldMapProgress {
  WorldMapProgress(this.map, this.state);

  final WorldMap map;
  final WorldMapState state;

  /// Where the player stands.
  HexCoord get position => state.position ?? map.startingLocation;

  /// How many hexes are fully surveyed.
  late final int fullySurveyedCount = map.hexes.where(isFullySurveyed).length;

  /// Whether every hex is fully surveyed, which opens hex mastery.
  late final bool isMapSurveyed = fullySurveyedCount == map.hexes.length;

  /// How many hexes are mastered.
  int get masteredCount => map.hexes.where(isMastered).length;

  /// The hex's survey XP. The starting hex begins fully surveyed
  /// (`WorldMap` construction sets its survey level).
  int xp(MapHex hex) {
    final stored = state.surveyXp[hex.index] ?? 0;
    if (hex.coord != map.startingLocation) return stored;
    return max(stored, surveyXpForLevel[hex.maxSurveyLevel]);
  }

  /// The highest survey level [hex] can reach now (`Hex.maxLevel`).
  int maxLevel(MapHex hex) => isMapSurveyed
      ? max(hex.maxSurveyLevel, hex.maxMasteryLevel)
      : hex.maxSurveyLevel;

  /// The hex's survey level, capped at [maxLevel].
  int level(MapHex hex) => _level(hex, xp(hex));

  int _level(MapHex hex, int xp) {
    final level = surveyLevelForXp(xp);
    // Only the cap past maxSurveyLevel depends on the whole map, so skip
    // counting it for the common case.
    if (level <= hex.maxSurveyLevel) return level;
    return min(level, maxLevel(hex));
  }

  bool isFullySurveyed(MapHex hex) =>
      surveyLevelForXp(xp(hex)) >= hex.maxSurveyLevel;

  bool isMastered(MapHex hex) => level(hex) >= hex.maxMasteryLevel;

  /// Whether surveying [hex] can raise it no further (`Hex.isMaxLevel`).
  bool isMaxLevel(MapHex hex) => level(hex) >= maxLevel(hex);

  /// Whether a neighbor of [hex] is fully surveyed, which surveying it
  /// needs (`Hex.hasSurveyedNeighbor`).
  bool hasSurveyedNeighbor(MapHex hex) =>
      map.neighborsOf(hex.coord).any(isFullySurveyed);

  /// [hex]'s state after one survey action adding [amount] survey XP:
  /// capped at the XP of its highest reachable level (`Hex.addSurveyXP`).
  WorldMapState surveyed(MapHex hex, int amount) {
    final cap = surveyXpForLevel[maxLevel(hex)];
    return state.withSurveyXp(hex.index, min(xp(hex) + amount, cap));
  }
}

/// The pet that doubles the modifiers of the point of interest the player
/// stands on (`PetIDs.Carthulu`).
const carthuluPetId = MelvorId('melvorAoD:MapMasteryPet');

/// The pet for fully surveying Melvor's world map (`PetIDs.Hex`,
/// `Cartography.checkForHexPetUnlock`).
const hexPetId = MelvorId('melvorAoD:Hex');

/// The world map whose full survey gives [hexPetId]
/// (`CartographyWorldMapIDs.Melvor`).
const melvorWorldMapId = MelvorId('melvorAoD:Melvor');

/// The combat effects the point of interest the player stands on applies
/// (Molten Peak's chance to Burn). Carthulu's doubling scales each one's
/// chance, as `Cartography.addProvidedStats` adds the point's activeStats
/// with its multiplier (`EffectApplicator.clone`).
List<EffectApplicator> standingOnCombatEffects(
  PointOfInterest? standingOn, {
  required bool doubled,
}) => [
  for (final applicator
      in standingOn?.activeCombatEffects ?? const <EffectApplicator>[])
    if (doubled) applicator.scaled(2) else applicator,
];

/// The modifiers Cartography gives the player
/// (`Cartography.addProvidedStats`): the point of interest they stand on
/// ([standingOn]; twice over with [doubleStandingOn], Carthulu's effect),
/// discovery modifiers with moves left, the last travel event's bonuses,
/// and each map's earned mastery bonuses.
Iterable<ModifierData> cartographyModifiers(
  CartographyRegistry registry,
  CartographyBonuses bonuses, {
  required PointOfInterest? standingOn,
  required bool doubleStandingOn,
}) sync* {
  if (standingOn != null) {
    for (final modifier in standingOn.activeModifiers.modifiers) {
      yield modifier.times(doubleStandingOn ? 2 : 1);
    }
  }
  for (final poiId in bonuses.discoveryMovesLeft.keys) {
    yield* registry.poiById(poiId)?.discoveryModifiers.modifiers ?? const [];
  }
  if (bonuses.travelEventId case final id?) {
    yield* registry.travelEventById(id)?.tempModifiers.modifiers ?? const [];
  }
  for (final MapEntry(key: mapId, value: earned)
      in bonuses.masteryBonusesEarned.entries) {
    final map = registry.worldMapById(mapId);
    if (map == null) continue;
    for (final bonus in map.masteryBonuses.take(earned)) {
      yield* bonus.modifiers.modifiers;
    }
  }
}

/// The mastery bonuses of [map] newly earned with [mastered] hexes, when
/// [earned] were earned before (`Cartography.onHexMastery`).
Iterable<WorldMapMasteryBonus> masteryBonusesDue(
  WorldMap map, {
  required int earned,
  required int mastered,
}) => map.masteryBonuses
    .skip(earned)
    .takeWhile((bonus) => bonus.masteredHexes <= mastered);

/// Cartography's world map: surveying hexes.
extension CartographyActions on GlobalState {
  /// The world map the player is on, or null without Cartography's maps.
  WorldMap? get activeWorldMap {
    final cartographyData = registries.cartography;
    if (cartographyData.worldMaps.isEmpty) return null;
    final id = cartography.activeMapId;
    return (id == null ? null : cartographyData.worldMapById(id)) ??
        cartographyData.worldMaps.first;
  }

  /// The point of interest the player stands on, whose modifiers apply
  /// while they stay (`PointOfInterest.activeStats`).
  PointOfInterest? get standingOnPoi {
    final map = activeWorldMap;
    if (map == null) return null;
    return map.poiAt(cartography.map(map.id).position ?? map.startingLocation);
  }

  /// The player's progress on [map].
  WorldMapProgress worldMapProgress(WorldMap map) =>
      WorldMapProgress(map, cartography.map(map.id));

  ModifierProvider get _surveyModifiers =>
      skillModifiers(registries.cartography.survey!);

  /// How far the player sees on the map (`WorldMap.sightRange`).
  int get sightRange =>
      max(1, baseSightRange + _surveyModifiers.cartographySightRange);

  /// How far from the player hexes can be surveyed
  /// (`WorldMap.surveyRange`).
  int get surveyRange =>
      (baseSurveyRange + _surveyModifiers.cartographySurveyRange).clamp(
        1,
        sightRange,
      );

  /// Why [hex] can't be surveyed now, or null when it can. Auto-survey has
  /// no [limitRange]: it reaches any hex next to a surveyed one.
  String? cannotSurveyReason(
    WorldMapProgress progress,
    MapHex hex, {
    bool limitRange = true,
  }) {
    if (progress.isMaxLevel(hex)) {
      return progress.isMapSurveyed ? 'Mastered' : 'Fully surveyed';
    }
    for (final requirement in hex.requirements) {
      if (!requirement.isMet(this)) return 'Requirements not met';
    }
    if (limitRange && hex.coord.distanceTo(progress.position) > surveyRange) {
      return 'Out of survey range';
    }
    if (!progress.hasSurveyedNeighbor(hex)) {
      return 'Survey a neighboring hex first';
    }
    return null;
  }

  /// The hex the next survey action surveys, or null when there is none.
  ///
  /// The first queued hex that can still improve is the target: surveyed
  /// itself when it can be, otherwise the surveyable hex nearest it, so a
  /// far hex is surveyed toward. With nothing queued, or nothing in range,
  /// the surveyable hex nearest the player however far away it is, so
  /// surveying spreads outward until the map is done
  /// (`Cartography.getNextAutoSurveyHex`).
  ///
  /// Exploring overrides both with the next hex on the way.
  MapHex? nextSurveyHex(WorldMapProgress progress) {
    final exploring = explorationTarget(progress);
    if (exploring != null) return exploring;
    final map = progress.map;
    final target = cartography.surveyQueue
        .map((index) => map.hexes[index])
        .where((hex) => !progress.isMaxLevel(hex))
        .firstOrNull;
    if (target == null) return _nextAutoSurveyHex(progress);
    final candidates = [
      for (final hex in hexesWithin(progress.position, surveyRange, map))
        if (cannotSurveyReason(progress, hex) == null) hex,
    ];
    if (candidates.isEmpty) return _nextAutoSurveyHex(progress);
    return candidates.reduce(
      (best, hex) =>
          hex.coord.distanceTo(target.coord) <
              best.coord.distanceTo(target.coord)
          ? hex
          : best,
    );
  }

  /// The surveyable hex nearest the player at any distance, or null when
  /// the player can survey nothing more.
  MapHex? _nextAutoSurveyHex(WorldMapProgress progress) {
    return _hexesByDistance(progress.map, progress.position).firstWhereOrNull(
      (hex) =>
          !progress.isMaxLevel(hex) &&
          cannotSurveyReason(progress, hex, limitRange: false) == null,
    );
  }

  /// The survey queue with [hex] added, or removed when it was queued.
  /// Choosing hexes by hand ends any exploration.
  CartographyState togglingSurveyQueue(MapHex hex) {
    final queue = cartography.surveyQueue;
    return cartography
        .withExploration(null)
        .withSurveyQueue(
          queue.contains(hex.index)
              ? [
                  for (final index in queue)
                    if (index != hex.index) index,
                ]
              : [...queue, hex.index],
        );
  }

  /// Why the survey action can't start, or null when it can.
  String? cannotStartSurveyReason() {
    final map = activeWorldMap;
    if (map == null) return 'No world map';
    if (nextSurveyHex(worldMapProgress(map)) == null) {
      return 'Nothing left to survey at your level';
    }
    return null;
  }
}

/// The hexes of [map] within [range] of [center], nearest first, each ring
/// in a fixed order (`HexCoords.getNextInSpiral`).
Iterable<MapHex> hexesWithin(HexCoord center, int range, WorldMap map) sync* {
  if (map.hexAt(center) case final hex?) yield hex;
  for (var radius = 1; radius <= range; radius++) {
    // Start at the ring's corner in direction 4 and walk each side.
    var coord = HexCoord(
      center.q + HexCoord.directions[4].q * radius,
      center.r + HexCoord.directions[4].r * radius,
    );
    for (final direction in HexCoord.directions) {
      for (var step = 0; step < radius; step++) {
        if (map.hexAt(coord) case final hex?) yield hex;
        coord = coord + direction;
      }
    }
  }
}

/// Every hex of [map] from [center] outward, kept for the last center asked
/// about: auto-survey asks after each action, and the player rarely moves.
List<MapHex> _hexesByDistance(WorldMap map, HexCoord center) {
  final kept = _lastHexesByDistance[map];
  if (kept != null && kept.center == center) return kept.hexes;
  final farthest = map.hexes.map((hex) => hex.coord.distanceTo(center)).max;
  final hexes = hexesWithin(center, farthest, map).toList();
  _lastHexesByDistance[map] = (center: center, hexes: hexes);
  return hexes;
}

final _lastHexesByDistance = Expando<({HexCoord center, List<MapHex> hexes})>();

/// The Cartography XP for a survey action that left [hex] at its new
/// level: more once it is fully surveyed
/// (`Cartography.getSkillXPForHexSurveyAction`), fractional like Melvor's.
double surveySkillXp(MapHex hex, {required bool fullySurveyed}) =>
    hex.cartographyLevel * 2.6 * (fullySurveyed ? 2.1 : 1);

/// The chance of a travel event for each water hex a journey crosses
/// (`Cartography.BASE_TRAVEL_EVENT_CHANCE`).
const double travelEventChancePerWaterHex = 1 / 50;

/// The tier of the free map discovering a dig site gives
/// (`DigSiteMap.tiers[2]`).
const MapTier discoveredDigSiteMapTier = MapTier.excellent;

/// What a journey did: the state after it, the travel event that happened
/// on the way, and the point of interest found on arrival, if any.
typedef Journey = ({
  GlobalState state,
  TravelEvent? event,
  PointOfInterest? discovered,
});

/// Cartography's world map: traveling and discovering points of interest.
extension CartographyTravel on GlobalState {
  /// What each hex's travel cost is multiplied by
  /// (`Cartography.travelCostMultiplier`).
  double get travelCostMultiplier =>
      max(1 + _surveyModifiers.cartographyTravelCost / 100, 0);

  /// The cheapest way from the player to [goal] over fully surveyed hexes,
  /// excluding where the player stands; null when there is none
  /// (`WorldMap.computePath`). Fast travel between discovered points of one
  /// group, such as ports, is a free step.
  List<MapHex>? travelPath(WorldMapProgress progress, MapHex goal) {
    final map = progress.map;
    final start = map.hexAt(progress.position);
    if (start == null || goal == start || !progress.isFullySurveyed(goal)) {
      return null;
    }
    final cost = <MapHex, int>{start: 0};
    final from = <MapHex, MapHex>{};
    final open = PriorityQueue<(int, MapHex)>((a, b) => a.$1.compareTo(b.$1))
      ..add((0, start));
    while (open.isNotEmpty) {
      final (soFar, hex) = open.removeFirst();
      if (hex == goal) break;
      if (soFar > cost[hex]!) continue;
      for (final (next, step) in _stepsFrom(progress, hex)) {
        final total = soFar + step;
        if (total < (cost[next] ?? total + 1)) {
          cost[next] = total;
          from[next] = hex;
          open.add((total, next));
        }
      }
    }
    if (!from.containsKey(goal)) return null;
    final path = [goal];
    for (var hex = from[goal]!; hex != start; hex = from[hex]!) {
      path.add(hex);
    }
    return path.reversed.toList();
  }

  /// Where one step from [hex] leads and what it weighs
  /// (`WorldMap.getHexNeighboursAndCosts`): fast travel first, free, then
  /// each fully surveyed neighbor not reached that way.
  Iterable<(MapHex, int)> _stepsFrom(
    WorldMapProgress progress,
    MapHex hex,
  ) sync* {
    final fast = fastTravelFrom(progress, hex).toSet();
    for (final next in fast) {
      yield (next, 0);
    }
    for (final next in progress.map.neighborsOf(hex.coord)) {
      if (fast.contains(next) || !progress.isFullySurveyed(next)) continue;
      yield (next, _stepCost(next));
    }
  }

  /// The hexes [hex] fast-travels to for free: the other discovered points
  /// of interest in its point's group, when its point is discovered
  /// (`Hex.canFastTravelTo`). A point with an unlock cost stays closed: no
  /// data has one, so nothing unlocks it.
  Iterable<MapHex> fastTravelFrom(WorldMapProgress progress, MapHex hex) {
    final map = progress.map;
    final discovered = progress.state.discoveredPoints;
    bool open(PointOfInterest poi) =>
        poi.fastTravelUnlockCost == null && discovered.contains(poi.id);
    final poi = map.poiAt(hex.coord);
    final group = poi?.fastTravelGroupId;
    if (poi == null || group == null || !open(poi)) return const [];
    return [
      for (final other in map.fastTravelGroup(group))
        if (other != poi && open(other)) ?map.hexAt(other.coord),
    ];
  }

  /// What stepping onto [hex] weighs when finding the cheapest path.
  int _stepCost(MapHex hex) => travelAmount(hex.travelCost);

  /// What traveling [path] from where the player stands costs
  /// (`Cartography.getTravelCosts`): each hex entered, except by fast
  /// travel. [multiplier] is [travelCostMultiplier] unless given.
  ItemCurrencyCosts travelCost(
    WorldMapProgress progress,
    List<MapHex> path, {
    double? multiplier,
  }) {
    final scale = multiplier ?? travelCostMultiplier;
    final items = <MelvorId, int>{};
    final currencies = <Currency, int>{};
    var previous = progress.map.hexAt(progress.position);
    for (final hex in path) {
      final fast =
          previous != null && fastTravelFrom(progress, previous).contains(hex);
      previous = hex;
      if (fast) continue;
      final scaled = hex.travelCost.scaled(scale);
      for (final MapEntry(:key, :value) in scaled.items.entries) {
        items[key] = (items[key] ?? 0) + value;
      }
      for (final cost in scaled.currencies.costs) {
        currencies[cost.currency] =
            (currencies[cost.currency] ?? 0) + cost.amount;
      }
    }
    return ItemCurrencyCosts(
      items: items,
      currencies: CurrencyCosts([
        for (final MapEntry(:key, :value) in currencies.entries)
          CurrencyStack(key, value),
      ]),
    );
  }

  /// Why the player can't travel to [goal], or null when they can.
  String? cannotTravelReason(WorldMapProgress progress, MapHex goal) {
    if (goal.coord == progress.position) return 'You are here';
    if (!progress.isFullySurveyed(goal)) return 'Survey it first';
    final path = travelPath(progress, goal);
    if (path == null) return 'No surveyed way there';
    return cannotAffordReason(travelCost(progress, path));
  }

  /// Whether [poi] on [map] is discovered.
  bool isPoiDiscovered(WorldMap map, PointOfInterest poi) =>
      cartography.map(map.id).discoveredPoints.contains(poi.id);

  /// Whether the map marks [poi] (`CartographyMapDisplay.updatePOIMarker`).
  /// Every point is marked from the start, so the player has somewhere to
  /// head for, except a hidden one: that needs its clue found, and some
  /// are never marked.
  bool isPoiMarked(WorldMap map, PointOfInterest poi) {
    final hidden = poi.hidden;
    return hidden == null ||
        isPoiDiscovered(map, poi) ||
        (hidden.showMarker && hidden.requirements.every((r) => r.isMet(this)));
  }

  /// Why the player, standing on [poi], can't discover it, or null when
  /// they can: its hex must be fully surveyed, and a hidden point's
  /// requirements met and gear worn (`Cartography.isHiddenPOIMet`).
  String? cannotDiscoverReason(WorldMapProgress progress, PointOfInterest poi) {
    if (isPoiDiscovered(progress.map, poi)) return 'Already discovered';
    final hex = progress.map.hexAt(poi.coord);
    if (hex == null || !progress.isFullySurveyed(hex)) {
      return 'Survey it first';
    }
    if (poi.hidden case final hidden?) {
      for (final requirement in hidden.requirements) {
        if (!requirement.isMet(this)) return 'Something is still hidden here';
      }
      for (final itemId in hidden.itemsWorn) {
        if (!equipment.hasItemEquipped(itemId)) {
          return 'Wear ${registries.items.byId(itemId).name}';
        }
      }
    }
    return null;
  }

  /// This state with [poi] on [map] discovered (`Cartography.discoverPOI`):
  /// its rewards given, its discovery modifiers started, and a dig site's
  /// first map, free.
  GlobalState discoveringPoi(WorldMap map, PointOfInterest poi) {
    var state = copyWith(
      cartography: cartography
          .withMap(map.id, cartography.map(map.id).discovering(poi.id))
          .withBonuses(
            cartography.bonuses.discovering(poi.id, poi.discoveryModifierMoves),
          ),
    ).receiving(poi.discoveryRewards);
    if (poi.digSiteId case final siteId?) {
      final site = state.archaeology.digSite(siteId);
      state = state.copyWith(
        archaeology: state.archaeology.withDigSite(
          siteId,
          site.withMap(DigSiteMap.average(discoveredDigSiteMapTier)),
        ),
      );
    }
    return state;
  }

  /// Travels to [goal], paying the way, maybe meeting a travel event on
  /// water, and discovering what is there when it can be
  /// (`Cartography.movePlayer`). Going somewhere by hand ends any
  /// exploration.
  Journey travelTo(MapHex goal, {required Random random}) {
    final map = activeWorldMap!;
    final progress = worldMapProgress(map);
    final reason = cannotTravelReason(progress, goal);
    if (reason != null) throw StateError(reason);
    final path = travelPath(progress, goal)!;
    var state = paying(travelCost(progress, path));
    final event = state.rollTravelEvent(path, random);
    if (event != null) {
      state = state._withTravelEvent(event);
    }
    // The last event's bonuses give way to this one's, and discovery
    // modifiers count the move before anything is discovered on arrival.
    final cartography = state.cartography;
    state = state.copyWith(
      cartography: cartography
          .withMap(map.id, cartography.map(map.id).movedTo(goal.coord))
          .withBonuses(cartography.bonuses.afterJourney(event?.id))
          .withExploration(null),
    );
    final poi = map.poiAt(goal.coord);
    final arrived = state.worldMapProgress(map);
    if (poi != null && state.cannotDiscoverReason(arrived, poi) == null) {
      return (
        state: state.discoveringPoi(map, poi),
        event: event,
        discovered: poi,
      );
    }
    return (state: state, event: event, discovered: null);
  }

  /// Why the player can't step through [portal] on [map], or null when
  /// they can: it must be discovered and stood on.
  String? cannotUsePortalReason(WorldMap map, PointOfInterest portal) {
    if (portal.type != PoiType.portal) return 'Not a portal';
    final progress = worldMapProgress(map);
    if (portal.coord != progress.position) return 'Travel there first';
    if (!isPoiDiscovered(map, portal)) return 'Discover it first';
    if (portal.destinationMapId == null ||
        registries.cartography.worldMapById(portal.destinationMapId!) == null) {
      return 'It leads nowhere';
    }
    return null;
  }

  /// Steps through [portal] on [map] to the other end, which becomes the
  /// active map, discovering the far end when it can be
  /// (`Cartography.goToWorldMapOnClick`). The survey queue belongs to the
  /// map left behind, so it empties.
  Journey usingPortal(WorldMap map, PointOfInterest portal) {
    final reason = cannotUsePortalReason(map, portal);
    if (reason != null) throw StateError(reason);
    final destination = registries.cartography.worldMapById(
      portal.destinationMapId!,
    )!;
    final coord = portal.destinationCoord ?? destination.startingLocation;
    final state = copyWith(
      cartography: cartography
          .withActiveMap(destination.id)
          .withMap(
            destination.id,
            cartography.map(destination.id).movedTo(coord),
          ),
    );
    final far = destination.poiAt(coord);
    final arrived = state.worldMapProgress(destination);
    if (far != null && state.cannotDiscoverReason(arrived, far) == null) {
      return (
        state: state.discoveringPoi(destination, far),
        event: null,
        discovered: far,
      );
    }
    return (state: state, event: null, discovered: null);
  }

  /// The travel event a journey over [path] meets, if any
  /// (`Cartography.rollForTravelEvent`): each water hex gives a chance, and
  /// the event is drawn by weight from those whose items the player holds.
  TravelEvent? rollTravelEvent(List<MapHex> path, Random random) {
    final water = path.where((hex) => hex.isWater).length;
    if (water == 0) return null;
    final perHex =
        travelEventChancePerWaterHex *
        (1 + _surveyModifiers.travelEventChance / 100);
    final chance = 1 - pow(1 - perHex, water);
    if (random.nextDouble() >= chance) return null;
    final events = [
      for (final event in registries.cartography.travelEvents)
        if (cannotAffordReason(ItemCurrencyCosts(items: event.itemsRequired)) ==
            null)
          event,
    ];
    final total = events.fold(0, (sum, event) => sum + event.weight);
    if (total == 0) return null;
    var roll = random.nextInt(total);
    for (final event in events) {
      roll -= event.weight;
      if (roll < 0) return event;
    }
    return null;
  }

  /// This state having met [event]: its items spent and rewards given
  /// (`Cartography.processTravelEvent`). Its bonuses last until the next
  /// journey ([CartographyBonuses.travelEventId]).
  GlobalState _withTravelEvent(TravelEvent event) => paying(
    ItemCurrencyCosts(items: event.itemsRequired),
  ).receiving(event.rewards);
}
