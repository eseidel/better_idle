import 'dart:math';

import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/item_costs.dart';
import 'package:logic/src/data/level_cap_increases.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// Which column of the combat triangle a game mode reads.
///
/// Melvor's combat triangle sets carry one table per type; the mode picks
/// which applies.
enum CombatTriangleType {
  standard('Standard'),
  hardcore('Hardcore'),
  invertedHardcore('InvertedHardcore');

  const CombatTriangleType(this.jsonName);

  factory CombatTriangleType.fromJson(String json) => values.firstWhere(
    (t) => t.jsonName == json,
    orElse: () => throw ArgumentError('Unknown combat triangle: $json'),
  );

  /// The name Melvor's data uses for this type.
  final String jsonName;
}

/// A way to play the game, chosen when a save is created and fixed for its
/// lifetime.
///
/// Every difference between modes is a property here. The engine and UI ask
/// the mode what it allows rather than checking which mode it is.
@immutable
class GameMode {
  const GameMode({
    required this.id,
    required this.name,
    required this.description,
    required this.rules,
    required this.isPermadeath,
    required this.isEvent,
    required this.combatTriangle,
    required this.numberMultiplier,
    required this.hasRegen,
    required this.capNonCombatSkillLevels,
    required this.startingItems,
    required this.startingSkills,
    required this.skillUnlockCosts,
    this.allowAncientRelicDrops = false,
    this.playerModifiers = const ModifierDataSet([]),
    this.enemyModifiers = const ModifierDataSet([]),
    this.disabledModifiers = const {},
    this.disableItemDoubling = false,
    this.skillUnlockRequirements = const {},
    this.defaultInitialLevelCap,
    this.levelCapIncreases = const [],
    this.allowXPOverLevelCap = true,
    this.media,
    this.isSupported = true,
    this.defaultInitialAbyssalLevelCap,
    this.initialAbyssalLevelCaps = const {},
    this.abyssalLevelCapCost,
  });

