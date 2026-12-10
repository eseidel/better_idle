import 'package:flutter_test/flutter_test.dart';
import 'package:ui/src/logic/chunk_sizer.dart';

void main() {
  const ms = Duration(milliseconds: 1);

  test('starts at the initial size', () {
    expect(ChunkSizer(initialTicks: 50).ticks, 50);
  });

  test('fits the next chunk to the budget', () {
    final sizer = ChunkSizer()..record(100, ms * 40);
    // 100 ticks took 40ms, so 8ms fits 20.
    expect(sizer.ticks, 20);
  });

  test('grows at most twofold per chunk', () {
    final sizer = ChunkSizer()..record(100, ms);
    expect(sizer.ticks, 200);
    sizer.record(200, Duration.zero);
    expect(sizer.ticks, 400);
  });

  test('never goes below one tick or above the maximum', () {
    final slow = ChunkSizer()..record(1, const Duration(seconds: 1));
    expect(slow.ticks, 1);
    final fast = ChunkSizer(initialTicks: 900, maxTicks: 1000)..record(900, ms);
    expect(fast.ticks, 1000);
  });

  test('settles where a chunk costs the budget', () {
    // A tick costing 0.1ms settles at 80 ticks per 8ms chunk.
    final sizer = ChunkSizer(initialTicks: 1);
    for (var i = 0; i < 20; i++) {
      sizer.record(sizer.ticks, Duration(microseconds: sizer.ticks * 100));
    }
    expect(sizer.ticks, 80);
  });
}
