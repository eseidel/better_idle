import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Township finds Ancient Relics on each building built or repaired, ten
/// times per town update, and on an abyssal wave (Melvor: township.js
/// `buildBuilding`, `repairBuilding`, `repairAllBuildings`, `tick` and
/// `onAbyssalWaveProcessed`, each calling `rollForAncientRelics`).
void main() {
  late Registries aod;

  setUpAll(() async {
    aod = await loadCachedRegistries(expansions: {Expansion.atlasOfDiscovery});
  });

  const forest = MelvorId('melvorF:Forest');
  const cabin = MelvorId('melvorF:Hunters_Cabin');
  MelvorId relic(int n) => MelvorId('melvorAoD:TownshipRelic$n');

  GameMode relicsMode() =>
      aod.gameModes.byId(const MelvorId('melvorAoD:AncientRelics'));

  GlobalState town({
    GameMode? gameMode,
    Map<MelvorId, BiomeState> biomes = const {},
  }) => GlobalState.test(
    aod,
    gameMode: gameMode ?? relicsMode(),
    township: TownshipState(
      registry: aod.township,
      resources: {for (final r in aod.township.resources) r.id: 1000000},
      biomes: biomes,
      worshipId: aod.township.deities.first.id,
    ),
  ).addCurrency(Currency.gp, 1000000);

  BiomeState cabins(int count, {double efficiency = 100}) => BiomeState(
    buildings: {cabin: BuildingState(count: count, efficiency: efficiency)},
  );

  test('each copy built rolls once', () {
    // A roll of 0 always finds the first missing relic.
    final built = town().buildTownshipBuilding(
      forest,
      cabin,
      count: 2,
      random: FixedRandom(0),
    );
    expect(built.foundRelics, {relic(1), relic(2)});
  });

  test('a miss finds nothing', () {
    final built = town().buildTownshipBuilding(
      forest,
      cabin,
      random: FixedRandom(0.99),
    );
    expect(built.foundRelics, isEmpty);
  });

  test('a repair rolls once', () {
    final worn = town(biomes: {forest: cabins(3, efficiency: 50)});
    final repaired = worn.repairTownshipBuilding(
      forest,
      cabin,
      random: FixedRandom(0),
    );
    expect(repaired.foundRelics, {relic(1)});
  });

  test('repairing all rolls once per building repaired', () {
    const grasslands = MelvorId('melvorF:Grasslands');
    const smithy = MelvorId('melvorF:Blacksmiths_Smithy');
    final worn = town(
      biomes: {
        forest: cabins(3, efficiency: 50),
        grasslands: BiomeState(
          buildings: {smithy: const BuildingState(count: 1, efficiency: 90)},
        ),
      },
    );
    final repaired = worn.repairAllTownshipBuildings(random: FixedRandom(0));
    // The cabins and the smithy: two buildings repaired, two rolls.
    expect(repaired.foundRelics, {relic(1), relic(2)});
  });

  test('a town update rolls ten times', () {
    final state = town();
    final builder = StateUpdateBuilder(state);
    consumeTicks(
      builder,
      state.township.ticksUntilUpdate,
      random: FixedRandom(0),
    );
    // One relic per roll until the set's five are found.
    expect(builder.state.foundRelics, {for (var n = 1; n <= 5; n++) relic(n)});
  });

  test('Standard mode finds none', () {
    final built = town(
      gameMode: aod.gameModes.standard,
    ).buildTownshipBuilding(forest, cabin, random: FixedRandom(0));
    expect(built.foundRelics, isEmpty);
  });

  test('rollTownshipRelics rolls in the realm it is given', () {
    // Atlas of Discovery alone has no abyssal Township set.
    final state = town().rollTownshipRelics(
      3,
      random: Random(0),
      realm: Realm.abyssal,
    );
    expect(state.foundRelics, isEmpty);
  });
}
