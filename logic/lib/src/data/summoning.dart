import 'dart:math' as math;

import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/item_costs.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:meta/meta.dart';

const _summoningDuration = Duration(seconds: 5);

/// GP worth of a non-shard item a tablet costs (Melvor:
/// `Summoning.recipeGPCost`).
const int summoningNonShardGpCost = 1000;

/// Abyssal Pieces worth of a non-shard item that sells for AP a tablet
/// costs (Melvor: `Summoning.recipeAPCost`).
const int summoningNonShardApCost = 5000;

/// How many of non-shard [item] a tablet costs before reductions (Melvor:
/// `Summoning.addNonShardCosts`): 1000 GP worth, or 5000 AP worth for an
/// item that sells for Abyssal Pieces, valuing the item at no less than 20.
double nonShardBaseQuantity(Item item) {
  final cost = item.sellsForCurrency == Currency.abyssalPieces
      ? summoningNonShardApCost
      : summoningNonShardGpCost;
  return cost / math.max(20, item.sellsFor);
}

/// A summoning action parsed from Melvor data.
///
/// Summoning actions consume shards and an item to produce familiar tablets.
/// The nonShardItemCosts from JSON are converted to alternativeRecipes,
/// where each alternative uses the same shards plus one of the non-shard items
/// (a non-shard item that is also one of the shards adds to its count).
@immutable
class SummoningAction extends SkillAction with ArtisanMasteryTime {
  const SummoningAction({
    required super.id,
    required super.name,
    required super.unlockLevel,
    required super.xp,
    required super.recipe,
    required this.productId,
    required this.tier,
    required this.markMedia,
    required this.markSkillIds,
    required this.shardCosts,
    required this.shardItemIds,
    this.nonShardBaseQuantities = const {},
    super.placement,
  }) : super(skill: Skill.summoning, duration: _summoningDuration);

