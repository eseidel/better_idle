import 'dart:math' as math;

import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:meta/meta.dart';

const _runecraftingDuration = Duration(seconds: 2);

/// A runecrafting category parsed from Melvor data.
@immutable
class RunecraftingCategory {
  const RunecraftingCategory({
    required this.id,
    required this.name,
    required this.media,
    this.realm = Realm.melvor,
  });

  factory RunecraftingCategory.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return RunecraftingCategory(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      media: json['media'] as String,
      realm: Realm.fromJsonField(json['realm'], namespace: namespace),
    );
  }

  final MelvorId id;
  final String name;
  final String media;

  /// The realm whose recipes this category holds (the page's tabs follow
  /// the selected realm).
  final Realm realm;
}

/// The subcategory of every rune recipe, Melvor's and abyssal.
const _runesSubcategory = MelvorId('melvorF:Runes');

/// A runecrafting action parsed from Melvor data.
///
/// Runecrafting actions consume rune essence and produce runes, staves,
/// and magical gear.
@immutable
class RunecraftingAction extends SkillAction with ArtisanMasteryTime {
  const RunecraftingAction({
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
  }) : super(skill: Skill.runecrafting, duration: _runecraftingDuration);

  factory RunecraftingAction.fromJson(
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
    return RunecraftingAction(
      id: ActionId(Skill.runecrafting.id, localId),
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

  /// Whether this recipe makes runes (any rune, not only elemental and
  /// combination ones), for the modifiers on rune XP (Melvor:
  /// `Runecrafting.isMakingRunes`, the Runes subcategory).
  bool get makesRunes => subcategoryIds.contains(_runesSubcategory);

  /// The Melvor product ID (e.g., "melvorD:Air_Rune").
  final MelvorId productId;

  /// Base quantity of items produced per runecrafting action.
  final int baseQuantity;

  /// The category ID ("melvorF:StandardRunes", "melvorF:CombinationRunes").
  @override
  final MelvorId? categoryId;
}

/// Unified registry for all runecrafting-related data.
@immutable
class RunecraftingRegistry {
  RunecraftingRegistry({
    required List<RunecraftingAction> actions,
    required List<RunecraftingCategory> categories,
    required Set<MelvorId> runeItemIds,
    Set<MelvorId> elementalRuneIds = const {},
    Set<MelvorId> comboRuneIds = const {},
  }) : _actions = actions,
       _categories = categories,
       _runeItemIds = runeItemIds,
       _elementalRuneIds = elementalRuneIds,
       _comboRuneIds = comboRuneIds {
    _byId = {for (final a in _actions) a.id.localId: a};
    _categoryById = {for (final c in _categories) c.id: c};
  }

  RunecraftingRegistry.empty()
    : this(actions: const [], categories: const [], runeItemIds: const {});

  final List<RunecraftingAction> _actions;
  final List<RunecraftingCategory> _categories;
  final Set<MelvorId> _runeItemIds;
  final Set<MelvorId> _elementalRuneIds;
  final Set<MelvorId> _comboRuneIds;
  late final Map<MelvorId, RunecraftingAction> _byId;
  late final Map<MelvorId, RunecraftingCategory> _categoryById;

  /// All runecrafting actions.
  List<RunecraftingAction> get actions => _actions;

  /// All runecrafting categories.
  List<RunecraftingCategory> get categories => _categories;

  /// Look up a runecrafting action by its local ID.
  RunecraftingAction? byId(MelvorId localId) => _byId[localId];

  /// Returns a runecrafting category by ID, or null if not found.
  RunecraftingCategory? categoryById(MelvorId id) => _categoryById[id];

  /// Returns true if the given item ID is a rune (elemental or combination).
  bool isRune(MelvorId itemId) => _runeItemIds.contains(itemId);

  /// Returns true if the item ID is an elemental rune.
  bool isElementalRune(MelvorId itemId) => _elementalRuneIds.contains(itemId);

  /// Returns true if the item ID is a combination rune.
  bool isComboRune(MelvorId itemId) => _comboRuneIds.contains(itemId);

  /// All elemental rune item IDs.
  Set<MelvorId> get elementalRuneIds => _elementalRuneIds;

  /// All combination rune item IDs.
  Set<MelvorId> get comboRuneIds => _comboRuneIds;

  late final List<MelvorId> _elementalRuneList = _elementalRuneIds.toList();
  late final List<MelvorId> _comboRuneList = _comboRuneIds.toList();

  /// The elemental runes, in the order [randomElementalRune] picks from.
  List<MelvorId> get elementalRunes => _elementalRuneList;

  /// The combination runes, in the order [randomComboRune] picks from.
  List<MelvorId> get comboRunes => _comboRuneList;

  /// A random elemental rune, or null if the data has none.
  MelvorId? randomElementalRune(math.Random random) =>
      _randomOf(_elementalRuneList, random);

  /// A random combination rune, or null if the data has none.
  MelvorId? randomComboRune(math.Random random) =>
      _randomOf(_comboRuneList, random);

  static MelvorId? _randomOf(List<MelvorId> runes, math.Random random) =>
      runes.isEmpty ? null : runes[random.nextInt(runes.length)];

  /// Applies rune cost reduction to a set of inputs.
  ///
  /// [reductionPercent] is the total percentage reduction (e.g., 45 = 45%).
  /// Only items that are runes have their costs reduced.
  Map<MelvorId, int> applyRuneCostReduction(
    Map<MelvorId, int> inputs,
    int reductionPercent,
  ) => applyItemCostReduction(inputs, reductionPercent, isRune);
}

/// Reduces input costs by [reductionPercent] for items matching [isAffected].
///
/// Each matching item's cost becomes `max(1, floor(cost * (1 - pct/100)))`.
/// Non-matching items are returned unchanged.
Map<MelvorId, int> applyItemCostReduction(
  Map<MelvorId, int> inputs,
  int reductionPercent,
  bool Function(MelvorId) isAffected,
) {
  if (reductionPercent <= 0) return inputs;
  final result = <MelvorId, int>{};
  for (final entry in inputs.entries) {
    if (isAffected(entry.key)) {
      final reduced = (entry.value * (1 - reductionPercent / 100)).floor();
      result[entry.key] = math.max(1, reduced);
    } else {
      result[entry.key] = entry.value;
    }
  }
  return result;
}
