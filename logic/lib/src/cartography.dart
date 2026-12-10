import 'dart:math';

import 'package:logic/src/cartography_state.dart';
import 'package:logic/src/data/world_map.dart';
import 'package:logic/src/state.dart';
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

  /// The player's progress on [map].
  WorldMapProgress worldMapProgress(WorldMap map) =>
      WorldMapProgress(map, cartography.map(map.id));

  ModifierProvider get _surveyModifiers => createActionModifierProvider(
    registries.cartography.survey!,
    conditionContext: ConditionContext.empty,
    consumesOnType: null,
  );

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

  /// Why [hex] can't be surveyed now, or null when it can.
  String? cannotSurveyReason(WorldMapProgress progress, MapHex hex) {
    if (progress.isMaxLevel(hex)) {
      return progress.isMapSurveyed ? 'Mastered' : 'Fully surveyed';
    }
    for (final requirement in hex.requirements) {
      if (!requirement.isMet(this)) return 'Requirements not met';
    }
    if (hex.coord.distanceTo(progress.position) > surveyRange) {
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
  /// far hex is surveyed toward. With nothing queued, the surveyable hex
  /// nearest the player.
  MapHex? nextSurveyHex(WorldMapProgress progress) {
    final map = progress.map;
    final target = cartography.surveyQueue
        .map((index) => map.hexes[index])
        .where((hex) => !progress.isMaxLevel(hex))
        .firstOrNull;
    final candidates = [
      for (final hex in hexesWithin(progress.position, surveyRange, map))
        if (cannotSurveyReason(progress, hex) == null) hex,
    ];
    if (candidates.isEmpty) return null;
    if (target == null) return candidates.first;
    return candidates.reduce(
      (best, hex) =>
          hex.coord.distanceTo(target.coord) <
              best.coord.distanceTo(target.coord)
          ? hex
          : best,
    );
  }

  /// The survey queue with [hex] added, or removed when it was queued.
  CartographyState togglingSurveyQueue(MapHex hex) {
    final queue = cartography.surveyQueue;
    return cartography.withSurveyQueue(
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
      return 'Nothing in range to survey; travel somewhere new';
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

/// The Cartography XP for a survey action that left [hex] at its new
/// level: more once it is fully surveyed
/// (`Cartography.getSkillXPForHexSurveyAction`).
int surveySkillXp(MapHex hex, {required bool fullySurveyed}) =>
    (hex.cartographyLevel * 2.6 * (fullySurveyed ? 2.1 : 1)).round();
