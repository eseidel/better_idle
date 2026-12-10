import 'dart:math';

import 'package:logic/src/data/astrology.dart';
import 'package:logic/src/data/mining.dart';
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/types/modifier_names.dart';

/// Percent chance per mining swing to find a gem vein, before choosing its
/// size: 200/375% raised by `gemVeinChance` (Melvor:
/// `Mining.rollRandomHPForGemVein`).
double gemVeinChance(ModifierAccessors modifiers) =>
    (200 / 375) * (1 + modifiers.gemVeinChance / 100);

/// Rolls for a gem vein after a swing at [rock]; a found vein adds HP to a
/// gem vein picked by weight (Melvor: `Mining.rollForRandomGemVein`).
///
/// A small vein (5 in 8) adds 6–15 HP, a medium one (2 in 8) 11–25 HP and
/// a large one (1 in 8) 21–60 HP.
void rollForGemVein(
  StateUpdateBuilder builder,
  MiningAction rock,
  ModifierAccessors modifiers,
  Random random,
) {
  if (!rock.givesGemVeins) return;
  if (random.nextDouble() * 100 >= gemVeinChance(modifiers)) return;
  final veins = builder.registries.mining.gemVeins.toList();
  if (veins.isEmpty) return;

  final size = random.nextInt(8);
  final hp = switch (size) {
    < 5 => 6 + random.nextInt(10),
    < 7 => 11 + random.nextInt(15),
    _ => 21 + random.nextInt(40),
  };

  final totalWeight = veins.fold(0, (sum, v) => sum + v.gemVeinWeight);
  var roll = random.nextInt(totalWeight);
  for (final vein in veins) {
    roll -= vein.gemVeinWeight;
    if (roll < 0) {
      builder.addVeinHp(vein, hp);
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
  builder.addVeinHp(meteorite, 5 + random.nextInt(20));
}