  /// [itemById] looks up each non-shard item, whose sale price sets how
  /// many of it a tablet costs.
  factory SummoningAction.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
    required Item Function(MelvorId itemId) itemById,
  }) {
    final productId = MelvorId.fromJsonWithNamespace(
      json['productID'] as String,
      defaultNamespace: namespace,
    );
    final baseQuantity = json['baseQuantity'] as int? ?? 25;

    // Parse shard costs from itemCosts.
    final shardInputs = parseItemQuantities(
      json['itemCosts'] as List<dynamic>?,
      namespace: namespace,
    );

    // Parse tier for non-shard item cost calculation.
    final tier = json['tier'] as int? ?? 1;

    // Parse nonShardItemCosts as alternative recipes.
    // Each non-shard item becomes an alternative recipe with shards + item.
    final nonShardItems = json['nonShardItemCosts'] as List<dynamic>? ?? [];
    final nonShardBaseQuantities = <MelvorId, double>{
      for (final itemIdJson in nonShardItems)
        MelvorId.fromJsonWithNamespace(
          itemIdJson as String,
          defaultNamespace: namespace,
        ): 0,
    };
    for (final itemId in nonShardBaseQuantities.keys) {
      nonShardBaseQuantities[itemId] = nonShardBaseQuantity(itemById(itemId));
    }
    final alternativeRecipes = nonShardBaseQuantities.isEmpty
        ? null
        : [
            for (final entry in nonShardBaseQuantities.entries)
              AlternativeRecipe(
                inputs: _adding(shardInputs, entry.key, entry.value.ceil()),
                quantityMultiplier: 1,
              ),
          ];

    final localId = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );

    // Parse skillIDs - the skills where marks for this familiar can be found.
    final skillIdsJson = json['skillIDs'] as List<dynamic>? ?? [];
    final markSkillIds = skillIdsJson
        .map(
          (id) => MelvorId.fromJsonWithNamespace(
            id as String,
            defaultNamespace: namespace,
          ),
        )
        .toList();

    // For display, use shards as base inputs (first alternative is default).
    final baseInputs =
        alternativeRecipes != null && alternativeRecipes.isNotEmpty
        ? alternativeRecipes.first.inputs
        : shardInputs;

    return SummoningAction(
      id: ActionId(Skill.summoning.id, localId),
      placement: RealmPlacement.fromJson(json, namespace: namespace),
      name: productId.name,
      unlockLevel: json['level'] as int,
      xp: json['baseExperience'] as int,
      recipe: Recipe(
        inputs: baseInputs,
        outputs: {productId: baseQuantity},
        alternatives: alternativeRecipes,
        currencyCosts: CurrencyCosts.fromJson(
          json['currencyCosts'] as List<dynamic>?,
        ),
      ),
      productId: productId,
      tier: tier,
      markMedia: json['markMedia'] as String?,
      markSkillIds: markSkillIds,
      shardCosts: shardInputs,
      shardItemIds: {
        for (final id in {...shardInputs.keys, ...nonShardBaseQuantities.keys})
          if (itemById(id).itemType == 'Shard') id,
      },
      nonShardBaseQuantities: nonShardBaseQuantities,
    );
  }

  /// [costs] with [count] more of [itemId].
  static Map<MelvorId, int> _adding(
    Map<MelvorId, int> costs,
    MelvorId itemId,
    int count,
  ) => {...costs, itemId: (costs[itemId] ?? 0) + count};

  /// The Melvor product ID (e.g., "melvorF:Summoning_Familiar_Golbin_Thief").
  final MelvorId productId;

  /// The summoning tier (1, 2, or 3).
  final int tier;

  /// Media path for the summoning mark icon.
  final String? markMedia;

  /// The skill IDs that can discover marks for this familiar.
  /// When performing actions in these skills, players have a chance to
  /// discover marks for this familiar.
  final List<MelvorId> markSkillIds;

  /// The shards every tablet costs, before reductions (`itemCosts`).
  final Map<MelvorId, int> shardCosts;

  /// The items among the costs that are shards, which the flat shard cost
  /// modifiers move (Melvor: `Summoning.getFlatCostReduction`, for an item
  /// of type `Shard`).
  final Set<MelvorId> shardItemIds;

  /// Each non-shard item's unrounded cost before reductions
  /// ([nonShardBaseQuantity]); reductions apply to it before rounding up.
  final Map<MelvorId, double> nonShardBaseQuantities;

  /// What one tablet costs with the non-shard item at [nonShardIndex] of
  /// [nonShardBaseQuantities] (Melvor: `Summoning.getAltRecipeCosts`).
  ///
  /// Each shard cost is cut by [costReduction] (`Skill.modifyItemCost`) and
  /// the non-shard item's base by [nonShardReduction]
  /// (`modifyNonShardItemCost`), each rounded up; then each item that is a
  /// shard ([shardItemIds]) moves by [flatShardCost]; none goes below 1. A
  /// non-shard item that is also one of the shards adds to that shard's
  /// count, as Melvor's `Costs.addItem` does.
  Map<MelvorId, int> costs({
    required int nonShardIndex,
    required num costReduction,
    required num nonShardReduction,
    required int flatShardCost,
  }) {
    int flat(MelvorId id, int quantity) => shardItemIds.contains(id)
        ? math.max(1, quantity + flatShardCost)
        : quantity;
    var costs = {
      for (final MapEntry(key: id, value: quantity) in shardCosts.entries)
        id: flat(id, reducedItemCost(quantity, costReduction)),
    };
    if (nonShardBaseQuantities.isNotEmpty) {
      final MapEntry(key: id, value: base) = nonShardBaseQuantities.entries
          .elementAt(nonShardIndex);
      costs = _adding(
        costs,
        id,
        flat(id, reducedSummoningCost(base, nonShardReduction)),
      );
    }
    return costs;
  }

  /// The summon/recipe ID for this familiar (e.g., "melvorF:GolbinThief").
  /// This is used for synergy lookups.
  MelvorId get summonId => id.localId;

  /// Summoning's mastery XP counts 4.85s per action, whatever the recipe's
  /// interval (Melvor: `Summoning.masteryModifiedInterval`).
  @override
  double get masteryActionTime => 4.85;
}

