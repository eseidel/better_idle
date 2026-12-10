import 'dart:math';

import 'package:logic/src/data/actions.dart' show Skill;
import 'package:logic/src/data/astrology.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/mining.dart';
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/types/modifier_names.dart';

/// A vein's HP for each size, as inclusive ranges.
typedef VeinSizes = ({(int, int) small, (int, int) medium, (int, int) large});

/// Gem veins: 6–15, 11–25 or 21–60 HP (Melvor:
/// `Mining.rollRandomHPForGemVein`).
const VeinSizes gemVeinSizes = (
  small: (6, 15),
  medium: (11, 25),
  large: (21, 60),
);

/// Abyssal gem veins: 3–5, 6–10 or 11–20 HP (Melvor:
/// `Mining.rollRandomHPForAbyssalGemVein`).
const VeinSizes abyssalGemVeinSizes = (
  small: (3, 5),
  medium: (6, 10),
  large: (11, 20),
);

/// Percent chance per mining swing to find a gem vein, before choosing its
/// size: 200/375% raised by `gemVeinChance` (Melvor:
/// `Mining.rollRandomHPForGemVein`).
double gemVeinChance(ModifierAccessors modifiers) =>
    _veinChance(modifiers.gemVeinChance);

/// Percent chance per mining swing at an abyssal ore to find an abyssal gem
/// vein: 200/375% raised by `abyssalGemVeinChanceIncrease` (Melvor:
/// `Mining.rollRandomHPForAbyssalGemVein`).
double abyssalGemVeinChance(ModifierAccessors modifiers) =>
    _veinChance(modifiers.abyssalGemVeinChanceIncrease);

double _veinChance(int increasePercent) =>
    (200 / 375) * (1 + increasePercent / 100);

/// A found vein is small 5 times in 8, medium 2 in 8 and large 1 in 8
/// (Melvor: `Mining.rollRandomHPForGemVein`): each size of [sizes] with its
/// weight out of [veinSizeWeight] and its HP range.
List<(int weight, int min, int max)> veinSizeOdds(VeinSizes sizes) => [
  (5, sizes.small.$1, sizes.small.$2),
  (2, sizes.medium.$1, sizes.medium.$2),
  (1, sizes.large.$1, sizes.large.$2),
];

/// The total weight of [veinSizeOdds].
const veinSizeWeight = 8;

/// Rolls for a gem vein after a swing at [rock]; a found vein adds HP to a
/// gem vein picked by weight (Melvor: `Mining.rollForRandomGemVein`).
/// Rocks of Into the Abyss's abyssal ores roll for an abyssal gem vein
/// instead (`Mining.rollForRandomAbyssalGemVein`).
///
/// A vein is small 5 times in 8, medium 2 in 8 and large 1 in 8; see
/// [gemVeinSizes] and [abyssalGemVeinSizes].
void rollForGemVein(
  StateUpdateBuilder builder,
  MiningAction rock,
  ModifierAccessors modifiers,
  Random random,
) {
  for (final roll in gemVeinRolls(builder.registries.mining, rock, modifiers)) {
    _rollForVein(builder, random, roll);
  }
}

/// One roll a mining swing makes for a vein: its percent `chance`, the
/// `sizes` it can be and the `veins` it may be, each with its weight.
typedef VeinRoll = ({
  double chance,
  VeinSizes sizes,
  List<(MiningAction vein, int weight)> veins,
});

/// The vein rolls a swing at [rock] makes, in order: a gem vein, then an
/// abyssal gem vein, for the rocks that give each.
List<VeinRoll> gemVeinRolls(
  MiningRegistry mining,
  MiningAction rock,
  ModifierAccessors modifiers,
) => [
  if (rock.givesGemVeins)
    (
      chance: gemVeinChance(modifiers),
      sizes: gemVeinSizes,
      veins: [for (final v in mining.gemVeins) (v, v.gemVeinWeight)],
    ),
  if (rock.givesAbyssalGemVeins)
    (
      chance: abyssalGemVeinChance(modifiers),
      sizes: abyssalGemVeinSizes,
      veins: [
        for (final v in mining.abyssalGemVeins) (v, v.abyssalGemVeinWeight),
      ],
    ),
];

