import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart';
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
    required this.hitpointMultiplier,
    required this.hasRegen,
    required this.capNonCombatSkillLevels,
    required this.startingItems,
    required this.startingSkills,
    required this.skillUnlockCosts,
    this.media,
    this.isSupported = true,
  });

  factory GameMode.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final allowSkillUnlock = json['allowSkillUnlock'] as bool? ?? false;
    final startingSkillsJson = json['startingSkills'] as List<dynamic>?;
    final playerModifiers = json['playerModifiers'] as Map? ?? const {};
    final enemyModifiers = json['enemyModifiers'] as Map? ?? const {};
    return GameMode(
      isSupported:
          playerModifiers.isEmpty &&
          enemyModifiers.isEmpty &&
          !_unsupportedKeys.any(json.containsKey),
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
      hitpointMultiplier: json['hitpointMultiplier'] as int,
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
    );
  }

  /// Data keys for rules that depend on systems this game does not have yet
  /// (purchasable level caps, ancient relics, mode-wide combat effects).
  static const _unsupportedKeys = [
    'levelCapIncreases',
    'levelCapCost',
    'defaultInitialLevelCap',
    'initialLevelCaps',
    'allowAncientRelicDrops',
    'disabledModifiers',
    'disablePreservation',
    'disableItemDoubling',
    'enemyPassives',
    'enemySpecialAttacks',
    'playerCombatEffects',
    'enemyCombatEffects',
    'overrideMaxHitpoints',
    'skillUnlockRequirements',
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
    hitpointMultiplier: 10,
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

  /// Melvor's number multiplier: hit points per Hitpoints level, and the
  /// scale of damage and healing. Standard and Hardcore use 10.
  final int hitpointMultiplier;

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

  /// False when the mode's rules need a system this game does not have yet.
  final bool isSupported;

  /// Whether new saves may pick this mode: not a past event, and every rule
  /// it has is one this game enforces.
  bool get isSelectable => !isEvent && isSupported;

  /// Whether some skills start locked.
  bool get hasSkillLocks => startingSkills != null;

  @override
  String toString() => 'GameMode($id)';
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
