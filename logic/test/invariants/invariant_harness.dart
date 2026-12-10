/// A whole-game invariant harness: start an activity on a fixture save, run
/// the tick loop for a while with a fixed seed, and check that the result
/// is a valid game state.
///
/// It exists to catch semantic merge races: two changes that each pass
/// their own tests but together leave a state no single test looks at (a
/// negative count, a NaN, a field that no longer round-trips through JSON).
///
/// The game says a fixture can't start something by throwing [StateError]
/// or [ArgumentError], so the harness catches those to skip the case.
// ignore_for_file: avoid_catching_errors
library;

import 'dart:convert';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:logic/logic.dart';
import 'package:logic/src/data/registries_io.dart';
import 'package:test/test.dart';

import '../../tool/benchmark/resume_benchmark.dart';

/// The saves the harness starts from.
enum Fixture {
  /// A new game, with the activity's skill just high enough to start it.
  fresh,

  /// Every skill at 60 with half its mastery, some gear and currency.
  midGame,

  /// Every skill at its cap (abyssal levels too), full mastery, every pet,
  /// shop purchase, dungeon and stronghold completion, the best gear, and
  /// plenty of every currency. Meant for registries with every expansion.
  lateGame,
}

/// The base save for [fixture], with no activity running.
GlobalState fixtureSave(Registries registries, Fixture fixture) =>
    switch (fixture) {
      Fixture.fresh => emptySave(registries),
      Fixture.midGame => _midGame(registries),
      Fixture.lateGame => _lateGame(registries),
    };

GlobalState _midGame(Registries registries) {
  final state = emptySave(registries);
  final xp = startXpForLevel(60);
  return _withCurrencies(
    state.copyWith(
      skillStates: {
        for (final skill in Skill.values)
          skill: SkillState(
            xp: xp,
            masteryPoolXp:
                maxMasteryPoolXpForSkill(registries, skill).toDouble() / 2,
          ),
      },
      actionStates: {
        for (final skill in Skill.values)
          for (final a in registries.masteryActionsForSkill(skill))
            a.id: ActionState(masteryXp: startXpForLevel(50).toDouble()),
      },
    ),
    1000000,
  );
}

GlobalState _lateGame(Registries registries) {
  final base = lateGameSave(registries);
  final xp = startXpForLevel(120);
  final abyssalXp = startXpForAbyssalLevel(60);
  return _withCurrencies(
    base.copyWith(
      skillStates: {
        for (final MapEntry(key: skill, value: s) in base.skillStates.entries)
          skill: SkillState(
            xp: xp,
            masteryPoolXp: s.masteryPoolXp,
            abyssalXp: abyssalXp,
            otherRealmPoolXp: {
              for (final realm in Realm.values)
                if (realm != Realm.melvor) realm: s.masteryPoolXp,
            },
            // copyWith keeps the caps given; GlobalState.test and loading a
            // save set them from the registries.
            levelCap: registries.skillLevelCap,
            abyssalLevelCap: registries.abyssalLevelCap,
          ),
      },
      dungeonCompletions: {for (final d in registries.dungeons.all) d.id: 1},
      strongholdCompletions: {
        for (final s in registries.strongholds.all) s.id: 1,
      },
      unlockedPlots: {for (final p in registries.farming.plots) p.id},
      cartography: _everyDigSiteFound(registries, base.cartography),
    ),
    1000000000,
  );
}

/// [cartography] with every dig site's point of interest discovered.
CartographyState _everyDigSiteFound(
  Registries registries,
  CartographyState cartography,
) {
  var found = cartography;
  for (final site in registries.allActions.whereType<DigSite>()) {
    final poi = registries.cartography.digSitePoi(site.id.localId);
    if (poi == null) continue;
    found = found.withMap(
      poi.map.id,
      found.map(poi.map.id).discovering(poi.poi.id),
    );
  }
  return found;
}

GlobalState _withCurrencies(GlobalState state, int amount) =>
    state.copyWith(currencies: {for (final c in Currency.values) c: amount});

/// One thing the harness runs: an activity started on a fixture save.
class HarnessCase {
  const HarnessCase(this.name, this.start, {this.isSkillAction = false});

  /// Whether the case runs one skill action, whose completions batch.
  final bool isSkillAction;

  /// What the case runs, e.g. `woodcutting:Normal Tree`.
  final String name;

  /// The save with the activity started, or null when the fixture can't
  /// start it (missing requirements). Throws if starting it throws.
  final GlobalState? Function(GlobalState base, Random random) start;

