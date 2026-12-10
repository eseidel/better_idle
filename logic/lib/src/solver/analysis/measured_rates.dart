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

import 'dart:convert';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:logic/src/agility_state.dart';
import 'package:logic/src/astrology_state.dart';
import 'package:logic/src/consume_ticks.dart';
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/data/xp.dart';
import 'package:logic/src/solver/analysis/estimate_rates.dart' show Rates;
import 'package:logic/src/solver/prof.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/township_state.dart';
import 'package:logic/src/types/health.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/modifier_provider.dart';
import 'package:logic/src/types/statistics.dart';
import 'package:logic/src/types/stunned.dart';
import 'package:logic/src/types/time_away.dart';
import 'package:meta/meta.dart';

/// What an action's measured rates depend on.
///
/// The skill level is part of the key only for actions whose rates change
/// with it (`includeLevel`); most skills' rates don't (Woodcutting,
/// Fishing, Firemaking), and leaving it out lets one measurement serve a
/// whole skill from 1 to 99 (#586). Levels and the pool checkpoint are
/// values. So are astrology and the agility courses, which the strategic
/// layer's investments change: every projection that buys a constellation
/// level makes its own copy, and comparing those by identity re-measured
/// three of every four rates in planning. The other collections that build
/// modifiers (gear, pets, potions, summoning) are compared by identity,
/// since solver states share them until one changes. An identity miss only
/// costs a re-measurement, never a wrong answer. Township is not in the
/// key: a measurement runs without it, and its income is added
/// analytically.
@immutable
class RateKey {
  RateKey(GlobalState state, Action action, {bool includeLevel = true})
    : actionId = action.id,
      recipeIndex = state.actionState(action.id).selectedRecipeIndex,
      skillLevel = includeLevel
          ? state.skillState(action.skill).skillLevel
          : null,
      masteryLevel = masteryBandStart(
        state.actionState(action.id).masteryLevel,
      ),
      poolCheckpoints = _poolCheckpointsReached(state, action.skill),
      shopPurchases = _purchasesFor(state, action.skill),
      astrology = _astrologyKey(state, action.skill),
      courses = _coursesKey(state, action.skill),
      _identities = [
        state.equipment.gearSlots,
        state.unlockedPets,
        state.selectedPotions,
        state.summoning,
      ];

  /// The constellation modifiers bought, as a value.
  final String astrology;

  /// What each agility course has built, as a value.
  final String courses;

  // Each state's value key for a skill, worked out once per instance.
  static final _astrologyKeys = Expando<Map<Skill, String>>();
  static final _coursesKeys = Expando<Map<Skill, String>>();

  /// The constellation modifier levels bought that can touch [skill].
  static String _astrologyKey(GlobalState state, Skill skill) =>
      (_astrologyKeys[state.astrology] ??= {})[skill] ??= [
        for (final MapEntry(key: id, value: levels)
            in state.astrology.constellationStates.entries)
          if (state.registries.astrology.byId(id) case final constellation?)
            for (final type in AstrologyModifierType.values)
              for (final (i, modifier)
                  in constellation.modifiersOf(type).indexed)
                if (levels.levelFor(type, i) case final level
                    when level > 0 &&
                        (modifier.conditionalModifiers.isNotEmpty ||
                            _canTouch(modifier.modifiers, skill)))
                  '${id.localId}/${type.name}/$i=$level',
      ].join(',');

  /// The active obstacles and pillars in each course that can touch
  /// [skill], or every course whole for Agility itself (an obstacle's own
  /// rewards depend on the course around it).
  static String _coursesKey(GlobalState state, Skill skill) =>
      (_coursesKeys[state.agility] ??= {})[skill] ??= skill == Skill.agility
      ? jsonEncode({
          for (final MapEntry(key: realm, value: course)
              in state.agility.courses.entries)
            realm.id.toJson(): course.toJson(),
        })
      : [
          for (final MapEntry(key: realm, value: course)
              in state.agility.courses.entries) ...[
            for (var slot = 0; slot < course.activeObstacleCount; slot++)
              if (state.registries.agility.byId(
                    course.obstacleInSlot(slot)!.localId,
                  )
                  case final obstacle?
                  when _canTouch(obstacle.modifiers, skill))
                '${realm.id.localId}/$slot=${obstacle.id.localId}',
            for (final MapEntry(key: slot, value: id) in course.pillars.entries)
              if (course.isPillarActive(
                    slot,
                    state.registries.agility.courseForRealm(realm),
                  ))
                if (state.registries.agility.pillarById(id) case final pillar?
                    when _canTouch(pillar.modifiers, skill))
                  '${realm.id.localId}/pillar$slot=${id.localId}',
          ],
        ].join(',');

