// Platform-neutral core of the resume benchmark, shared by the native entry
// point (tool/benchmark_resume.dart) and the web one
// (tool/benchmark_resume_web.dart), so the same saves and cases are measured
// under AOT, JIT, dart2js and dart2wasm.
//
// It must not import dart:io.

import 'dart:convert';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:logic/logic.dart';

/// Which save a benchmark case resumes.
enum BenchSave {
  /// A fresh game: no pets, purchases, gear or mastery, and the action's
  /// skill just at the level the action needs.
  empty,

  /// A late-game save: every skill at 99, every pet, every shop purchase,
  /// a full set of gear, a familiar and a potion for the skill, and mastery
  /// 99 on every action. This is where modifier lookups are expensive.
  lateGame,
}

/// An action to resume, named by skill and action name.
class BenchCase {
  const BenchCase(this.skill, this.actionName);

  /// Parses `skill:Action Name`, e.g. `woodcutting:Normal Tree`.
  factory BenchCase.parse(String spec) {
    final i = spec.indexOf(':');
    if (i < 0) throw FormatException('Expected skill:Action Name', spec);
    return BenchCase(spec.substring(0, i), spec.substring(i + 1));
  }

  /// Lower-case skill name, or `combat` for a monster.
  final String skill;
  final String actionName;

  @override
  String toString() => '$skill:$actionName';
}

/// The cases run when none are named.
const defaultCases = <BenchCase>[
  BenchCase('woodcutting', 'Normal Tree'),
  BenchCase('mining', 'Copper'),
  BenchCase('smithing', 'Bronze Bar'),
  BenchCase('combat', 'Chicken'),
];

/// Finds the action for [c]. Names are not unique across skills (Golbin is
/// both a thieving target and a monster), hence the skill.
Action findAction(Registries registries, BenchCase c) {
  final action = registries.allActions.firstWhereOrNull(
    (a) => c.skill == 'combat'
        ? a is CombatAction && a.name == c.actionName
        : a.name == c.actionName && a.skill.name.toLowerCase() == c.skill,
  );
  if (action == null) throw ArgumentError('Unknown action $c');
  return action;
}

/// A new game at a fixed start time, like the fixed seed, so runs are
/// reproducible.
GlobalState emptySave(Registries registries) =>
    GlobalState.empty(registries).copyWith(updatedAt: DateTime.utc(2026));

/// Builds the save for [save] with [action] running.
GlobalState buildSave(Registries registries, Action action, BenchSave save) {
  final base = switch (save) {
    BenchSave.empty => emptySave(registries),
    BenchSave.lateGame => withSkillBoosts(
      registries,
      lateGameSave(registries),
      action,
    ),
  };
  return prepareSave(
    registries,
    base,
    action,
  ).startAction(action, random: Random(1));
}

/// [base] ready to start [action]: its skill raised to the action's level
/// if below it, and supplied by [supplyFor].
GlobalState prepareSave(
  Registries registries,
  GlobalState base,
  Action action,
) {
  var state = base;
  if (action is SkillAction &&
      state.skillState(action.skill).skillLevel < action.unlockLevel) {
    // Just high enough to start the action, past 99 for an expansion's.
    final skill = state.skillState(action.skill);
    state = state.copyWith(
      skillStates: {
        ...state.skillStates,
        action.skill: SkillState(
          xp: startXpForLevel(action.unlockLevel),
          masteryPoolXp: skill.masteryPoolXp,
          abyssalXp: skill.abyssalXp,
          otherRealmPoolXp: skill.otherRealmPoolXp,
          levelCap: max(skill.levelCap, action.unlockLevel),
        ),
      },
    );
  }
  return supplyFor(registries, state, action);
}

