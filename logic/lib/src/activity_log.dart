import 'package:logic/src/types/time_away.dart';
import 'package:meta/meta.dart';

/// One line of the [ActivityLog]: when it happened and a short label.
@immutable
class ActivityLogEntry {
  const ActivityLogEntry({required this.time, required this.message});

  factory ActivityLogEntry.fromJson(Map<String, dynamic> json) =>
      ActivityLogEntry(
        time: DateTime.parse(json['time'] as String),
        message: json['message'] as String,
      );

  final DateTime time;

  /// A short label, e.g. "Started Runecrafting – Air Rune".
  final String message;

  Map<String, dynamic> toJson() => {
    'time': time.toIso8601String(),
    'message': message,
  };

  @override
  bool operator ==(Object other) =>
      other is ActivityLogEntry &&
      other.time == time &&
      other.message == message;

  @override
  int get hashCode => Object.hash(time, message);

  @override
  String toString() => '$time $message';
}

/// The last [maxEntries] things the player chose to do, and why the game
/// stopped doing something without being asked: what answers "what is it
/// doing, and why did it stop?" after time away.
///
/// Holds choices and stops, never ticks.
@immutable
class ActivityLog {
  const ActivityLog.empty() : entries = const [];

  const ActivityLog._(this.entries);

  /// Reads a log written by [toJson]; empty when [json] is null.
  factory ActivityLog.fromJson(Object? json) => ActivityLog._(
    List.unmodifiable([
      for (final entry in json as List<dynamic>? ?? const [])
        ActivityLogEntry.fromJson(entry as Map<String, dynamic>),
    ]),
  );

  /// How many entries are kept; older ones are dropped.
  static const maxEntries = 100;

  /// Oldest first.
  final List<ActivityLogEntry> entries;

  bool get isEmpty => entries.isEmpty;

  /// The entries, newest first.
  Iterable<ActivityLogEntry> get newestFirst => entries.reversed;

  /// This log with [entry] added, dropping the oldest past [maxEntries].
  ActivityLog adding(ActivityLogEntry entry) {
    final start = entries.length >= maxEntries
        ? entries.length - maxEntries + 1
        : 0;
    return ActivityLog._(List.unmodifiable([...entries.skip(start), entry]));
  }

  List<dynamic> toJson() => [for (final entry in entries) entry.toJson()];
}

/// A short label for why the game stopped an action, e.g. "bank full".
String stopReasonLabel(ActionStopReason reason) => switch (reason) {
  ActionStopReason.stillRunning => 'still running',
  ActionStopReason.outOfInputs => 'out of inputs',
  ActionStopReason.inventoryFull => 'bank full',
  ActionStopReason.playerDied => 'died',
  ActionStopReason.slayerTaskComplete => 'slayer task done',
  ActionStopReason.outOfRunes => 'out of runes',
  ActionStopReason.outOfAmmo => 'out of ammo',
  ActionStopReason.stunned => 'stunned',
  ActionStopReason.sequenceComplete => 'cleared',
  ActionStopReason.combatEventAreaComplete => 'area cleared',
  ActionStopReason.wrongDamageType => 'wrong damage type',
};
