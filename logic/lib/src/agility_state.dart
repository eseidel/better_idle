import 'package:logic/src/activity/active_activity.dart' show AgilityActivity;
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/agility.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/realm.dart';
import 'package:meta/meta.dart';

/// What is built in one realm's agility course: an obstacle per slot and a
/// pillar per pillar slot (Melvor: `AgilityCourse.builtObstacles`,
/// `builtPillars`).
///
/// The obstacle being run is tracked in [AgilityActivity], not here.
@immutable
class AgilityCourseState {
  const AgilityCourseState({
    this.obstacles = const {},
    this.pillars = const {},
  });

  const AgilityCourseState.empty() : this();

  factory AgilityCourseState.fromJson(Map<String, dynamic> json) {
    final obstaclesJson = json['obstacles'] as Map<String, dynamic>? ?? {};
    final pillarsJson = json['pillars'] as Map<String, dynamic>? ?? {};
    return AgilityCourseState(
      obstacles: {
        for (final MapEntry(:key, :value) in obstaclesJson.entries)
          int.parse(key): ActionId.fromJson(value as String),
      },
      pillars: {
        for (final MapEntry(:key, :value) in pillarsJson.entries)
          int.parse(key): MelvorId(value as String),
      },
    );
  }

  /// The obstacle built in each slot, keyed by slot index.
  final Map<int, ActionId> obstacles;

  /// The pillar built in each pillar slot, keyed by slot index.
  final Map<int, MelvorId> pillars;

  /// Whether nothing is built.
  bool get isEmpty => obstacles.isEmpty && pillars.isEmpty;

  /// Whether [slot] has an obstacle built.
  bool hasObstacle(int slot) => obstacles.containsKey(slot);

  /// The obstacle built in [slot], or null.
  ActionId? obstacleInSlot(int slot) => obstacles[slot];

  /// How many obstacles are built from the first slot on without a gap.
  /// Only these are active, and a pillar slot needs enough of them
  /// (Melvor: `AgilityCourse.activeObstacleCount`).
  int get activeObstacleCount {
    var count = 0;
    while (hasObstacle(count)) {
      count++;
    }
    return count;
  }

  /// The built obstacles in slot order: the order a run takes them.
  List<ActionId> get builtObstacles => [
    for (final slot in obstacles.keys.toList()..sort()) obstacles[slot]!,
  ];

  /// Whether the pillar in [slot] of [course] gives its modifiers: one is
  /// built and the course has enough obstacles in a row (Melvor: agility.js
  /// `forEachActiveObstacle`).
  bool isPillarActive(int slot, AgilityCourse? course) {
    final pillarSlots = course?.pillarSlots;
    return pillarSlots != null &&
        slot < pillarSlots.length &&
        pillars.containsKey(slot) &&
        activeObstacleCount >= pillarSlots[slot].obstacleCount;
  }

  AgilityCourseState _copyWith({
    Map<int, ActionId>? obstacles,
    Map<int, MelvorId>? pillars,
  }) => AgilityCourseState(
    obstacles: obstacles ?? this.obstacles,
    pillars: pillars ?? this.pillars,
  );

  Map<String, dynamic> toJson() => {
    if (obstacles.isNotEmpty)
      'obstacles': {
        for (final MapEntry(:key, :value) in obstacles.entries)
          '$key': value.toJson(),
      },
    if (pillars.isNotEmpty)
      'pillars': {
        for (final MapEntry(:key, :value) in pillars.entries)
          '$key': value.toJson(),
      },
  };
}

/// The player's agility courses, one per realm, and how often each obstacle
/// has been built.
///
/// Building costs resources and unlocks the obstacle's passive modifiers.
/// Every course's active obstacles and pillars give their modifiers; running
/// a course completes its built obstacles in sequence.
@immutable
class AgilityState {
  const AgilityState({this.courses = const {}, this.buildCounts = const {}});

  const AgilityState.empty() : this();

  factory AgilityState.fromJson(Map<String, dynamic> json) {
    final coursesJson = json['courses'] as Map<String, dynamic>? ?? {};
    final countsJson = json['buildCounts'] as Map<String, dynamic>? ?? {};
    return AgilityState(
      courses: {
        for (final MapEntry(:key, :value) in coursesJson.entries)
          Realm.fromJsonField(key, namespace: 'melvorD'):
              AgilityCourseState.fromJson(value as Map<String, dynamic>),
      },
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

  /// What is built in each realm's course. A realm with nothing built may
  /// be missing.
  final Map<Realm, AgilityCourseState> courses;

  /// How many times each obstacle has ever been built. Every build makes
  /// that obstacle's items cheaper (Melvor: `obstacleBuildCount`).
  final Map<ActionId, int> buildCounts;

  /// How many times [obstacleId] has ever been built.
  int buildCount(ActionId obstacleId) => buildCounts[obstacleId] ?? 0;

  /// What is built in [realm]'s course.
  AgilityCourseState course(Realm realm) =>
      courses[realm] ?? const AgilityCourseState.empty();

  /// Whether nothing is built in any course.
  bool get isEmpty => courses.values.every((course) => course.isEmpty);

  /// The built pillars that are active, in every course.
  Iterable<AgilityPillar> activePillars(AgilityRegistry registry) => [
    for (final MapEntry(key: realm, value: course) in courses.entries)
      for (final MapEntry(key: slot, value: id) in course.pillars.entries)
        if (course.isPillarActive(slot, registry.courseForRealm(realm)))
          ?registry.pillarById(id),
  ];

  AgilityState _withCourse(Realm realm, AgilityCourseState course) =>
      AgilityState(
        courses: {...courses, realm: course},
        buildCounts: buildCounts,
      );

  /// Returns a copy with [pillarId] built in pillar slot [slot] of [realm]'s
  /// course, replacing any pillar there.
  AgilityState withPillar(Realm realm, int slot, MelvorId pillarId) {
    final built = course(realm);
    return _withCourse(
      realm,
      built._copyWith(pillars: {...built.pillars, slot: pillarId}),
    );
  }

  /// Returns a copy with pillar slot [slot] of [realm]'s course emptied.
  AgilityState withPillarDestroyed(Realm realm, int slot) {
    final built = course(realm);
    return _withCourse(
      realm,
      built._copyWith(pillars: {...built.pillars}..remove(slot)),
    );
  }

  /// Returns a copy with [obstacleId] built in [slot] of [realm]'s course.
  /// Counts the build towards [obstacleId]'s discount.
  AgilityState withObstacle(Realm realm, int slot, ActionId obstacleId) {
    final built = course(realm);
    return AgilityState(
      courses: {
        ...courses,
        realm: built._copyWith(
          obstacles: {...built.obstacles, slot: obstacleId},
        ),
      },
      buildCounts: {...buildCounts, obstacleId: buildCount(obstacleId) + 1},
    );
  }

  /// Returns a copy with the obstacle in [slot] of [realm]'s course
  /// destroyed.
  AgilityState withObstacleDestroyed(Realm realm, int slot) {
    final built = course(realm);
    if (!built.hasObstacle(slot)) return this;
    return _withCourse(
      realm,
      built._copyWith(obstacles: {...built.obstacles}..remove(slot)),
    );
  }

  Map<String, dynamic> toJson() => {
    if (!isEmpty)
      'courses': {
        for (final MapEntry(key: realm, value: course) in courses.entries)
          if (!course.isEmpty) realm.id.toJson(): course.toJson(),
      },
    if (buildCounts.isNotEmpty)
      'buildCounts': {
        for (final entry in buildCounts.entries)
          entry.key.toJson(): entry.value,
      },
  };
}
