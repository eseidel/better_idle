import 'dart:math';

import 'package:collection/collection.dart';
import 'package:logic/src/cartography.dart';
import 'package:logic/src/cartography_state.dart';
import 'package:logic/src/data/item_costs.dart';
import 'package:logic/src/data/world_map.dart';
import 'package:logic/src/item_currency_payments.dart';
import 'package:logic/src/state.dart';
import 'package:meta/meta.dart';

/// The way to a far hex: what is left to survey and what traveling costs.
@immutable
class ExplorationRoute {
  const ExplorationRoute({
    required this.path,
    required this.surveysLeft,
    required this.cost,
  });

  /// The hexes to enter in order, ending at the goal.
  final List<MapHex> path;

  /// How many survey actions the unsurveyed hexes on [path] still need.
  final int surveysLeft;

  /// What traveling all of [path] costs at most: at full price, or more if
  /// something raises the price now. Discounts can run out on the way, so
  /// they aren't counted on.
  final ItemCurrencyCosts cost;
}

/// What moving an exploration along did.
typedef ExplorationProgress = ({
  GlobalState state,

  /// The journeys made, in order.
  List<Journey> journeys,

  /// Why the exploration ended, for the activity log, or null while it
  /// goes on.
  String? ended,
});

/// How much of one thing [costs] amounts to. Every hex of a map costs the
/// same thing (GP on Melvor, Lemons on Lemvor), so the sum is meaningful.
int travelAmount(ItemCurrencyCosts costs) =>
    costs.items.values.sum +
    costs.currencies.costs.map((cost) => cost.amount).sum;

/// Exploring toward a far hex: surveying the way there and traveling along
/// it, without the player having to come back for each step. Melvor has
/// nothing like it.
extension CartographyExploration on GlobalState {
  /// The way to [goal] with the fewest surveys left, then the cheapest,
  /// over hexes that are surveyed or that the player may survey now; null
  /// when there is none.
  ExplorationRoute? explorationRoute(WorldMapProgress progress, MapHex goal) {
    final start = progress.map.hexAt(progress.position);
    if (start == null || start == goal) return null;
    int surveys(MapHex hex) => progress.isFullySurveyed(hex)
        ? 0
        : surveyXpForLevel[hex.maxSurveyLevel] - progress.xp(hex);
    bool open(MapHex hex) =>
        progress.isFullySurveyed(hex) ||
        hex.requirements.every((requirement) => requirement.isMet(this));

    // Dijkstra, comparing surveys before cost.
    final best = <MapHex, (int, int)>{start: (0, 0)};
    final from = <MapHex, MapHex>{};
    bool less((int, int) a, (int, int) b) =>
        a.$1 < b.$1 || (a.$1 == b.$1 && a.$2 < b.$2);
    final queue = PriorityQueue<((int, int), MapHex)>(
      (a, b) => less(a.$1, b.$1) ? -1 : (less(b.$1, a.$1) ? 1 : 0),
    )..add(((0, 0), start));
    while (queue.isNotEmpty) {
      final (soFar, hex) = queue.removeFirst();
      if (hex == goal) break;
      if (less(best[hex]!, soFar)) continue;
      void step(MapHex next, int cost) {
        final total = (soFar.$1 + surveys(next), soFar.$2 + cost);
        final known = best[next];
        if (known != null && !less(total, known)) return;
        best[next] = total;
        from[next] = hex;
        queue.add((total, next));
      }

      for (final next in fastTravelFrom(progress, hex)) {
        step(next, 0);
      }
      for (final next in progress.map.neighborsOf(hex.coord)) {
        if (open(next)) step(next, travelAmount(next.travelCost));
      }
    }
    if (!from.containsKey(goal)) return null;
    final path = [goal];
    for (var hex = from[goal]!; hex != start; hex = from[hex]!) {
      path.add(hex);
    }
    final ordered = path.reversed.toList();
    return ExplorationRoute(
      path: ordered,
      surveysLeft: best[goal]!.$1,
      cost: travelCost(
        progress,
        ordered,
        multiplier: max(1, travelCostMultiplier),
      ),
    );
  }

