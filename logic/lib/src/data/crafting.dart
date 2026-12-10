import 'dart:math' as math;

import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:meta/meta.dart';

const _craftingDuration = Duration(seconds: 2);

/// A crafting category parsed from Melvor data.
@immutable
class CraftingCategory {
  const CraftingCategory({
    required this.id,
    required this.name,
    required this.media,
  });

  factory CraftingCategory.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return CraftingCategory(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      media: json['media'] as String,
    );
  }

  final MelvorId id;
  final String name;
  final String media;
}

/// A crafting action parsed from Melvor data.
///
/// Crafting actions consume materials and produce items like leather armor,
/// jewelry, and other craftable goods.
@immutable
class CraftingAction extends SkillAction with ArtisanMasteryTime {
  const CraftingAction({
    required super.id,
    required super.name,
    required super.unlockLevel,
    required super.xp,
    required super.recipe,
    required this.productId,
    required this.baseQuantity,
    required this.categoryId,
    super.subcategoryIds,
    super.placement,
  }) : super(skill: Skill.crafting, duration: _craftingDuration);

  factory CraftingAction.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final productId = MelvorId.fromJsonWithNamespace(
      json['productID'] as String,
      defaultNamespace: namespace,
    );
    final baseQuantity = json['baseQuantity'] as int? ?? 1;

    // Parse item costs into inputs map.
    final itemCosts = json['itemCosts'] as List<dynamic>? ?? [];
    final inputs = <MelvorId, int>{};
    for (final cost in itemCosts) {
      final costMap = cost as Map<String, dynamic>;
      final itemId = MelvorId.fromJsonWithNamespace(
        costMap['id'] as String,
        defaultNamespace: namespace,
      );
      final quantity = costMap['quantity'] as int;
      inputs[itemId] = quantity;
    }

    final localId = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );
    return CraftingAction(
      id: ActionId(Skill.crafting.id, localId),
      placement: RealmPlacement.fromJson(json, namespace: namespace),
      name: productId.name,
      unlockLevel: json['level'] as int,
      xp: json['baseExperience'] as int,
      recipe: Recipe(
        inputs: inputs,
        outputs: {productId: baseQuantity},
        currencyCosts: CurrencyCosts.fromJson(
          json['currencyCosts'] as List<dynamic>?,
        ),
      ),
      productId: productId,
      baseQuantity: baseQuantity,
      subcategoryIds: parseSubcategoryIds(json, namespace: namespace),
      categoryId: json['categoryID'] != null
          ? MelvorId.fromJsonWithNamespace(
              json['categoryID'] as String,
              defaultNamespace: namespace,
            )
          : null,
    );
  }

  /// The Melvor product ID (e.g., "melvorD:Leather_Boots").
  final MelvorId productId;

  /// Base quantity of items produced per crafting action.
  final int baseQuantity;

  /// The category ID (e.g., "melvorD:Leather", "melvorD:Dragonhide").
  @override
  final MelvorId? categoryId;

  /// Crafting's mastery XP counts 1.65s per action, whatever the recipe's
  /// interval (Melvor: `Crafting.masteryModifiedInterval`).
  @override
  double get masteryActionTime => 1.65;
}

/// The enchanted version of each urn Crafting makes, which
/// craftingEnchantedUrnChance can give instead (Melvor:
/// `Crafting.actionRewards`).
final Map<MelvorId, MelvorId> enchantedUrns = {
  const MelvorId('melvorF:Small_Urn'): const MelvorId(
    'melvorF:Small_Urn_Enchanted',
  ),
  const MelvorId('melvorF:Medium_Urn'): const MelvorId(
    'melvorF:Medium_Urn_Enchanted',
  ),
  const MelvorId('melvorTotH:Large_Urn'): const MelvorId(
    'melvorTotH:Large_Urn_Enchanted',
  ),
};

/// Unified registry for all crafting-related data.
@immutable
class CraftingRegistry {
  CraftingRegistry({
    required List<CraftingAction> actions,
    required List<CraftingCategory> categories,
  }) : _actions = actions,
       _categories = categories {
    _byId = {for (final a in _actions) a.id.localId: a};
    _categoryById = {for (final c in _categories) c.id: c};
  }

  final List<CraftingAction> _actions;
  final List<CraftingCategory> _categories;
  late final Map<MelvorId, CraftingAction> _byId;
  late final Map<MelvorId, CraftingCategory> _categoryById;

  /// All crafting actions.
  List<CraftingAction> get actions => _actions;

  /// All crafting categories.
  List<CraftingCategory> get categories => _categories;

  /// Look up a crafting action by its local ID.
  CraftingAction? byId(MelvorId localId) => _byId[localId];

  /// Returns a crafting category by ID, or null if not found.
  CraftingCategory? categoryById(MelvorId id) => _categoryById[id];
}

/// The category of dragonhide crafting recipes.
const dragonhideCategory = MelvorId('melvorF:Dragonhide');

/// Lowers every input cost of a dragonhide recipe by the (negative)
/// flatCraftingDragonhideCost [modifier], never below 1
/// (Melvor: `Crafting.getFlatCostReduction` and `Skill.modifyItemCost`).
Map<MelvorId, int> applyDragonhideCostModifier(
  Map<MelvorId, int> inputs,
  int modifier,
) {
  if (modifier == 0) return inputs;
  return {
    for (final entry in inputs.entries)
      entry.key: math.max(1, entry.value + modifier),
  };
}
