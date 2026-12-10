/// Rates measured by running the engine, not derived by hand.
///
/// The solver used to compute an action's flows with its own model of the
/// game (`estimateRates`), which had to learn every engine feature a second
/// time and missed many: cooking's burn chance, thieving stealth modifiers,
/// preservation, interval modifiers other than the shop's. This measures
/// instead: it plays the action on the engine for a short window from a
/// canonical copy of the state and divides what changed by the ticks that
/// passed.
///
/// A measurement depends only on a [RateKey] (the action, its recipe, the
/// skill and mastery levels, the mastery pool checkpoint and the state that
/// makes modifiers), so results are cached per registries and the solver can
/// ask for the same rates many times at the cost of a map lookup.
library;

import 'dart:math';

import 'package:collection/collection.dart';
import 'package:logic/src/consume_ticks.dart';
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/data/xp.dart';
import 'package:logic/src/solver/analysis/estimate_rates.dart' show Rates;
import 'package:logic/src/state.dart';
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/township_state.dart';
import 'package:logic/src/types/health.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/modifier_provider.dart';
import 'package:logic/src/types/statistics.dart';
import 'package:logic/src/types/stunned.dart';
import 'package:logic/src/types/time_away.dart';
import 'package:meta/meta.dart';

/// What an action's measured rates depend on.
///
/// Levels and the pool checkpoint are values; the collections that build
/// modifiers (gear, pets, astrology, agility, potions, summoning) are
/// compared by identity, since solver states share them until one changes.
/// An identity miss only costs a re-measurement, never a wrong answer.
@immutable
class RateKey {
  RateKey(GlobalState state, SkillAction action)
    : actionId = action.id,
      recipeIndex = state.actionState(action.id).selectedRecipeIndex,
      skillLevel = state.skillState(action.skill).skillLevel,
      masteryLevel = masteryBandStart(
        state.actionState(action.id).masteryLevel,
      ),
      poolCheckpoints = _poolCheckpointsReached(state, action.skill),
      shopPurchases = state.shop.purchaseCounts,
      _identities = [
        state.equipment.gearSlots,
        state.unlockedPets,
        state.astrology,
        state.agility,
        state.selectedPotions,
        state.summoning,
        state.township,
      ];

  final ActionId actionId;
  final int? recipeIndex;
  final int skillLevel;

  /// The first mastery level of the band the action's mastery is in; the
  /// measurement plays from the middle of the band.
  final int masteryLevel;

  /// Mastery levels measured together. Mastery climbs fast (a level every
  /// few dozen completions early on) and moves most rates a little per level
  /// (thieving stealth, cooking success, rock HP), so one measurement per
  /// band keeps the count of measurements down at a small, bounded error.
  static const masteryBand = 5;

  /// The first level of [level]'s band.
  static int masteryBandStart(int level) => max(1, level - level % masteryBand);

  /// Mastery XP where the band after [level]'s starts, or null at the cap:
  /// the point the action's measured rates next change with mastery.
  static int? nextMasteryBandXp(int level) {
    final next = masteryBandStart(level) + masteryBand;
    return next <= masteryLevelCap ? startXpForLevel(next) : null;
  }

  final int poolCheckpoints;
  final Map<MelvorId, int> shopPurchases;
  final List<Object> _identities;

  static const _mapEquality = MapEquality<MelvorId, int>();

  static int _poolCheckpointsReached(GlobalState state, Skill skill) {
    final bonuses = state.registries.masteryPoolBonuses.forSkill(skill.id);
    if (bonuses == null) return 0;
    final percent = state
        .skillState(skill)
        .masteryPoolPercent(state.registries, skill);
    return bonuses.bonuses
        .where((b) => b.realm == Realm.melvor && b.percent <= percent)
        .length;
  }

  @override
  bool operator ==(Object other) {
    if (other is! RateKey) return false;
    if (actionId != other.actionId ||
        recipeIndex != other.recipeIndex ||
        skillLevel != other.skillLevel ||
        masteryLevel != other.masteryLevel ||
        poolCheckpoints != other.poolCheckpoints ||
        !_mapEquality.equals(shopPurchases, other.shopPurchases)) {
      return false;
    }
    for (var i = 0; i < _identities.length; i++) {
      if (!identical(_identities[i], other._identities[i])) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    actionId,
    recipeIndex,
    skillLevel,
    masteryLevel,
    poolCheckpoints,
    _mapEquality.hash(shopPurchases),
    Object.hashAll(_identities.map(identityHashCode)),
  );
}

/// Measures and caches action rates by playing them on the engine.
class RateOracle {
  /// The oracle for [registries]; one cache per set of game data.
  factory RateOracle.of(Registries registries) =>
      _byRegistries[registries] ??= RateOracle._();

