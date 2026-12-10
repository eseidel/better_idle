import 'package:logic/logic.dart';
import 'package:test/test.dart';

const _grasslands = MelvorId('melvorF:Grasslands');
const _food = MelvorId('melvorF:Food');
const _farmId = MelvorId('melvorF:Farmland');

// Melvor: township.js `computeTownEducation` floors education without a
// lower bound, and `getSingleResourceGainAmountInBiome` multiplies each
// building's production by 1 + education / 100, never below 0.
void main() {
  final farm = TownshipBuilding(
    id: _farmId,
    name: 'Farmland',
    tier: 1,
    validBiomes: {_grasslands},
    biomeData: {
      _grasslands: BuildingBiomeData(
        biomeId: _grasslands,
        costs: const {},
        population: 0,
        happiness: 0,
        education: 0,
        storage: 0,
        production: {_food: 100},
        worship: 0,
      ),
    },
  );
  final town = TownshipState(
    registry: TownshipRegistry(
      buildings: [farm],
      resources: const [TownshipResource(id: _food, name: 'Food', type: 'Raw')],
    ),
    biomes: {
      _grasslands: BiomeState(
        buildings: {_farmId: const BuildingState(count: 1)},
      ),
    },
  );

  test('education can go negative and slows production', () {
    const winter = TownshipModifiers(flatEducation: -50);
    expect(TownshipStats.calculate(town, modifiers: winter).education, -50);
    expect(town.productionRatesPerHour()[_food], 100);
    expect(town.productionRatesPerHour(modifiers: winter)[_food], 50);
  });

  test('production never goes below zero', () {
    const bleak = TownshipModifiers(flatEducation: -150);
    expect(TownshipStats.calculate(town, modifiers: bleak).education, -150);
    expect(town.productionRatesPerHour(modifiers: bleak)[_food], isNull);
  });
}
