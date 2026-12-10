import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/tick.dart';
import 'package:meta/meta.dart';

/// The player's Firemaking oil (Into the Abyss): which oil they chose and
/// how long their logs stay coated in it.
///
/// Oiling spends [oilCost] of the chosen oil and gives its modifiers for its
/// `oilInterval` of burning; the timer, like a bonfire's, runs only while
/// logs burn, and the logs are re-oiled when it runs out
/// (firemakingTicks.js `oilMyLog`, `endOilingOfMyLog`). The oil only ever
/// coats with the chosen one: choosing another stops the coating
/// (`selectOil`), so the state keeps one id.
@immutable
class FiremakingOilState {
  const FiremakingOilState({
    required this.selectedOilId,
    this.ticksRemaining = 0,
    this.totalTicks = 0,
  });

  const FiremakingOilState.empty()
    : selectedOilId = null,
      ticksRemaining = 0,
      totalTicks = 0;

  factory FiremakingOilState.fromJson(Map<String, dynamic> json) =>
      FiremakingOilState(
        selectedOilId: MelvorId.maybeFromJson(json['selectedOilId'] as String?),
        ticksRemaining: json['ticksRemaining'] as Tick? ?? 0,
        totalTicks: json['totalTicks'] as Tick? ?? 0,
      );

  static FiremakingOilState? maybeFromJson(dynamic json) => json == null
      ? null
      : FiremakingOilState.fromJson(json as Map<String, dynamic>);

  /// Oil spent on each oiling (`FiremakingLog.oilCost`, the same for every
  /// log).
  static const int oilCost = 10;

  /// The oil the player chose, remembered whether or not it coats the logs.
  final MelvorId? selectedOilId;

  /// Ticks of burning left before the coating runs out.
  final Tick ticksRemaining;

  /// Ticks the current coating lasts in all (for the progress bar).
  final Tick totalTicks;

  /// Whether the logs are coated in the selected oil.
  bool get isOiling => selectedOilId != null && ticksRemaining > 0;

  /// The oil coating the logs, or null.
  MelvorId? get activeOilId => isOiling ? selectedOilId : null;

  bool get isEmpty => selectedOilId == null;

  /// Chooses [oilId], stopping the coating if it was another oil.
  FiremakingOilState selecting(MelvorId? oilId) =>
      oilId == selectedOilId ? this : FiremakingOilState(selectedOilId: oilId);

  /// Coats the logs in the selected oil for [ticks].
  FiremakingOilState started(Tick ticks) => FiremakingOilState(
    selectedOilId: selectedOilId,
    ticksRemaining: ticks,
    totalTicks: ticks,
  );

  /// The coating stopped, keeping the chosen oil.
  FiremakingOilState stopped() =>
      FiremakingOilState(selectedOilId: selectedOilId);

  /// The coating after [ticks] of burning; stopped once it runs out.
  FiremakingOilState consumeTicks(Tick ticks) => ticks >= ticksRemaining
      ? stopped()
      : FiremakingOilState(
          selectedOilId: selectedOilId,
          ticksRemaining: ticksRemaining - ticks,
          totalTicks: totalTicks,
        );

  Map<String, dynamic> toJson() => {
    if (selectedOilId != null) 'selectedOilId': selectedOilId!.toJson(),
    if (isOiling) 'ticksRemaining': ticksRemaining,
    if (isOiling) 'totalTicks': totalTicks,
  };
}