  /// Whether any of [modifiers] can apply to [skill]: one scoped to no
  /// skill counts, since it may apply to every skill.
  static bool _canTouch(ModifierDataSet modifiers, Skill skill) =>
      modifiers.modifiers.any(
        (m) => m.entries.any((e) => e.appliesToSkill(skill.id)),
      );

  final ActionId actionId;
  final int? recipeIndex;

  /// The skill level, or null when the action's rates don't depend on it.
  final int? skillLevel;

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

  /// The purchases made that can change [actionId]'s rates: those with a
  /// modifier for its skill or for every skill. An axe doesn't change a
  /// fishing rate, so buying one keeps every fishing measurement (#788).
  final Map<MelvorId, int> shopPurchases;

  static Map<MelvorId, int> _purchasesFor(GlobalState state, Skill skill) {
    final counts = state.shop.purchaseCounts;
    if (counts.isEmpty) return counts;
    final relevant = _relevantPurchases(state.registries, skill);
    return {
      for (final MapEntry(:key, :value) in counts.entries)
        if (relevant.contains(key)) key: value,
    };
  }

  static final _relevant = Expando<Map<Skill, Set<MelvorId>>>();

  /// Shop purchases with a modifier that applies to [skill], bank space
  /// aside.
  static Set<MelvorId> _relevantPurchases(Registries registries, Skill skill) =>
      (_relevant[registries] ??= {}).putIfAbsent(
        skill,
        () => {
          for (final purchase in registries.shop.all)
            if (purchase.contains.modifiers.modifiers.any(
              (m) =>
                  m.name != 'bankSpace' &&
                  m.entries.any((e) => e.appliesToSkill(skill.id)),
            ))
              purchase.id,
        },
      );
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
        astrology != other.astrology ||
        courses != other.courses ||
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
    astrology,
    courses,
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

  /// Measurements of level-independent actions, keyed without the level,
  /// with the mastery XP per action at the state they were measured from.
  final Map<RateKey, ({Rates rates, double masteryPerAction})> _levelFree = {};

  /// Whether each action's rates change with its skill level.
  final Map<ActionId, bool> _levelDependent = {};

  /// Measurements taken (cache misses), for profiling.
  int get measurements => _measurements;
  int _measurements = 0;

  /// Calls to [ratesFor], for profiling.
  int get lookups => _lookups;
  int _lookups = 0;

  /// Expected flows per tick for doing [action] from [state].
  ///
  /// An action whose rates don't depend on its skill level is measured once
  /// for every level; only its mastery XP, which grows with the number of
  /// actions the level unlocks, is scaled to [state].
  Rates ratesFor(GlobalState state, SkillAction action) =>
      prof('ratesFor', () => _ratesFor(state, action));

  static final _verified = <String>{};
  static final _origin = <RateKey, GlobalState>{};
  Rates _ratesFor(GlobalState state, SkillAction action) {
    _lookups++;
    final key = RateKey(state, action);
    final cached = _cache[key];
    if (cached != null) {
      final full =
          '${key.actionId} ${key.recipeIndex} ${key.skillLevel} '
          '${key.masteryLevel} ${key.poolCheckpoints} ${key.shopPurchases} '
          '${jsonEncode(state.astrology.toJson())} '
          '${state.agility.courses.values.map((c) => c.toJson()).toList()}';
      if (_verified.add(full)) {
        final origin = _origin[key]!;
        final fresh = _measure(state, action);
        final cached = _measure(
          state.copyWith(astrology: origin.astrology, agility: origin.agility),
          action,
        );
        double xp(Rates r) =>
            r.xpPerTickBySkill.values.fold(0.0, (a, b) => a + b);
        final a = xp(cached);
        final b = xp(fresh);
        if ((a - b).abs() > 1e-9 * (a.abs() + 1) ||
            (cached.directGpPerTick - fresh.directGpPerTick).abs() > 1e-9) {
          print('MISMATCH ${action.name} xp $a vs $b gp '
              '${cached.directGpPerTick} vs ${fresh.directGpPerTick} '
              'astro ${key.astrology} courses ${key.courses} | '
              'origin ${origin.agility.courses.values.map((c) => c.toJson()).toList()} '
              '${jsonEncode(origin.astrology.toJson())} | now '
              '${state.agility.courses.values.map((c) => c.toJson()).toList()} '
              '${jsonEncode(state.astrology.toJson())}');
        }
      }
    }
    _origin.putIfAbsent(key, () => state);
    return _cache.putIfAbsent(key, () {
      if (dependsOnLevel(state, action)) {
        return _measureCounted(state, action);
      }
      final free = _levelFree.putIfAbsent(
        RateKey(state, action, includeLevel: false),
        () => (
          rates: _measureCounted(state, action),
          masteryPerAction: state.masteryXpPerAction(action),
        ),
      );
      return _scaleMastery(
        free.rates,
        state.masteryXpPerAction(action) / free.masteryPerAction,
      );
    });
  }

