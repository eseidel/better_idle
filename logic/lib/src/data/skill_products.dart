import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/types/drop.dart';
import 'package:meta/meta.dart';

/// What a product's quantity scales with (`quantityScaling.type`).
enum QuantityScalingType {
  /// The action's base interval in milliseconds (Ash: 0.001, so 2 Ash from
  /// a 2s log).
  baseInterval,

  /// The action's abyssal level (Withered Ash: 0.1, so 1 per 10 levels).
  abyssalLevel,
}

/// A product quantity that is multiplied by [factor] times what [type]
/// names (`Firemaking.computeProductInfo`).
@immutable
class QuantityScaling {
  const QuantityScaling({required this.type, required this.factor});

  factory QuantityScaling.fromJson(Map<String, dynamic> json) =>
      QuantityScaling(
        type: switch (json['type']) {
          'BaseInterval' => QuantityScalingType.baseInterval,
          'AbyssalLevel' => QuantityScalingType.abyssalLevel,
          final type => throw UnsupportedError(
            'Unsupported quantityScaling: $type',
          ),
        },
        factor: (json['factor'] as num).toDouble(),
      );

  final QuantityScalingType type;
  final double factor;
}

/// How one bonus product rolls, from a skill-level product table such as
/// Firemaking's `primaryProducts` (Coal, Ash) or Woodcutting's
/// `randomProducts` (Bird Nest).
@immutable
class SkillProductInfo {
  const SkillProductInfo({
    required this.chancePercent,
    required this.quantity,
    this.scaling,
  });

  factory SkillProductInfo.fromJson(Map<String, dynamic> json) {
    final scaling = json['quantityScaling'] as Map<String, dynamic>?;
    return SkillProductInfo(
      chancePercent: (json['chance'] as num).toDouble(),
      quantity: json['quantity'] as int,
      scaling: scaling == null ? null : QuantityScaling.fromJson(scaling),
    );
  }

  /// A product with no table entry: only `randomProductChance` modifiers
  /// can give it (the Firemaking skillcape's Ash, for example).
  static const unlisted = SkillProductInfo(chancePercent: 0, quantity: 1);

  /// Percent chance to receive the product on each action.
  final double chancePercent;

  /// Base quantity received.
  final int quantity;

  /// How the quantity grows with the action, or null for a fixed quantity.
  final QuantityScaling? scaling;

  /// The drop this product gives on an action with [baseInterval] and
  /// [abyssalLevel].
  ///
  /// Mirrors `Firemaking.computeProductInfo`: the scaled quantity is floored
  /// and never below 1.
  Drop dropFor(
    MelvorId itemId, {
    required Duration baseInterval,
    required int abyssalLevel,
  }) {
    final scaled = switch (scaling) {
      null => quantity,
      QuantityScaling(:final type, :final factor) =>
        (quantity *
                factor *
                switch (type) {
                  QuantityScalingType.baseInterval =>
                    baseInterval.inMilliseconds,
                  QuantityScalingType.abyssalLevel => abyssalLevel,
                })
            .floor(),
    };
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
  /// the defaults), with [baseInterval] and [abyssalLevel].
  List<Drop> dropsFor(
    List<MelvorId>? ids, {
    required Duration baseInterval,
    int abyssalLevel = 0,
  }) => [
    for (final id in ids ?? defaults)
      (products[id] ?? SkillProductInfo.unlisted).dropFor(
        id,
        baseInterval: baseInterval,
        abyssalLevel: abyssalLevel,
      ),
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
