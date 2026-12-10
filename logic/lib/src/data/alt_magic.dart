import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_spells.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

/// The base interval for casting alt magic spells (2 seconds).
const _altMagicCastDuration = Duration(seconds: 2);

/// An alt magic spell action parsed from Melvor data.
///
/// Alt Magic spells convert items or resources into other items/GP.
@immutable
///
/// Its runes are paid like a combat spell's (CombatMagic.runeCost): staves
/// supply runes and combination runes can stand in.
class AltMagicAction extends SkillAction with ArtisanMasteryTime, RuneSpell {
  AltMagicAction({
    required super.id,
    required super.name,
    required super.unlockLevel,
    required super.xp,
    required this.media,
    required this.runes,
    required this.produces,
    required this.productionRatio,
    required this.specialCostType,
    this.combinationRunes,
  }) : super(
         skill: Skill.altMagic,
         duration: _altMagicCastDuration,
         recipe: Recipe(inputs: runes),
       );

  factory AltMagicAction.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final localId = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );

    final combinationJson = json['runesRequiredAlt'] as List<dynamic>?;

    // Parse what it produces (can be an item ID, "GP", or "Bar")
    final produces = json['produces'] as String?;

    // Parse special cost type
    final specialCost = json['specialCost'] as Map<String, dynamic>?;
    final specialCostType = specialCost?['type'] as String?;

    return AltMagicAction(
      id: ActionId(Skill.altMagic.id, localId),
      name: json['name'] as String,
      unlockLevel: json['level'] as int,
      xp: json['baseExperience'] as int,
      media: json['media'] as String,
      runes: runeCostFromJson(
        json['runesRequired'] as List<dynamic>? ?? const [],
        namespace: namespace,
      ),
      combinationRunes: combinationJson == null
          ? null
          : runeCostFromJson(combinationJson, namespace: namespace),
      produces: produces,
      productionRatio: (json['productionRatio'] as num?)?.toDouble() ?? 1.0,
      specialCostType: specialCostType,
    );
  }

  /// The media path for the spell icon.
  final String media;

  @override
  final RuneCost runes;

  @override
  final RuneCost? combinationRunes;

  /// What this spell produces (item ID, "GP", or "Bar").
  final String? produces;

  /// The production ratio (e.g., 0.4 for alchemy means 40% of item value).
  final double productionRatio;

  /// The type of special cost (e.g., "AnyItem", "BarIngredientsWithCoal").
  final String? specialCostType;
}

/// Registry for alt magic skill data.
@immutable
class AltMagicRegistry {
  const AltMagicRegistry(this.actions) : _byId = null;

  const AltMagicRegistry._withCache(this.actions, this._byId);

  /// All alt magic spell actions.
  final List<AltMagicAction> actions;

  final Map<MelvorId, AltMagicAction>? _byId;

  Map<MelvorId, AltMagicAction> get _actionMap {
    if (_byId != null) return _byId;
    return {for (final a in actions) a.id.localId: a};
  }

  /// Look up an alt magic action by its local ID.
  AltMagicAction? byId(MelvorId localId) => _actionMap[localId];

  /// Create a cached version for faster lookups.
  AltMagicRegistry withCache() {
    if (_byId != null) return this;
    return AltMagicRegistry._withCache(actions, _actionMap);
  }
}
