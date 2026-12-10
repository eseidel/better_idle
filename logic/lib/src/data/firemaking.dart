import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/types/drop.dart';
import 'package:meta/meta.dart';

/// How one Firemaking product rolls, from the skill-level `primaryProducts`
/// or `secondaryProducts` tables (`FiremakingProduct` in firemakingTicks.js).
@immutable
class FiremakingProductInfo {
  const FiremakingProductInfo({
    required this.chancePercent,
    required this.quantity,
    this.intervalScaling,
  });

  factory FiremakingProductInfo.fromJson(Map<String, dynamic> json) {
    final scaling = json['quantityScaling'] as Map<String, dynamic>?;
    double? intervalScaling;
    if (scaling != null) {
      final type = scaling['type'] as String;
      if (type != 'BaseInterval') {
        // AbyssalLevel scaling belongs to Into the Abyss's logs, which are
        // not loaded until abyssal levels exist (#296).
        throw UnsupportedError('Unsupported quantityScaling: $type');
      }
      intervalScaling = (scaling['factor'] as num).toDouble();
    }
    return FiremakingProductInfo(
      chancePercent: (json['chance'] as num).toDouble(),
      quantity: json['quantity'] as int,
      intervalScaling: intervalScaling,
    );
  }

  /// Percent chance to receive the product on each burn.
  final double chancePercent;

  /// Base quantity received.
  final int quantity;

  /// When set, the quantity is multiplied by this factor times the log's
  /// base interval in milliseconds (Ash: 0.001, so 2 Ash from a 2s log).
  final double? intervalScaling;

  /// The drop this product gives when burning a log with [baseInterval].
  ///
  /// Mirrors `Firemaking.computeProductInfo`: the scaled quantity is floored
  /// and never below 1.
  Drop dropFor(MelvorId itemId, Duration baseInterval) {
    final scaling = intervalScaling;
    final scaled = scaling == null
        ? quantity
        : (quantity * scaling * baseInterval.inMilliseconds).floor();
    return Drop(
      itemId,
      rate: chancePercent / 100,
      count: scaled < 1 ? 1 : scaled,
    );
  }
}

/// The skill-level product tables every log draws from.
///
/// Each log names which products it can give (its own `primaryProducts` and
/// `secondaryProducts` lists, or the skill's defaults); the tables say how
/// likely each one is and how many it gives.
@immutable
class FiremakingProductTables {
  const FiremakingProductTables({
    this.primary = const {},
    this.secondary = const {},
    this.defaultPrimary = const [],
    this.defaultSecondary = const [],
  });

  final Map<MelvorId, FiremakingProductInfo> primary;
  final Map<MelvorId, FiremakingProductInfo> secondary;
  final List<MelvorId> defaultPrimary;
  final List<MelvorId> defaultSecondary;

  /// The drops for a log listing [primaryIds] and [secondaryIds] (null means
  /// the defaults). A product missing from its table has no base chance;
  /// only `randomProductChance` modifiers can give it (the Firemaking
  /// skillcape's Ash, for example).
  List<Drop> dropsFor({
    required List<MelvorId>? primaryIds,
    required List<MelvorId>? secondaryIds,
    required Duration baseInterval,
  }) {
    Drop drop(Map<MelvorId, FiremakingProductInfo> table, MelvorId id) =>
        (table[id] ??
                const FiremakingProductInfo(chancePercent: 0, quantity: 1))
            .dropFor(id, baseInterval);
    return [
      for (final id in primaryIds ?? defaultPrimary) drop(primary, id),
      for (final id in secondaryIds ?? defaultSecondary) drop(secondary, id),
    ];
  }
}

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
    required super.inputs,
    required super.duration,
    required this.logId,
    required this.bonfireInterval,
    required this.bonfireXPBonus,
    this.products = const [],
  }) : super(
         skill: Skill.firemaking,
         outputs: const {},
         rewardsAtLevel: _firemakingRewards,
       );

  factory FiremakingAction.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
    FiremakingProductTables products = const FiremakingProductTables(),
  }) {
    final logId = MelvorId.fromJsonWithNamespace(
      json['logID'] as String,
      defaultNamespace: namespace,
    );
    final baseInterval = Duration(milliseconds: json['baseInterval'] as int);
    final baseBonfireInterval = json['baseBonfireInterval'] as int;
    final bonfireXPBonus = json['bonfireXPBonus'] as int;

    List<MelvorId>? ids(String key) => (json[key] as List<dynamic>?)
        ?.map(
          (id) => MelvorId.fromJsonWithNamespace(
            id as String,
            defaultNamespace: namespace,
          ),
        )
        .toList();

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
      inputs: {logId: 1},
      duration: baseInterval,
      logId: logId,
      bonfireInterval: Duration(milliseconds: baseBonfireInterval),
      bonfireXPBonus: bonfireXPBonus,
      products: products.dropsFor(
        primaryIds: ids('primaryProducts'),
        secondaryIds: ids('secondaryProducts'),
        baseInterval: baseInterval,
      ),
    );
  }

  /// Firemaking charges 60% of the log's base burn interval.
  @override
  double get masteryActionTime => maxDuration.inSeconds * 0.6;

  /// The Melvor log ID (e.g., "melvorD:Normal_Logs").
  final MelvorId logId;

  /// Duration of the bonfire effect.
  final Duration bonfireInterval;

  /// XP bonus percentage when bonfire is active.
  final int bonfireXPBonus;

  /// What burning this log can give besides XP: its primary products (Coal,
  /// Ash, Stardust from Magic Logs) and secondary ones (Generous Fire
  /// Spirit), rolled on every burn.
  final List<Drop> products;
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
