import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

const _food = MelvorId('melvorF:Food');
const _wood = MelvorId('melvorF:Wood');
const _lavaFish = MelvorId('melvorTotH:Lava_Fish');
const _tradingPost = MelvorId('melvorF:Trading_Post');

/// Bank-to-Township conversions (township.js
/// `getBaseConvertToTownshipRatio`, `processConversionToTownship`,
/// `getMaxPossibleConvertToTownshipValue`).
void main() {
  late Registries testRegistries;
  late TownshipConversion lavaFish;

  setUpAll(() async {
    testRegistries = await loadCachedRegistries(
      expansions: {Expansion.throneOfTheHerald},
    );
    lavaFish = testRegistries.township.conversion(_lavaFish, _food)!;
  });

  GlobalState town({
    int fish = 100,
    bool tradingPost = true,
    Map<MelvorId, int> resources = const {},
  }) {
    final building = testRegistries.township.buildingById(_tradingPost)!;
    return GlobalState.test(
      testRegistries,
      inventory: Inventory.fromItems(testRegistries.items, [
        ItemStack(testRegistries.items.byId(_lavaFish), count: fish),
      ]),
      township: TownshipState(
        registry: testRegistries.township,
        resources: resources,
        biomes: {
          if (tradingPost)
            building.validBiomes.first: BiomeState(
              buildings: {_tradingPost: const BuildingState(count: 1)},
            ),
        },
      ),
    );
  }

  test(
    "Throne of the Herald's conversions load; the base game has none",
    () async {
      final base = await loadCachedRegistries();
      expect(base.township.conversions, isEmpty);
      final conversions = testRegistries.township.conversions;
      expect(conversions, isNotEmpty);
      expect(
        conversions.every((c) => c.itemId.namespace == 'melvorTotH'),
        isTrue,
      );
      expect(testRegistries.township.conversionsForResource(_wood), isNotEmpty);
    },
  );

  test('an item gives its sell value / 25 in resources, at least 1', () {
    // Lava Fish sells for 1200 GP: 48 Food each.
    expect(lavaFish.resourcesPerItem(itemValue: 1200), 48);
    expect(lavaFish.resourcesPerItem(itemValue: 10), 1);
    // townshipTraderCost applies here too (applyModifier type 2).
    expect(
      lavaFish.resourcesPerItem(itemValue: 1200, traderCostPercent: -25),
      36,
    );
    // The Trading Post's own -0.33% townshipTraderCost floors 48 to 47.
    expect(town().townshipConversionRate(lavaFish), 47);
  });

  test('converting takes the items and adds the resources', () {
    final state = town().convertToTownship(lavaFish, quantity: 10);
    expect(
      state.inventory.countOfItem(testRegistries.items.byId(_lavaFish)),
      90,
    );
    expect(state.township.resourceAmount(_food), 470);
  });

  test('converts no more than fits in free storage', () {
    // 50,000 storage with 49,000 used leaves room for 21 fish (987 Food).
    final state = town(resources: {_wood: 49000});
    expect(state.maxTownshipConversionQuantity(lavaFish), 21);
    expect(
      state.cannotConvertToTownshipReason(lavaFish, quantity: 22),
      'Not enough Township storage',
    );
    expect(state.cannotConvertToTownshipReason(lavaFish, quantity: 21), isNull);
  });

  test('needs a Trading Post and the items', () {
    expect(
      town(
        tradingPost: false,
      ).cannotConvertToTownshipReason(lavaFish, quantity: 1),
      'Conversion is locked',
    );
    expect(
      town(fish: 5).cannotConvertToTownshipReason(lavaFish, quantity: 6),
      'Not enough Lava Fish',
    );
  });
}
