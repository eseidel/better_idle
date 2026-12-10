import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/batching/woodcutting_batch.dart';
import 'package:test/test.dart';

import '../../tool/benchmark/resume_benchmark.dart';
import '../test_helper.dart';

/// Mean and variance of a sample.
({double mean, double variance}) _moments(List<num> xs) {
  final mean = xs.fold<double>(0, (a, b) => a + b) / xs.length;
  final variance =
      xs.fold<double>(0, (a, b) => a + (b - mean) * (b - mean)) /
      (xs.length - 1);
  return (mean: mean, variance: variance);
}

/// Expects two samples to come from the same distribution: the same mean,
/// within 4.5 standard errors, and variances within a factor of 3 (the
/// 99.9% range of the ratio of two 40-run sample variances is about
/// 0.36..2.8). Every run is seeded, so this is deterministic.
void _expectSameMean(String what, List<num> stepped, List<num> batched) {
  final a = _moments(stepped);
  final b = _moments(batched);
  final error = sqrt(a.variance / stepped.length + b.variance / batched.length);
  final reason =
      '$what: stepped mean ${a.mean} (var ${a.variance}), '
      'batched mean ${b.mean} (var ${b.variance})';
  expect(
    (a.mean - b.mean).abs(),
    lessThanOrEqualTo(max(4.5 * error, 1e-9)),
    reason: reason,
  );
  if (a.variance > 0 && b.variance > 0 && stepped.length >= 40) {
    expect(b.variance / a.variance, inInclusiveRange(1 / 3, 3), reason: reason);
  }
}

/// What a resume produced, per run.
class _Outcome {
  _Outcome(this.before, this.after, this.timeAway);

  final GlobalState before;
  final GlobalState after;
  final TimeAway timeAway;

  int gained(MelvorId item) =>
      timeAway.changes.inventoryChanges.counts[item] ?? 0;

  int xp(Skill skill) => after.skillState(skill).xp;
}

List<_Outcome> _resumes(
  GlobalState state,
  Duration away, {
  required bool batch,
  required int runs,
}) => [
  for (var seed = 0; seed < runs; seed++)
    () {
      final (timeAway, after) = consumeManyTicks(
        state,
        ticksFromDuration(away),
        random: Random(seed * 7919 + (batch ? 1 : 0)),
        batch: batch,
      );
      return _Outcome(state, after, timeAway);
    }(),
];

