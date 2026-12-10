/// Shared helpers for the batched-versus-stepped tests.
library;

import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import '../../tool/benchmark/resume_benchmark.dart';

/// Mean and variance of a sample.
({double mean, double variance}) moments(List<num> xs) {
  final mean = xs.fold<double>(0, (a, b) => a + b) / xs.length;
  final variance =
      xs.fold<double>(0, (a, b) => a + (b - mean) * (b - mean)) /
      (xs.length - 1);
  return (mean: mean, variance: variance);
}

/// Expects two samples to come from the same distribution: the same mean,
/// within 4.5 standard errors, and, for counts large enough to be roughly
/// normal, variances within a factor of 4 (past the 99.99% range of the
/// ratio of two 30-run sample variances). Every run is seeded, so this is
/// deterministic.
void expectSameDistribution(String what, List<num> stepped, List<num> batched) {
  final a = moments(stepped);
  final b = moments(batched);
  final error = sqrt(a.variance / stepped.length + b.variance / batched.length);
  final reason =
      '$what: stepped mean ${a.mean} (var ${a.variance}), '
      'batched mean ${b.mean} (var ${b.variance})';
  expect(
    (a.mean - b.mean).abs(),
    // Mastery XP is fractional: a batch adds k * perAction where stepping
    // adds perAction k times, so allow for the float rounding between them.
    lessThanOrEqualTo(max(4.5 * error, 1e-9 * max(1, a.mean.abs()))),
    reason: reason,
  );
  // Fractional mastery XP leaves float-rounding noise even where both runs
  // are deterministic; that is no variance to compare.
  final noise = pow(1e-9 * max(1, a.mean.abs()), 2);
  if (a.variance > noise && b.variance > noise && a.mean >= 5 && b.mean >= 5) {
    expect(b.variance / a.variance, inInclusiveRange(1 / 4, 4), reason: reason);
  }
}

/// What a resume produced, per run.
class ResumeOutcome {
  ResumeOutcome(this.after, this.timeAway);

  final GlobalState after;
  final TimeAway timeAway;

  Map<MelvorId, int> get items => timeAway.changes.inventoryChanges.counts;

  int gained(MelvorId item) => items[item] ?? 0;

  double xp(Skill skill) => after.skillState(skill).xp;
}

List<ResumeOutcome> resumes(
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
      return ResumeOutcome(after, timeAway);
    }(),
];

/// Expects batched and stepped resumes of [state] to give the same
/// distribution of every item, every skill's XP, the action's mastery XP,
/// tablets, currencies and every mining rock's state.
void expectSameResumes(
  GlobalState state,
  SkillAction action,
  Duration away, {
  int runs = 30,
}) {
  // A found pet speeds up the rest of the run (the Crafting pet cuts its
  // interval): a rare event with a large effect that 30 runs cannot compare.
  // The pet test compares how often pets are found; here they are all found.
  final withPets = state.copyWith(
    unlockedPets: {for (final pet in state.registries.pets.pets) pet.id},
  );
  final stepped = resumes(withPets, away, batch: false, runs: runs);
  final batched = resumes(withPets, away, batch: true, runs: runs);
  void compare(String what, num Function(ResumeOutcome) measure) =>
      expectSameDistribution(
        what,
        [for (final o in stepped) measure(o)],
        [for (final o in batched) measure(o)],
      );

  final items = {
    for (final o in [...stepped, ...batched]) ...o.items.keys,
  };
  for (final item in items) {
    compare('$item', (o) => o.gained(item));
  }
  for (final skill in Skill.values) {
    compare('$skill XP', (o) => o.xp(skill));
  }
  compare('mastery XP', (o) => o.after.actionState(action.id).masteryXp);
  compare(
    'tablets left',
    (o) => o.after.equipment.summonCounts[EquipmentSlot.summon1] ?? 0,
  );
  for (final currency in Currency.values) {
    compare('$currency', (o) => o.after.currency(currency));
  }
  for (final rock in state.registries.mining.actions) {
    MiningState rockOf(ResumeOutcome o) =>
        o.after.miningState.rockState(rock.id.localId);
    compare('${rock.id} vein HP', (o) => rockOf(o).veinHp);
    compare('${rock.id} HP lost', (o) => rockOf(o).totalHpLost);
    compare('${rock.id} regen timer', (o) => rockOf(o).hpRegenTicksRemaining);
    compare('${rock.id} respawn', (o) => rockOf(o).respawnTicksRemaining ?? 0);
  }
  // The action keeps running.
  for (final o in batched) {
    expect(o.after.activeActivity, isNotNull);
  }
}

/// One batched action, by skill and name.
const batchedCases = [
  BenchCase('woodcutting', 'Normal Tree'),
  BenchCase('woodcutting', 'Yew Tree'),
  BenchCase('firemaking', 'Burn Normal Logs'),
  BenchCase('firemaking', 'Burn Magic Logs'),
  BenchCase('cooking', 'Shrimp'),
  BenchCase('cooking', 'Swordfish'),
  BenchCase('thieving', 'Man'),
  BenchCase('thieving', 'Golbin'),
  BenchCase('fishing', 'Raw Shrimp'),
  BenchCase('fishing', 'Raw Lobster'),
  // Barbarian Fishing also trains Strength.
  BenchCase('fishing', 'Leaping Trout'),
  BenchCase('mining', 'Copper'),
  BenchCase('mining', 'Rune Essence'),
  // A Throne of the Herald ore: its swings find gem veins.
  BenchCase('mining', 'Corundumite'),
  BenchCase('smithing', 'Bronze Bar'),
  BenchCase('fletching', 'Bronze Arrows'),
  BenchCase('crafting', 'Leather Gloves'),
  BenchCase('herblore', 'Melee Accuracy Potion'),
  BenchCase('runecrafting', 'Air Rune'),
  BenchCase('astrology', 'Deedree'),
  BenchCase('summoning', 'Summoning Familiar Golbin Thief'),
];

/// Registries with every expansion, so the tests and the modifier guard
/// reach code only an expansion enables (Astrology's meteorites). Call
/// [loadBatchRegistries] first.
late Registries batchRegistries;

/// Loads [batchRegistries].
Future<void> loadBatchRegistries() async {
  batchRegistries = await loadCachedRegistries(
    expansions: Expansion.values.toSet(),
  );
}

/// The action of [c].
SkillAction actionFor(BenchCase c) =>
    findAction(batchRegistries, c) as SkillAction;

/// A save of [which] kind running [c].
GlobalState saveFor(BenchCase c, BenchSave which) =>
    buildSave(batchRegistries, actionFor(c), which);

/// Whether [c] is a gathering skill (no inputs).
bool isGathering(BenchCase c) =>
    const {'woodcutting', 'fishing', 'mining'}.contains(c.skill);

/// [state] with [action]'s food already in the food slots if it is a cook:
/// a late-game save auto-equips cooked food, and food that would take an
/// empty slot is stepped until it has one.
GlobalState withCookedFoodEquipped(GlobalState state, SkillAction action) {
  if (action is! CookingAction) return state;
  var equipment = state.equipment;
  for (final id in [action.productId, ?action.perfectCookId]) {
    equipment = equipment.equipFood(
      ItemStack(batchRegistries.items.byId(id), count: 1),
    );
  }
  return state.copyWith(equipment: equipment);
}
