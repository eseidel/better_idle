import 'package:collection/collection.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/types/time_away.dart';
import 'package:meta/meta.dart';

/// What kind of thing an [ActivityLogEntry] is, for its icon.
enum ActivityLogKind {
  started('Started'),
  stopped('Stopped'),
  fled('Fled'),
  equipped('Equipped'),
  unequipped('Unequipped'),
  bought('Bought'),
  sold('Sold'),
  equipmentSet('Equipment set'),
  potion('Potion:'),
  slayerTask('Slayer task:'),
  exploring('Exploring'),
  discovered('Discovered');

  const ActivityLogKind(this.prefix);

  /// How the messages of this kind start.
  final String prefix;
}

/// Something gained (positive) or spent (negative) in an
/// [ActivityLogEntry], with its image.
@immutable
class ActivityLogAmount {
  const ActivityLogAmount(this.count, {required this.media});

  factory ActivityLogAmount.fromJson(Map<String, dynamic> json) =>
      ActivityLogAmount(json['count'] as int, media: json['media'] as String?);

  final int count;
  final String? media;

  Map<String, dynamic> toJson() => {'count': count, 'media': ?media};

  @override
  bool operator ==(Object other) =>
      other is ActivityLogAmount &&
      other.count == count &&
      other.media == media;

  @override
  int get hashCode => Object.hash(count, media);
}

/// One line of the [ActivityLog]: when it happened, a short label, and what
/// makes it quick to scan: images, amounts and why the game stopped.
@immutable
class ActivityLogEntry {
  const ActivityLogEntry({
    required this.time,
    required this.message,
    this.kind,
    this.skill,
    this.media,
    this.amounts = const [],
    this.reason,
  });

  factory ActivityLogEntry.fromJson(Map<String, dynamic> json) {
    final message = json['message'] as String;
    final kind = json['kind'] as String?;
    final skill = json['skill'] as String?;
    final reason = json['reason'] as String?;
    return ActivityLogEntry(
      time: DateTime.parse(json['time'] as String),
      message: message,
      // Entries from before kinds were saved still say it in words.
      kind: kind == null
          ? ActivityLogKind.values
                .where((kind) => message.startsWith('${kind.prefix} '))
                .firstOrNull
          : ActivityLogKind.values.asNameMap()[kind],
      skill: skill == null ? null : Skill.maybeFromId(MelvorId.fromJson(skill)),
      media: json['media'] as String?,
      amounts: [
        for (final amount in json['amounts'] as List<dynamic>? ?? const [])
          ActivityLogAmount.fromJson(amount as Map<String, dynamic>),
      ],
      reason: reason == null
          ? null
          : ActionStopReason.values.asNameMap()[reason],
    );
  }

  final DateTime time;

  /// A short label, e.g. "Started Runecrafting – Air Rune".
  final String message;

  final ActivityLogKind? kind;

  /// The skill it was done with, or null.
  final Skill? skill;

  /// The image of what it is about: an item, a tree, a monster.
  final String? media;

  /// What it gained and cost.
  final List<ActivityLogAmount> amounts;

  /// Why the game stopped without being asked, or null if it didn't.
  final ActionStopReason? reason;

  Map<String, dynamic> toJson() => {
    'time': time.toIso8601String(),
    'message': message,
    'kind': ?kind?.name,
    'skill': ?skill?.id.toJson(),
    'media': ?media,
    if (amounts.isNotEmpty)
      'amounts': [for (final amount in amounts) amount.toJson()],
    'reason': ?reason?.name,
  };

  @override
  bool operator ==(Object other) =>
      other is ActivityLogEntry &&
      other.time == time &&
      other.message == message &&
      other.kind == kind &&
      other.skill == skill &&
      other.media == media &&
      _amountsEqual.equals(other.amounts, amounts) &&
      other.reason == reason;

  static const _amountsEqual = ListEquality<ActivityLogAmount>();

  @override
  int get hashCode => Object.hash(
    time,
    message,
    kind,
    skill,
    media,
    _amountsEqual.hash(amounts),
    reason,
  );

  @override
  String toString() {
    final reason = this.reason;
    final why = reason == null ? '' : ': ${stopReasonLabel(reason)}';
    return '$time $message$why';
  }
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
