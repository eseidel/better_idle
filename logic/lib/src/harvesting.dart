import 'dart:math';

import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/harvesting.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/harvesting_state.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/tick.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:logic/src/types/modifier_provider.dart';

/// A vein's maximum intensity before modifiers
/// (`Harvesting.baseVeinIntensity`).
const baseVeinIntensity = 28800;

/// The percent chance of a vein's unique product on a harvest at full
/// intensity (`Harvesting.baseUniqueProductChance`).
const baseUniqueProductChance = 0.1;

/// The intensity percents at which a harvest yields 2, 3 and 4 times the
/// base quantity (`Harvesting.hpCheckpoints`).
const harvestingQuantityCheckpoints = [40, 80, 100];

/// A vein's maximum intensity with [maxIntensityPercent], the
/// maxHarvestingIntensity modifier (`Harvesting.getVeinMaxIntensity`).
int maxVeinIntensity(num maxIntensityPercent) =>
    max(1, (baseVeinIntensity * (1 + maxIntensityPercent / 100)).floor());

/// How many times the base quantity a harvest at [intensity] of [maximum]
/// yields (`Harvesting.getVeinBaseRewardQuantity`).
int veinQuantityMultiplier({required int intensity, required int maximum}) {
  var multiplier = 1;
  for (final checkpoint in harvestingQuantityCheckpoints) {
    if (intensity >= (maximum * checkpoint / 100).floor()) multiplier++;
  }
  return multiplier;
}

/// The percent chance of a vein's unique product at full intensity, raised
/// by harvestingUniqueProductChance (`Harvesting.uniqueProductChance`).
double uniqueProductChance(num uniqueProductChanceModifier) =>
    baseUniqueProductChance * (1 + max(0, uniqueProductChanceModifier) / 100);

/// Harvesting's questions about veins.
extension HarvestingQueries on GlobalState {
  ModifierProvider harvestingModifiers(HarvestingVein vein) =>
      createActionModifierProvider(
        vein,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      );

  /// [vein]'s maximum intensity under the current modifiers.
  int veinMaxIntensity(HarvestingVein vein) => maxVeinIntensity(
    harvestingModifiers(vein).maxHarvestingIntensity(actionId: vein.id.localId),
  );

  /// [vein]'s intensity, never above its current maximum
  /// (`Harvesting.updateVeinMaxIntensity` clamps it when the maximum falls).
  int veinIntensity(HarvestingVein vein) =>
      min(harvesting.intensity(vein.id.localId), veinMaxIntensity(vein));

  /// [vein]'s intensity as a percent of its maximum.
  double veinIntensityPercent(HarvestingVein vein) =>
      veinIntensity(vein) / veinMaxIntensity(vein) * 100;
}

/// The outcome of one harvest, before it is applied.
typedef HarvestRoll = ({HarvestingProduct product, int quantity, bool unique});

/// Rolls one harvest of [vein] at [intensity] of [maximum]
/// (`Harvesting.actionRewards`): a product by weight, which yields its base
/// quantity times the intensity multiplier if the vein is intense enough
/// for it (else 0), and at full intensity a chance of the unique product.
HarvestRoll rollHarvest(
  HarvestingVein vein, {
  required int intensity,
  required int maximum,
  required ModifierAccessors modifiers,
  required Random random,
}) {
  var pick = random.nextInt(vein.totalProductWeight);
  var product = vein.products.first;
  for (final candidate in vein.products) {
    if (pick < candidate.weight) {
      product = candidate;
      break;
    }
    pick -= candidate.weight;
  }
  final percent = intensity / maximum * 100;
  var quantity = 0;
  if (product.minIntensityPercent <= percent) {
    quantity =
        vein.baseQuantity *
        veinQuantityMultiplier(intensity: intensity, maximum: maximum);
    if (random.nextDouble() * 100 < vein.doublingChance(modifiers)) {
      quantity *= 2;
    }
  }
  final unique =
      intensity >= maximum &&
      random.nextDouble() * 100 <
          uniqueProductChance(modifiers.harvestingUniqueProductChance);
  return (product: product, quantity: quantity, unique: unique);
}

/// What the Imp + Devil synergy does to one harvest
/// (`Harvesting.IMP_DEVIL_TABLE`, weighed 5 / 25 / 30 / 40).
enum ImpDevilResult {
  /// The harvest is unchanged.
  unchanged(1),

  /// The harvest gives no items (it still grants XP).
  noItems(0),

  /// The harvest gives three times the items.
  tripleItems(3),

  /// The harvest also pays Abyssal Pieces: twice the Harvesting level,
  /// after the skill's currency modifiers.
  abyssalPieces(1);

  const ImpDevilResult(this.itemMultiplier);

  /// What the harvest's product and unique product are multiplied by.
  final int itemMultiplier;

  /// Rolls the synergy, or [unchanged] without it (drawing nothing).
  static ImpDevilResult roll(ModifierAccessors modifiers, Random random) {
    if (modifiers.summoningSynergyImpDevil <= 0) return unchanged;
    final roll = random.nextInt(100);
    if (roll < 5) return unchanged;
    if (roll < 30) return noItems;
    if (roll < 60) return tripleItems;
    return abyssalPieces;
  }
}

/// A vein's intensity after a harvest (`Harvesting.postAction`): one more,
/// plus flatHarvestingIntensity, doubled on a doubleHarvestingIntensityChance
/// roll, up to [maximum].
int intensityAfterHarvest(
  int intensity, {
  required int maximum,
  required ModifierAccessors modifiers,
  required Random random,
}) {
  var increase = 1 + modifiers.flatHarvestingIntensity;
  if (random.nextDouble() * 100 < modifiers.doubleHarvestingIntensityChance) {
    increase *= 2;
  }
  return min(maximum, intensity + max(0, increase));
}

/// Runs the passive decay clock for [ticks] (`Harvesting.reduceVeinIntensity`):
/// every 20 seconds each vein other than [activeVein] loses one intensity,
/// down to minimumHarvestingIntensity percent of its maximum, unless
/// noHarvestingIntensityDecay holds for it (mastery 90).
HarvestingState decayHarvesting(
  GlobalState state,
  Tick ticks, {
  ActionId? activeVein,
}) {
  final current = state.harvesting;
  if (current.isEmpty) return current;
  final elapsed = ticks + (harvestingDecayTicks - current.decayTicksRemaining);
  final steps = elapsed ~/ harvestingDecayTicks;
  final remaining = harvestingDecayTicks - elapsed % harvestingDecayTicks;
  if (steps == 0) return current.copyWith(decayTicksRemaining: remaining);

  final intensities = <MelvorId, int>{};
  for (final MapEntry(key: veinId, value: intensity)
      in current.intensities.entries) {
    final vein = state.registries.harvesting.byId(veinId);
    if (vein == null) continue;
    if (vein.id == activeVein) {
      intensities[veinId] = intensity;
      continue;
    }
    final modifiers = state.harvestingModifiers(vein);
    if (modifiers.noHarvestingIntensityDecay(actionId: veinId) > 0) {
      intensities[veinId] = intensity;
      continue;
    }
    final maximum = state.veinMaxIntensity(vein);
    final floor = (maximum * modifiers.minimumHarvestingIntensity / 100)
        .floor();
    final decayed = intensity > floor
        ? max(floor, intensity - steps)
        : intensity;
    if (decayed > 0) intensities[veinId] = decayed;
  }
  return HarvestingState(
    intensities: intensities,
    decayTicksRemaining: remaining,
  );
}
