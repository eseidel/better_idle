import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A Random whose every roll is [value].
class _Fixed implements Random {
  _Fixed(this.value);

  final double value;

  @override
  double nextDouble() => value;

  @override
  int nextInt(int max) => (value * max).floor();

  @override
  bool nextBool() => value < 0.5;
}

// Melvor player.js assignEquipmentEventHandlers hooks an equipped item's
// `consumesItemOn` to consumeBankItem: on each matching event, while the bank
// holds the item, rollPercentage(chance) removes one. The Crown of Rhaelyx
// spends a Charge Stone with 0.1% chance per artisan action.
void main() {
  setUpAll(loadTestRegistries);

  late Item crown;
  late Item stone;

  setUp(() {
    crown = testItems.byName('Crown of Rhaelyx');
    stone = testItems.byName('Charge Stone of Rhaelyx');
  });

  test('parses the Crown of Rhaelyx consumesItemOn', () {
    final consumption = crown.consumesItemOn!;
    expect(consumption.itemId, stone.id);
    expect(consumption.chance, 0.1);
    expect(consumption.firesOn(ConsumesOnType.smithingAction), isTrue);
    expect(consumption.firesOn(ConsumesOnType.cartographyMapUpgrade), isTrue);
    expect(consumption.firesOn(ConsumesOnType.woodcuttingAction), isFalse);
  });

  /// Smelts one Bronze Bar wearing the crown with [stones] Charge Stones in
  /// the bank and every roll [roll]; returns the stones left.
  int smelt({required double roll, int stones = 3, bool wearCrown = true}) {
    final bar = testRegistries.smithingAction('Bronze Bar');
    final state = GlobalState.test(
      testRegistries,
      inventory: Inventory.fromItems(testItems, [
        for (final entry in bar.recipe.inputs.entries)
          ItemStack(testItems.byId(entry.key), count: entry.value),
        if (stones > 0) ItemStack(stone, count: stones),
      ]),
      equipment: Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: {if (wearCrown) EquipmentSlot.helmet: crown},
      ),
    );
    final builder = StateUpdateBuilder(state);
    completeAction(builder, bar, random: _Fixed(roll));
    return builder.state.inventory.countOfItem(stone);
  }

  test('a smithing action may use up one Charge Stone', () {
    // 0.0005 * 100 = 0.05 < 0.1% chance.
    expect(smelt(roll: 0.0005), 2);
    // 0.002 * 100 = 0.2, over the chance: the stone stays.
    expect(smelt(roll: 0.002), 3);
  });

  test('only while the crown is worn', () {
    expect(smelt(roll: 0, wearCrown: false), 3);
  });

  test('nothing to use up without stones', () {
    expect(smelt(roll: 0, stones: 0), 0);
  });
}
