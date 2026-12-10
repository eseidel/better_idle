import 'package:test/test.dart';

import '../../tool/benchmark/resume_benchmark.dart';
import '../test_helper.dart';
import 'batch_test_helpers.dart';

void main() {
  setUpAll(loadTestRegistries);

  group('batched completions match stepping', () {
    for (final c in batchedCases.where((c) => !isGathering(c))) {
      for (final which in BenchSave.values) {
        test('${c.skill}:${c.actionName}, ${which.name} save', () {
          expectSameResumes(
            saveFor(c, which),
            actionFor(c),
            const Duration(hours: 2),
          );
        });
      }
    }
  });
}
