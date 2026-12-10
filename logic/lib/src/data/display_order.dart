import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

/// The type of insertion for a display order entry.
enum DisplayOrderInsertType {
  /// Insert at the start of the order (base ordering).
  start,

  /// Insert after a specific item.
  after,

  /// Insert before a specific item.
  before,

  /// Append to the end of the order.
  end;

  /// Parses the insert type from a JSON string.
  static DisplayOrderInsertType fromString(String s) {
    return switch (s) {
      'Start' => start,
      'After' => after,
      'Before' => before,
      'End' => end,
      _ => throw ArgumentError('Unknown insertAt type: $s'),
    };
  }
}

/// A single display order directive from the game data.
///
/// Used for bank item sorting, building display order, and other ordered lists.
@immutable
class DisplayOrderEntry {
  const DisplayOrderEntry({
    required this.insertAt,
    required this.ids,
    this.afterId,
    this.beforeId,
  });

  factory DisplayOrderEntry.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    MelvorId? maybeId(String key) {
      final id = json[key] as String?;
      if (id == null) return null;
      return MelvorId.fromJsonWithNamespace(id, defaultNamespace: namespace);
    }

    return DisplayOrderEntry(
      insertAt: DisplayOrderInsertType.fromString(json['insertAt'] as String),
      afterId: maybeId('afterID'),
      beforeId: maybeId('beforeID'),
      ids: (json['ids'] as List<dynamic>)
          .map(
            (id) => MelvorId.fromJsonWithNamespace(
              id as String,
              defaultNamespace: namespace,
            ),
          )
          .toList(),
    );
  }

  /// The type of insertion (start or after).
  final DisplayOrderInsertType insertAt;

  /// The item ID to insert after (only for [DisplayOrderInsertType.after]).
  final MelvorId? afterId;

  /// The item ID to insert before (only for [DisplayOrderInsertType.before]).
  final MelvorId? beforeId;

  /// The item IDs to insert.
  final List<MelvorId> ids;
}

/// Computes the final display order from a list of order entries.
///
/// Algorithm:
/// 1. Process "Start" entries first - these form the base order
/// 2. Process the rest in order: "After" and "Before" insert next to their
///    reference item, "End" appends
/// 3. If the reference item is not found, items are appended to the end
List<MelvorId> computeDisplayOrder(List<DisplayOrderEntry> entries) {
  final result = <MelvorId>[];

  // Process "Start" entries first
  for (final entry in entries) {
    if (entry.insertAt == DisplayOrderInsertType.start) {
      result.addAll(entry.ids);
    }
  }

  // Process the relative entries in order (NamespacedArray.registerData).
  for (final entry in entries) {
    final index = switch (entry.insertAt) {
      DisplayOrderInsertType.start => null,
      DisplayOrderInsertType.end => result.length,
      DisplayOrderInsertType.after => _indexOrEnd(result, entry.afterId!, 1),
      DisplayOrderInsertType.before => _indexOrEnd(result, entry.beforeId!, 0),
    };
    if (index != null) result.insertAll(index, entry.ids);
  }

  return result;
}

/// The index [offset] past [id] in [order], or the end if [id] is missing.
int _indexOrEnd(List<MelvorId> order, MelvorId id, int offset) {
  final index = order.indexOf(id);
  return index == -1 ? order.length : index + offset;
}

/// Builds a lookup map from ID to sort index for O(1) lookups.
Map<MelvorId, int> buildDisplayOrderIndex(List<MelvorId> displayOrder) {
  return {for (var i = 0; i < displayOrder.length; i++) displayOrder[i]: i};
}
