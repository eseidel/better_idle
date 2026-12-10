import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A Random whose nextInt always returns [_value].
class _FixedRandom implements Random {
  _FixedRandom(this._value);

  final int _value;

  @override
  int nextInt(int max) => _value;

  @override
  double nextDouble() => 0;

  @override
  bool nextBool() => false;
}

void main() {
  setUpAll(loadTestRegistries);

  group('useEight', () {
    // bank2.js useEightOnClick: rollInteger(1, 8) === 8 adds eight "8"s,
    // then one is removed whatever the roll.
    Item eight() => testItems.byId(eightItemId);

    GlobalState holding(int count) => GlobalState.test(
      testRegistries,
      inventory: Inventory.fromItems(testItems, [
        ItemStack(eight(), count: count),
      ]),
    );

    test('a losing roll uses up the 8', () {
      final (state, won) = holding(3).useEight(_FixedRandom(0));
      expect(won, isFalse);
      expect(state.inventory.countOfItem(eight()), 2);
    });

    test('rolling an 8 gives eight more for the one used', () {
      final (state, won) = holding(3).useEight(_FixedRandom(7));
      expect(won, isTrue);
      expect(state.inventory.countOfItem(eight()), 3 - 1 + 8);
    });

    test('the last 8 can win itself back', () {
      final (state, _) = holding(1).useEight(_FixedRandom(7));
      expect(state.inventory.countOfItem(eight()), 8);
    });

    test('needs an 8 in the bank', () {
      expect(() => holding(0).useEight(_FixedRandom(7)), throwsStateError);
    });
  });
}