  factory GameMode.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final allowSkillUnlock = json['allowSkillUnlock'] as bool? ?? false;
    final startingSkillsJson = json['startingSkills'] as List<dynamic>?;
    ModifierDataSet modifierSet(String key) => ModifierDataSet.fromJson(
      json[key] as Map<String, dynamic>? ?? const {},
      namespace: namespace,
    );
    return GameMode(
      isSupported: !_unsupportedKeys.any(json.containsKey),
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      description: json['description'] as String? ?? '',
      rules: (json['rules'] as List<dynamic>? ?? []).cast<String>(),
      media: json['media'] as String?,
      isPermadeath: json['isPermaDeath'] as bool? ?? false,
      isEvent: json['isEvent'] as bool? ?? false,
      combatTriangle: CombatTriangleType.fromJson(
        json['combatTriangle'] as String,
      ),
      numberMultiplier: json['hitpointMultiplier'] as int,
      hasRegen: json['hasRegen'] as bool? ?? true,
      capNonCombatSkillLevels:
          json['capNonCombatSkillLevels'] as bool? ?? false,
      startingItems: (json['startingItems'] as List<dynamic>? ?? [])
          .map(
            (e) => ItemCost.fromJson(
              e as Map<String, dynamic>,
              namespace: namespace,
            ),
          )
          .toList(),
      startingSkills: startingSkillsJson
          // Skills this game does not implement yet are dropped.
          ?.map((e) => Skill.maybeFromId(MelvorId(e as String)))
          .nonNulls
          .toSet(),
      skillUnlockCosts: allowSkillUnlock
          ? (json['skillUnlockCost'] as List<dynamic>).cast<int>()
          : const [],
      defaultInitialAbyssalLevelCap:
          json['defaultInitialAbyssalLevelCap'] as int?,
      initialAbyssalLevelCaps: {
        for (final entry
            in (json['initialAbyssalLevelCaps'] as List<dynamic>? ?? const [])
                .cast<Map<String, dynamic>>())
          ?Skill.maybeFromId(MelvorId(entry['skillID'] as String)):
              entry['value'] as int,
      },
      abyssalLevelCapCost: switch (json['abyssalLevelCapCost']) {
        final Map<String, dynamic> cost => LevelCapCost.fromJson(
          cost,
          namespace: namespace,
        ),
        _ => null,
      },
      allowAncientRelicDrops: json['allowAncientRelicDrops'] as bool? ?? false,
      playerModifiers: modifierSet('playerModifiers'),
      enemyModifiers: modifierSet('enemyModifiers'),
      disabledModifiers: {
        for (final key in json['disabledModifiers'] as List<dynamic>? ?? [])
          modifierNameFromKey(key as String),
      },
      // `disablePreservation` is read by nothing in Melvor (its modes turn
      // preservation off through playerModifiers and disabledModifiers),
      // so it is not modelled.
      disableItemDoubling: json['disableItemDoubling'] as bool? ?? false,
      defaultInitialLevelCap: json['defaultInitialLevelCap'] as int?,
      levelCapIncreases: [
        for (final id in json['levelCapIncreases'] as List<dynamic>? ?? [])
          MelvorId.fromJsonWithNamespace(
            id as String,
            defaultNamespace: namespace,
          ),
      ],
      allowXPOverLevelCap: json['allowXPOverLevelCap'] as bool? ?? true,
      skillUnlockRequirements: {
        for (final entry
            in (json['skillUnlockRequirements'] as List<dynamic>? ?? [])
                .cast<Map<String, dynamic>>())
          ?Skill.maybeFromId(
            MelvorId.fromJsonWithNamespace(
              entry['skillID'] as String,
              defaultNamespace: namespace,
            ),
          ): [
            for (final req
                in (entry['requirements'] as List<dynamic>)
                    .cast<Map<String, dynamic>>())
              ShopRequirement.fromJson(req, namespace: namespace),
          ],
      },
    );
  }

  /// Data keys for rules that depend on systems this game does not have yet
  /// (purchasable level caps, per-skill starting caps, mode-wide combat
  /// effects).
  static const _unsupportedKeys = [
    'levelCapCost',
    'initialLevelCaps',
    'enemyPassives',
    'enemySpecialAttacks',
    'playerCombatEffects',
    'enemyCombatEffects',
    'overrideMaxHitpoints',
  ];

  /// Melvor's Standard mode, used when the data has none (test fixtures).
  static const defaultStandard = GameMode(
    id: GameModeRegistry.standardId,
    name: 'Standard Mode',
    description: '',
    rules: [],
    isPermadeath: false,
    isEvent: false,
    combatTriangle: CombatTriangleType.standard,
    numberMultiplier: 10,
    hasRegen: true,
    capNonCombatSkillLevels: false,
    startingItems: [],
    startingSkills: null,
    skillUnlockCosts: [],
  );

  final MelvorId id;
  final String name;

  /// One line saying who the mode is for.
  final String description;

  /// The rules as Melvor words them, for the mode picker.
  final List<String> rules;

  /// The asset path for the mode's icon.
  final String? media;

  /// Whether dying ends the character for good.
  final bool isPermadeath;

  /// Whether this was a limited-time event mode. Event modes are not offered
  /// for new saves.
  final bool isEvent;

  /// Which combat triangle table applies.
  final CombatTriangleType combatTriangle;

  /// Melvor's `numberMultiplier` (the data's `hitpointMultiplier`): hit
  /// points per Hitpoints level, and the scale of every damage, healing
  /// and regeneration amount. Standard and Hardcore use 10, Adventure 100.
  ///
  /// This is the one place the engine reads the scale from; read it through
  /// `GlobalState.numberMultiplier`.
  final int numberMultiplier;

  /// Whether hit points regenerate passively over time.
  final bool hasRegen;

  /// Whether non-combat skill levels are capped at the player's combat level.
  final bool capNonCombatSkillLevels;

  /// Items placed in the bank when a save is created.
  final List<ItemCost> startingItems;

  /// The skills unlocked when a save is created, or null if every skill
  /// starts unlocked.
  final Set<Skill>? startingSkills;

  /// GP cost of each further skill unlock, by how many skills have been
  /// bought so far. The last entry repeats. Empty when skills cannot be
  /// bought.
  final List<int> skillUnlockCosts;

  /// Whether training skills finds Ancient Relics (Ancient Relics mode).
  final bool allowAncientRelicDrops;

  /// Modifiers the mode gives the player throughout (the speed run modes'
  /// faster intervals, Ancient Relics' turned-off doubling and
  /// preservation).
  final ModifierDataSet playerModifiers;

  /// Modifiers the mode gives every enemy.
  final ModifierDataSet enemyModifiers;

  /// Modifiers that count for nothing in this mode, from any source
  /// (`Modifier.disabled`, which `ModifierTable.addModifier` skips).
  final Set<String> disabledModifiers;

  /// Whether Thieving's stealth adds nothing to the doubling chance
  /// (`Thieving.getUncappedDoublingChance`).
  final bool disableItemDoubling;

  /// Skills that unlock by themselves once their requirements are met
  /// (`Skill.autoUnlock`): Ancient Relics opens Fishing and Cooking with
  /// Impending Darkness.
  final Map<Skill, List<ShopRequirement>> skillUnlockRequirements;

  /// Every skill's starting level cap, when the mode caps levels.
  final int? defaultInitialLevelCap;

  /// The [SkillLevelCapIncrease]s that raise this mode's caps.
  final List<MelvorId> levelCapIncreases;

  /// Whether skills keep earning XP at their level cap. When false, XP
  /// stops at the cap (`Skill.capXPForGamemode`).
  final bool allowXPOverLevelCap;

  /// Whether the mode caps skill levels below the game's own caps. Abyssal
  /// level caps are [initialAbyssalLevelCap].
  bool get capsLevels => defaultInitialLevelCap != null;

  /// False when the mode's rules need a system this game does not have yet.
  final bool isSupported;

  /// The abyssal level cap every skill starts at, unless
  /// [initialAbyssalLevelCaps] names it; null for no starting cap.
  final int? defaultInitialAbyssalLevelCap;

  /// Skills whose abyssal level cap starts somewhere other than
  /// [defaultInitialAbyssalLevelCap] (Adventure's combat skills: 60).
  final Map<Skill, int> initialAbyssalLevelCaps;

  /// What buying a higher abyssal level cap costs, or null if this mode
  /// doesn't sell them.
  final LevelCapCost? abyssalLevelCapCost;

  /// The abyssal level cap [skill] starts at, or null if the mode sets none
  /// (Game.onLoad's `initialAbyssalLevelCaps` and
  /// `defaultInitialAbyssalLevelCap`).
  int? initialAbyssalLevelCap(Skill skill) =>
      initialAbyssalLevelCaps[skill] ?? defaultInitialAbyssalLevelCap;

  /// Whether new saves may pick this mode: not a past event, and every rule
  /// it has is one this game enforces.
  bool get isSelectable => !isEvent && isSupported;

  /// Whether some skills start locked.
  bool get hasSkillLocks => startingSkills != null;

  @override
  String toString() => 'GameMode($id)';
}