/// [base] with what [action] consumes, enough for days: its inputs, food
/// and auto-eat for a fight, and a mark for a familiar's tablets.
GlobalState supplyFor(Registries registries, GlobalState base, Action action) {
  var state = base;
  if (action is SkillAction && action.recipe.inputs.isNotEmpty) {
    var inventory = state.inventory;
    for (final input in action.recipe.inputs.keys) {
      inventory = inventory.adding(
        ItemStack(registries.items.byId(input), count: 10000000),
      );
    }
    state = state.copyWith(inventory: inventory);
  }
  // A failed pickpocket hurts too.
  if (action is CombatAction || action is ThievingAction) {
    state = combatSupplies(registries, state);
  }
  if (action is SummoningAction) {
    // Crafting a familiar's tablets takes one of its marks.
    state = state.copyWith(
      summoning: state.summoning.withMarks(action.productId, 1),
    );
  }
  if (action is ThievingAction &&
      !action.allowsDamageType(state.playerDamageType)) {
    // The late-game weapon may deal abyssal damage, which Melvor-realm NPCs
    // refuse: pickpocket bare-handed instead.
    final gear = {...state.equipment.gearSlots}..remove(EquipmentSlot.weapon);
    state = state.copyWith(
      equipment: state.equipment.copyWith(gearSlots: gear),
    );
  }
  return state;
}

/// Food and auto-eat, so a combat or thieving case runs for the whole
/// resume. Without them even a fresh player slowly loses to Chickens (regen
/// cannot keep up), or to a fresh thief's failed pickpockets, and the case
/// would end at the first death and measure nothing.
GlobalState combatSupplies(Registries registries, GlobalState state) {
  const autoEat = MelvorId('melvorD:Auto_Eat_Tier_I');
  final food = registries.items.byId(const MelvorId('melvorD:Shrimp'));
  return state.copyWith(
    equipment: state.equipment.equipFood(ItemStack(food, count: 10000000)),
    shop: state.shop.owns(autoEat)
        ? state.shop
        : ShopState(purchaseCounts: {...state.shop.purchaseCounts, autoEat: 1}),
  );
}

/// A late-game save: every skill at 99 with full mastery, every pet and
/// shop purchase, and the last-listed (highest tier) gear in each slot.
GlobalState lateGameSave(Registries registries) {
  final state = emptySave(registries);
  final xp99 = startXpForLevel(99);
  final skillStates = {
    for (final skill in Skill.values)
      skill: SkillState(
        xp: xp99,
        masteryPoolXp: maxMasteryPoolXpForSkill(registries, skill).toDouble(),
      ),
  };
  final actionStates = {
    for (final skill in Skill.values)
      for (final a in registries.masteryActionsForSkill(skill))
        a.id: ActionState(masteryXp: maxMasteryXp),
  };

  // The last item listed for each gear slot; later items are higher tier.
  final gear = <EquipmentSlot, Item>{};
  for (final item in registries.items.all) {
    for (final slot in item.validSlots) {
      if (slot.isSummonSlot || slot == EquipmentSlot.consumable) continue;
      gear[slot] = item;
    }
  }

  return state.copyWith(
    skillStates: skillStates,
    actionStates: actionStates,
    unlockedPets: {for (final p in registries.pets.pets) p.id},
    shop: ShopState(
      purchaseCounts: {for (final p in registries.shop.all) p.id: 1},
    ),
    equipment: state.equipment.copyWith(gearSlots: gear),
  );
}

/// [state] with a familiar and the best potion for [action]'s skill.
GlobalState withSkillBoosts(
  Registries registries,
  GlobalState state,
  Action action,
) {
  var inventory = state.inventory;
  var equipment = state.equipment;
  final familiar = registries.summoning
      .familiarsForSkill(action.skill)
      .firstOrNull;
  if (familiar != null) {
    final tablet = registries.items.byId(familiar.productId);
    equipment = equipment.copyWith(
      gearSlots: {...equipment.gearSlots, EquipmentSlot.summon1: tablet},
      summonCounts: {EquipmentSlot.summon1: 10000000},
    );
  }

  final potion = registries.items.all.lastWhereOrNull(
    (i) => i.isPotion && i.potionAction == action.skill.id,
  );
  final selectedPotions = <MelvorId, MelvorId>{};
  if (potion != null) {
    inventory = inventory.adding(ItemStack(potion, count: 100000));
    selectedPotions[action.skill.id] = potion.id;
  }

  return state.copyWith(
    equipment: equipment,
    inventory: inventory,
    selectedPotions: {...state.selectedPotions, ...selectedPotions},
  );
}

