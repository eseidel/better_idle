import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/modifier_metadata.dart';
import 'package:meta/meta.dart';

/// The base interval for studying constellations (3 seconds).
const _astrologyStudyDuration = Duration(seconds: 3);

/// Type of astrology modifier (standard uses stardust, unique uses golden).
enum AstrologyModifierType {
  standard,
  unique;

  /// The item ID for the currency used to buy this modifier type.
  MelvorId get currencyItemId => switch (this) {
    AstrologyModifierType.standard => const MelvorId('melvorF:Stardust'),
    AstrologyModifierType.unique => const MelvorId('melvorF:Golden_Stardust'),
  };
}

/// A single modifier that can be purchased multiple times on a constellation.
@immutable
class AstrologyModifier {
  const AstrologyModifier({
    required this.type,
    required this.modifiers,
    required this.maxCount,
    required this.costs,
    required this.unlockMasteryLevel,
    this.targetsEnemy = false,
  });

  factory AstrologyModifier.fromJson(
    Map<String, dynamic> json,
    AstrologyModifierType type, {
    required String namespace,
  }) {
    // Throne of the Herald adds constellation modifiers that apply to the
    // enemy instead.
    final playerModifiers = json['modifiers'] as Map<String, dynamic>?;
    final modifiers =
        playerModifiers ?? json['enemyModifiers'] as Map<String, dynamic>;

    // Parse costs
    final costsJson = json['costs'] as List<dynamic>;
    final costs = costsJson.map((c) => c as int).toList();

    // Parse unlock requirements (mastery level)
    var unlockMasteryLevel = 1;
    final requirements = json['unlockRequirements'] as List<dynamic>?;
    if (requirements != null && requirements.isNotEmpty) {
      final req = requirements[0] as Map<String, dynamic>;
      if (req['type'] == 'MasteryLevel') {
        unlockMasteryLevel = req['level'] as int;
      }
    }

    return AstrologyModifier(
      type: type,
      modifiers: ModifierDataSet.fromJson(modifiers, namespace: namespace),
      maxCount: json['maxCount'] as int,
      costs: costs,
      unlockMasteryLevel: unlockMasteryLevel,
      targetsEnemy: playerModifiers == null,
    );
  }

  /// Whether this is a standard or unique modifier.
  final AstrologyModifierType type;

  /// What one purchase gives, every stat with its own value and scope; each
  /// purchase adds this again (Melvor: `Astrology.addAstroModProvidedStats`).
  final ModifierDataSet modifiers;

  /// Maximum number of times this modifier can be purchased.
  final int maxCount;

  /// Cost for each purchase level (length == maxCount).
  final List<int> costs;

  /// Mastery level required to unlock this modifier.
  final int unlockMasteryLevel;

  /// Whether this modifies the enemy in combat rather than the player.
  final bool targetsEnemy;

  /// The modifiers [level] purchases give.
  ModifierDataSet modifiersAt(int level) => modifiers.scaled(level);

  /// One display line per stat and scope for the total effect at
  /// [currentLevel] (e.g. "+3% Woodcutting Skill XP").
  List<String> formatDescriptionLines(
    ModifierMetadataRegistry registry, {
    required int currentLevel,
  }) => registry.describeModifiers(modifiersAt(currentLevel));

  /// The values each purchase adds, e.g. "(+1% per level)" or, for a
  /// modifier with several stats, "(-1%, +5 per level)".
  String formatIncrementDescription(ModifierMetadataRegistry registry) {
    final values = {
      for (final modifier in modifiers.modifiers)
        for (final entry in modifier.entries)
          registry.formatValue(name: modifier.name, value: entry.value),
    };
    return '(${values.join(', ')} per level)';
  }

  /// Returns the cost for the next purchase, or null if maxed out.
  int? costForLevel(int currentLevel) {
    if (currentLevel >= maxCount) return null;
    return costs[currentLevel];
  }
}

