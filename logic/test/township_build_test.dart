import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

/// Building several copies at once and repairing one biome, from Melvor's
/// township.js (`buildBuilding`, `getMaxAffordableBuildingQty`,
/// `TownshipBiome.addBuildings`, `repairAllBuildingsInCurrentBiome`).
void main() {
  const grasslands = MelvorId('melvorF:Grasslands');
  const forest = MelvorId('melvorF:Forest');
  const hutId = MelvorId('melvorF:Hut');
  const woodId = MelvorId('melvorF:Wood');

  final hut = TownshipBuilding(
    id: hutId,
    name: 'Hut',
    tier: 1,
    maxUpgrades: 20,
    validBiomes: {grasslands, forest},
    biomeData: {
      for (final biome in [grasslands, forest])
        biome: BuildingBiomeData(
          biomeId: biome,
          costs: {Currency.gp.id: 100, woodId: 30},
          population: 0,
          happiness: 0,
          education: 0,
          storage: 0,
          production: const {},
        ),
    },
  );

  final registries = Registries.test(
    township: TownshipRegistry(
      buildings: [hut],
      biomes: const [
        TownshipBiome(id: grasslands, name: 'Grasslands', tier: 1),
        TownshipBiome(id: forest, name: 'Forest', tier: 1),
      ],
      resources: const [
        TownshipResource(id: woodId, name: 'Wood', type: 'Raw'),
      ],
    ),
  );

  GlobalState town({
    int gp = 100000,
    int wood = 100000,
    Map<MelvorId, BiomeState> biomes = const {},
  }) => GlobalState.test(
    registries,
    township: TownshipState(
      registry: registries.township,
      resources: {woodId: wood},
      biomes: biomes,
    ),
  ).addCurrency(Currency.gp, gp);

  BiomeState huts(int count, {double efficiency = 100}) => BiomeState(
    buildings: {hutId: BuildingState(count: count, efficiency: efficiency)},
  );

  group('building several copies', () {
    test('charges each copy and adds them all', () {
      final state = town().buildTownshipBuilding(
        grasslands,
        hutId,
        count: 10,
        random: Random(0),
      );
      expect(state.township.buildingState(grasslands, hutId).count, 10);
      expect(state.gp, 100000 - 1000);
      expect(state.township.resourceAmount(woodId), 100000 - 300);
    });

    test('stops at the copies the biome has room for', () {
      final state = town(biomes: {grasslands: huts(15)});
      expect(
        state.cannotBuildTownshipBuildingReason(grasslands, hutId, count: 6),
        contains('Only 5 more'),
      );
      expect(
        state.cannotBuildTownshipBuildingReason(grasslands, hutId, count: 5),
        null,
      );
    });

    test('needs the costs of every copy', () {
      final state = town(wood: 89);
      expect(
        state.cannotBuildTownshipBuildingReason(grasslands, hutId, count: 3),
        contains('Not enough Wood'),
      );
      expect(
        state.cannotBuildTownshipBuildingReason(grasslands, hutId, count: 2),
        null,
      );
    });

    test('the most to build is limited by room and every cost', () {
      expect(town().maxTownshipBuildQuantity(grasslands, hutId), 20);
      expect(town(wood: 95).maxTownshipBuildQuantity(grasslands, hutId), 3);
      expect(town(gp: 250).maxTownshipBuildQuantity(grasslands, hutId), 2);
      expect(
        town(
          biomes: {grasslands: huts(18)},
        ).maxTownshipBuildQuantity(grasslands, hutId),
        2,
      );
    });

    test('building restores full efficiency', () {
      // TownshipBiome.addBuildings sets the efficiency to 100.
      final state = town(
        biomes: {grasslands: huts(3, efficiency: 40)},
      ).buildTownshipBuilding(grasslands, hutId, random: Random(0));
      final built = state.township.buildingState(grasslands, hutId);
      expect(built.count, 4);
      expect(built.efficiency, 100);
    });
  });

  group('repairing one biome', () {
    final damaged = {
      grasslands: huts(10, efficiency: 70),
      forest: huts(10, efficiency: 70),
    };

    test('costs what its buildings cost to repair', () {
      final state = town(biomes: damaged);
      expect(
        state.townshipBiomeRepairCosts(grasslands),
        state.townshipRepairCosts(grasslands, hutId),
      );
      // Both biomes together make the town-wide cost.
      expect(state.totalTownshipRepairCosts[woodId], 2 * 30);
    });

    test('repairs only that biome', () {
      final before = town(biomes: damaged);
      final costs = before.townshipBiomeRepairCosts(grasslands);
      final state = before.repairTownshipBiome(grasslands, random: Random(0));
      expect(state.township.buildingState(grasslands, hutId).efficiency, 100);
      expect(state.township.buildingState(forest, hutId).efficiency, 70);
      expect(state.gp, before.gp - costs[Currency.gp.id]!);
      expect(
        state.township.resourceAmount(woodId),
        before.township.resourceAmount(woodId) - costs[woodId]!,
      );
    });

    test('throws with nothing to repair', () {
      final state = town(biomes: {grasslands: huts(10)});
      expect(
        () => state.repairTownshipBiome(grasslands, random: Random(0)),
        throwsStateError,
      );
    });
  });
}
