import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:meta/meta.dart';

/// How long one harvest takes (`Harvesting.baseInterval`).
const harvestingInterval = Duration(seconds: 3);

/// One product a [HarvestingVein] can yield (`HarvestingVein.products`).
@immutable
class HarvestingProduct {
  const HarvestingProduct({
    required this.itemId,
    required this.weight,
    this.minIntensityPercent = 0,
  });

  factory HarvestingProduct.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) => HarvestingProduct(
    itemId: MelvorId.fromJsonWithNamespace(
      json['itemID'] as String,
      defaultNamespace: namespace,
    ),
    weight: json['weight'] as int,
    minIntensityPercent: json['minIntensityPercent'] as int? ?? 0,
  );

  final MelvorId itemId;

  /// Its weight in the vein's product roll.
  final int weight;

  /// The vein intensity (percent of its maximum) a roll of this product
  /// needs to yield anything.
  final int minIntensityPercent;
}

/// A Harvesting vein (`HarvestingVein` in harvesting.js), Into the Abyss's
/// gathering skill.
///
/// Each harvest rolls one product by weight; it yields only if the vein's
/// intensity is high enough for it. Intensity builds by one per harvest and
/// raises the quantity at 40%, 80% and 100% of the maximum. Veins grant
/// abyssal XP only.
@immutable
class HarvestingVein extends SkillAction {
  HarvestingVein({
    required super.id,
    required super.name,
    required super.unlockLevel,
    required super.xp,
    required this.media,
    required this.products,
    required this.uniqueProductId,
    this.uniqueProductQuantity = 1,
    this.baseQuantity = 1,
    super.placement,
  }) : totalProductWeight = products.fold(0, (sum, p) => sum + p.weight),
       super(skill: Skill.harvesting, duration: harvestingInterval);

  factory HarvestingVein.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final unique = json['uniqueProduct'] as Map<String, dynamic>;
    return HarvestingVein(
      id: ActionId(
        Skill.harvesting.id,
        MelvorId.fromJsonWithNamespace(
          json['id'] as String,
          defaultNamespace: namespace,
        ),
      ),
      name: json['name'] as String,
      unlockLevel: json['level'] as int? ?? 0,
      xp: json['baseExperience'] as int? ?? 0,
      media: json['media'] as String,
      products: [
        for (final product in json['products'] as List<dynamic>)
          HarvestingProduct.fromJson(
            product as Map<String, dynamic>,
            namespace: namespace,
          ),
      ],
      uniqueProductId: MelvorId.fromJsonWithNamespace(
        unique['id'] as String,
        defaultNamespace: namespace,
      ),
      uniqueProductQuantity: unique['quantity'] as int? ?? 1,
      baseQuantity: json['baseQuantity'] as int? ?? 1,
      placement: RealmPlacement.fromJson(json, namespace: namespace),
    );
  }

  final String media;
  final List<HarvestingProduct> products;
  final int totalProductWeight;

  /// The rare item a vein at full intensity can give on any harvest.
  final MelvorId uniqueProductId;
  final int uniqueProductQuantity;

  /// Items per successful harvest before the intensity multiplier.
  final int baseQuantity;
}

/// Every Harvesting vein.
@immutable
class HarvestingRegistry {
  HarvestingRegistry(this.veins)
    : _byId = {for (final v in veins) v.id.localId: v};

  const HarvestingRegistry.empty() : veins = const [], _byId = const {};

  final List<HarvestingVein> veins;
  final Map<MelvorId, HarvestingVein> _byId;

  /// The vein with local id [localId], or null.
  HarvestingVein? byId(MelvorId localId) => _byId[localId];
}

/// Reads `veinData` from Harvesting's skill data entries.
HarvestingRegistry parseHarvesting(
  Iterable<({String namespace, Map<String, dynamic> data})>? entries,
) {
  if (entries == null) return const HarvestingRegistry.empty();
  return HarvestingRegistry([
    for (final entry in entries)
      for (final json in entry.data['veinData'] as List<dynamic>? ?? const [])
        HarvestingVein.fromJson(
          json as Map<String, dynamic>,
          namespace: entry.namespace,
        ),
  ]);
}