void main() {
  setUpAll(loadTestRegistries);

  GlobalState save(String tree, BenchSave which) => buildSave(
    testRegistries,
    findAction(testRegistries, BenchCase('woodcutting', tree)),
    which,
  );

  const birdNest = MelvorId('melvorD:Bird_Nest');
  const token = MelvorId('melvorD:Mastery_Token_Woodcutting');

  group('batched woodcutting matches stepping', () {
    for (final (tree, which, hours, runs) in [
      ('Normal Tree', BenchSave.empty, 6, 40),
      ('Normal Tree', BenchSave.lateGame, 3, 40),
      ('Yew Tree', BenchSave.lateGame, 3, 40),
    ]) {
      test('$tree, ${which.name} save, ${hours}h', () {
        final state = save(tree, which);
        final action =
            findAction(testRegistries, BenchCase('woodcutting', tree))
                as SkillAction;
        final away = Duration(hours: hours);
        final stepped = _resumes(state, away, batch: false, runs: runs);
        final batched = _resumes(state, away, batch: true, runs: runs);

        final logs = action.recipe.outputs.keys.single;
        for (final item in [logs, birdNest, token]) {
          _expectSameMean(
            '$item',
            [for (final o in stepped) o.gained(item)],
            [for (final o in batched) o.gained(item)],
          );
        }
        for (final skill in [
          Skill.woodcutting,
          Skill.summoning,
          Skill.firemaking,
        ]) {
          _expectSameMean(
            '$skill XP',
            [for (final o in stepped) o.xp(skill)],
            [for (final o in batched) o.xp(skill)],
          );
        }
        _expectSameMean(
          'mastery XP',
          [for (final o in stepped) o.after.actionState(action.id).masteryXp],
          [for (final o in batched) o.after.actionState(action.id).masteryXp],
        );
        _expectSameMean(
          'tablets left',
          [
            for (final o in stepped)
              o.after.equipment.summonCounts[EquipmentSlot.summon1] ?? 0,
          ],
          [
            for (final o in batched)
              o.after.equipment.summonCounts[EquipmentSlot.summon1] ?? 0,
          ],
        );
        final potionId = state.selectedPotions[Skill.woodcutting.id];
        if (potionId != null) {
          _expectSameMean(
            'potions used',
            [for (final o in stepped) o.gained(potionId)],
            [for (final o in batched) o.gained(potionId)],
          );
        }
        // The action keeps running, at the same point of its interval.
        for (final o in batched) {
          expect(o.after.activeActivity, isNotNull);
          expect(
            o.after.actionState(action.id).cumulativeTicks,
            stepped.first.after.actionState(action.id).cumulativeTicks,
          );
        }
      });
    }

    test('rare drops come out as often batched as stepped', () {
      // A bird nest is about 0.5% per completion on a fresh save; over a
      // day that is a few dozen, and the counts must agree.
      final state = save('Normal Tree', BenchSave.empty);
      const away = Duration(hours: 24);
      final stepped = _resumes(state, away, batch: false, runs: 30);
      final batched = _resumes(state, away, batch: true, runs: 30);
      _expectSameMean(
        'nests',
        [for (final o in stepped) o.gained(birdNest)],
        [for (final o in batched) o.gained(birdNest)],
      );
    });

    test('pets are found as often batched as stepped', () {
      // Raise the pet chance so a short run finds it often enough to
      // compare: count the runs that found the woodcutting pet.
      final state = save('Normal Tree', BenchSave.empty);
      final pets = state.lockedSkillPets(Skill.woodcutting);
      expect(pets, isNotEmpty);
      const away = Duration(hours: 24);
      int found(List<_Outcome> outcomes) => outcomes
          .where((o) => o.after.unlockedPets.contains(pets.first.id))
          .length;
      final stepped = _resumes(state, away, batch: false, runs: 60);
      final batched = _resumes(state, away, batch: true, runs: 60);
      _expectSameMean(
        'pet found',
        [
          for (final o in stepped) found([o]),
        ],
        [
          for (final o in batched) found([o]),
        ],
      );
    });
  });

  group('modifiers the batch models', () {
    test('arrow shafts come out as often batched as stepped', () {
      const shafts = MelvorId('melvorF:Arrow_Shafts');
      final state = save(
        'Normal Tree',
        BenchSave.empty,
      ).copyWith(equipment: ringWithModifier('woodcuttingArrowShaftChance', 5));
      const away = Duration(hours: 6);
      final stepped = _resumes(state, away, batch: false, runs: 40);
      final batched = _resumes(state, away, batch: true, runs: 40);
      final steppedShafts = [for (final o in stepped) o.gained(shafts)];
      expect(steppedShafts.any((n) => n > 0), isTrue);
      _expectSameMean('arrow shafts', steppedShafts, [
        for (final o in batched) o.gained(shafts),
      ]);
    });

    test('signet halves replace the ring while allowed', () {
      const ring = MelvorId('melvorD:Gold_Topaz_Ring');
      const half = MelvorId('melvorD:Signet_Ring_Half_A');
      final state = save(
        'Normal Tree',
        BenchSave.empty,
      ).copyWith(equipment: ringWithModifier('allowSignetDrops', 1));
      const away = Duration(hours: 24 * 7);
      final stepped = _resumes(state, away, batch: false, runs: 10);
      final batched = _resumes(state, away, batch: true, runs: 10);
      for (final o in [...stepped, ...batched]) {
        expect(o.gained(ring), 0);
      }
      _expectSameMean(
        'signet halves',
        [for (final o in stepped) o.gained(half)],
        [for (final o in batched) o.gained(half)],
      );
    });
  });

  test('a stepped completion reads only modifiers the batch knows', () {
    for (final which in BenchSave.values) {
      final state = save('Normal Tree', which);
      final names = <String>{};
      ModifierProvider.debugOnLookup = (name, _) => names.add(name);
      try {
        final builder = StateUpdateBuilder(state);
        final action =
            findAction(
                  testRegistries,
                  const BenchCase('woodcutting', 'Normal Tree'),
                )
                as SkillAction;
        completeAction(builder, action, random: Random(1));
      } finally {
        ModifierProvider.debugOnLookup = null;
      }
      final known = {
        ...batchedWoodcuttingModifiers,
        ...zeroOnlyWoodcuttingModifiers,
      };
      expect(
        names.difference(known),
        isEmpty,
        reason:
            'A woodcutting completion reads modifiers the batch does not '
            'know: model them in woodcutting_batch.dart or list them as '
            'not modeled.',
      );
    }
  });

  test('currencyGainBasedOnProduct scoped to a currency steps', () {
    // Skill.addCurrencyFromPrimaryProductGain asks the modifier with the
    // product's currency, so a GP-scoped entry pays on every log; the
    // batch does not model it and must see it to step.
    final action =
        findAction(
              testRegistries,
              const BenchCase('woodcutting', 'Normal Tree'),
            )
            as WoodcuttingTree;
    int batched(GlobalState state) => batchWoodcutting(
      StateUpdateBuilder(state, batchCompletions: true),
      action,
      ticksFromDuration(const Duration(hours: 1)),
      Random(1),
    );
    final state = save('Normal Tree', BenchSave.lateGame);
    expect(batched(state), greaterThan(0));
    final paid = state.copyWith(
      equipment: ringWithModifier(
        'currencyGainBasedOnProduct',
        10,
        scope: const ModifierScope(currencyId: MelvorId('melvorD:GP')),
      ),
    );
    expect(batched(paid), 0);
  });

  test('batches stop before a level up and step it', () {
    // A fresh save levels up within minutes: the level-ups still happen at
    // exactly the XP stepping would reach.
    final state = save('Normal Tree', BenchSave.empty);
    final (_, stepped) = consumeManyTicks(
      state,
      ticksFromDuration(const Duration(hours: 2)),
      random: Random(1),
      batch: false,
    );
    final (_, batched) = consumeManyTicks(
      state,
      ticksFromDuration(const Duration(hours: 2)),
      random: Random(1),
    );
    expect(
      batched.skillState(Skill.woodcutting).xp,
      stepped.skillState(Skill.woodcutting).xp,
    );
    expect(
      batched.skillState(Skill.woodcutting).skillLevel,
      stepped.skillState(Skill.woodcutting).skillLevel,
    );
  });

  test('a short stretch is stepped, not batched', () {
    final state = save('Normal Tree', BenchSave.empty);
    final builder = StateUpdateBuilder(state, batchCompletions: true);
    final action =
        findAction(
              testRegistries,
              const BenchCase('woodcutting', 'Normal Tree'),
            )
            as WoodcuttingTree;
    // Fewer ticks than minBatchCompletions completions.
    expect(batchWoodcutting(builder, action, 100, Random(1)), 0);
  });
}
