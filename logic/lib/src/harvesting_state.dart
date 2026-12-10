import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/tick.dart';
import 'package:meta/meta.dart';

/// Ticks between passive intensity losses (`Harvesting.passiveRegenInterval`,
/// 20 seconds).
const Tick harvestingDecayTicks = 200;

/// Each Harvesting vein's intensity, and the countdown to the next decay.
///
/// Only veins with intensity are kept, so a save without Harvesting has none.
/// A vein's maximum is not saved: it follows from modifiers
/// (`Harvesting.getVeinMaxIntensity`).
@immutable
class HarvestingState {
  const HarvestingState({
    this.intensities = const {},
    this.decayTicksRemaining = harvestingDecayTicks,
  });

  const HarvestingState.empty()
    : intensities = const {},
      decayTicksRemaining = harvestingDecayTicks;

  static HarvestingState? maybeFromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final intensities = json['intensities'] as Map<String, dynamic>? ?? {};
    return HarvestingState(
      intensities: {
        for (final MapEntry(:key, :value) in intensities.entries)
          MelvorId(key): value as int,
      },
      decayTicksRemaining:
          json['decayTicksRemaining'] as int? ?? harvestingDecayTicks,
    );
  }

  /// Intensity by vein local id; absent means zero.
  final Map<MelvorId, int> intensities;

  /// Ticks until every idle vein loses one intensity.
  final Tick decayTicksRemaining;

  bool get isEmpty => intensities.isEmpty;

  /// The intensity of the vein with local id [veinId].
  int intensity(MelvorId veinId) => intensities[veinId] ?? 0;

  HarvestingState withIntensity(MelvorId veinId, int value) => HarvestingState(
    intensities: {
      for (final MapEntry(:key, value: v) in intensities.entries)
        if (key != veinId) key: v,
      if (value > 0) veinId: value,
    },
    decayTicksRemaining: decayTicksRemaining,
  );

  HarvestingState copyWith({
    Map<MelvorId, int>? intensities,
    Tick? decayTicksRemaining,
  }) => HarvestingState(
    intensities: intensities ?? this.intensities,
    decayTicksRemaining: decayTicksRemaining ?? this.decayTicksRemaining,
  );

  Map<String, dynamic> toJson() => {
    'intensities': {
      for (final MapEntry(:key, :value) in intensities.entries)
        key.toJson(): value,
    },
    'decayTicksRemaining': decayTicksRemaining,
  };
}
