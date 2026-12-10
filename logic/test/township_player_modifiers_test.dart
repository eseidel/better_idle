import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  TownshipModifiers modifiersFor(
    String name,
    num value, {
    ModifierScope? scope,
  }) => GlobalState.test(
    testRegistries,
    equipment: ringWithModifier(
      name,
      value,
      scope: scope ?? const ModifierScope(),
    ),
  ).townshipModifiers;

  // The player's township modifiers reach the township calculations through
  // GlobalState.townshipModifiers (Melvor: township.js `taxRate`,
  // `getGPGainRate`, `getSingleResourceRepairCostForBuilding`,
  // `getResourceGainModifier`).
  group('townshipModifiers', () {
    test('tax, GP production and repair cost come from the player', () {
      expect(modifiersFor('townshipTaxPerCitizen', 10).taxPerCitizen, 10);
      expect(modifiersFor('townshipGPProduction', 25).gpProductionPercent, 25);
      expect(modifiersFor('townshipRepairCost', -25).repairCostPercent, -25);
    });

    test('resource production is read per resource', () {
      const food = MelvorId('melvorF:Food');
      final modifiers = modifiersFor(
        'townshipResourceProduction',
        25,
        scope: const ModifierScope(actionId: food),
      );
      expect(modifiers.resourceProductionPercent, {food: 25});
    });

    test('are zero without the modifiers', () {
      final modifiers = GlobalState.test(testRegistries).townshipModifiers;
      expect(modifiers.taxPerCitizen, 0);
      expect(modifiers.resourceProductionPercent, isEmpty);
    });
  });
}
