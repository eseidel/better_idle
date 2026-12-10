import 'dart:math';

/// A tick is the smallest unit of time in the game (100ms).
typedef Tick = int;

/// Duration of a single tick.
const int msPerTick = 100;

/// Ticks an attack timer runs for an interval of [ms] milliseconds.
///
/// Melvor floors attack intervals, never rounding up: computeAttackInterval
/// floors to its 50 ms tick (roundToTickInterval) and Timer.start floors the
/// interval to whole ticks. Every attack and hit timer converts this way so
/// a fight's first attack, a reset and a stun reset agree. At least one tick.
Tick attackIntervalMsToTicks(num ms) => max(1, ms.round() ~/ msPerTick);

/// [attackIntervalMsToTicks] for an attack interval of [seconds].
Tick attackIntervalTicks(double seconds) =>
    attackIntervalMsToTicks(seconds * 1000);

/// Converts milliseconds to ticks, rounding to the nearest tick.
Tick msToTicks(num ms) => (ms / msPerTick).round();

const Duration tickDuration = Duration(milliseconds: msPerTick);

/// Converts a Duration to ticks.
Tick ticksFromDuration(Duration duration) {
  return duration.inMilliseconds ~/ tickDuration.inMilliseconds;
}

/// Converts ticks to a Duration.
Duration durationFromTicks(Tick ticks) {
  return Duration(milliseconds: ticks * msPerTick);
}

/// Ticks required to regenerate 1 HP (10 seconds = 100 ticks).
final int ticksPer1Hp = ticksFromDuration(const Duration(seconds: 10));