/// An astrology constellation action parsed from Melvor data.
///
/// Astrology actions represent constellations that can be studied to gain XP
/// and unlock modifiers that affect other skills.
@immutable
class AstrologyAction extends SkillAction {
  const AstrologyAction({
    required super.id,
    required super.name,
    required super.unlockLevel,
    required super.xp,
    required this.media,
    required this.skillIds,
    required this.standardModifiers,
    required this.uniqueModifiers,
    this.masteryXpModifier,
    this.canLocateMeteorites = true,
    this.canLocateStarfalls = false,
  }) : super(skill: Skill.astrology, duration: _astrologyStudyDuration);

  factory AstrologyAction.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final localId = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );

    // Parse the skillIDs that this constellation affects
    final skillIdsJson = json['skillIDs'] as List<dynamic>? ?? [];
    final skillIds = skillIdsJson
        .map((s) => MelvorId.fromJson(s as String))
        .toList();

    // Parse standard modifiers (use stardust)
    final standardModifiersJson =
        json['standardModifiers'] as List<dynamic>? ?? [];
    final standardModifiers = standardModifiersJson
        .map(
          (m) => AstrologyModifier.fromJson(
            m as Map<String, dynamic>,
            AstrologyModifierType.standard,
            namespace: namespace,
          ),
        )
        .toList();

    // Parse unique modifiers (use golden stardust)
    final uniqueModifiersJson = json['uniqueModifiers'] as List<dynamic>? ?? [];
    final uniqueModifiers = uniqueModifiersJson
        .map(
          (m) => AstrologyModifier.fromJson(
            m as Map<String, dynamic>,
            AstrologyModifierType.unique,
            namespace: namespace,
          ),
        )
        .toList();

    return AstrologyAction(
      id: ActionId(Skill.astrology.id, localId),
      name: json['name'] as String,
      unlockLevel: json['level'] as int,
      xp: json['baseExperience'] as int,
      media: json['media'] as String,
      skillIds: skillIds,
      standardModifiers: standardModifiers,
      uniqueModifiers: uniqueModifiers,
      masteryXpModifier: json['masteryXPModifier'] as String?,
      canLocateMeteorites: json['canLocateMeteorites'] as bool? ?? true,
      canLocateStarfalls: json['canLocateStarfalls'] as bool? ?? false,
    );
  }

  /// The media path for the constellation icon.
  final String media;

  /// The skill IDs that this constellation provides modifiers for.
  final List<MelvorId> skillIds;

  /// Standard modifiers that can be purchased with stardust.
  final List<AstrologyModifier> standardModifiers;

  /// Unique modifiers that can be purchased with golden stardust.
  final List<AstrologyModifier> uniqueModifiers;

  /// The modifier (`skillMasteryXPPerDeedree`, ...) that gives mastery XP for
  /// every fully upgraded modifier of this constellation, or null.
  final String? masteryXpModifier;

  /// Whether studying this constellation can locate a meteorite (Melvor:
  /// `AstrologyRecipe.canLocateMeteorite`); Into the Abyss's can't.
  final bool canLocateMeteorites;

  /// Whether studying this constellation can locate a starfall (Melvor:
  /// `AstrologyRecipe.canLocateStarfalls`); only Into the Abyss's can.
  final bool canLocateStarfalls;
}

/// Registry for astrology skill data.
@immutable
class AstrologyRegistry {
  const AstrologyRegistry(this.actions) : _byId = null;

  const AstrologyRegistry._withCache(this.actions, this._byId);

  /// All astrology constellation actions.
  final List<AstrologyAction> actions;

  final Map<MelvorId, AstrologyAction>? _byId;

  Map<MelvorId, AstrologyAction> get _actionMap {
    if (_byId != null) return _byId;
    return {for (final a in actions) a.id.localId: a};
  }

  /// Look up an astrology action by its local ID.
  AstrologyAction? byId(MelvorId localId) => _actionMap[localId];

  /// Create a cached version for faster lookups.
  AstrologyRegistry withCache() {
    if (_byId != null) return this;
    return AstrologyRegistry._withCache(actions, _actionMap);
  }
}
