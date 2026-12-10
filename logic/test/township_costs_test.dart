import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

const _grasslands = MelvorId('melvorF:Grasslands');
const _wood = MelvorId('melvorF:Wood');
const _hutId = MelvorId('melvorF:Hut');
const _houseId = MelvorId('melvorF:House');
final MelvorId _gp = Currency.gp.id;

TownshipBuilding _building(
  MelvorId id, {
  required Map<MelvorId, int> costs,
  int maxUpgrades = 0,
  MelvorId? upgradesFrom,
}) => TownshipBuilding(
  id: id,
  name: id.localId,
  tier: 1,
  validBiomes: {_grasslands},
  maxUpgrades: maxUpgrades,
  upgradesFrom: upgradesFrom,
  biomeData: {
    _grasslands: BuildingBiomeData(
      biomeId: _grasslands,
      costs: costs,
      population: 0,
      happiness: 0,
      education: 0,
      storage: 0,
      production: const {},
      worship: 0,
    ),
  },
);

// Melvor: township.js `modifyBuildingResourceCost`,
// `getRepairCostInBiomeForBuilding` and
// `getSingleResourceRepairCostForBuilding`.
void main() {
  final registry = TownshipRegistry(
    biomes: const [TownshipBiome(id: _grasslands, name: 'Grasslands', tier: 1)],
    buildings: [
      _building(_hutId, costs: {_gp: 300, _wood: 300}, maxUpgrades: 2),
      _building(_houseId, costs: {_gp: 900, _wood: 900}, upgradesFrom: _hutId),
    ],
    upgradesTo: {_hutId: _houseId},
  );

  TownshipState town(Map<MelvorId, BuildingState> buildings) => TownshipState(
    registry: registry,
    biomes: {_grasslands: BiomeState(buildings: buildings)},
  );

  group('building costs', () {
    test('discount resources, not GP, rounding down', () {
      final costs = town({}).buildingCostsWithModifier({
        _gp: 1000,
        _wood: 333,
      }, modifiers: const TownshipModifiers(buildingCostPercent: -10));
      expect(costs[_gp], 1000);
      expect(costs[_wood], 299); // floor(333 * 0.9) = floor(299.7)
    });

    test('the discount stops at -80%', () {
      // 1 - 80 / 100 is just under 0.2 in floating point, in Melvor too.
      expect(TownshipState.modifiedBuildingCost(1000, -95), 199);
      expect(TownshipState.modifiedBuildingCost(1000, -80), 199);
      expect(TownshipState.modifiedBuildingCost(1000, -50), 500);
      expect(TownshipState.modifiedBuildingCost(1000, 10), 1100);
    });

    // The Township Skillcape's -15% (and the Max Skillcape's) reach
    // building costs like the deity's.
    test("the player's townshipBuildingCost applies", () {
      final registries = Registries.test(township: registry);
      final caped = GlobalState.test(
        registries,
        gp: 1000,
        township: TownshipState(registry: registry, resources: {_wood: 255}),
        equipment: ringWithModifier('townshipBuildingCost', -15),
      );
      expect(caped.townshipModifiers.buildingCostPercent, -15);
      // The Hut's 300 Wood costs 255; its 300 GP stays 300.
      expect(caped.canAffordTownshipBuildingCosts(_grasslands, _hutId), isTrue);
      final built = caped.buildTownshipBuilding(
        _grasslands,
        _hutId,
        random: Random(0),
      );
      expect(built.township.resourceAmount(_wood), 0);
      expect(built.gp, 700);
    });
  });

  group('repair costs', () {
    test('include the building cost discount', () {
      final damaged = town({_hutId: const BuildingState(count: 1)})
          .withBiomeState(
            _grasslands,
            BiomeState(
              buildings: {
                _hutId: const BuildingState(count: 1, efficiency: 50),
              },
            ),
          );
      // floor(300 * 1 * 0.5) / 3 = 50; with -20% cost:
      // floor(240 * 0.5) / 3 = 40, and GP is discounted for repairs too.
      expect(damaged.repairCosts(_grasslands, _hutId), {_gp: 50, _wood: 50});
      expect(
        damaged.repairCosts(
          _grasslands,
          _hutId,
          modifiers: const TownshipModifiers(buildingCostPercent: -20),
        ),
        {_gp: 40, _wood: 40},
      );
    });

    test('skip a building upgraded past', () {
      // Two Huts max it, so it has been upgraded to the House.
      final state = town({
        _hutId: const BuildingState(count: 2, efficiency: 50),
        _houseId: const BuildingState(count: 1, efficiency: 50),
      });
      expect(state.hasBeenUpgraded(_grasslands, _hutId), isTrue);
      expect(state.repairCosts(_grasslands, _hutId), isEmpty);
      expect(state.repairCosts(_grasslands, _houseId), {_gp: 150, _wood: 150});
      expect(state.totalRepairCosts(), {_gp: 150, _wood: 150});
    });

    test(
      "an upgrade with no copies uses its predecessor's count and costs",
      () {
        final state = town({
          _hutId: const BuildingState(count: 2),
          _houseId: const BuildingState(count: 0, efficiency: 70),
        });
        // floor(300 * 2 * 0.3) / 3 = 60.
        expect(state.repairCosts(_grasslands, _houseId), {_gp: 60, _wood: 60});
      },
    );
  });
}