  RateOracle._();

  static final _byRegistries = Expando<RateOracle>('RateOracle');

  /// A measurement plays [chunks] windows of [chunkCompletions] each, every
  /// one from the canonical state, so XP gained inside the measurement
  /// doesn't level the skill and blur the rate into the next level's.
  static const chunks = 8;
  static const chunkCompletions = 25;

  /// Fixed seed so that a measurement is a function of its [RateKey].
  static const _seed = 0x5eed;

  final Map<RateKey, Rates> _cache = {};

  /// Measurements taken (cache misses), for profiling.
  int get measurements => _measurements;
  int _measurements = 0;

  /// Expected flows per tick for doing [action] from [state].
  Rates ratesFor(GlobalState state, SkillAction action) =>
      _cache.putIfAbsent(RateKey(state, action), () {
        _measurements++;
        return _measure(state, action);
      });

  Rates _measure(GlobalState state, SkillAction action) {
    final random = Random(_seed);
    final ticksPerCompletion = max(1, state.meanDurationWithModifiers(action));
    final chunkTicks = ticksPerCompletion * chunkCompletions;
    final stock = _inputStock(state, action, chunkCompletions + 2);
    final canonical = _canonical(state, action, stock);
    final tally = _Tally();
    // A chunk ends early when the action stops (a death, a full bank); the
    // next one starts afresh, so the tally covers the time it ran.
    for (var i = 0; i < chunks; i++) {
      final GlobalState start;
      try {
        start = _restart(canonical, action, stock, random);
      } on Object {
        return Rates.empty; // The action can't run from this state.
      }
      final builder = StateUpdateBuilder(start);
      consumeTicks(builder, chunkTicks, random: random);
      tally.add(
        start,
        builder.build(),
        action,
        ticks: builder.ticksElapsed,
        died: builder.stopReason == ActionStopReason.playerDied,
      );
    }
    return tally.toRates(
      action,
      ticksPerCompletion,
      _expectedDropsPerSuccess(canonical, action),
    );
  }

  /// Expected items per successful completion from the action's drop
  /// tables (its products, skill drops and global drops), with doubling.
  static Map<MelvorId, double> _expectedDropsPerSuccess(
    GlobalState state,
    SkillAction action,
  ) {
    final selection = state.actionState(action.id).recipeSelection(action);
    final modifiers = state.createActionModifierProvider(
      action,
      conditionContext: ConditionContext.empty,
      consumesOnType: null,
    );
    final multiplier = 1 + action.doublingChance(modifiers);
    final result = <MelvorId, double>{};
    for (final drop in state.registries.drops.allDropsForAction(
      action,
      selection,
    )) {
      for (final MapEntry(:key, :value) in drop.expectedItems.entries) {
        result[key] = (result[key] ?? 0) + value * multiplier;
      }
    }
    return result;
  }

  /// [state] as a measurement starts from it: skill and mastery XP at the
  /// start of their levels so the result depends only on the [RateKey], no
  /// background income (Township is added analytically), nothing in the
  /// bank but the action's inputs.
  static GlobalState _canonical(
    GlobalState state,
    SkillAction action,
    Inventory stock,
  ) {
    final skillState = state.skillState(action.skill);
    final actionState = state.actionState(action.id);
    // The middle of the mastery band, so the band's rate is its average.
    final masteryLevel = min(
      RateKey.masteryBandStart(actionState.masteryLevel) +
          RateKey.masteryBand ~/ 2,
      masteryLevelCap,
    );
    return state.copyWith(
      skillStates: {
        ...state.skillStates,
        action.skill: skillState.copyWith(
          xp: startXpForLevel(skillState.skillLevel),
        ),
      },
      actionStates: {
        ...state.actionStates,
        action.id: actionState.copyWith(
          masteryXp: startXpForLevel(masteryLevel),
        ),
      },
      inventory: stock,
      township: const TownshipState.empty(),
    );
  }

