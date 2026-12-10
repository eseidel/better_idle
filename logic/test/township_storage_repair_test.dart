import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

/// Repairing by storage type: Into the Abyss's Repair All buttons for normal
/// and soul storage each repair only the buildings whose costs are all in
/// that storage or currencies (township.js
/// `repairAllBuildingsFromStorageType`, `getTotalRepairCostForStorage`).
void main() {
  late Registries abyss;
  const plains = MelvorId('melvorItA:Abyssal_Plains');
  // Costs base-game resources (normal storage).
  const gateway = MelvorId('melvorItA:Abyssal_Gateway');
  // Costs AP and abyssal resources (soul storage).
  const weaponsmith = MelvorId('melvorItA:Weaponsmith_I');
  const abyssalStone = MelvorId('melvorItA:Abyssal_Stone');
  const planks = MelvorId('melvorItA:Reinforced_Planks');
  const wood = MelvorId('melvorF:Wood');

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  GlobalState town() => GlobalState.test(
    abyss,
    currencies: const {Currency.abyssalPieces: 1000000},
    township: TownshipState(
      registry: abyss.township,
      resources: {
        for (final resource in abyss.township.resources) resource.id: 1000000,
      },
      biomes: {
        plains: BiomeState(
          buildings: {
            gateway: const BuildingState(count: 1, efficiency: 50),
            weaponsmith: const BuildingState(count: 1, efficiency: 50),
          },
        ),
      },
    ),
  );

  test('a building repairs from a storage when all its costs are in it', () {
    final township = town().township;
    expect(
      township.repairsFromStorage(plains, gateway, TownshipStorage.normal),
      isTrue,
    );
    expect(
      township.repairsFromStorage(plains, gateway, TownshipStorage.soul),
      isFalse,
    );
    // AP is a currency, so it does not stop the soul repair.
    expect(
      township.repairsFromStorage(plains, weaponsmith, TownshipStorage.soul),
      isTrue,
    );
    expect(
      township.repairsFromStorage(plains, weaponsmith, TownshipStorage.normal),
      isFalse,
    );
  });

  test('soul storage costs cover only the abyssal buildings', () {
    final state = town();
    final soul = state.townshipStorageRepairCosts(TownshipStorage.soul);
    expect(soul.keys, containsAll([abyssalStone, planks]));
    expect(soul.containsKey(wood), isFalse);
    expect(soul, state.townshipRepairCosts(plains, weaponsmith));
    expect(
      state.townshipStorageRepairCosts(TownshipStorage.normal),
      state.townshipRepairCosts(plains, gateway),
    );
  });

  test('repairing soul storage leaves the normal buildings worn', () {
    final state = town();
    final repaired = state.repairTownshipStorage(
      TownshipStorage.soul,
      random: Random(0),
    );
    final biome = repaired.township.biomeState(plains);
    expect(biome.buildingState(weaponsmith).efficiency, 100);
    expect(biome.buildingState(gateway).efficiency, 50);
    final stoneCost = state.townshipRepairCosts(
      plains,
      weaponsmith,
    )[abyssalStone]!;
    expect(repaired.township.resources[abyssalStone], 1000000 - stoneCost);
    expect(repaired.township.resources[wood], 1000000);
    expect(
      () => repaired.repairTownshipStorage(
        TownshipStorage.soul,
        random: Random(0),
      ),
      throwsStateError,
    );
  });
}
