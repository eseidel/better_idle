import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

const _grasslands = MelvorId('melvorF:Grasslands');
const _forest = MelvorId('melvorF:Forest');
const _shelter = MelvorId('melvorF:Basic_Shelter');
const _tavern = MelvorId('melvorF:Tavern');
const _camp = MelvorId('melvorF:Woodcutters_Camp');
const _wood = MelvorId('melvorF:Wood');
const _winter = MelvorId('melvorF:Winter');
const _aeris = MelvorId('melvorF:Aeris');

/// The summary screen's numbers, checked against the stats they explain
/// (township.js `computeTownHappiness`, `computeTownPopulation`,
/// `getMaxStorage`, `getBiomeProgress`).
void main() {
  setUpAll(loadTestRegistries);

  GlobalState town({
    Map<MelvorId, Map<MelvorId, BuildingState>> biomes = const {},
    MelvorId? seasonId,
    Map<MelvorId, int> resources = const {},
  }) => GlobalState.test(
    testRegistries,
    currencies: const {Currency.gp: 1000000},
    township: TownshipState(
      registry: testRegistries.township,
      worshipId: _aeris,
      seasonId: seasonId,
      resources: resources,
      biomes: {
        for (final MapEntry(:key, :value) in biomes.entries)
          key: BiomeState(buildings: value),
      },
    ),
  );

  double sum(StatBreakdown breakdown) =>
      breakdown.sources.fold<double>(0, (a, s) => a + s.value);

  group('happiness', () {
    test('adds up from buildings and the season', () {
      final state = town(
        seasonId: _winter,
        biomes: {
          _grasslands: {_tavern: const BuildingState(count: 20)},
        },
      );
      final report = TownshipReport.of(state);
      expect(report.happiness.total, state.townshipStats.happiness);
      expect(sum(report.happiness), report.happiness.total);
      // Winter's flatTownshipHappiness is -50, and is what hurts most.
      expect(report.happiness.worstSource?.label, 'Winter');
      expect(report.happiness.worstSource?.value, -50);
    });

    test('counts what damage takes away', () {
      final report = TownshipReport.of(
        town(
          biomes: {
            _grasslands: {
              _tavern: const BuildingState(count: 20, efficiency: 50),
            },
          },
        ),
      );
      // Each Tavern gives 0.5 happiness; at 50% efficiency half is lost.
      expect(report.happiness.repairGain, 5);
    });
  });

  test('population is housing scaled by happiness and health', () {
    final state = town(
      biomes: {
        _grasslands: {
          _shelter: const BuildingState(count: 20),
          _tavern: const BuildingState(count: 20),
        },
      },
    );
    final report = TownshipReport.of(state);
    expect(report.population.total, state.townshipStats.effectivePopulation);
    expect(report.population.sources.first.label, 'Housing');
    expect(report.population.sources.first.value, 100);
    expect(sum(report.population), report.population.total);
  });

  test('storage adds the base, buildings and modifiers', () {
    final state = town();
    final report = TownshipReport.of(state);
    expect(report.storage.total, state.townshipStats.storage);
    expect(sum(report.storage), report.storage.total);
  });

  test('resources list each producer and when storage fills', () {
    final state = town(
      biomes: {
        _forest: {_camp: const BuildingState(count: 2)},
      },
      resources: {_wood: 100},
    );
    final report = TownshipReport.of(state);
    final wood = report.resources.singleWhere((r) => r.resource.id == _wood);
    expect(wood.stored, 100);
    expect(wood.producers.single.label, contains('Forest'));
    expect(wood.producers.single.value, wood.perHour);
    expect(wood.hoursUntilFull, (wood.maxAmount - 100) / wood.perHour);
  });

  test('biome progress counts copies against every maxUpgrades', () {
    final report = TownshipReport.of(
      town(
        biomes: {
          _grasslands: {_shelter: const BuildingState(count: 20)},
        },
      ),
    );
    final grasslands = report.biomes.singleWhere(
      (b) => b.biome.id == _grasslands,
    );
    expect(grasslands.built, 20);
    expect(grasslands.capacity, greaterThan(20));
    expect(grasslands.lockReason, isNull);
  });

  test('suggests the buildings that add the most citizens', () {
    final report = TownshipReport.of(town());
    expect(report.suggestions, isNotEmpty);
    expect(report.suggestions.length, lessThanOrEqualTo(5));
    final gains = report.suggestions.map((s) => s.populationGain).toList();
    expect(gains, [...gains]..sort((a, b) => b.compareTo(a)));
    expect(report.suggestions.every((s) => s.populationGain > 0), isTrue);
  });
}
