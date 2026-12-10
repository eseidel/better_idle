// The long run of the whole-game invariant harness: eight hours of game time
// per case, and batched against stepped skill actions. Skipped by default;
// run it with `dart test -t slow --run-skipped test/invariants_slow_test.dart`.
@Tags(['slow'])
library;

import 'package:test/test.dart';

import 'invariants/invariant_harness.dart';

Future<void> main() async {
  final registries = await loadAllExpansionRegistries();
  defineInvariantTests(
    registries,
    duration: const Duration(hours: 8),
    compareBatching: true,
  );
}
