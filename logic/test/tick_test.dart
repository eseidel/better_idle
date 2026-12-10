import 'package:logic/logic.dart';
import 'package:test/test.dart';

void main() {
  group('tick utilities', () {
    test('msPerTick is 100ms', () {
      expect(msPerTick, 100);
    });

    test('tickDuration is 100ms', () {
      expect(tickDuration, const Duration(milliseconds: 100));
    });

    // Melvor's roundToTickInterval and Timer.start floor attack intervals.
    test('attackIntervalTicks floors to whole ticks', () {
      expect(attackIntervalTicks(1), 10);
      expect(attackIntervalTicks(3), 30);
      expect(attackIntervalTicks(0.5), 5);
      // A modified speed that isn't a whole tick never rounds up.
      expect(attackIntervalTicks(2.28), 22);
      expect(attackIntervalTicks(2.25), 22);
      // Floating-point error in seconds * 1000 doesn't lose a tick.
      expect(attackIntervalTicks(2.3), 23);
      expect(attackIntervalTicks(0.05), 1);
    });

    test('attackIntervalMsToTicks floors, at least one tick', () {
      expect(attackIntervalMsToTicks(150), 1);
      expect(attackIntervalMsToTicks(250), 2);
      expect(attackIntervalMsToTicks(50), 1);
    });

    test('msToTicks converts correctly', () {
      expect(msToTicks(100), 1);
      expect(msToTicks(1000), 10);
      expect(msToTicks(150), 2); // Rounds to nearest
      expect(msToTicks(50), 1); // Rounds to nearest
    });

    test('ticksFromDuration converts correctly', () {
      expect(ticksFromDuration(const Duration(seconds: 1)), 10);
      expect(ticksFromDuration(const Duration(milliseconds: 300)), 3);
    });

    test('durationFromTicks converts correctly', () {
      expect(durationFromTicks(10), const Duration(seconds: 1));
      expect(durationFromTicks(30), const Duration(seconds: 3));
      expect(durationFromTicks(1), const Duration(milliseconds: 100));
    });

    test('ticksPer1Hp is 100 ticks (10 seconds)', () {
      expect(ticksPer1Hp, 100);
    });
  });
}