  @override
  String toString() => name;
}

/// The skill actions the harness starts with [GlobalState.startAction]:
/// every action of every skill but the ones with their own cases (Agility
/// obstacles run as a course; Farming crops are planted).
List<SkillAction> sweptSkillActions(Registries registries) => [
  for (final action in registries.allActions)
    if (action is SkillAction &&
        action is! AgilityObstacle &&
        action.skill != Skill.farming)
      action,
];

/// A case starting [action] after [prepareSave] supplies it.
HarnessCase actionCase(Registries registries, Action action) =>
    HarnessCase('${action.skill.name}:${action.name}', (base, random) {
      var state = prepareSave(registries, base, action);
      if (action is AltMagicAction) state = _withAltMagicPick(state, action);
      if (action is CombatAction) {
        state = combatSupplies(registries, state);
      } else {
        state = _withEffectiveInputs(registries, state, action);
      }
      if (state.cannotStartReason(action) case final reason?) {
        throw CannotStart(reason);
      }
      return state.startAction(action, random: random);
    }, isSkillAction: action is SkillAction);

/// [state] with the first item [spell] can work on picked, and plenty of
/// it, if the spell needs a pick.
GlobalState _withAltMagicPick(GlobalState state, AltMagicAction spell) {
  if (!spell.cost.needsSelection) return state;
  final item = state.registries.items.all.firstWhereOrNull(
    (i) => state.altMagicPickProblem(spell, i.id) == null,
  );
  if (item == null) return state;
  return state
      .selectAltMagicItem(spell, item.id)
      .copyWith(
        inventory: state.inventory.adding(ItemStack(item, count: 10000000)),
      );
}

/// [state] with plenty of what [action] actually consumes, which can differ
/// from its recipe's listed inputs (a selected alternative recipe).
GlobalState _withEffectiveInputs(
  Registries registries,
  GlobalState state,
  Action action,
) {
  if (action is! SkillAction) return state;
  var inventory = state.inventory;
  for (final id in state.effectiveInputs(action).keys) {
    final item = registries.items.byId(id);
    if (inventory.countOfItem(item) < 1000000) {
      inventory = inventory.adding(ItemStack(item, count: 10000000));
    }
  }
  return state.copyWith(inventory: inventory);
}

/// Every [stride]th monster of the combat areas, slayer areas and dungeons,
/// and each slayer task category, the agility courses, farming and
/// Township.
List<HarnessCase> specialCases(Registries registries, {int stride = 1}) {
  List<T> every<T>(List<T> xs) => [
    for (var i = 0; i < xs.length; i += stride) xs[i],
  ];
  return [
    for (final area in every(registries.combatAreas.all))
      if (area.monsterIds.isNotEmpty)
        actionCase(
          registries,
          registries.combat.monsterById(area.monsterIds.last),
        ),
    for (final area in every(registries.slayer.areas.all))
      if (area.monsterIds.isNotEmpty)
        HarnessCase('slayerArea:${area.name}', (base, random) {
          final monster = registries.combat.monsterById(area.monsterIds.first);
          final state = combatSupplies(registries, base);
          return state.startSlayerAreaCombat(
            area: area,
            monster: monster,
            random: random,
          );
        }),
    for (final dungeon in every(registries.dungeons.all))
      HarnessCase('dungeon:${dungeon.name}', (base, random) {
        final state = combatSupplies(registries, base);
        return state.startDungeon(dungeon, random: random);
      }),
    for (final category in registries.slayer.taskCategories.all)
      HarnessCase('slayerTask:${category.name}', (base, random) {
        if (base.skillState(Skill.slayer).skillLevel < category.level) {
          return null;
        }
        final state = combatSupplies(registries, base);
        return state.startSlayerTask(category: category, random: random);
      }),
    for (final realm in Realm.values)
      if (registries.agility.courseForRealm(realm) != null)
        HarnessCase('agility:${realm.name}', (base, random) {
          if (!base.isRealmUnlocked(realm)) return null;
          final built = _buildCourse(registries, base, realm);
          return built.startAgilityCourse(random: random, realm: realm);
        }),
    HarnessCase('farming:all plots', (base, random) {
      final planted = _plantEveryPlot(registries, base, random);
      if (planted == null) return null;
      // Something to run while the crops grow.
      return _startFirst(registries, planted, Skill.woodcutting, random);
    }),
    HarnessCase('township:every building', (base, random) {
      final built = _buildTownship(registries, base, random);
      if (built == null) return null;
      return _startFirst(registries, built, Skill.woodcutting, random);
    }),
  ];
}

