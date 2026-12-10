/// What growing a crop yields, per plot and per tick, measured on the engine.
///
/// Farming is not an active action: a crop grows in a plot while the player
/// does something else, so its rates are per plot and the number of plots
/// bounds them, not the player's time. A measurement plants, grows and
/// harvests the crop on the engine ([GlobalState.plantCrop], [consumeTicks],
/// [GlobalState.harvestCrop]) many times from one canonical state, so every
/// rule the engine has (growth chance and compost, quantity, seed return,
/// mastery, plant XP for trees, the abyssal seed refund) is in the rates
/// without a second model.
library;

import 'dart:math';

import 'package:logic/src/consume_ticks.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/data/xp.dart';
import 'package:logic/src/solver/analysis/measured_rates.dart' show RateKey;
import 'package:logic/src/state.dart';
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/township_state.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:meta/meta.dart';

/// Expected flows of keeping one plot growing [crop], per tick.
@immutable
class CropRates {
  const CropRates({
    required this.crop,
    required this.compost,
    required this.growthTicks,
    required this.xpPerPlotTick,
    required this.masteryXpPerPlotTick,
    required this.madePerPlotTick,
    required this.usedPerPlotTick,
  });

  /// The crop grown.
  final FarmingCrop crop;

  /// The compost put on the plot before each planting, or null for none.
  final Item? compost;

  /// Ticks from planting to harvest.
  final int growthTicks;

  /// Farming XP per plot per tick, from planting and harvesting.
  final double xpPerPlotTick;

  /// Mastery XP for [crop] per plot per tick.
  final double masteryXpPerPlotTick;

  /// Items gained per plot per tick: the product, seeds given back, tokens.
  final Map<MelvorId, double> madePerPlotTick;

  /// Items spent per plot per tick: the seeds planted and the compost.
  final Map<MelvorId, double> usedPerPlotTick;
}

/// Measures and caches crop rates for one set of game data.
class FarmingRateOracle {
  /// The oracle for [registries].
  factory FarmingRateOracle.of(Registries registries) =>
      _byRegistries[registries] ??= FarmingRateOracle._();

  FarmingRateOracle._();

  static final _byRegistries = Expando<FarmingRateOracle>('FarmingRates');

  /// Harvests per measurement, each from the canonical state.
  static const harvests = 200;

  /// Fixed seed so that a measurement is a function of its key.
  static const _seed = 0xfa53;

  final Map<(RateKey, MelvorId?), CropRates> _cache = {};

  /// Expected flows of growing [crop] in one plot from [state], composting
  /// each planting with [compost] up to the plot's limit when given.
  ///
  /// Like [RateKey]'s measurements, this depends on the crop's mastery band,
  /// the pool checkpoints and what makes modifiers, not on the Farming
  /// level, so one measurement serves every level.
  CropRates ratesFor(GlobalState state, FarmingCrop crop, {Item? compost}) =>
      _cache.putIfAbsent((
        RateKey(state, crop, includeLevel: false),
        compost?.id,
      ), () => _measure(state, crop, compost));

  static CropRates _measure(
    GlobalState state,
    FarmingCrop crop,
    Item? compost,
  ) {
    final random = Random(_seed);
    final canonical = _canonical(state, crop);
    final plot = state.registries.farming
        .plotsForCategory(crop.categoryId)
        .first
        .id;
    final compostPerPlanting = compost == null
        ? 0
        : maxPlotCompost ~/ (compost.compostValue ?? maxPlotCompost);
    final seedsPerPlanting = canonical.cropSeedCost(crop);
    final items = state.registries.items;
    var stock = Inventory.empty(
      items,
    ).adding(ItemStack(items.byId(crop.seedId), count: seedsPerPlanting));
    if (compost != null) {
      stock = stock.adding(ItemStack(compost, count: compostPerPlanting));
    }
    final start = canonical.copyWith(
      inventory: stock,
      unlockedPlots: {...canonical.unlockedPlots, plot},
      plotStates: {...canonical.plotStates}..remove(plot),
    );

    var xp = 0;
    var masteryXp = 0.0;
    var compostKept = 0;
    final made = <MelvorId, int>{};
    for (var i = 0; i < harvests; i++) {
      var s = start;
      for (var c = 0; c < compostPerPlanting; c++) {
        s = s.applyCompost(plot, compost!);
      }
      s = s.plantCrop(plot, crop);
      // The last tick of growth, where the crop lives or dies.
      s = s.copyWith(
        plotStates: {
          ...s.plotStates,
          plot: s.plotStates[plot]!.copyWith(growthTicksRemaining: 1),
        },
      );
      final grower = StateUpdateBuilder(s);
      consumeTicks(grower, 1, random: random);
      final (harvested, _) = grower.build().harvestCrop(plot, random);
      xp +=
          harvested.skillState(Skill.farming).xp -
          start.skillState(Skill.farming).xp;
      masteryXp +=
          harvested.actionState(crop.id).masteryXp -
          start.actionState(crop.id).masteryXp;
      for (final stack in harvested.inventory.items) {
        made[stack.item.id] = (made[stack.item.id] ?? 0) + stack.count;
      }
      // Compost the plot keeps serves the next planting.
      if (harvested.plotStates[plot]?.compostItems.isNotEmpty ?? false) {
        compostKept += compostPerPlanting;
      }
    }

    final growthTicks = canonical.cropGrowthTicks(crop);
    final plotTicks = (harvests * growthTicks).toDouble();
    double perPlotTick(num total) => total / plotTicks;
    return CropRates(
      crop: crop,
      compost: compost,
      growthTicks: growthTicks,
      xpPerPlotTick: perPlotTick(xp),
      masteryXpPerPlotTick: perPlotTick(masteryXp),
      madePerPlotTick: {
        for (final MapEntry(:key, :value) in made.entries)
          key: perPlotTick(value),
      },
      usedPerPlotTick: {
        crop.seedId: perPlotTick(harvests * seedsPerPlanting),
        if (compost != null)
          compost.id: perPlotTick(harvests * compostPerPlanting - compostKept),
      },
    );
  }

  /// [state] as a measurement starts from it: Farming XP at the start of its
  /// level, the crop's mastery in the middle of its band, nothing in the
  /// bank, no Township.
  static GlobalState _canonical(GlobalState state, FarmingCrop crop) {
    final skillState = state.skillState(Skill.farming);
    final actionState = state.actionState(crop.id);
    final masteryLevel = min(
      RateKey.masteryBandStart(actionState.masteryLevel) +
          RateKey.masteryBand ~/ 2,
      masteryLevelCap,
    );
    return state.copyWith(
      skillStates: {
        ...state.skillStates,
        Skill.farming: skillState.copyWith(
          xp: startXpForLevel(skillState.skillLevel),
        ),
      },
      actionStates: {
        ...state.actionStates,
        crop.id: actionState.copyWith(
          masteryXp: startXpForLevel(masteryLevel).toDouble(),
        ),
      },
      township: const TownshipState.empty(),
    );
  }
}

/// The compost a plot holds at most; at this much a crop always survives
/// (Farming.compostPlot).
const maxPlotCompost = 50;
