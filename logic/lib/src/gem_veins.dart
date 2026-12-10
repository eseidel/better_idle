import 'dart:math';

import 'package:logic/src/data/mining.dart';

/// The chance, in percent, that a swing finds a gem vein before modifiers:
/// 200/375%, about 1 in 188 (Melvor: `Mining.rollRandomHPForGemVein`).
const double baseGemVeinChancePercent = 200 / 375;

/// The HP ranges of a found vein's three sizes, in Melvor's 5:2:1 odds.
typedef GemVeinHpRanges = ({
  (int, int) small,
  (int, int) medium,
  (int, int) large,
});

/// Gem veins hold 6-15, 11-25 or 21-60 HP (Melvor:
/// `Mining.rollRandomHPForGemVein`).
const GemVeinHpRanges gemVeinHp = (
  small: (6, 15),
  medium: (11, 25),
  large: (21, 60),
);

/// Abyssal gem veins hold 3-5, 6-10 or 11-20 HP (Melvor:
/// `Mining.rollRandomHPForAbyssalGemVein`).
const GemVeinHpRanges abyssalGemVeinHp = (
  small: (3, 5),
  medium: (6, 10),
  large: (11, 20),
);

/// Rolls whether one swing finds a vein and, if so, how much HP it holds.
///
/// [chanceModifier] is `gemVeinChance` or `abyssalGemVeinChanceIncrease`,
/// which scale the base chance by percent. Returns 0 when nothing is found.
int rollGemVeinHp(
  Random random, {
  required int chanceModifier,
  required GemVeinHpRanges hp,
}) {
  final chance = baseGemVeinChancePercent * (1 + chanceModifier / 100);
  if (random.nextDouble() * 100 >= chance) return 0;
  final sizeRoll = random.nextInt(8);
  final (lo, hi) = sizeRoll < 5
      ? hp.small
      : sizeRoll < 7
      ? hp.medium
      : hp.large;
  return lo + random.nextInt(hi - lo + 1);
}

/// A vein found by one swing: the rock it fills and the HP it adds.
typedef FoundVein = ({MiningAction rock, int hp});

/// Rolls the gem vein and abyssal gem vein a swing on [mined] can find
/// (Melvor: `Mining.postAction`). Rocks that roll neither consume no
/// randomness.
List<FoundVein> rollGemVeins(
  MiningAction mined,
  MiningRegistry mining,
  Random random, {
  required int gemVeinChance,
  required int abyssalGemVeinChance,
}) {
  final found = <FoundVein>[];
  if (mined.rollsGemVeins) {
    final hp = rollGemVeinHp(
      random,
      chanceModifier: gemVeinChance,
      hp: gemVeinHp,
    );
    final rock = hp > 0 ? mining.pickGemVeinRock(random) : null;
    if (rock != null) found.add((rock: rock, hp: hp));
  }
  if (mined.rollsAbyssalGemVeins) {
    final hp = rollGemVeinHp(
      random,
      chanceModifier: abyssalGemVeinChance,
      hp: abyssalGemVeinHp,
    );
    final rock = hp > 0 ? mining.pickAbyssalGemVeinRock(random) : null;
    if (rock != null) found.add((rock: rock, hp: hp));
  }
  return found;
}