GlobalState _startFirst(
  Registries registries,
  GlobalState state,
  Skill skill,
  Random random,
) {
  final action = registries.allActions.firstWhere(
    (a) => a is SkillAction && a.skill == skill,
  );
  return state.startAction(action, random: random);
}

/// [state] with the first obstacle it can build in each slot of [realm]'s
/// course.
GlobalState _buildCourse(
  Registries registries,
  GlobalState state,
  Realm realm,
) {
  var built = state;
  final obstacles = registries.agility.obstacles.where(
    (o) => o.placement.realm == realm,
  );
  final slots = groupBy(obstacles, (o) => o.category);
  for (final MapEntry(key: slot, value: options) in slots.entries) {
    for (final obstacle in options) {
      final costs = built.agilityObstacleBuildCosts(obstacle);
      var supplied = built;
      for (final MapEntry(key: id, value: count) in costs.items.entries) {
        supplied = supplied.copyWith(
          inventory: supplied.inventory.adding(
            ItemStack(registries.items.byId(id), count: count),
          ),
        );
      }
      try {
        built = supplied.buildAgilityObstacle(slot, obstacle.id);
        break;
      } on StateError {
        continue;
      }
    }
  }
  return built;
}

/// [state] with a crop planted in every unlocked plot, or null if it can
/// plant none.
GlobalState? _plantEveryPlot(
  Registries registries,
  GlobalState state,
  Random random,
) {
  var planted = state;
  var any = false;
  for (final plot in registries.farming.plots) {
    if (!planted.unlockedPlots.contains(plot.id)) continue;
    // The highest-level crop the player can grow there.
    for (final crop
        in registries.farming.cropsForCategory(plot.categoryId).reversed) {
      final seed = registries.items.byId(crop.seedId);
      final supplied = planted.copyWith(
        inventory: planted.inventory.adding(ItemStack(seed, count: 1000)),
      );
      try {
        planted = supplied.plantCrop(plot.id, crop, random);
        any = true;
        break;
      } on StateError {
        continue;
      }
    }
  }
  return any ? planted : null;
}

/// [state] with one of each Township building it can build, in the first
/// biome that takes it, or null if it can build none.
GlobalState? _buildTownship(
  Registries registries,
  GlobalState state,
  Random random,
) {
  var built = state.copyWith(
    township: state.township.copyWith(
      resources: {
        for (final r in registries.township.resources) r.id: 1000000000,
      },
    ),
  );
  var any = false;
  for (final building in registries.township.buildings) {
    for (final biomeId in building.validBiomes) {
      if (built.cannotBuildTownshipBuildingReason(biomeId, building.id) !=
          null) {
        continue;
      }
      built = built.buildTownshipBuilding(biomeId, building.id, random: random);
      any = true;
      break;
    }
  }
  return any ? built : null;
}

/// Thrown by [HarnessCase.start] when the fixture can't start the case.
class CannotStart implements Exception {
  const CannotStart(this.reason);

  final String reason;
}

/// What [runCase] found.
class CaseResult {
  CaseResult(this.name, {this.skipReason, this.violations = const []});

  final String name;

  /// Why the fixture can't start the case, or null if it ran.
  final String? skipReason;

  bool get skipped => skipReason != null;

  /// Broken invariants, empty when the run was valid.
  final List<String> violations;
}

/// [c] started on [base]: the started save, or why it could not start.
/// A case the fixture's (abyssal) weapon can't fight or steal with starts
/// again with a normal-damage weapon. Starting throws [CannotStart],
/// [StateError] or [ArgumentError] for unmet requirements; anything else
/// it throws is a bug and propagates.
({GlobalState? state, String? skipReason}) startCase(
  HarnessCase c,
  GlobalState base,
  int seed,
) {
  var result = _tryStart(c, base, seed);
  if (result.skipReason?.contains('Damage') ?? false) {
    result = _tryStart(c, withNormalWeapon(base), seed);
  }
  return result;
}

({GlobalState? state, String? skipReason}) _tryStart(
  HarnessCase c,
  GlobalState base,
  int seed,
) {
  try {
    final state = c.start(base, Random(seed));
    return (
      state: state,
      skipReason: state == null ? 'nothing to start' : null,
    );
  } on CannotStart catch (e) {
    return (state: null, skipReason: e.reason);
  } on StateError catch (e) {
    return (state: null, skipReason: e.message);
  } on ArgumentError catch (e) {
    return (state: null, skipReason: '${e.message}');
  }
}

