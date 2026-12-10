import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

/// Shop purchases whose cost and requirements change with the game mode
/// (`ShopPurchase.costs` and `purchaseRequirements` in shop.js, set per
/// mode by `ShopPurchase.applyDataModification`).
void main() {
  late Registries aod;
  late GameMode ancientRelics;
  late ShopPurchase autoSwapFood;

  setUpAll(() async {
    aod = await loadCachedRegistries(expansions: {Expansion.atlasOfDiscovery});
    ancientRelics = aod.gameModes.byId(
      const MelvorId('melvorAoD:AncientRelics'),
    );
    autoSwapFood = aod.shop.byId(const MelvorId('melvorD:AutoSwapFood'))!;
  });

  List<(Currency, int)> gpCost(GameMode mode) => autoSwapFood
      .costIn(mode)
      .currencyCosts(bankSlotsPurchased: 0, hasMerchantsPermit: false);

  test('Ancient Relics sells Auto Swap Food for 5M GP after Bandit Base', () {
    expect(gpCost(aod.gameModes.standard), [(Currency.gp, 75000000)]);
    expect(gpCost(ancientRelics), [(Currency.gp, 5000000)]);

    final standardReqs = autoSwapFood.purchaseRequirementsIn(
      aod.gameModes.standard,
    );
    expect(standardReqs.single, isA<SkillLevelRequirement>());
    final relicReqs = autoSwapFood.purchaseRequirementsIn(ancientRelics);
    expect(
      relicReqs.single,
      isA<DungeonCompletionRequirement>().having(
        (r) => r.dungeonId,
        'dungeonId',
        const MelvorId('melvorD:Bandit_Base'),
      ),
    );
  });

  test('buying it in Ancient Relics pays the mode price', () {
    final state = GlobalState.test(
      aod,
      gameMode: ancientRelics,
      gp: 6000000,
      dungeonCompletions: {const MelvorId('melvorD:Bandit_Base'): 1},
    );
    expect(state.resolveShopCost(autoSwapFood).canAfford, isTrue);
    expect(state.resolveShopCost(autoSwapFood).unmetRequirements, isEmpty);
    final bought = state.purchaseShopItem(autoSwapFood.id);
    expect(bought.gp, 1000000);
  });
}
