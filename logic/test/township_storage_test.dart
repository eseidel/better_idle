import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

/// Resource caps and discarding, from Melvor's township.js
/// (`getMaxResourceAmount`, `setResourceCap`, `addResources`, `processYeet`).
void main() {
  const biomeId = MelvorId('melvorF:Grasslands');
  const woodId = MelvorId('melvorF:Wood');
  const stoneId = MelvorId('melvorF:Stone');
  const campId = MelvorId('melvorF:Camp');
  const pitId = MelvorId('melvorF:Pit');

  TownshipBuilding producer(MelvorId id, MelvorId resourceId, double amount) =>
      TownshipBuilding(
        id: id,
        name: id.localId,
        tier: 1,
        validBiomes: {biomeId},
        canDegrade: false,
        biomeData: {
          biomeId: BuildingBiomeData(
            biomeId: biomeId,
            costs: const {},
            population: 0,
            happiness: 0,
            education: 0,
            storage: 0,
            production: {resourceId: amount},
          ),
        },
      );

  final registry = TownshipRegistry(
    buildings: [producer(campId, woodId, 1000), producer(pitId, stoneId, 1000)],
    biomes: const [TownshipBiome(id: biomeId, name: 'Grasslands', tier: 1)],
    resources: const [
      TownshipResource(id: woodId, name: 'Wood', type: 'Raw'),
      TownshipResource(id: stoneId, name: 'Stone', type: 'Raw'),
    ],
  );

  TownshipState town({Map<MelvorId, int> resources = const {}}) =>
      TownshipState(
        registry: registry,
        resources: resources,
        biomes: {
          biomeId: BiomeState(
            buildings: {
              campId: const BuildingState(count: 1),
              pitId: const BuildingState(count: 1),
            },
          ),
        },
      );

  TownshipState update(TownshipState state) =>
      processTownUpdate(state, registry, Random(1), townshipLevel: 1).state;

  group('resource caps', () {
    test('default to all of storage', () {
      final state = town();
      expect(state.resourceCap(woodId), 100);
      expect(state.maxResourceAmount(woodId, 50000), 50000);
    });

    test('maxResourceAmount is the cap share of storage, rounded down', () {
      // getMaxResourceAmount: getMaxStorage() * (resource.cap / 100).
      final state = town().setResourceCap(woodId, 33);
      expect(state.maxResourceAmount(woodId, 1001), 330);
    });

    test('setResourceCap clamps to 0-100', () {
      expect(town().setResourceCap(woodId, 150).resourceCap(woodId), 100);
      expect(town().setResourceCap(woodId, -5).resourceCap(woodId), 0);
    });

    test('survive a save', () {
      final state = town().setResourceCap(woodId, 40);
      final loaded = TownshipState.fromJson(registry, state.toJson());
      expect(loaded.resourceCap(woodId), 40);
      expect(loaded.resourceCap(stoneId), 100);
      // The default is not written.
      expect(town().toJson().containsKey('resourceCaps'), isFalse);
    });

    test('production stops at the cap', () {
      // 1% of the 50,000 base storage.
      final state = update(town().setResourceCap(woodId, 1));
      expect(state.resourceAmount(woodId), 500);
      expect(state.resourceAmount(stoneId), 1000);
    });

    test('a lowered cap discards the excess at the next update', () {
      // addResources clamps every resource, produced this update or not.
      final state = town(
        resources: {stoneId: 20000},
      ).setResourceCap(stoneId, 10);
      expect(update(state).resourceAmount(stoneId), 5000);
    });

    test('storage freed by a cap goes to the resources after it', () {
      // Wood comes first and fills storage; Stone gets nothing.
      final full = town(resources: {woodId: 49500});
      final uncapped = update(full);
      expect(uncapped.resourceAmount(woodId), 50000);
      expect(uncapped.resourceAmount(stoneId), 0);

      // Capping Wood at 90% throws away 4,500, leaving room for Stone.
      final capped = update(full.setResourceCap(woodId, 90));
      expect(capped.resourceAmount(woodId), 45000);
      expect(capped.resourceAmount(stoneId), 1000);
    });
  });

  group('discardResource', () {
    test('throws away the amount asked for', () {
      final state = town(resources: {woodId: 500}).discardResource(woodId, 100);
      expect(state.resourceAmount(woodId), 400);
    });

    test('throws away no more than the town has', () {
      final state = town(
        resources: {woodId: 500},
      ).discardResource(woodId, 1000000);
      expect(state.resourceAmount(woodId), 0);
      expect(state.resources.containsKey(woodId), isFalse);
    });

    test('does nothing with none stored', () {
      final state = town();
      expect(state.discardResource(woodId, 10), same(state));
    });
  });
}