/// [state] wielding the last-listed (best) normal-damage weapon.
GlobalState withNormalWeapon(GlobalState state) {
  final weapon = state.registries.items.all.lastWhere(
    (i) =>
        i.validSlots.contains(EquipmentSlot.weapon) &&
        i.damageType == DamageType.normal,
  );
  return state.copyWith(
    equipment: state.equipment.copyWith(
      gearSlots: {...state.equipment.gearSlots, EquipmentSlot.weapon: weapon},
    ),
  );
}

/// Starts [c] on [base] (see [startCase]) and runs [duration] of ticks with
/// a fixed seed, then checks [stateViolations]. An exception from starting
/// or from the tick loop is a violation.
CaseResult runCase(
  HarnessCase c,
  GlobalState base,
  Duration duration, {
  bool batch = true,
  int seed = 1,
}) {
  final GlobalState started;
  try {
    final result = startCase(c, base, seed);
    if (result.skipReason case final reason?) {
      return CaseResult(c.name, skipReason: reason);
    }
    started = result.state!;
  } on Object catch (e) {
    return CaseResult(c.name, violations: ['starting threw $e']);
  }
  final GlobalState after;
  try {
    (_, after) = consumeManyTicks(
      started,
      ticksFromDuration(duration),
      random: Random(seed),
      batch: batch,
    );
  } on Object catch (e, stack) {
    final frames = stack.toString().split('\n').take(6).join('\n');
    return CaseResult(c.name, violations: ['ticking threw $e\n$frames']);
  }
  return CaseResult(c.name, violations: stateViolations(started, after));
}

/// The invariants [after] breaks, having been ticked forward from
/// [before].
List<String> stateViolations(GlobalState before, GlobalState after) {
  final violations = <String>[];
  void check(bool ok, String message) {
    if (!ok) violations.add(message);
  }

  for (final stack in after.inventory.items) {
    check(stack.count >= 0, 'item ${stack.item.id} count ${stack.count}');
  }
  for (final currency in Currency.values) {
    final amount = after.currency(currency);
    check(amount >= 0, '${currency.name} is $amount');
  }

  final maxHp = after.maxPlayerHp;
  check(maxHp > 0, 'max HP $maxHp');
  check(
    after.health.lostHp >= 0 && after.health.lostHp <= maxHp,
    'lost HP ${after.health.lostHp} outside 0..$maxHp',
  );
  check(after.prayerPoints >= 0, 'prayer points ${after.prayerPoints}');

  for (final skill in Skill.values) {
    final was = before.skillState(skill);
    final now = after.skillState(skill);
    check(now.xp >= was.xp, '$skill XP fell ${was.xp} -> ${now.xp}');
    check(
      now.abyssalXp >= was.abyssalXp,
      '$skill abyssal XP fell ${was.abyssalXp} -> ${now.abyssalXp}',
    );
    for (final realm in Realm.values) {
      final pool = now.masteryPoolXpIn(realm);
      check(pool.isFinite && pool >= 0, '$skill $realm pool XP $pool');
      check(
        pool >= was.masteryPoolXpIn(realm),
        '$skill $realm pool XP fell ${was.masteryPoolXpIn(realm)} -> $pool',
      );
    }
  }
  for (final MapEntry(key: id, value: state) in after.actionStates.entries) {
    final was = before.actionState(id).masteryXp;
    check(state.masteryXp.isFinite, '$id mastery XP ${state.masteryXp}');
    check(
      state.masteryXp >= was,
      '$id mastery XP fell $was -> '
      '${state.masteryXp}',
    );
  }

  final township = after.township;
  for (final MapEntry(key: id, value: amount) in township.resources.entries) {
    check(amount >= 0, 'township $id is $amount');
  }
  check(
    township.health >= TownshipState.minHealth && township.health.isFinite,
    'township health ${township.health}',
  );

  final json = after.toJson();
  violations
    ..addAll(_badNumbers(json, r'$'))
    ..addAll(_negativeNumbers(json, r'$'));
  final String encoded;
  try {
    encoded = jsonEncode(json);
  } on Object catch (e) {
    return violations..add('toJson does not encode: $e');
  }
  try {
    final reloaded = GlobalState.fromJson(
      after.registries,
      jsonDecode(encoded) as Map<String, dynamic>,
    );
    final again = jsonEncode(reloaded.toJson());
    if (again != encoded) {
      final where = _firstDifference(
        jsonDecode(encoded),
        jsonDecode(again),
        r'$',
      );
      violations.add('JSON round trip changed $where');
    }
  } on Object catch (e) {
    violations.add('fromJson(toJson()) threw $e');
  }
  return violations;
}