/// What a game mode charges to raise a skill's level cap
/// (`LevelCapIncreaseCost` in gamemode.js). Each purchase raises the cap by
/// [increase], up to the lowest level of the [skillLevelGates] plus
/// [baseGateLevel], and costs more the more have been bought.
@immutable
class LevelCapCost {
  const LevelCapCost({
    required this.increase,
    required this.baseCost,
    required this.scalingFactor,
    required this.maxCostScaling,
    this.skillLevelGates = const [],
    this.baseGateLevel = 0,
  });

  factory LevelCapCost.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) => LevelCapCost(
    increase: json['increase'] as int,
    baseCost: ItemCurrencyCosts.fromJson(
      json['baseCost'] as Map<String, dynamic>,
      namespace: namespace,
    ),
    scalingFactor: (json['scalingFactor'] as num).toDouble(),
    maxCostScaling: (json['maxCostScaling'] as num).toDouble(),
    skillLevelGates: [
      for (final id in json['skillLevelGates'] as List<dynamic>? ?? const [])
        ?Skill.maybeFromId(MelvorId(id as String)),
    ],
    baseGateLevel: json['baseGateLevel'] as int? ?? 0,
  );

  /// Levels each purchase adds to the cap.
  final int increase;

  /// The first purchase's cost.
  final ItemCurrencyCosts baseCost;

  /// Each purchase costs this much more than the last, as a multiplier...
  final double scalingFactor;

  /// ...up to this multiple of [baseCost].
  final double maxCostScaling;

  /// The skills whose levels gate purchases. Their own caps are not sold.
  final List<Skill> skillLevelGates;

  /// How far past the lowest gating level a cap may be bought.
  final int baseGateLevel;

  /// What [count] purchases cost after [bought] have been made, across all
  /// skills (`getCosts`).
  ItemCurrencyCosts costOf({required int bought, required int count}) {
    var total = ItemCurrencyCosts.empty;
    for (var i = bought; i < bought + count; i++) {
      total += baseCost.scaled(min(pow(scalingFactor, i), maxCostScaling));
    }
    return total;
  }

  /// How many purchases a cap of [currentCap] can take when the lowest
  /// gating skill is at [lowestGateLevel], never past [maxCap]
  /// (`getMaxIncreases`).
  int maxIncreases({
    required int lowestGateLevel,
    required int currentCap,
    required int maxCap,
  }) {
    final gateLevel = lowestGateLevel + baseGateLevel;
    final purchaseCap = min((gateLevel ~/ increase) * increase, maxCap);
    return max(0, ((purchaseCap - currentCap) / increase).ceil());
  }
}

/// All game modes in the data.
@immutable
class GameModeRegistry {
  GameModeRegistry(this.all) : _byId = {for (final m in all) m.id: m};

  const GameModeRegistry.empty() : all = const [], _byId = const {};

  static const standardId = MelvorId('melvorD:Standard');

  /// Every mode, in data order.
  final List<GameMode> all;
  final Map<MelvorId, GameMode> _byId;

  /// The default mode; also the mode of saves made before modes existed.
  GameMode get standard => _byId[standardId] ?? GameMode.defaultStandard;

  /// Modes a new save may pick, in data order.
  List<GameMode> get selectable {
    final modes = all.where((m) => m.isSelectable).toList();
    return modes.isEmpty ? [standard] : modes;
  }

  /// Returns the mode with [id], or throws if there is none.
  GameMode byId(MelvorId id) {
    if (id == standardId) return standard;
    return _byId[id] ?? (throw StateError('Missing game mode with id: $id'));
  }
}
