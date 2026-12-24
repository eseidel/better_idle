import 'dart:math';

import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/items.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/tick.dart';
import 'package:meta/meta.dart';

/// State for an individual farming plot.
@immutable
class PlotState {
  const PlotState({
    this.cropId,
    this.growthTicksRemaining,
    this.compostItems = const [],
    this.isDead = false,
  });

  const PlotState.empty() : this();

  factory PlotState.fromJson(ItemRegistry items, Map<String, dynamic> json) {
    final compostItemsJson = json['compostItems'] as List<dynamic>? ?? [];
    final compostItems = compostItemsJson
        .map((id) => items.byId(MelvorId.fromJson(id as String)))
        .toList();
    return PlotState(
      cropId: ActionId.maybeFromJson(json['cropId']),
      growthTicksRemaining: json['growthTicksRemaining'] as int?,
      compostItems: compostItems,
      isDead: json['isDead'] as bool? ?? false,
    );
  }

  /// The most compost a plot holds: 50% on top of the base 50% chance to
  /// grow makes a sure harvest.
  static const maxCompost = 50;

  /// The crop planted in this plot (null if empty).
  final ActionId? cropId;

  /// Ticks remaining until crop is ready to harvest (null if empty or ready).
  /// Follows the countdown pattern used by mining respawn, stunned, etc.
  final Tick? growthTicksRemaining;

  /// Compost items applied to this plot.
  final List<Item> compostItems;

  /// Whether the crop died as it finished growing (Melvor:
  /// `Farming.growPlots`). A dead plot is collected like a grown one, for
  /// nothing.
  final bool isDead;

  /// Compost value applied (0-50). Increases success chance.
  /// Base success chance is 50%, compost adds to it (e.g., 50 compost = 100%).
  int get compostApplied =>
      compostItems.fold(0, (sum, item) => sum + (item.compostValue ?? 0));

  /// Harvest bonus percentage applied (e.g., 20 for +20% harvest quantity).
  ///
  /// Melvor's plot holds one compost item, the one with the highest harvest
  /// bonus, so the bonus applies once however many were used
  /// (Farming.compostPlot).
  int get harvestBonusApplied =>
      compostItems.fold(0, (best, item) => max(best, item.harvestBonus ?? 0));

  /// Whether this plot's compost turns off the seeds a harvest gives back
  /// (`disableSeedRefund`, Farming.harvestPlot).
  bool get disablesSeedRefund =>
      compostItems.any((item) => item.disablesSeedRefund);

  /// Returns true if this plot is empty.
  bool get isEmpty => cropId == null;

  /// Returns true if this plot has a crop growing (not empty and not ready).
  bool get isGrowing =>
      cropId != null &&
      growthTicksRemaining != null &&
      growthTicksRemaining! > 0;

  /// Returns true if this plot has finished growing and is waiting to be
  /// collected: harvested if it grew, cleared if it died ([isDead]).
  bool get isReadyToHarvest =>
      cropId != null &&
      (growthTicksRemaining == null || growthTicksRemaining == 0);

  PlotState copyWith({
    ActionId? cropId,
    Tick? growthTicksRemaining,
    List<Item>? compostItems,
    bool? isDead,
  }) {
    return PlotState(
      cropId: cropId ?? this.cropId,
      growthTicksRemaining: growthTicksRemaining ?? this.growthTicksRemaining,
      compostItems: compostItems ?? this.compostItems,
      isDead: isDead ?? this.isDead,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (cropId != null) 'cropId': cropId!.toJson(),
      if (growthTicksRemaining != null)
        'growthTicksRemaining': growthTicksRemaining,
      if (compostItems.isNotEmpty)
        'compostItems': compostItems.map((i) => i.id.toJson()).toList(),
      if (isDead) 'isDead': true,
    };
  }

  @override
  String toString() =>
      'PlotState(cropId: $cropId, growthTicksRemaining: $growthTicksRemaining'
      '${isDead ? ', dead' : ''})';
}