  /// Why the player can't explore to [goal], or null when they can.
  String? cannotExploreReason(
    WorldMapProgress progress,
    MapHex goal,
    ExplorationRoute? route,
  ) {
    if (goal.coord == progress.position) return 'You are here';
    if (route == null) return 'No way there at your level yet';
    return cannotAffordReason(route.cost);
  }

  /// This state setting out to explore to [goal], which may travel right
  /// away. What the route costs now is the most it will ever spend.
  ExplorationProgress startingExploration(
    MapHex goal, {
    required Random random,
  }) {
    final progress = worldMapProgress(activeWorldMap!);
    final route = explorationRoute(progress, goal);
    final reason = cannotExploreReason(progress, goal, route);
    if (reason != null) throw StateError(reason);
    return copyWith(
      cartography: cartography
          .withSurveyQueue(const [])
          .withExploration(
            Exploration(goal: goal.index, allowance: travelAmount(route!.cost)),
          ),
    ).advancingExploration(random: random);
  }

  /// The hex the exploration is surveying, when it still can.
  MapHex? explorationTarget(WorldMapProgress progress) {
    final target = cartography.exploration?.target;
    if (target == null) return null;
    final hex = progress.map.hexes[target];
    return !progress.isFullySurveyed(hex) &&
            cannotSurveyReason(progress, hex) == null
        ? hex
        : null;
  }

  /// This state with its exploration moved along to the next hex to
  /// survey, traveling there as needed, or ended.
  ///
  /// Finding the way is too slow to do each survey action, so the hex being
  /// surveyed is remembered and the way is only looked for again once that
  /// hex is done.
  ExplorationProgress advancingExploration({required Random random}) {
    var state = this;
    final journeys = <Journey>[];
    ExplorationProgress end(String reason) => (
      state: state.copyWith(
        cartography: state.cartography.withExploration(null),
      ),
      journeys: journeys,
      ended: reason,
    );

    while (true) {
      final exploration = state.cartography.exploration;
      if (exploration == null) {
        return (state: state, journeys: journeys, ended: null);
      }
      final map = state.activeWorldMap!;
      final progress = state.worldMapProgress(map);
      if (state.explorationTarget(progress) != null) {
        return (state: state, journeys: journeys, ended: null);
      }
      final goal = map.hexes[exploration.goal];
      if (goal.coord == progress.position) {
        return end('Reached ${state.hexName(map, goal)}');
      }
      final route = state.explorationRoute(progress, goal);
      if (route == null) {
        return end('Stopped exploring: no way there at your level');
      }
      final frontier = route.path.firstWhereOrNull(
        (hex) => !progress.isFullySurveyed(hex),
      );
      if (frontier != null &&
          state.cannotSurveyReason(progress, frontier) == null) {
        return (
          state: state.copyWith(
            cartography: state.cartography.withExploration(
              exploration.surveying(frontier.index),
            ),
          ),
          journeys: journeys,
          ended: null,
        );
      }

      // Travel to the last surveyed hex before the frontier, stopping at
      // anything there is to discover on the way: it costs no more.
      final surveyed = route.path.takeWhile(progress.isFullySurveyed).toList();
      final stop =
          surveyed.firstWhereOrNull((hex) {
            final poi = map.poiAt(hex.coord);
            return poi != null &&
                state.cannotDiscoverReason(progress, poi) == null;
          }) ??
          surveyed.last;
      final reason = state.cannotTravelReason(progress, stop);
      if (reason != null) return end('Stopped exploring: $reason');
      final cost = travelAmount(
        state.travelCost(progress, state.travelPath(progress, stop)!),
      );
      if (cost > exploration.allowance) {
        return end('Stopped exploring: travel now costs more than you agreed');
      }
      final journey = state.travelTo(stop, random: random);
      journeys.add(journey);
      state = journey.state.copyWith(
        cartography: journey.state.cartography.withExploration(
          exploration.paying(cost),
        ),
      );
    }
  }

  /// What to call [hex]: the place discovered there, else what is known.
  String hexName(WorldMap map, MapHex hex) {
    final poi = map.poiAt(hex.coord);
    if (poi != null) {
      if (isPoiDiscovered(map, poi)) return poi.name;
      if (isPoiMarked(map, poi)) {
        return poi.type == PoiType.digSite
            ? 'Undiscovered dig site'
            : 'Undiscovered place';
      }
    }
    return hex.isWater ? 'Sea' : 'Land';
  }
}
