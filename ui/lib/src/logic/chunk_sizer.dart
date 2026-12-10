import 'dart:math';

/// Sizes the chunks of a long catch-up so each takes about [budget] of wall
/// time, leaving the rest of the frame to the UI.
///
/// The cost of a tick varies by a factor of hundreds between a new save and a
/// late-game one, and between native and the web, so no fixed chunk size keeps
/// the app responsive everywhere. After each chunk, [record] what it cost and
/// read the next size from [ticks].
class ChunkSizer {
  ChunkSizer({
    this.budget = const Duration(milliseconds: 8),
    int initialTicks = 100,
    this.maxTicks = 100000,
  }) : assert(initialTicks > 0, 'initialTicks must be positive'),
       _ticks = min(initialTicks, maxTicks);

  /// The wall time to spend per chunk.
  final Duration budget;

  /// The most ticks in one chunk.
  final int maxTicks;

  int _ticks;

  /// How many ticks to process in the next chunk.
  int get ticks => _ticks;

  /// Records that a chunk of [processed] ticks took [elapsed], and sizes the
  /// next chunk to fit [budget]. A chunk at most doubles the size of the last
  /// one, so a cheap stretch does not overshoot into an expensive one.
  void record(int processed, Duration elapsed) {
    final grown = min(maxTicks, max(1, processed * 2));
    if (elapsed <= Duration.zero) {
      _ticks = grown;
      return;
    }
    final fit = processed * budget.inMicroseconds ~/ elapsed.inMicroseconds;
    _ticks = fit.clamp(1, grown);
  }
}
