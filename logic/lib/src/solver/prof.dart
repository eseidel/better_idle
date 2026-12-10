// Temporary profiling counters.
// ignore_for_file: public_member_api_docs
final Map<String, Stopwatch> profWatches = {};
final Map<String, int> profCounts = {};
T prof<T>(String name, T Function() f) {
  final w = profWatches.putIfAbsent(name, Stopwatch.new);
  profCounts[name] = (profCounts[name] ?? 0) + 1;
  final running = w.isRunning;
  if (!running) w.start();
  try {
    return f();
  } finally {
    if (!running) w.stop();
  }
}

String profReport() => [
  for (final e in profWatches.entries)
    '${e.key}: ${e.value.elapsedMilliseconds}ms n=${profCounts[e.key]}',
].join('\n');
