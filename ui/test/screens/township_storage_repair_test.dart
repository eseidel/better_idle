import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';

import '../helpers/ui_harness.dart';

/// Into the Abyss's Repair buttons per storage type on the Town tab
/// (township.js `repairAllBuildingsFromStorageType`).
void main() {
  const plains = MelvorId('melvorItA:Abyssal_Plains');
  const gateway = MelvorId('melvorItA:Abyssal_Gateway');
  const weaponsmith = MelvorId('melvorItA:Weaponsmith_I');

  testScreen('the base game has only Repair All', (t) async {
    final registries = t.registries;
    final building = registries.township.buildings.first;
    await t.pumpRoute(
      '/township',
      GlobalState.test(
        registries,
        township: TownshipState(
          registry: registries.township,
          worshipId: registries.township.deities.first.id,
          biomes: {
            building.validBiomes.first: BiomeState(
              buildings: {
                building.id: const BuildingState(count: 1, efficiency: 50),
              },
            ),
          },
        ),
      ),
    );
    expect(find.text('Repair All'), findsOneWidget);
    expect(find.text('Repair Soul'), findsNothing);
    expect(find.text('Repair Normal'), findsNothing);
  });

  testScreen('Repair Soul mends only the abyssal buildings', (t) async {
    final registries = (await t.tester.runAsync(
      () => loadCachedRegistries(
        cacheDir: Directory('.cache'),
        expansions: {Expansion.intoTheAbyss},
      ),
    ))!;
    final state = GlobalState.test(
      registries,
      currencies: const {Currency.abyssalPieces: 1000000},
      township: TownshipState(
        registry: registries.township,
        worshipId: registries.township.deities.first.id,
        resources: {
          for (final resource in registries.township.resources)
            resource.id: 1000000,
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
    await t.pumpRoute('/township', state);
    expect(find.text('Repair Normal'), findsOneWidget);
    expect(find.text('Repair Soul'), findsOneWidget);
    await t.tap(find.text('Repair Soul'));
    final biome = t.store.state.township.biomeState(plains);
    expect(biome.buildingState(weaponsmith).efficiency, 100);
    expect(biome.buildingState(gateway).efficiency, 50);
    expect(find.text('Repair Soul'), findsNothing);
  });
}