void _rollForVein(StateUpdateBuilder builder, Random random, VeinRoll vein) {
  if (random.nextDouble() * 100 >= vein.chance) return;
  final candidates = vein.veins;
  if (candidates.isEmpty) return;

  // The weights of veinSizeOdds.
  final (low, high) = switch (random.nextInt(veinSizeWeight)) {
    < 5 => vein.sizes.small,
    < 7 => vein.sizes.medium,
    _ => vein.sizes.large,
  };
  final hp = low + random.nextInt(high - low + 1);

  final totalWeight = candidates.fold(0, (sum, v) => sum + v.$2);
  var roll = random.nextInt(totalWeight);
  for (final (rock, weight) in candidates) {
    roll -= weight;
    if (roll < 0) {
      builder.findVein(rock, hp, skill: Skill.mining);
      return;
    }
  }
}

/// Percent chance that studying [constellation] locates a meteorite: 0.25%
/// plus `meteoriteLocationChance`, or 0 for a constellation that can't
/// (Melvor: `Astrology.meteoriteChance`).
double meteoriteChance(
  AstrologyAction constellation,
  ModifierAccessors modifiers,
) {
  if (!constellation.canLocateMeteorites) return 0;
  return 0.25 + modifiers.meteoriteLocationChance;
}

/// Rolls for a meteorite after studying [constellation]; one adds 5–24 HP
/// to the Meteorite vein in Mining (Melvor: `Astrology.rollForMeteorite`
/// and `Mining.addMeteoriteVein`). Without Throne of the Herald there is no
/// Meteorite rock and nothing is rolled.
void rollForMeteorite(
  StateUpdateBuilder builder,
  AstrologyAction constellation,
  ModifierAccessors modifiers,
  Random random,
) {
  final meteorite = builder.registries.mining.meteorite;
  if (meteorite == null) return;
  final chance = meteoriteChance(constellation, modifiers);
  if (chance <= 0 || random.nextDouble() * 100 >= chance) return;
  builder.findVein(
    meteorite,
    meteoriteHp.min + random.nextInt(meteoriteHp.max - meteoriteHp.min + 1),
    skill: Skill.astrology,
  );
}

/// Percent chance that studying [constellation] locates a starfall: 0.1%
/// plus `starFallChance`, or 0 for a constellation that can't (Melvor:
/// `Astrology.starfallChance`).
double starfallChance(
  AstrologyAction constellation,
  ModifierAccessors modifiers,
) {
  if (!constellation.canLocateStarfalls) return 0;
  return 0.1 + modifiers.starFallChance;
}

/// A starfall vein and its HP for a large, medium and small starfall.
typedef StarfallVein = ({MelvorId rockId, VeinSizes sizes});

/// The rocks a starfall fills, each with its own HP ranges (Melvor:
/// `Mining.addAbyciteVein`, `addMysticiteVein`, `addEchociteVein`).
const List<StarfallVein> starfallVeins = [
  (
    rockId: MelvorId('melvorItA:Abycite'),
    sizes: (small: (20, 59), medium: (40, 119), large: (80, 199)),
  ),
  (
    rockId: MelvorId('melvorItA:Mysticite'),
    sizes: (small: (10, 29), medium: (20, 59), large: (30, 89)),
  ),
  (
    rockId: MelvorId('melvorItA:Echocite'),
    sizes: (small: (2, 6), medium: (4, 13), large: (6, 20)),
  ),
];

/// Rolls for a starfall after studying [constellation]. One starfall has a
/// single size (large at 0.875 and up, medium from 0.625, else small) and
/// adds HP to each of Abycite, Mysticite and Echocite (Melvor:
/// `Astrology.rollForStarfall`). Without Into the Abyss nothing is rolled.
void rollForStarfall(
  StateUpdateBuilder builder,
  AstrologyAction constellation,
  ModifierAccessors modifiers,
  Random random,
) {
  final chance = starfallChance(constellation, modifiers);
  if (chance <= 0 || random.nextDouble() * 100 >= chance) return;
  final size = random.nextDouble();
  for (final vein in starfallVeins) {
    final rock = builder.registries.mining.byId(vein.rockId);
    if (rock == null) continue;
    final (low, high) = size >= 0.875
        ? vein.sizes.large
        : size >= 0.625
        ? vein.sizes.medium
        : vein.sizes.small;
    builder.findVein(
      rock,
      low + random.nextInt(high - low + 1),
      skill: Skill.astrology,
    );
  }
}

/// The HP one located meteorite adds to the Meteorite vein, inclusive.
const ({int min, int max}) meteoriteHp = (min: 5, max: 24);
