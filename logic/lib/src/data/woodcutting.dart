import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/skill_products.dart';
import 'package:logic/src/types/drop.dart';
import 'package:meta/meta.dart';

List<Droppable> _woodcuttingRewards(
  SkillAction action,
  RecipeSelection selection,
) => [
  ...defaultRewards(action, selection),
  ...(action as WoodcuttingTree).randomProducts,
];

/// A woodcutting tree action parsed from Melvor data.
///
/// Extends SkillAction so it can be used directly in the game.
@immutable
class WoodcuttingTree extends SkillAction {
  const WoodcuttingTree({
    required super.id,
    required super.name,
    required super.unlockLevel,
    required super.xp,
    required super.recipe,
    required super.duration,
    required this.productId,
    required this.media,
    this.randomProducts = const [],
    super.placement,
  }) : super(skill: Skill.woodcutting, rewardsAtLevel: _woodcuttingRewards);

  factory WoodcuttingTree.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
    SkillProductTable randomProducts = const SkillProductTable(),
  }) {
    final productId = MelvorId.fromJsonWithNamespace(
      json['productId'] as String,
      defaultNamespace: namespace,
    );
    final baseInterval = json['baseInterval'] as int;
    final placement = RealmPlacement.fromJson(json, namespace: namespace);

    final localId = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );
    return WoodcuttingTree(
      id: ActionId(Skill.woodcutting.id, localId),
      name: json['name'] as String,
      unlockLevel: json['level'] as int,
      duration: Duration(milliseconds: baseInterval),
      xp: json['baseExperience'] as int,
      recipe: Recipe(outputs: {productId: 1}),
      productId: productId,
      media: json['media'] as String,
      randomProducts: randomProducts.dropsFor(
        parseProductIds(json, 'randomProducts', namespace: namespace),
        baseInterval: Duration(milliseconds: baseInterval),
        abyssalLevel: placement.abyssalLevel,
      ),
      placement: placement,
    );
  }

  /// The Melvor product ID (e.g., "melvorD:Normal_Logs").
  final MelvorId productId;

  /// The media path for the tree icon.
  final String media;

  /// Nests this tree can drop besides its logs (Bird Nest; Raven Nest from
  /// Throne of the Herald's trees), rolled on every cut.
  final List<Drop> randomProducts;

  /// Duration in seconds.
  int get durationSeconds => minDuration.inSeconds;
}

/// Registry for woodcutting skill data.
@immutable
class WoodcuttingRegistry {
  const WoodcuttingRegistry(this.actions) : _byId = null;

  const WoodcuttingRegistry._withCache(this.actions, this._byId);

  /// All woodcutting tree actions.
  final List<WoodcuttingTree> actions;

  final Map<MelvorId, WoodcuttingTree>? _byId;

  Map<MelvorId, WoodcuttingTree> get _actionMap {
    if (_byId != null) return _byId;
    return {for (final a in actions) a.id.localId: a};
  }

  /// Look up a woodcutting action by its local ID.
  WoodcuttingTree? byId(MelvorId localId) => _actionMap[localId];

  /// Create a cached version for faster lookups.
  WoodcuttingRegistry withCache() {
    if (_byId != null) return this;
    return WoodcuttingRegistry._withCache(actions, _actionMap);
  }
}
