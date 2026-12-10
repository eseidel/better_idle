import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_spells.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/types/drop.dart';
import 'package:meta/meta.dart';

/// The base interval for casting alt magic spells (2 seconds).
const _altMagicCastDuration = Duration(seconds: 2);

/// What an Alt. Magic spell consumes besides runes and its fixed item costs
/// (Melvor: `AltMagicConsumptionID`).
enum AltMagicCost {
  /// Nothing more.
  none('None'),

  /// One item the player picks.
  anyItem('AnyItem'),

  /// One fishing junk item the player picks.
  junkItem('JunkItem'),

  /// Superior gems the player picks.
  anySuperiorGem('AnySuperiorGem'),

  /// A cooked food the player picks.
  anyNormalFood('AnyNormalFood'),

  /// A bar's smelting ingredients, coal included; the player picks the bar.
  barIngredientsWithCoal('BarIngredientsWithCoal'),

  /// A bar's smelting ingredients without its coal.
  barIngredientsWithoutCoal('BarIngredientsWithoutCoal');

  const AltMagicCost(this.jsonName);

  factory AltMagicCost.fromJson(String json) => values.firstWhere(
    (cost) => cost.jsonName == json,
    orElse: () => throw FormatException('Unknown Alt. Magic cost: $json'),
  );

  /// The name Melvor's data uses.
  final String jsonName;

  /// Whether the player picks an item for the spell to consume.
  bool get picksItem => switch (this) {
    anyItem || junkItem || anySuperiorGem || anyNormalFood => true,
    none || barIngredientsWithCoal || barIngredientsWithoutCoal => false,
  };

  /// Whether the player picks a bar for the spell to superheat.
  bool get picksBar =>
      this == barIngredientsWithCoal || this == barIngredientsWithoutCoal;

  /// Whether the spell needs the player to pick something before casting.
  bool get needsSelection => picksItem || picksBar;
}

/// What kind of thing an Alt. Magic spell makes (Melvor:
/// `AltMagicProductionID`, or an item).
enum AltMagicProductKind {
  /// A fixed item, [AltMagicAction.productId].
  item,

  /// GP for the picked item (Item Alchemy).
  gp,

  /// The picked bar (Superheat).
  bar,

  /// A gem from the random gem table.
  randomGem,

  /// A superior gem from the random superior gem table.
  randomSuperiorGem,

  /// Summoning shards worth about four times the picked item
  /// (Fragmentation).
  randomShards,

  /// The perfect version of the picked food (Embellish).
  perfectFood,

  /// Extra Alt. Magic XP for the picked item's value (Transmutation).
  magicXp,
}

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
    required this.productKind,
    required this.productionRatio,
    required this.cost,
    this.productId,
    this.costQuantity = 1,
    this.costCurrency,
    this.fixedItemCosts = const {},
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

    final produces = json['produces'] as String;
    final productKind = switch (produces) {
      'GP' => AltMagicProductKind.gp,
      'Bar' => AltMagicProductKind.bar,
      'RandomGem' => AltMagicProductKind.randomGem,
      'RandomSuperiorGem' => AltMagicProductKind.randomSuperiorGem,
      'RandomShards' => AltMagicProductKind.randomShards,
      'PerfectFood' => AltMagicProductKind.perfectFood,
      'MagicXP' => AltMagicProductKind.magicXp,
      _ => AltMagicProductKind.item,
    };

    final specialCost = json['specialCost'] as Map<String, dynamic>;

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
      productKind: productKind,
      productId: productKind == AltMagicProductKind.item
          ? MelvorId.fromJsonWithNamespace(
              produces,
              defaultNamespace: namespace,
            )
          : null,
      productionRatio: (json['productionRatio'] as num?)?.toDouble() ?? 1.0,
      cost: AltMagicCost.fromJson(specialCost['type'] as String),
      costQuantity: specialCost['quantity'] as int? ?? 1,
      costCurrency: switch (specialCost['currency']) {
        final String id => Currency.fromIdString(id),
        _ => null,
      },
      fixedItemCosts: runeCostFromJson(
        json['fixedItemCosts'] as List<dynamic>? ?? const [],
        namespace: namespace,
      ),
    );
  }

  /// The media path for the spell icon.
  final String media;

  @override
  final RuneCost runes;

  @override
  final RuneCost? combinationRunes;

  /// What kind of thing this spell makes.
  final AltMagicProductKind productKind;

  /// The item made, for [AltMagicProductKind.item] spells.
  final MelvorId? productId;

  /// How many of the product a cast makes, or for Item Alchemy the share of
  /// the item's value paid in GP (0.4 is 40%).
  final double productionRatio;

  /// What the spell consumes besides runes and [fixedItemCosts].
  final AltMagicCost cost;

  /// How many of the picked item, or sets of bar ingredients, [cost] takes.
  final int costQuantity;

  /// The sale currency a picked item must have, or null for any (Item
  /// Alchemy takes only items that sell for GP: `specialCost.currency`).
  final Currency? costCurrency;

  /// Items every cast consumes (Holy Invocation's urn).
  final Map<MelvorId, int> fixedItemCosts;
}

/// Registry for alt magic skill data.
@immutable
class AltMagicRegistry {
  const AltMagicRegistry(this.actions, {this.randomShards}) : _byId = null;

  const AltMagicRegistry._withCache(
    this.actions,
    this._byId, {
    this.randomShards,
  });

  /// All alt magic spell actions.
  final List<AltMagicAction> actions;

  /// The shards Fragmentation picks from (Melvor: `AltMagic.
  /// randomShardTable`), or null if no loaded data has one.
  final DropTable? randomShards;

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
    return AltMagicRegistry._withCache(
      actions,
      _actionMap,
      randomShards: randomShards,
    );
  }
}
