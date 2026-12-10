import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Melvor: township.js `addProvidedStats` adds every building's modifiers to
// the player's, scaled by `setBuildingProvidedStatsMultiplier`: a negative
// one once per copy, a positive one by copies times efficiency. The Farmers
// Market, Cemetery and Trading Post modifiers in melvorFull.json.
void main() {
  setUpAll(loadTestRegistries);

  GlobalState townWith(MelvorId buildingId, int count) {
    final registry = testRegistries.township;
    final building = registry.buildingById(buildingId)!;
    return GlobalState.test(
      testRegistries,
      township: TownshipState(
        registry: registry,
        biomes: {
          building.validBiomes.first: BiomeState(
            buildings: {buildingId: BuildingState(count: count)},
          ),
        },
      ),
    );
  }

  test('each Farmers Market cuts repair costs by 0.25%', () {
    final state = townWith(const MelvorId('melvorF:Farmers_Market'), 4);
    expect(state.townshipModifiers.repairCostPercent, closeTo(-1, 1e-9));
  });

  test('each Cemetery adds 2% Potions production', () {
    final state = townWith(const MelvorId('melvorF:Cemetery'), 3);
    final production = state.townshipModifiers.resourceProductionPercent;
    expect(production[const MelvorId('melvorF:Potions')], closeTo(6, 1e-9));
    expect(production[const MelvorId('melvorF:Food')], isNull);
  });

  test('each Trading Post cuts trader prices by 0.33%', () {
    final trade = testRegistries.township.trades.first;
    final value = testRegistries.items.byId(trade.itemId).sellsFor;
    final plain = townWith(const MelvorId('melvorF:Trading_Post'), 0);
    final posts = townWith(const MelvorId('melvorF:Trading_Post'), 100);
    expect(plain.townshipTradeCost(trade), trade.costPerItem(itemValue: value));
    expect(
      posts.townshipTradeCost(trade),
      trade.costPerItem(itemValue: value, traderCostPercent: -33),
    );
    expect(
      posts.townshipTradeCost(trade),
      lessThan(plain.townshipTradeCost(trade)),
    );
  });
}