/// One measured resume.
class BenchResult {
  const BenchResult({
    required this.benchCase,
    required this.save,
    required this.duration,
    required this.elapsed,
    required this.ticks,
    this.digest,
  });

  final BenchCase benchCase;
  final BenchSave save;
  final Duration duration;
  final Duration elapsed;
  final int ticks;

  /// A digest of the resumed state, with `--digest`: equal digests from two
  /// builds mean a change kept the simulation exactly the same.
  final String? digest;

  double get ticksPerSecond => ticks / (elapsed.inMicroseconds / 1e6);

  String format() {
    final secs = (elapsed.inMicroseconds / 1e6).toStringAsFixed(2);
    final rate = (ticksPerSecond / 1e6).toStringAsFixed(2);
    return '${save.name.padRight(8)} ${benchCase.toString().padRight(24)} '
        '${duration.inHours.toString().padLeft(4)}h '
        '${secs.padLeft(8)}s ${rate.padLeft(7)}M ticks/s'
        '${digest == null ? '' : '  $digest'}';
  }

  Map<String, Object> toJson() => {
    'case': benchCase.toString(),
    'save': save.name,
    'hours': duration.inHours,
    'seconds': elapsed.inMicroseconds / 1e6,
    'ticksPerSecond': ticksPerSecond,
    'digest': ?digest,
  };
}

/// A modifier the benchmark puts on a ring in place of the save's, to
/// measure a code path only some gear reaches.
class BenchModifier {
  const BenchModifier(this.name, this.value, {this.currency});

  /// Parses `name=value`, or `name=value@currency` for a modifier asked for
  /// a currency, e.g. `fletchingItemToCurrencyChance=30@gp`.
  factory BenchModifier.parse(String spec) {
    final match = RegExp(r'^(\w+)=(-?[\d.]+)(?:@(\w+))?$').firstMatch(spec);
    if (match == null) {
      throw FormatException('Expected name=value[@currency]', spec);
    }
    return BenchModifier(
      match[1]!,
      num.parse(match[2]!),
      currency: match[3] == null ? null : Currency.values.byName(match[3]!),
    );
  }

  final String name;
  final num value;
  final Currency? currency;
}

/// [state] wearing a ring with [modifiers] in place of its own.
GlobalState wearBenchRing(GlobalState state, List<BenchModifier> modifiers) {
  if (modifiers.isEmpty) return state;
  final ring = Item(
    id: const MelvorId('bench:Ring'),
    name: 'Benchmark ring',
    itemType: 'Equipment',
    sellsFor: 1,
    validSlots: const [EquipmentSlot.ring],
    modifiers: ModifierDataSet([
      for (final m in modifiers)
        ModifierData(
          name: m.name,
          entries: [
            ModifierEntry(
              value: m.value,
              scope: ModifierScope(currencyId: m.currency?.id),
            ),
          ],
        ),
    ]),
  );
  return state.copyWith(
    equipment: state.equipment.equipGear(ring, EquipmentSlot.ring).$1,
  );
}

/// Resumes [benchCase] on [save] after [away], with a fixed seed.
BenchResult runResume(
  Registries registries,
  BenchCase benchCase,
  BenchSave save,
  Duration away, {
  bool digest = false,
  List<BenchModifier> modifiers = const [],
}) {
  final action = findAction(registries, benchCase);
  final state = wearBenchRing(buildSave(registries, action, save), modifiers);
  final ticks = ticksFromDuration(away);
  final stopwatch = Stopwatch()..start();
  final (_, resumed) = consumeManyTicks(
    state,
    ticks,
    endTime: state.updatedAt.add(away),
    random: Random(42),
  );
  stopwatch.stop();
  return BenchResult(
    benchCase: benchCase,
    save: save,
    duration: away,
    elapsed: stopwatch.elapsed,
    ticks: ticks,
    digest: digest ? stateDigest(resumed) : null,
  );
}