/// Unified registry for all summoning-related data.
@immutable
class SummoningRegistry {
  SummoningRegistry(List<SummoningAction> actions) : _actions = actions {
    _byId = {for (final a in _actions) a.id.localId: a};
    _byProductId = {for (final a in _actions) a.productId: a};
    for (final action in _actions) {
      for (final skillId in action.markSkillIds) {
        (_familiarsByMarkSkill[skillId] ??= []).add(action);
      }
    }
  }

  final List<SummoningAction> _actions;
  late final Map<MelvorId, SummoningAction> _byId;
  late final Map<MelvorId, SummoningAction> _byProductId;
  final Map<MelvorId, List<SummoningAction>> _familiarsByMarkSkill = {};

  /// All summoning actions (familiars).
  List<SummoningAction> get actions => _actions;

  /// Look up a summoning action by its local ID.
  SummoningAction? byId(MelvorId localId) => _byId[localId];

  /// Finds the SummoningAction that produces a tablet with the given ID.
  /// Returns null if no matching action is found.
  SummoningAction? actionForTablet(MelvorId tabletId) => _byProductId[tabletId];

  /// Returns all summoning familiars that can have marks discovered while
  /// performing actions in the given skill.
  ///
  /// Alt Magic uses the Magic skill's familiars, since Melvor treats alt magic
  /// as part of the Magic skill for mark discovery.
  List<SummoningAction> familiarsForSkill(Skill skill) {
    final id = skill == Skill.altMagic ? Skill.magic.id : skill.id;
    return _familiarsByMarkSkill[id] ?? const [];
  }

  /// Returns true if the familiar (tablet) is relevant to the given skill.
  ///
  /// A familiar is relevant if the skill is in its markSkillIds.
  bool isFamiliarRelevantToSkill(MelvorId tabletId, Skill skill) {
    final action = actionForTablet(tabletId);
    if (action == null) return false;
    return action.markSkillIds.contains(skill.id);
  }
}

/// [base] reduced by [reductionPercent], rounded up, at least 1 (Melvor:
/// `Summoning.modifyNonShardItemCost` and `modifyCurrencyCost`).
int reducedSummoningCost(num base, num reductionPercent) =>
    math.max(1, (base * (1 - reductionPercent / 100)).ceil());

/// The Summoning XP one tablet charge grants for covering [intervalSeconds]
/// of an action, for a tablet made at Summoning level [tabletLevel]
/// (Melvor: `Summoning.getTabletConsumptionXP`).
double summoningTabletXp(int tabletLevel, double intervalSeconds) =>
    intervalSeconds * tabletLevel * 10 / (tabletLevel + 10);

/// The abyssal Summoning XP a charge of a tablet made at [abyssalLevel]
/// grants when used up, whatever the interval
/// (Summoning.getTabletConsumptionAXP).
double summoningTabletAbyssalXp(int abyssalLevel) =>
    (abyssalLevel + 120) * abyssalLevel / 2;

/// The Abyssal Octopus tablet, which useNoSummoningChargesAbyssalOctopus
/// makes free.
const abyssalOctopusTabletId = MelvorId(
  'melvorItA:Summoning_Familiar_Abyssal_Octopus',
);

/// The percent chance (0-80, or 100) that spending a charge of [tabletId]
/// keeps it (Melvor: `Player.getSummoningTabletPreservationChance`).
num summoningTabletPreservationChance(
  MelvorId tabletId,
  ModifierAccessors modifiers,
) {
  if (tabletId == abyssalOctopusTabletId &&
      modifiers.useNoSummoningChargesAbyssalOctopus > 0) {
    return 100;
  }
  return (modifiers.summoningChargePreservationChance +
          modifiers.summoningChargePreservationChanceBypass)
      .clamp(0, 80);
}
