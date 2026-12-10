import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A [Random] that fails the test if it is drawn from.
class _NoDraws implements Random {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      fail('drew from the random source');
}

void main() {
  group('rollCrit', () {
    num Function(String) mods(Map<String, num> values) =>
        (name) => values[name] ?? 0;

    test('a sure crit deals (150 + critMultiplier)%', () {
      expect(
        rollCrit(
          100,
          modifier: mods({'critChance': 100, 'critMultiplier': 50}),
          combatType: CombatType.melee,
          random: Random(1),
        ),
        200,
      );
    });

    test("the style's crit chance adds to critChance", () {
      expect(
        rollCrit(
          100,
          modifier: mods({'rangedCritChance': 100}),
          combatType: CombatType.ranged,
          random: Random(1),
        ),
        150,
      );
    });

    test('without a chance it never draws', () {
      expect(
        rollCrit(
          100,
          modifier: mods({'meleeCritChance': 100}),
          combatType: CombatType.magic,
          random: _NoDraws(),
        ),
        100,
      );
    });
  });

  group('preservation rolls', () {
    test('never draw at zero chance', () {
      final none = StubModifierProvider();
      expect(rollAmmoPreservation(none, _NoDraws()), isFalse);
      expect(rollFoodPreservation(none, _NoDraws()), isFalse);
    });

    test('food preservation is capped at 80%', () {
      final modifiers = StubModifierProvider({'foodPreservationChance': 200});
      final random = Random(3);
      final kept = [
        for (var i = 0; i < 2000; i++) rollFoodPreservation(modifiers, random),
      ].where((kept) => kept).length;
      expect(kept / 2000, closeTo(0.8, 0.04));
    });
  });
}
