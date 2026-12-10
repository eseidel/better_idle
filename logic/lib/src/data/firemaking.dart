import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/skill_products.dart';
import 'package:logic/src/types/drop.dart';
import 'package:meta/meta.dart';

List<Droppable> _firemakingRewards(
  SkillAction action,
  RecipeSelection selection,
) => (action as FiremakingAction).products;

/// A firemaking action parsed from Melvor data.
///
/// Firemaking actions consume logs and produce XP, with chances for
/// bonus products like Coal and Ash that depend on the log.
@immutable
class FiremakingAction extends SkillAction {
  const FiremakingAction({
    required super.id,
    required super.name,
    required super.unlockLevel,
    required super.xp,
    required super.recipe,
    required super.duration,
    required this.logId,
    required this.bonfireInterval,
    required this.bonfireXPBonus,
    this.bonfireAbyssalXPBonus = 0,
    this.hasAbyssalBonfire = false,
    this.products = const [],
    super.placement,
  }) : super(skill: Skill.firemaking, rewardsAtLevel: _firemakingRewards);

  factory FiremakingAction.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
    SkillProductTable primaryProducts = const SkillProductTable(),
    SkillProductTable secondaryProducts = const SkillProductTable(),
  }) {
    final logId = MelvorId.fromJsonWithNamespace(
      json['logID'] as String,
      defaultNamespace: namespace,
    );
    final baseInterval = Duration(milliseconds: json['baseInterval'] as int);
    final baseBonfireInterval = json['baseBonfireInterval'] as int;
    final bonfireXPBonus = json['bonfireXPBonus'] as int;
    final placement = RealmPlacement.fromJson(json, namespace: namespace);

    // Action name is "Burn X Logs" based on the log name.
    final actionName = 'Burn ${logId.name}';

    final localId = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );
    return FiremakingAction(
      id: ActionId(Skill.firemaking.id, localId),
      name: actionName,
      unlockLevel: json['level'] as int,
      xp: json['baseExperience'] as int,
      recipe: Recipe(inputs: {logId: 1}),
      duration: baseInterval,
      logId: logId,
      bonfireInterval: Duration(milliseconds: baseBonfireInterval),
      bonfireXPBonus: bonfireXPBonus,
      bonfireAbyssalXPBonus: json['bonfireAXPBonus'] as int? ?? 0,
      hasAbyssalBonfire: json.containsKey('bonfireAXPBonus'),
      placement: placement,
      products: [
        ...primaryProducts.dropsFor(
          parseProductIds(json, 'primaryProducts', namespace: namespace),
          baseInterval: baseInterval,
          abyssalLevel: placement.abyssalLevel,
        ),
        ...secondaryProducts.dropsFor(
          parseProductIds(json, 'secondaryProducts', namespace: namespace),
          baseInterval: baseInterval,
          abyssalLevel: placement.abyssalLevel,
        ),
      ],
    );
  }

  /// Firemaking charges 60% of the log's base burn interval.
  @override
  double get masteryActionTime => maxDuration.inMilliseconds / 1000 * 0.6;

  @override
  bool get masteryChargesModifiedInterval => false;

  /// The Melvor log ID (e.g., "melvorD:Normal_Logs").
  final MelvorId logId;

  /// Duration of the bonfire effect.
  final Duration bonfireInterval;

  /// Skill XP bonus percentage while this log's bonfire burns.
  final int bonfireXPBonus;

  /// Abyssal XP bonus percentage while this log's bonfire burns
  /// (`bonfireAXPBonus`; abyssal logs only).
  final int bonfireAbyssalXPBonus;

  /// Whether this log's bonfire is an abyssal one: its data sets
  /// `bonfireAXPBonus`, even to 0 as Riftwood's does
  /// (`FiremakingLog.hasAbyssalBonfire`). Abyssal bonfires always cost logs.
  final bool hasAbyssalBonfire;

  /// What burning this log can give besides XP: its primary products (Coal,
  /// Ash, Stardust from Magic Logs) and secondary ones (Generous Fire
  /// Spirit), rolled on every burn.
  final List<Drop> products;

  /// Every product of a burn is doubled as a primary product is
  /// (Firemaking.actionRewards, `modifySecondaryProductQuantity`).
  @override
  ItemDoubling doublingOf(Droppable drop) =>
      drop is RareDrop ? ItemDoubling.none : ItemDoubling.primary;
}

/// Registry for firemaking skill data.
@immutable
class FiremakingRegistry {
  const FiremakingRegistry(this.actions) : _byId = null;

  const FiremakingRegistry._withCache(this.actions, this._byId);

  /// All firemaking actions.
  final List<FiremakingAction> actions;

  final Map<MelvorId, FiremakingAction>? _byId;

  Map<MelvorId, FiremakingAction> get _actionMap {
    if (_byId != null) return _byId;
    return {for (final a in actions) a.id.localId: a};
  }

  /// Look up a firemaking action by its local ID.
  FiremakingAction? byId(MelvorId localId) => _actionMap[localId];

  /// Create a cached version for faster lookups.
  FiremakingRegistry withCache() {
    if (_byId != null) return this;
    return FiremakingRegistry._withCache(actions, _actionMap);
  }
}
