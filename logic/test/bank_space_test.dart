import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Melvor: bank2.js `maximumSlots` (base slots + bankSpace), shop.js
// `computeProvidedStats` (a purchase's stats times its count) and game.js
// `computeTokenItemStats` / bank2.js `claimItemOnClick`.
void main() {
  late Item bankSlotToken;

  setUpAll(() async {
    await loadTestRegistries();
    bankSlotToken = testItems.byName('Bank Slot Token');
  });

  test('each bank slot purchase adds one bankSpace', () {
    final state = GlobalState.test(
      testRegistries,
      shop: ShopState(
        purchaseCounts: {const MelvorId('melvorD:Extra_Bank_Slot'): 3},
      ),
    );
    expect(state.inventoryCapacity, initialBankSlots + 3);
  });

  test('claiming Bank Slot Tokens adds a slot each and keeps them', () {
    final state = GlobalState.test(
      testRegistries,
      inventory: Inventory.fromItems(testItems, [
        ItemStack(bankSlotToken, count: 5),
      ]),
    );
    expect(bankSlotToken.isToken, isTrue);

    final claimed = state.claimTokens(bankSlotToken, 2);
    expect(claimed.inventory.countById(bankSlotToken.id), 3);
    expect(claimed.inventoryCapacity, initialBankSlots + 2);

    final loaded = GlobalState.fromJson(testRegistries, claimed.toJson());
    expect(loaded.claimedTokens, {bankSlotToken.id: 2});
    expect(loaded.inventoryCapacity, initialBankSlots + 2);
  });

  test('cannot claim more tokens than held, or a non-token', () {
    final state = GlobalState.test(
      testRegistries,
      inventory: Inventory.fromItems(testItems, [
        ItemStack(bankSlotToken, count: 1),
        ItemStack(testItems.byName('Oak Logs'), count: 1),
      ]),
    );
    expect(() => state.claimTokens(bankSlotToken, 2), throwsStateError);
    expect(
      () => state.claimTokens(testItems.byName('Oak Logs'), 1),
      throwsStateError,
    );
  });

  test('an active Pillar of Generosity adds 10 bank slots', () {
    final generosity = testRegistries.agility.pillars.firstWhere(
      (p) => p.name == 'Pillar of Generosity',
    );
    final state = GlobalState.test(testRegistries).copyWith(
      agility: const AgilityState.empty().withPillar(
        Realm.melvor,
        0,
        generosity.id,
      ),
    );
    // Built but inactive until 10 obstacles stand in a row.
    expect(state.inventoryCapacity, initialBankSlots);

    final active = state.withObstacleBuilt(
      testRegistries.agility.obstacles.firstWhere((o) => o.category == 9),
    );
    expect(active.inventoryCapacity, initialBankSlots + 10);
  });
}
