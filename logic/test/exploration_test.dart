import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

void main() {
  late Registries aod;
  setUpAll(() async {
    aod = await loadCachedRegistries(expansions: {Expansion.atlasOfDiscovery});
  });

  WorldMap melvor() => aod.cartography.worldMaps.first;
  MapHex hexAt(int q, int r) => melvor().hexAt(HexCoord(q, r))!;
  SurveyAction survey() => aod.cartography.survey!;

  GlobalState player({
    List<(int, int)> surveyed = const [],
    int gp = 100000,
    int level = 1,
  }) {
    var map = WorldMapState.empty;
    for (final (q, r) in surveyed) {
      final hex = hexAt(q, r);
      map = map.withSurveyXp(hex.index, surveyXpForLevel[hex.maxSurveyLevel]);
    }
    return GlobalState.test(
      aod,
      currencies: {Currency.gp: gp},
      skillStates: {
        Skill.cartography: SkillState(
          xp: startXpForLevel(level),
          masteryPoolXp: 0,
        ),
      },
      cartography: CartographyState(maps: {melvor().id: map}),
    );
  }

  /// [state] exploring to [goal], run for [ticks].
  StateUpdateBuilder explore(GlobalState state, MapHex goal, int ticks) {
    final random = Random(0);
    final builder = StateUpdateBuilder(
      state
          .startingExploration(goal, random: random)
          .state
          .startAction(survey(), random: random),
    );
    consumeTicks(builder, ticks, random: random);
    return builder;
  }

  List<String> log(GlobalState state) => [
    for (final entry in state.activityLog.entries) entry.message,
  ];

  test('the route counts the surveys left and the full travel price', () {
    final state = player();
    final route = state.explorationRoute(
      state.worldMapProgress(melvor()),
      hexAt(13, 11),
    )!;
    expect(route.path, [hexAt(14, 10), hexAt(13, 11)]);
    expect(
      route.surveysLeft,
      surveyXpForLevel[hexAt(14, 10).maxSurveyLevel] +
          surveyXpForLevel[hexAt(13, 11).maxSurveyLevel],
    );
    expect(travelAmount(route.cost), 754 + 336);
  });

  test('surveys and travels to a far place, discovering what it passes', () {
    final state = player();
    final goal = hexAt(13, 11);
    final route = state.explorationRoute(
      state.worldMapProgress(melvor()),
      goal,
    )!;
    final builder = explore(state, goal, route.surveysLeft * 50);
    final after = builder.build();
    expect(after.worldMapProgress(melvor()).position, goal.coord);
    expect(after.cartography.exploration, isNull);
    // A New Start is on the way, and Old Village at the end.
    final found = after.cartography.map(melvor().id).discoveredPoints;
    expect(found, {
      melvor().poiAt(const HexCoord(14, 10))!.id,
      melvor().poiAt(goal.coord)!.id,
    });
    expect(builder.changes.placesFound, found);
    expect(Changes.fromJson(builder.changes.toJson()).placesFound, found);
    expect(log(after), contains('Reached Old Village'));
    // What it spent shows in the summary, with what the places gave.
    expect(
      builder.changes.currenciesGained[Currency.gp] ?? 0,
      after.gp - state.gp,
    );
    // It goes on surveying around the goal rather than idling.
    expect(after.isActionActive(survey()), isTrue);
  });

  test('never spends more on travel than was agreed', () {
    final state = player();
    final goal = hexAt(13, 11);
    final random = Random(0);
    final started = state.startingExploration(goal, random: random).state;
    expect(started.cartography.exploration!.allowance, 754 + 336);
    final short = started
        .copyWith(
          cartography: started.cartography.withExploration(
            Exploration(goal: goal.index, allowance: 100),
          ),
        )
        .startAction(survey(), random: random);
    final builder = StateUpdateBuilder(short);
    consumeTicks(builder, 24 * 50, random: random);
    final after = builder.build();
    expect(after.gp, state.gp);
    expect(after.cartography.exploration, isNull);
    expect(
      log(after),
      contains('Stopped exploring: travel now costs more than you agreed'),
    );
  });

  test('needs the GP for the whole way and a way there', () {
    final poor = player(gp: 1000);
    final progress = poor.worldMapProgress(melvor());
    String? reason(MapHex goal) => poor.cannotExploreReason(
      progress,
      goal,
      poor.explorationRoute(progress, goal),
    );
    expect(reason(hexAt(13, 11)), 'Need 1090 gp');
    // Cartography 10 opens this one.
    expect(reason(hexAt(16, 9)), 'No way there at your level yet');
    expect(reason(hexAt(15, 9)), 'You are here');
    expect(
      () => poor.startingExploration(hexAt(13, 11), random: Random(0)),
      throwsStateError,
    );
  });

  test('travels at once when the way is already surveyed', () {
    final state = player(surveyed: [(14, 10)]);
    final goal = hexAt(13, 11);
    final started = state.startingExploration(goal, random: Random(0));
    expect(started.journeys, hasLength(1));
    expect(
      started.state.worldMapProgress(melvor()).position,
      const HexCoord(14, 10),
    );
    expect(started.state.cartography.exploration!.target, goal.index);
    expect(started.state.cartography.exploration!.allowance, 336);
  });

  test('traveling or queueing a hex by hand ends it', () {
    final random = Random(0);
    final state = player(
      surveyed: [(14, 10)],
    ).startingExploration(hexAt(13, 11), random: random).state;
    expect(state.togglingSurveyQueue(hexAt(15, 10)).exploration, isNull);
    final home = state.travelTo(hexAt(15, 9), random: random).state;
    expect(home.cartography.exploration, isNull);
  });

  test('saves and loads', () {
    final state = player()
        .startingExploration(hexAt(13, 11), random: Random(0))
        .state;
    expect(state.cartography.exploration!.target, hexAt(14, 10).index);
    expect(
      CartographyState.fromJson(state.cartography.toJson()),
      state.cartography,
    );
  });

  test('Lemvor is explored for Lemons', () {
    final lemvor = aod.cartography.worldMapById(
      const MelvorId('melvorAoD:Lemvor'),
    )!;
    final lemon = aod.items.byId(const MelvorId('melvorD:Lemon'));
    final base = player(level: 99);
    final state = base.copyWith(
      cartography: base.cartography.withActiveMap(lemvor.id),
      inventory: base.inventory.adding(ItemStack(lemon, count: 10000)),
    );
    final progress = state.worldMapProgress(lemvor);
    final goal = lemvor.hexes.lastWhere(
      (hex) =>
          hex.coord.distanceTo(progress.position) > 2 &&
          state.explorationRoute(progress, hex) != null,
    );
    final route = state.explorationRoute(progress, goal)!;
    final builder = explore(state, goal, route.surveysLeft * 50);
    final after = builder.build();
    expect(after.worldMapProgress(lemvor).position, goal.coord);
    expect(
      after.inventory.countOfItem(lemon),
      greaterThanOrEqualTo(10000 - travelAmount(route.cost)),
    );
  });
}