  /// Expected flows per tick for running [state]'s Melvor Agility course as
  /// built (#1002); empty when nothing is built. The course's first
  /// obstacle keys the cache, and the course itself is in the key.
  Rates courseRates(GlobalState state) {
    final lead = _courseLead(state);
    if (lead == null) return Rates.empty;
    return ratesFor(state, lead);
  }

  /// Mean ticks per obstacle of [state]'s Melvor course.
  static int courseObstacleTicks(GlobalState state) {
    final built = state.agility.course(Realm.melvor).builtObstacles;
    if (built.isEmpty) return 1;
    final total = built.fold<int>(
      0,
      (sum, id) =>
          sum +
          state.meanDurationWithModifiers(
            state.registries.agility.byId(id.localId)!,
          ),
    );
    return max(1, total ~/ built.length);
  }

  static AgilityObstacle? _courseLead(GlobalState state) {
    final built = state.agility.course(Realm.melvor).builtObstacles;
    if (built.isEmpty) return null;
    return state.registries.agility.byId(built.first.localId);
  }

  /// Whether [action]'s rates change with its skill level.
  ///
  /// Decided once per action by measuring it at its unlock level and at
  /// [_highProbeLevel] from [state] with the same seed: an action the level
  /// doesn't touch plays out the same, up to mastery XP (the level unlocks
  /// actions, which speeds mastery) and what that mastery moves within a
  /// measurement. Among the solver's skills only Thieving (stealth) differs.
  /// The low probe is kept as the level-free measurement, so the probe costs
  /// one extra measurement per action.
  bool dependsOnLevel(GlobalState state, SkillAction action) {
    final known = _levelDependent[action.id];
    if (known != null) return known;
    final lowState = _atLevel(state, action, action.unlockLevel);
    final low = _measureCounted(lowState, action);
    final high = _measureCounted(
      _atLevel(state, action, max(action.unlockLevel + 1, _highProbeLevel)),
      action,
    );
    final dependent = !_closeRates(low, high);
    _levelDependent[action.id] = dependent;
    if (!dependent) {
      _levelFree[RateKey(lowState, action, includeLevel: false)] = (
        rates: low,
        masteryPerAction: lowState.masteryXpPerAction(action),
      );
    }
    return dependent;
  }

  /// The high level [dependsOnLevel] probes at, below every level cap.
  static const _highProbeLevel = 98;

  /// Relative difference under which two probes count as the same rate.
  static const _probeTolerance = 0.01;

  static bool _close(double a, double b, [double? scale]) =>
      (a - b).abs() <= _probeTolerance * (scale ?? max(a.abs(), b.abs()));

  /// Each entry within tolerance of the larger map's largest flow, so rare
  /// items (mastery tokens, whose chance grows with unlocked actions, and
  /// perfect cooks) don't count against an action's main flows.
  static bool _closeMaps<K>(Map<K, double> a, Map<K, double> b) {
    final scale = [...a.values, ...b.values].fold<double>(0, max);
    return {
      ...a.keys,
      ...b.keys,
    }.every((k) => _close(a[k] ?? 0, b[k] ?? 0, scale));
  }

  /// Whether [a] and [b] agree on everything but mastery XP.
  static bool _closeRates(Rates a, Rates b) =>
      _close(a.directGpPerTick, b.directGpPerTick) &&
      _close(a.hpLossPerTick, b.hpLossPerTick) &&
      _closeMaps(a.itemFlowsPerTick, b.itemFlowsPerTick) &&
      _closeMaps(a.itemsConsumedPerTick, b.itemsConsumedPerTick) &&
      _closeMaps(a.xpPerTickBySkill, b.xpPerTickBySkill);

  static Rates _scaleMastery(Rates rates, double factor) => factor == 1
      ? rates
      : Rates(
          directGpPerTick: rates.directGpPerTick,
          itemFlowsPerTick: rates.itemFlowsPerTick,
          itemsConsumedPerTick: rates.itemsConsumedPerTick,
          xpPerTickBySkill: rates.xpPerTickBySkill,
          itemTypesPerTick: rates.itemTypesPerTick,
          hpLossPerTick: rates.hpLossPerTick,
          masteryXpPerTick: rates.masteryXpPerTick * factor,
          actionId: rates.actionId,
        );

