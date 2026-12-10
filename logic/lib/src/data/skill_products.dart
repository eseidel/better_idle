import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/types/drop.dart';
import 'package:meta/meta.dart';

/// How one bonus product rolls, from a skill-level product table such as
/// Firemaking's `primaryProducts` (Coal, Ash) or Woodcutting's
/// `randomProducts` (Bird Nest).
@immutable
class SkillProductInfo {
  const SkillProductInfo({
    required this.chancePercent,
    required this.quantity,
    this.intervalScaling,
  });

  factory SkillProductInfo.fromJson(Map<String, dynamic> json) {
    final scaling = json['quantityScaling'] as Map<String, dynamic>?;
    double? intervalScaling;
    if (scaling != null) {
      final type = scaling['type'] as String;
      if (type != 'BaseInterval') {
        // AbyssalLevel scaling belongs to Into the Abyss's actions, which
        // are not loaded until abyssal levels exist (#296).
        throw UnsupportedError('Unsupported quantityScaling: $type');
      }
      intervalScaling = (scaling['factor'] as num).toDouble();
    }
    return SkillProductInfo(
      chancePercent: (json['chance'] as num).toDouble(),
      quantity: json['quantity'] as int,
      intervalScaling: intervalScaling,
    );
  }

  /// A product with no table entry: only `randomProductChance` modifiers
  /// can give it (the Firemaking skillcape's Ash, for example).
  static const unlisted = SkillProductInfo(chancePercent: 0, quantity: 1);

  /// Percent chance to receive the product on each action.
  final double chancePercent;

  /// Base quantity received.
  final int quantity;

  /// When set, the quantity is multiplied by this factor times the action's
  /// base interval in milliseconds (Ash: 0.001, so 2 Ash from a 2s log).
  final double? intervalScaling;

  /// The drop this product gives on an action with [baseInterval].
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

/// A skill-level product table and the products an action gets when it
/// doesn't list its own.
///
/// Melvor keeps the odds in one table per skill and lets each action name
/// which products it can give (`FiremakingLog.primaryProducts`,
/// `WoodcuttingTree.randomProducts`). An action without a list uses the
/// defaults of every loaded package: the demo's Bird Nest, plus nothing more
/// until an expansion lists its trees explicitly.
@immutable
class SkillProductTable {
  const SkillProductTable({this.products = const {}, this.defaults = const []});

  final Map<MelvorId, SkillProductInfo> products;
  final List<MelvorId> defaults;

  /// The drops for an action whose own product list is [ids] (null means
  /// the defaults) and whose base interval is [baseInterval].
  List<Drop> dropsFor(List<MelvorId>? ids, {required Duration baseInterval}) =>
      [
        for (final id in ids ?? defaults)
          (products[id] ?? SkillProductInfo.unlisted).dropFor(id, baseInterval),
      ];
}

/// Reads an action's own product list, [key] in [json], or null when the
/// action uses the skill's defaults.
List<MelvorId>? parseProductIds(
  Map<String, dynamic> json,
  String key, {
  required String namespace,
}) => (json[key] as List<dynamic>?)
    ?.map(
      (id) => MelvorId.fromJsonWithNamespace(
        id as String,
        defaultNamespace: namespace,
      ),
    )
    .toList();
