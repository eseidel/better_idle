import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/shop.dart' show ShopRequirement;
import 'package:logic/src/json.dart';
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/src/types/drop.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/modifier_metadata.dart';
import 'package:meta/meta.dart';

/// The base interval for studying constellations (3 seconds).
const _astrologyStudyDuration = Duration(seconds: 3);

/// Type of astrology modifier: standard ones are bought with Stardust,
/// unique ones with Golden Stardust and Into the Abyss's abyssal ones with
/// Abyssal Stardust.
enum AstrologyModifierType {
  standard,
  unique,
  abyssal;

  /// The item ID for the currency used to buy this modifier type.
  MelvorId get currencyItemId => switch (this) {
    AstrologyModifierType.standard => const MelvorId('melvorF:Stardust'),
    AstrologyModifierType.unique => const MelvorId('melvorF:Golden_Stardust'),
    AstrologyModifierType.abyssal => const MelvorId(
      'melvorItA:Abyssal_Stardust',
    ),
  };
}

/// The items a constellation without its own `randomItems` can find
/// (`AstrologyRecipe.DEFAULT_RANDOM_ITEMS`).
const _defaultRandomItems = [
  MelvorId('melvorF:Stardust'),
  MelvorId('melvorF:Golden_Stardust'),
];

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
    this.otherRequirements = const [],
    this.conditionalModifiers = const [],
  });

  factory AstrologyModifier.fromJson(
    Map<String, dynamic> json,
    AstrologyModifierType type, {
    required String namespace,
  }) {
    // Throne of the Herald adds constellation modifiers that apply to the
    // enemy instead, and Into the Abyss ones that only have conditional
    // modifiers.
    final playerModifiers = json['modifiers'] as Map<String, dynamic>?;
    final enemyModifiers = json['enemyModifiers'] as Map<String, dynamic>?;
    final modifiers = playerModifiers ?? enemyModifiers;

    // Parse costs
    final costsJson = json['costs'] as List<dynamic>;
    final costs = costsJson.map((c) => c as int).toList();

    // The constellation's own mastery level gates every modifier; Into the
    // Abyss's also ask for another skill's abyssal level.
    var unlockMasteryLevel = 1;
    final otherRequirements = <Map<String, dynamic>>[];
    for (final req
        in (json['unlockRequirements'] as List<dynamic>? ?? [])
            .cast<Map<String, dynamic>>()) {
      if (req['type'] == 'MasteryLevel') {
        unlockMasteryLevel = req['level'] as int;
      } else {
        otherRequirements.add(req);
      }
    }

    return AstrologyModifier(
      type: type,
      modifiers: modifiers == null
          ? const ModifierDataSet([])
          : ModifierDataSet.fromJson(modifiers, namespace: namespace),
      maxCount: json['maxCount'] as int,
      costs: costs,
      unlockMasteryLevel: unlockMasteryLevel,
      targetsEnemy: playerModifiers == null && enemyModifiers != null,
      otherRequirements: ShopRequirement.parseEntryRequirements(
        otherRequirements,
        namespace: namespace,
      ),
      conditionalModifiers:
          maybeList<ConditionalModifier>(
            json['conditionalModifiers'],
            (e) => ConditionalModifier.fromJson(e, namespace: namespace),
          ) ??
          const [],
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

  /// What else unlocking this modifier needs, such as another skill's
  /// abyssal level. A requirement this game can't check keeps it locked.
  final List<ShopRequirement> otherRequirements;

  /// Whether this modifies the enemy in combat rather than the player.
  final bool targetsEnemy;

  /// Modifiers that apply only while their condition holds, such as an
  /// abyssal modifier that needs the enemy corrupted.
  final List<ConditionalModifier> conditionalModifiers;

  /// The modifiers [level] purchases give.
  ModifierDataSet modifiersAt(int level) => modifiers.scaled(level);

  /// The conditional modifiers [level] purchases give.
  Iterable<ConditionalModifier> conditionalModifiersAt(int level) =>
      conditionalModifiers.map((conditional) => conditional.scaled(level));

  /// One display line per stat and scope for the total effect at
  /// [currentLevel] (e.g. "+3% Woodcutting Skill XP"), with the save's
  /// [numberMultiplier].
  List<String> formatDescriptionLines(
    ModifierMetadataRegistry registry, {
    required int currentLevel,
    required int numberMultiplier,
  }) => registry.describeModifiers(
    modifiersAt(currentLevel),
    numberMultiplier: numberMultiplier,
  );

  /// The values each purchase adds, e.g. "(+1% per level)" or, for a
  /// modifier with several stats, "(-1%, +5 per level)".
  String formatIncrementDescription(
    ModifierMetadataRegistry registry, {
    required int numberMultiplier,
  }) {
    final values = {
      for (final modifier in modifiers.modifiers)
        for (final entry in modifier.entries)
          registry.formatValue(
            name: modifier.name,
            value: entry.value,
            numberMultiplier: numberMultiplier,
          ),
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
    this.abyssalModifiers = const [],
    this.randomItems = _defaultRandomItems,
    this.masteryXpModifier,
    this.canLocateMeteorites = true,
    this.canLocateStarfalls = false,
    super.placement,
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

    // Into the Abyss's constellations have abyssal modifiers instead (use
    // abyssal stardust).
    final abyssalModifiers = [
      for (final m in json['abyssalModifiers'] as List<dynamic>? ?? const [])
        AstrologyModifier.fromJson(
          m as Map<String, dynamic>,
          AstrologyModifierType.abyssal,
          namespace: namespace,
        ),
    ];
    final randomItems = json['randomItems'] as List<dynamic>?;

    return AstrologyAction(
      id: ActionId(Skill.astrology.id, localId),
      name: json['name'] as String,
      unlockLevel: json['level'] as int,
      xp: json['baseExperience'] as int,
      media: json['media'] as String,
      skillIds: skillIds,
      standardModifiers: standardModifiers,
      uniqueModifiers: uniqueModifiers,
      abyssalModifiers: abyssalModifiers,
      randomItems: randomItems == null
          ? _defaultRandomItems
          : [
              for (final id in randomItems)
                MelvorId.fromJsonWithNamespace(
                  id as String,
                  defaultNamespace: namespace,
                ),
            ],
      masteryXpModifier: json['masteryXPModifier'] as String?,
      canLocateMeteorites: json['canLocateMeteorites'] as bool? ?? true,
      canLocateStarfalls: json['canLocateStarfalls'] as bool? ?? false,
      placement: RealmPlacement.fromJson(json, namespace: namespace),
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

  /// Abyssal modifiers that can be purchased with abyssal stardust.
  final List<AstrologyModifier> abyssalModifiers;

  /// The modifiers of [type].
  List<AstrologyModifier> modifiersOf(AstrologyModifierType type) =>
      switch (type) {
        AstrologyModifierType.standard => standardModifiers,
        AstrologyModifierType.unique => uniqueModifiers,
        AstrologyModifierType.abyssal => abyssalModifiers,
      };

  /// The stardust this constellation deals in: what studying it finds and
  /// what its modifiers cost.
  Set<MelvorId> get stardustIds => {
    ...randomItems,
    for (final type in AstrologyModifierType.values)
      if (modifiersOf(type).isNotEmpty) type.currencyItemId,
  };

  /// The items studying this constellation can find (stardust), each at
  /// the skill's base chance for it (`AstrologyRecipe.randomItems`,
  /// `DropsRegistry.astrologyRandomItemChances`).
  final List<MelvorId> randomItems;

  /// The modifier (`skillMasteryXPPerDeedree`, ...) that gives mastery XP for
  /// every fully upgraded modifier of this constellation, or null.
  final String? masteryXpModifier;

  /// Whether studying this constellation can locate a meteorite (Melvor:
  /// `AstrologyRecipe.canLocateMeteorite`); Into the Abyss's can't.
  final bool canLocateMeteorites;

  /// Whether studying this constellation can locate a starfall (Melvor:
  /// `AstrologyRecipe.canLocateStarfalls`); only Into the Abyss's can.
  final bool canLocateStarfalls;

  /// A constellation's random items are doubled on the doubling chance
  /// alone (Astrology.getRandomItemQuantity).
  @override
  ItemDoubling doublingOf(Droppable drop) =>
      drop is RareDrop ? ItemDoubling.none : ItemDoubling.chance;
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