/// A short digest of [state]'s JSON, for telling whether two builds
/// simulate alike. A polynomial hash modulo a prime small enough that
/// every step stays exact in JavaScript's doubles, so the VM and the web
/// agree.
String stateDigest(GlobalState state) {
  const prime = 1000000007;
  var hash = 0;
  for (final unit in jsonEncode(state.toJson()).codeUnits) {
    hash = (hash * 31 + unit) % prime;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

/// What to run, parsed from the command line by [SuiteOptions.parse].
class SuiteOptions {
  const SuiteOptions({
    this.cases = defaultCases,
    this.saves = BenchSave.values,
    this.durations = const [Duration(days: 1)],
    this.repeat = 1,
    this.json = false,
    this.digest = false,
    this.modifiers = const [],
  });

  /// Parses the shared command-line options. Returns null and logs [usage]
  /// if [args] are invalid.
  static SuiteOptions? parse(List<String> args, void Function(String) log) {
    final cases = <BenchCase>[];
    var saves = BenchSave.values;
    var durations = const [Duration(days: 1)];
    var repeat = 1;
    var json = false;
    var digest = false;
    final modifiers = <BenchModifier>[];
    for (final arg in args) {
      if (arg == '--json') {
        json = true;
      } else if (arg == '--digest') {
        digest = true;
      } else if (arg.startsWith('--save=')) {
        saves = arg
            .substring(7)
            .split(',')
            .map(BenchSave.values.byName)
            .toList();
      } else if (arg.startsWith('--hours=')) {
        durations = arg
            .substring(8)
            .split(',')
            .map((h) => Duration(hours: int.parse(h)))
            .toList();
      } else if (arg.startsWith('--repeat=')) {
        repeat = int.parse(arg.substring(9));
      } else if (arg.startsWith('--modifier=')) {
        modifiers.add(BenchModifier.parse(arg.substring(11)));
      } else if (arg.startsWith('--')) {
        log(usage);
        return null;
      } else {
        cases.add(BenchCase.parse(arg));
      }
    }
    return SuiteOptions(
      cases: cases.isEmpty ? defaultCases : cases,
      saves: saves,
      durations: durations,
      repeat: repeat,
      json: json,
      digest: digest,
      modifiers: modifiers,
    );
  }

  final List<BenchCase> cases;
  final List<BenchSave> saves;
  final List<Duration> durations;

  /// Runs of each case; the fastest is reported, which is the least noisy
  /// estimate on a busy machine.
  final int repeat;

  /// Print one JSON object per result instead of a table row.
  final bool json;

  /// Report a digest of each resumed state ([BenchResult.digest]).
  final bool digest;

  /// Modifiers worn on a ring in place of the save's ([wearBenchRing]).
  final List<BenchModifier> modifiers;
}

/// Runs every combination of cases, saves and durations in [options],
/// logging each result as it completes, after a short warm-up so JIT and
/// dart2js numbers measure steady state.
List<BenchResult> runSuite(
  Registries registries,
  SuiteOptions options, {
  required void Function(String line) log,
}) {
  for (final c in options.cases) {
    final action = findAction(registries, c);
    consumeManyTicks(
      buildSave(registries, action, BenchSave.lateGame),
      ticksFromDuration(const Duration(minutes: 30)),
      random: Random(0),
    );
  }
  final results = <BenchResult>[];
  for (final save in options.saves) {
    for (final c in options.cases) {
      for (final away in options.durations) {
        final result = List.generate(
          options.repeat,
          (_) => runResume(
            registries,
            c,
            save,
            away,
            digest: options.digest,
            modifiers: options.modifiers,
          ),
        ).reduce((a, b) => a.elapsed <= b.elapsed ? a : b);
        results.add(result);
        log(options.json ? jsonEncode(result.toJson()) : result.format());
      }
    }
  }
  return results;
}

const usage = '''
Options:
  [skill:Action Name ...]   cases to run (default: woodcutting:Normal Tree,
                            mining:Copper, smithing:Bronze Bar, combat:Chicken)
  --save=empty,lateGame     which saves (default: both)
  --hours=24,72,168         how long the player was away (default: 24)
  --repeat=N                run each case N times and report the fastest
  --json                    one JSON object per result
  --digest                  print a digest of each resumed state, to check
                            that a change keeps the simulation the same
  --modifier=name=value[@currency]
                            wear a ring with this modifier (asked for that
                            currency, e.g. gp) in place of the save's ring;
                            repeat for more''';
