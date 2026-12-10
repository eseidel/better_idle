import 'package:logic/logic.dart';
import 'package:test/test.dart';

import '../../tool/benchmark/resume_benchmark.dart';
import '../test_helper.dart';
import 'batch_test_helpers.dart';

void main() {
  setUpAll(loadTestRegistries);

  group('batched completions match stepping', () {
    for (final c in batchedCases.where(isGathering)) {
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

    test('rare drops come out as often batched as stepped', () {
      // A bird nest is about 0.5% per completion on a fresh save; over a
      // day that is a few dozen, and the counts must agree.
      const birdNest = MelvorId('melvorD:Bird_Nest');
      const c = BenchCase('woodcutting', 'Normal Tree');
      final state = saveFor(c, BenchSave.empty);
      const away = Duration(hours: 24);
      final stepped = resumes(state, away, batch: false, runs: 30);
      final batched = resumes(state, away, batch: true, runs: 30);
      expectSameDistribution(
        'nests',
        [for (final o in stepped) o.gained(birdNest)],
        [for (final o in batched) o.gained(birdNest)],
      );
    });

    test('pets are found as often batched as stepped', () {
      const c = BenchCase('woodcutting', 'Normal Tree');
      final state = saveFor(c, BenchSave.empty);
      final pets = state.lockedSkillPets(Skill.woodcutting);
      expect(pets, isNotEmpty);
      const away = Duration(hours: 24);
      int found(ResumeOutcome o) =>
          o.after.unlockedPets.contains(pets.first.id) ? 1 : 0;
      final stepped = resumes(state, away, batch: false, runs: 60);
      final batched = resumes(state, away, batch: true, runs: 60);
      expectSameDistribution(
        'pet found',
        [for (final o in stepped) found(o)],
        [for (final o in batched) found(o)],
      );
    });
  });
}