  static final _seenNoId = <String>{};
  static final _seenNoIdCause = <String, int>{};
  Rates _measureCounted(GlobalState state, SkillAction action) {
    _measurements++;
    final k = RateKey(state, action);
    final noId = '${k.actionId} ${k.recipeIndex} ${k.skillLevel} ${k.masteryLevel} ${k.poolCheckpoints} ${k.shopPurchases}';
    if (!_seenNoId.add(noId)) {
      profCounts['identityMiss'] = (profCounts['identityMiss'] ?? 0) + 1;
    }
    return _measure(state, action);
  }

  static GlobalState _atLevel(
    GlobalState state,
    SkillAction action,
    int level,
  ) => state.copyWith(
    skillStates: {
      ...state.skillStates,
      action.skill: state
          .skillState(action.skill)
          .copyWith(xp: startXpForLevel(level)),
    },
  );

  Rates _measure(GlobalState state, SkillAction action) =>
      prof('measure', () => _measure2(state, action));

  Rates _measure2(GlobalState state, SkillAction action) {
    final random = Random(_seed);
    // An obstacle stands for the course it leads ([courseRates]).
    final ticksPerCompletion = action is AgilityObstacle
        ? courseObstacleTicks(state)
        : max(1, state.meanDurationWithModifiers(action));
    final chunkTicks = ticksPerCompletion * chunkCompletions;
    final stock = _inputStock(state, action, chunkCompletions + 2);
    final canonical = _canonical(state, action, stock);
    final tally = _Tally();
    // A chunk ends early when the action stops (a full bank), and the
    // tally covers the time it ran. A death doesn't end it: the player
    // revives at a fifth of their HP and starts again, as the controller
    // does. Health carries from one chunk to the next, so a target that
    // can kill is measured at the health it is really robbed at. Ending
    // the chunk at a death, from full health each time, measured King
    // thieving at 1.9x its rate (#1085).
    var health = const HealthState.full();
    for (var i = 0; i < chunks; i++) {
      GlobalState start;
      try {
        start = _restart(canonical, action, stock, random, health: health);
      } on Object {
        return Rates.empty; // The action can't run from this state.
      }
      var left = chunkTicks;
      while (left > 0) {
        final builder = StateUpdateBuilder(start);
        // Until a condition, so the elapsed ticks include the completion
        // the action stopped on: the fatal steal took its time. One that
        // stopped for anything else (a tablet with no mark) counts the
        // time before it, as plain consumeTicks would.
        consumeTicksUntil(
          builder,
          random: random,
          stopCondition: _never,
          maxTicks: left,
        );
        final end = builder.build();
        final died = builder.stopReason == ActionStopReason.playerDied;
        final ticks = died
            ? builder.ticksElapsed
            : builder.stoppedAtTick ?? builder.ticksElapsed;
        tally.add(start, end, action, ticks: ticks, died: died);
        left -= builder.ticksElapsed;
        health = end.health;
        if (!died || builder.ticksElapsed == 0) break;
        try {
          start = end.startAction(action, random: random);
        } on Object {
          break;
        }
      }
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
    final multiplier = action.expectedPrimaryMultiplier(modifiers);
    final result = <MelvorId, double>{};
    for (final drop in state.registries.drops.allDropsForAction(
      action,
      selection,
      gameModeId: state.gameMode.id,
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
          masteryXp: startXpForLevel(masteryLevel).toDouble(),
        ),
      },
      inventory: stock,
      township: const TownshipState.empty(),
    );
  }

  /// [state] with the action (re)started at [health] and a fresh stock.
  static GlobalState _restart(
    GlobalState state,
    SkillAction action,
    Inventory stock,
    Random random, {
    HealthState health = const HealthState.full(),
  }) {
    var probe = state.copyWith(
      inventory: stock,
      health: health,
      stunned: const StunnedState.fresh(),
    );
    if (probe.activeActivity != null) probe = probe.clearAction();
    if (action is AgilityObstacle) {
      if (action != _courseLead(probe)) {
        throw ArgumentError('${action.name} does not lead the course');
      }
      return probe.startAgilityCourse(random: random, realm: Realm.melvor)!;
    }
    return probe.startAction(action, random: random);
  }

  static bool _never(GlobalState _) => false;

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
  double masteryXp = 0;
  int hpLost = 0;

  /// Completions that succeeded (not burnt, not caught); drops roll on these.
  int successes = 0;
  final Map<Skill, double> xp = {};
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
