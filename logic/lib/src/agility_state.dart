import 'package:logic/logic.dart' show AgilityActivity;
import 'package:logic/src/activity/active_activity.dart' show AgilityActivity;
import 'package:logic/src/data/action_id.dart';
import 'package:meta/meta.dart';

/// State for a single obstacle slot in an agility course.
@immutable
class AgilitySlotState {
  const AgilitySlotState({this.obstacleId});

  const AgilitySlotState.empty() : this();

  factory AgilitySlotState.fromJson(Map<String, dynamic> json) {
    return AgilitySlotState(
      obstacleId: ActionId.maybeFromJson(json['obstacleId']),
    );
  }

  /// The obstacle built in this slot (null if empty).
  final ActionId? obstacleId;

  /// Returns true if no obstacle is built in this slot.
  bool get isEmpty => obstacleId == null;

  /// Returns true if an obstacle is built in this slot.
  bool get hasObstacle => obstacleId != null;

  Map<String, dynamic> toJson() {
    return {if (obstacleId != null) 'obstacleId': obstacleId!.toJson()};
  }
}

/// State for an agility course, tracking built obstacles in each slot.
///
/// Each slot can have one obstacle built. Building costs resources and
/// unlocks the obstacle's passive modifiers. Running the course completes
/// all built obstacles in sequence.
///
/// Note: Current obstacle index during a run is tracked in [AgilityActivity],
/// not here. This class only stores persistent configuration (built obstacles).
@immutable
class AgilityState {
  const AgilityState({this.slots = const {}, this.buildCounts = const {}});

  const AgilityState.empty() : this();

  factory AgilityState.fromJson(Map<String, dynamic> json) {
    final slotsJson = json['slots'] as Map<String, dynamic>? ?? {};
    final slots = <int, AgilitySlotState>{};
    for (final entry in slotsJson.entries) {
      final slotIndex = int.parse(entry.key);
      slots[slotIndex] = AgilitySlotState.fromJson(
        entry.value as Map<String, dynamic>,
      );
    }
    final countsJson = json['buildCounts'] as Map<String, dynamic>? ?? {};
    return AgilityState(
      slots: slots,
      buildCounts: {
        for (final entry in countsJson.entries)
          ActionId.fromJson(entry.key): entry.value as int,
      },
    );
  }

  /// Deserializes an [AgilityState] from a dynamic JSON value.
  /// Returns null if [json] is null.
  static AgilityState? maybeFromJson(dynamic json) {
    if (json == null) return null;
    return AgilityState.fromJson(json as Map<String, dynamic>);
  }

  /// State for each obstacle slot, keyed by slot index (0-9 for standard).
  final Map<int, AgilitySlotState> slots;

  /// How many times each obstacle has ever been built. Every build makes
  /// that obstacle's items cheaper (Melvor: `obstacleBuildCount`).
  final Map<ActionId, int> buildCounts;

  /// How many times [obstacleId] has ever been built.
  int buildCount(ActionId obstacleId) => buildCounts[obstacleId] ?? 0;

  /// Returns the state for a specific slot.
  AgilitySlotState slotState(int slotIndex) {
    return slots[slotIndex] ?? const AgilitySlotState.empty();
  }

  /// Returns true if the specified slot has an obstacle built.
  bool hasObstacle(int slotIndex) {
    return slots[slotIndex]?.hasObstacle ?? false;
  }

  /// Returns the obstacle ID built in the specified slot, or null.
  ActionId? obstacleInSlot(int slotIndex) {
    return slots[slotIndex]?.obstacleId;
  }

  /// Returns a list of all built obstacle IDs in slot order.
  List<ActionId> get builtObstacles {
    final result = <ActionId>[];
    // Iterate through slots in order (0, 1, 2, ...)
    final sortedSlots = slots.keys.toList()..sort();
    for (final slotIndex in sortedSlots) {
      final obstacle = slots[slotIndex]?.obstacleId;
      if (obstacle != null) {
        result.add(obstacle);
      }
    }
    return result;
  }

  /// Returns the number of built obstacles in the course.
  int get builtObstacleCount {
    return slots.values.where((s) => s.hasObstacle).length;
  }

  /// Returns true if no obstacles are built.
  bool get isEmpty => builtObstacleCount == 0;

  /// Returns true if at least one obstacle is built.
  bool get hasAnyObstacle => builtObstacleCount > 0;

  AgilityState copyWith({
    Map<int, AgilitySlotState>? slots,
    Map<ActionId, int>? buildCounts,
  }) {
    return AgilityState(
      slots: slots ?? this.slots,
      buildCounts: buildCounts ?? this.buildCounts,
    );
  }

  /// Returns a copy with an obstacle built in the specified slot.
  /// Counts the build towards [obstacleId]'s discount.
  AgilityState withObstacle(int slotIndex, ActionId obstacleId) {
    return copyWith(
      slots: {
        ...slots,
        slotIndex: AgilitySlotState(obstacleId: obstacleId),
      },
      buildCounts: {...buildCounts, obstacleId: buildCount(obstacleId) + 1},
    );
  }

  /// Returns a copy with the obstacle in the specified slot destroyed.
  AgilityState withObstacleDestroyed(int slotIndex) {
    if (slotState(slotIndex).isEmpty) return this;
    return copyWith(slots: {...slots}..remove(slotIndex));
  }

  Map<String, dynamic> toJson() {
    final slotsJson = <String, dynamic>{};
    for (final entry in slots.entries) {
      final slotJson = entry.value.toJson();
      if (slotJson.isNotEmpty) {
        slotsJson[entry.key.toString()] = slotJson;
      }
    }
    return {
      if (slotsJson.isNotEmpty) 'slots': slotsJson,
      if (buildCounts.isNotEmpty)
        'buildCounts': {
          for (final entry in buildCounts.entries)
            entry.key.toJson(): entry.value,
        },
    };
  }
}
