import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A Random whose nextDouble always returns [_value].
class _FixedRandom implements Random {
  _FixedRandom(this._value);

  final double _value;

  @override
  double nextDouble() => _value;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

void main() {
  // Melvor (altMagic.js): runePreservationChance =
  // min(getRunePreservationChance + altMagicRunePreservationChance, 80).
  group('rollRunePreservation', () {
    bool roll(Map<String, num> modifiers, double value, {bool alt = false}) =>
        rollRunePreservation(
          StubModifierProvider(modifiers),
          _FixedRandom(value),
          altMagic: alt,
        );

    test('combat casts ignore the alt magic modifier', () {
      expect(roll({'altMagicRunePreservationChance': 100}, 0.5), isFalse);
    });

    test('alt magic adds its modifier to the general chance', () {
      final modifiers = {
        'runePreservationChance': 20,
        'altMagicRunePreservationChance': 30,
      };
      // 20 + 30 = 50%: a roll of 0.4 keeps the runes, 0.6 does not.
      expect(roll(modifiers, 0.4, alt: true), isTrue);
      expect(roll(modifiers, 0.6, alt: true), isFalse);
      // The general chance alone is only 20%.
      expect(roll(modifiers, 0.4), isFalse);
    });

    test('is capped at 80%', () {
      final modifiers = {
        'runePreservationChance': 60,
        'altMagicRunePreservationChance': 60,
      };
      expect(roll(modifiers, 0.79, alt: true), isTrue);
      expect(roll(modifiers, 0.81, alt: true), isFalse);
    });

    test('no chance means no roll', () {
      expect(roll({}, 0, alt: true), isFalse);
    });

    // ModifierTable.getRunePreservationChance adds
    // bypassRunePreservationChance before the 80% cap.
    test('bypassRunePreservationChance adds to the chance', () {
      final modifiers = {
        'runePreservationChance': 20,
        'bypassRunePreservationChance': 20,
      };
      expect(runePreservationChance(StubModifierProvider(modifiers)), 40);
      expect(roll(modifiers, 0.39), isTrue);
      expect(roll(modifiers, 0.41), isFalse);
    });

    test('alt magic caps the general chance before adding its own', () {
      final modifiers = StubModifierProvider({
        'runePreservationChance': 100,
        'altMagicRunePreservationChance': 10,
      });
      expect(runePreservationChance(modifiers), 80);
      expect(runePreservationChance(modifiers, altMagic: true), 80);
    });
  });

  // AltMagic.getCurrentRecipeRuneCosts uses Player.getRuneCosts, the same
  // rules as combat spells.
  group('alt magic rune costs', () {
    setUpAll(loadTestRegistries);

    AltMagicAction spell(String id) =>
        testRegistries.altMagic.byId(MelvorId(id))!;
    MelvorId rune(String id) => MelvorId(id);

    GlobalState wearing(Map<EquipmentSlot, Item> gear) => GlobalState.test(
      testRegistries,
      equipment: Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: gear,
      ),
    );

    test('a staff supplies runes', () {
      final superheat = spell('melvorF:SuperheatI');
      expect(wearing(const {}).effectiveInputs(superheat), {
        rune('melvorF:Nature_Rune'): 1,
        rune('melvorD:Earth_Rune'): 2,
        rune('melvorD:Fire_Rune'): 2,
      });
      final staff = testItems.byId(const MelvorId('melvorF:Staff_of_Fire'));
      expect(
        wearing({EquipmentSlot.weapon: staff}).effectiveInputs(superheat),
        {
          rune('melvorF:Nature_Rune'): 1,
          rune('melvorD:Earth_Rune'): 2,
          rune('melvorD:Fire_Rune'): 1,
        },
      );
    });

    test('combination runes stand in when preferred', () {
      final state = wearing(const {}).setUseCombinationRunes(enabled: true);
      expect(state.effectiveInputs(spell('melvorF:SuperheatI')), {
        rune('melvorF:Nature_Rune'): 1,
        rune('melvorF:Lava_Rune'): 2,
      });
    });
  });
}