  /// [state] with the action (re)started at full health and a fresh stock.
  static GlobalState _restart(
    GlobalState state,
    SkillAction action,
    Inventory stock,
    Random random,
  ) {
    var probe = state.copyWith(
      inventory: stock,
      health: const HealthState.full(),
      stunned: const StunnedState.fresh(),
    );
    if (probe.activeActivity != null) probe = probe.clearAction();
    return probe.startAction(action, random: random);
  }

  /// Enough of each input for [completions] runs of [action].
  static Inventory _inputStock(
    GlobalState state,
    SkillAction action,
    int completions,
  ) {
    var stock = Inventory.empty(state.registries.items);
    for (final MapEntry(key: id, value: count)
        in state.effectiveInputs(action).entries) {
      stock = stock.adding(
        ItemStack(state.registries.items.byId(id), count: count * completions),
      );
    }
    return stock;
  }
}

/// What changed across the windows of one measurement.
class _Tally {
  /// Items seen fewer times than this in a measurement take the drop
  /// tables' expectation instead of the count.
  static const minMeasuredItems = 25;

  int ticks = 0;
  int gp = 0;
  int masteryXp = 0;
  int hpLost = 0;

  /// Completions that succeeded (not burnt, not caught); drops roll on these.
  int successes = 0;
  final Map<Skill, int> xp = {};
  final Map<MelvorId, int> produced = {};
  final Map<MelvorId, int> consumed = {};

  void add(
    GlobalState start,
    GlobalState end,
    SkillAction action, {
    required int ticks,
    required bool died,
  }) {
    this.ticks += ticks;
    gp += end.currency(Currency.gp) - start.currency(Currency.gp);
    masteryXp +=
        end.actionState(action.id).masteryXp -
        start.actionState(action.id).masteryXp;
    hpLost += died ? start.playerHp : start.playerHp - end.playerHp;
    int stat(GlobalState s, SkillStat stat) =>
        s.statistics.skillStat(action.skill, stat);
    successes +=
        (stat(end, SkillStat.actions) - stat(start, SkillStat.actions)) -
        (stat(end, SkillStat.failures) - stat(start, SkillStat.failures));
    for (final skill in Skill.values) {
      if (skill == Skill.town) continue;
      final gained = end.skillState(skill).xp - start.skillState(skill).xp;
      if (gained != 0) xp[skill] = (xp[skill] ?? 0) + gained;
    }
    final items = {
      for (final stack in start.inventory.items) stack.item,
      for (final stack in end.inventory.items) stack.item,
    };
    for (final item in items) {
      final delta =
          end.inventory.countOfItem(item) - start.inventory.countOfItem(item);
      if (delta > 0) produced[item.id] = (produced[item.id] ?? 0) + delta;
      if (delta < 0) consumed[item.id] = (consumed[item.id] ?? 0) - delta;
    }
  }

  /// The tally as per-tick rates. [expectedPerSuccess] is the drop tables'
  /// expectation per successful completion; it stands in for items the
  /// window saw too few of to measure ([minMeasuredItems]), such as bird
  /// nests and gems, whose value would otherwise swing with the seed.
  Rates toRates(
    SkillAction action,
    int ticksPerCompletion,
    Map<MelvorId, double> expectedPerSuccess,
  ) {
    if (ticks <= 0) return Rates.empty;
    final t = ticks.toDouble();
    final itemFlows = <MelvorId, double>{
      for (final MapEntry(:key, :value) in produced.entries) key: value / t,
    };
    for (final MapEntry(key: id, value: perSuccess)
        in expectedPerSuccess.entries) {
      if ((produced[id] ?? 0) >= minMeasuredItems) continue;
      final expected = perSuccess * successes / t;
      if (expected > 0) itemFlows[id] = expected;
    }
    return Rates(
      directGpPerTick: max(0, gp) / t,
      itemFlowsPerTick: itemFlows,
      itemsConsumedPerTick: {
        for (final MapEntry(:key, :value) in consumed.entries) key: value / t,
      },
      xpPerTickBySkill: {
        for (final MapEntry(:key, :value) in xp.entries) key: value / t,
      },
      itemTypesPerTick: produced.isEmpty
          ? 0
          : produced.length / ticksPerCompletion,
      hpLossPerTick: max(0, hpLost) / t,
      masteryXpPerTick: masteryXp / t,
      actionId: action.id,
    );
  }
}