/// Paths in [json] holding a NaN or infinite number.
Iterable<String> _badNumbers(Object? json, String path) sync* {
  switch (json) {
    case final double d when !d.isFinite:
      yield '$path is $d';
    case final Map<dynamic, dynamic> map:
      for (final MapEntry(:key, :value) in map.entries) {
        yield* _badNumbers(value, '$path.$key');
      }
    case final List<dynamic> list:
      for (var i = 0; i < list.length; i++) {
        yield* _badNumbers(list[i], '$path[$i]');
      }
  }
}

/// Paths in [json] holding a negative number. Saved state holds counts,
/// XP, timers and amounts, none of which can be negative.
Iterable<String> _negativeNumbers(Object? json, String path) sync* {
  switch (json) {
    case final num n when n < 0:
      yield '$path is $n';
    case final Map<dynamic, dynamic> map:
      for (final MapEntry(:key, :value) in map.entries) {
        yield* _negativeNumbers(value, '$path.$key');
      }
    case final List<dynamic> list:
      for (var i = 0; i < list.length; i++) {
        yield* _negativeNumbers(list[i], '$path[$i]');
      }
  }
}

/// The first path at which [a] and [b] differ, with both values.
String? _firstDifference(Object? a, Object? b, String path) {
  if (a is Map && b is Map) {
    for (final key in {...a.keys, ...b.keys}) {
      final d = _firstDifference(a[key], b[key], '$path.$key');
      if (d != null) return d;
    }
    return null;
  }
  if (a is List && b is List) {
    for (var i = 0; i < max(a.length, b.length); i++) {
      final d = _firstDifference(
        i < a.length ? a[i] : null,
        i < b.length ? b[i] : null,
        '$path[$i]',
      );
      if (d != null) return d;
    }
    return null;
  }
  return a == b ? null : '$path: $a -> $b';
}

/// Registries with every expansion, which the late-game fixture is for.
Future<Registries> loadAllExpansionRegistries() =>
    loadCachedRegistries(expansions: Expansion.values.toSet());

/// Every case the harness runs: each swept skill action, and every
/// [stride]th special case (see [specialCases]).
List<HarnessCase> allCases(Registries registries, {int stride = 1}) => [
  for (final action in sweptSkillActions(registries))
    actionCase(registries, action),
  ...specialCases(registries, stride: stride),
];

/// Declares one test per case and fixture: run [duration] of ticks and
/// expect no broken invariants. With [compareBatching], skill actions also
/// run stepped and batched for an hour and must gain about the same XP.
void defineInvariantTests(
  Registries registries, {
  required Duration duration,
  bool compareBatching = false,
}) {
  final cases = allCases(registries);
  for (final fixture in Fixture.values) {
    group(fixture.name, () {
      late final base = fixtureSave(registries, fixture);
      for (final c in cases) {
        test(c.name, () {
          final result = runCase(c, base, duration);
          expect(result.violations, isEmpty);
        });
      }
      if (compareBatching) {
        for (final c in cases) {
          if (!c.isSkillAction) continue;
          test('${c.name} batched matches stepped', () {
            expectBatchingAgrees(c, base);
          });
        }
      }
    });
  }
}

/// Expects [c] to gain about the same XP in every skill over an hour
/// whether its completions are batched or stepped. The two use different
/// random sequences, so they agree within 10% (plus a little for skills
/// that gain only a few completions' worth).
void expectBatchingAgrees(HarnessCase c, GlobalState base) {
  final started = startCase(c, base, 1).state;
  if (started == null) return;
  final ticks = ticksFromDuration(const Duration(hours: 1));
  final (_, stepped) = consumeManyTicks(
    started,
    ticks,
    random: Random(1),
    batch: false,
  );
  final (_, batched) = consumeManyTicks(started, ticks, random: Random(1));
  for (final skill in Skill.values) {
    final was = started.skillState(skill).xp;
    final s = stepped.skillState(skill).xp - was;
    final b = batched.skillState(skill).xp - was;
    expect(
      (b - s).abs(),
      lessThanOrEqualTo(s * 0.1 + 100),
      reason: '$skill XP: stepped +$s, batched +$b',
    );
  }
}
