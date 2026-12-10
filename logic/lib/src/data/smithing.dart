import 'dart:math' as math;

import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:meta/meta.dart';

const _smithingDuration = Duration(seconds: 2);

/// The ore smithing recipes burn as fuel; only its cost can be modified.
const smithingCoalId = MelvorId('melvorD:Coal_Ore');

/// Lowers the Coal Ore cost of a smithing recipe by the (negative)
/// smithingCoalCost [percentModifier], capped at an 80% reduction, rounding up,
/// then by the (negative) flatSmithingCoalCost [flatModifier], never below 1
/// (Melvor: `Smithing.getUncappedCostReduction`, `getFlatCostReduction` and
/// `Skill.modifyItemCost`). With [removeCoalCost]
/// (removeSmithingCoalCosts) the recipe needs no Coal Ore at all. Other inputs
/// are returned unchanged.
Map<MelvorId, int> applySmithingCoalCost(
  Map<MelvorId, int> inputs, {
  required int percentModifier,
  required int flatModifier,
  bool removeCoalCost = false,
}) {
  final coal = inputs[smithingCoalId];
  if (coal == null) return inputs;
  if (removeCoalCost) return {...inputs}..remove(smithingCoalId);
  if (percentModifier == 0 && flatModifier == 0) return inputs;
  final reduction = math.min(80, -percentModifier);
  final scaled = (coal * (1 - reduction / 100)).ceil();
  return {...inputs, smithingCoalId: math.max(1, scaled + flatModifier)};
}

/// A smithing category parsed from Melvor data.
@immutable
class SmithingCategory {
  const SmithingCategory({
    required this.id,
    required this.name,
    required this.media,
  });

  factory SmithingCategory.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return SmithingCategory(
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

  @override
  String toString() => name;
}

/// A smithing action parsed from Melvor data.
///
/// Smithing actions consume ore/bars and produce equipment or bars.
@immutable
class SmithingAction extends SkillAction with ArtisanMasteryTime {
  const SmithingAction({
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
  }) : super(skill: Skill.smithing, duration: _smithingDuration);

  factory SmithingAction.fromJson(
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
    return SmithingAction(
      id: ActionId(Skill.smithing.id, localId),
      placement: RealmPlacement.fromJson(json, namespace: namespace),
      name: productId.name,
      unlockLevel: json['level'] as int,
      xp: json['baseExperience'] as int,
      recipe: Recipe(inputs: inputs, outputs: {productId: baseQuantity}),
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

  /// The Melvor product ID (e.g., "melvorD:Bronze_Bar").
  final MelvorId productId;

  /// Base quantity of items produced per smithing action.
  final int baseQuantity;

  /// The category ID (e.g., "melvorD:Bars", "melvorD:Weapons").
  @override
  final MelvorId? categoryId;
}

/// Unified registry for all smithing-related data.
@immutable
class SmithingRegistry {
  SmithingRegistry({
    required List<SmithingAction> actions,
    required List<SmithingCategory> categories,
  }) : _actions = actions,
       _categories = categories {
    _byId = {for (final a in _actions) a.id.localId: a};
    _categoryById = {for (final c in _categories) c.id: c};
    // Smelting recipes (the bar categories) tell which bar an ore becomes.
    _barForOre = {};
    for (final action in _actions) {
      if (!_barCategories.contains(action.categoryId)) continue;
      for (final inputId in action.recipe.inputs.keys) {
        if (inputId == smithingCoalId || !inputId.localId.contains('_Ore')) {
          continue;
        }
        _barForOre.putIfAbsent(inputId, () => action.productId);
      }
    }
  }

  static final _barCategories = {
    const MelvorId('melvorD:Bars'),
    const MelvorId('melvorItA:AbyssalBars'),
  };
  static const _barsCategory = MelvorId('melvorD:Bars');
  static const _abyssalBarsCategory = MelvorId('melvorItA:AbyssalBars');

  final List<SmithingAction> _actions;
  final List<SmithingCategory> _categories;
  late final Map<MelvorId, SmithingAction> _byId;
  late final Map<MelvorId, SmithingCategory> _categoryById;
  late final Map<MelvorId, MelvorId> _barForOre;

  /// All smithing actions.
  List<SmithingAction> get actions => _actions;

  /// All smithing categories.
  List<SmithingCategory> get categories => _categories;

  /// The recipes smelting the bars (not abyssal bars), in recipe order.
  /// Superheat spells make these bars (Melvor: `AltMagic.smithingBarRecipes`).
  late final List<SmithingAction> barRecipes = [
    for (final action in _actions)
      if (action.categoryId == _barsCategory) action,
  ];

  /// The bars smithing smelts (not abyssal bars), in recipe order.
  late final List<MelvorId> bars = [
    for (final action in barRecipes) action.productId,
  ];

  /// The abyssal bars smithing smelts, in recipe order (Melvor:
  /// `Thieving.abyssalBarItems`).
  late final List<MelvorId> abyssalBars = [
    for (final action in _actions)
      if (action.categoryId == _abyssalBarsCategory) action.productId,
  ];

  /// The recipe smelting [barId], or null if it is not one of [bars].
  SmithingAction? barRecipe(MelvorId barId) {
    for (final recipe in barRecipes) {
      if (recipe.productId == barId) return recipe;
    }
    return null;
  }

  /// Look up a smithing action by its local ID.
  SmithingAction? byId(MelvorId localId) => _byId[localId];

  /// The bar smelted from [oreId] (never coal), or null when the item is not
  /// an ore with a bar. Melvor keeps the same ore to bar map.
  MelvorId? barForOre(MelvorId oreId) => _barForOre[oreId];

  /// Returns a smithing category by ID, or null if not found.
  SmithingCategory? categoryById(MelvorId id) => _categoryById[id];
}
