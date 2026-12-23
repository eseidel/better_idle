import 'package:collection/collection.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/world_map.dart';
import 'package:meta/meta.dart';

/// The player's progress on one world map.
///
/// Kept small for the save: per-hex survey XP is stored by the hex's index
/// in its map ([MapHex.index]) as a flat list of index/XP pairs, and only
/// for hexes that have any.
@immutable
class WorldMapState {
  const WorldMapState({
    this.position,
    this.surveyXp = const {},
    this.discoveredPoints = const {},
  });

  factory WorldMapState.fromJson(Map<String, dynamic> json) {
    final pairs = (json['surveyXp'] as List<dynamic>? ?? const []).cast<int>();
    final position = json['position'] as List<dynamic>?;
    return WorldMapState(
      position: position == null
          ? null
          : HexCoord(position[0] as int, position[1] as int),
      surveyXp: {
        for (var i = 0; i + 1 < pairs.length; i += 2) pairs[i]: pairs[i + 1],
      },
      discoveredPoints: {
        for (final id in json['discoveredPoints'] as List<dynamic>? ?? const [])
          MelvorId.fromJson(id as String),
      },
    );
  }

  static const empty = WorldMapState();

  /// Where the player stands; null means the map's starting location.
  final HexCoord? position;

  /// Survey XP by hex index, only for hexes with some.
  final Map<int, int> surveyXp;

  /// Points of interest the player has discovered here.
  final Set<MelvorId> discoveredPoints;

  WorldMapState withSurveyXp(int hexIndex, int xp) =>
      _copyWith(surveyXp: {...surveyXp, hexIndex: xp});

  WorldMapState movedTo(HexCoord coord) => _copyWith(position: coord);

  WorldMapState discovering(MelvorId poiId) =>
      _copyWith(discoveredPoints: {...discoveredPoints, poiId});

  WorldMapState _copyWith({
    HexCoord? position,
    Map<int, int>? surveyXp,
    Set<MelvorId>? discoveredPoints,
  }) => WorldMapState(
    position: position ?? this.position,
    surveyXp: surveyXp ?? this.surveyXp,
    discoveredPoints: discoveredPoints ?? this.discoveredPoints,
  );

  Map<String, dynamic> toJson() {
    final indices = surveyXp.keys.toList()..sort();
    return {
      if (position case final p?) 'position': [p.q, p.r],
      if (indices.isNotEmpty)
        'surveyXp': [
          for (final i in indices) ...[i, surveyXp[i]!],
        ],
      if (discoveredPoints.isNotEmpty)
        'discoveredPoints': [for (final id in discoveredPoints) id.toJson()],
    };
  }

  @override
  bool operator ==(Object other) =>
      other is WorldMapState &&
      other.position == position &&
      const MapEquality<int, int>().equals(other.surveyXp, surveyXp) &&
      const SetEquality<MelvorId>().equals(
        other.discoveredPoints,
        discoveredPoints,
      );

  @override
  int get hashCode => Object.hash(
    position,
    const MapEquality<int, int>().hash(surveyXp),
    const SetEquality<MelvorId>().hash(discoveredPoints),
  );
}

/// What Cartography has granted that changes the player's modifiers: the
/// last travel event's bonuses, which last until the next journey, the
/// moves left on discovered points' discovery modifiers, and the hex
/// mastery bonuses earned on each map.
///
/// Kept apart from survey progress, which changes every survey action, so
/// the modifier table is rebuilt only when these change.
@immutable
class CartographyBonuses {
  const CartographyBonuses({
    this.travelEventId,
    this.discoveryMovesLeft = const {},
    this.masteryBonusesEarned = const {},
  });

  factory CartographyBonuses.fromJson(Map<String, dynamic> json) {
    final event = json['travelEventId'] as String?;
    final moves =
        json['discoveryMovesLeft'] as Map<String, dynamic>? ?? const {};
    final mastery =
        json['masteryBonusesEarned'] as Map<String, dynamic>? ?? const {};
    return CartographyBonuses(
      travelEventId: event == null ? null : MelvorId.fromJson(event),
      discoveryMovesLeft: {
        for (final MapEntry(:key, :value) in moves.entries)
          MelvorId.fromJson(key): value as int,
      },
      masteryBonusesEarned: {
        for (final MapEntry(:key, :value) in mastery.entries)
          MelvorId.fromJson(key): value as int,
      },
    );
  }

  static const none = CartographyBonuses();

  /// The travel event the last journey met, if any
  /// (`Cartography.lastTravelEvent`).
  final MelvorId? travelEventId;

  /// Moves left on each discovered point's discovery modifiers, only for
  /// points with some left (`PointOfInterest.discoveryModifiers.movesLeft`).
  final Map<MelvorId, int> discoveryMovesLeft;

  /// How many of each map's mastery bonuses, fewest mastered hexes first,
  /// the player has earned (`WorldMap.unlockedMasteryBonuses`).
  final Map<MelvorId, int> masteryBonusesEarned;

  bool get isEmpty =>
      travelEventId == null &&
      discoveryMovesLeft.isEmpty &&
      masteryBonusesEarned.isEmpty;

  /// How many of [mapId]'s mastery bonuses are earned.
  int masteryBonusesEarnedOn(MelvorId mapId) =>
      masteryBonusesEarned[mapId] ?? 0;

  /// These bonuses after a journey that met [event] (or none): the last
  /// event replaced and every discovery modifier one move closer to running
  /// out (`Cartography.movePlayer`).
  CartographyBonuses afterJourney(MelvorId? event) => _copyWith(
    travelEventId: () => event,
    discoveryMovesLeft: {
      for (final MapEntry(:key, :value) in discoveryMovesLeft.entries)
        if (value > 1) key: value - 1,
    },
  );

  /// These bonuses with [poiId]'s discovery modifiers starting, for
  /// [moves] moves.
  CartographyBonuses discovering(MelvorId poiId, int moves) => moves <= 0
      ? this
      : _copyWith(discoveryMovesLeft: {...discoveryMovesLeft, poiId: moves});

  /// These bonuses with [count] of [mapId]'s mastery bonuses earned.
  CartographyBonuses earningMasteryBonuses(MelvorId mapId, int count) =>
      _copyWith(masteryBonusesEarned: {...masteryBonusesEarned, mapId: count});

  CartographyBonuses _copyWith({
    MelvorId? Function()? travelEventId,
    Map<MelvorId, int>? discoveryMovesLeft,
    Map<MelvorId, int>? masteryBonusesEarned,
  }) => CartographyBonuses(
    travelEventId: travelEventId == null ? this.travelEventId : travelEventId(),
    discoveryMovesLeft: discoveryMovesLeft ?? this.discoveryMovesLeft,
    masteryBonusesEarned: masteryBonusesEarned ?? this.masteryBonusesEarned,
  );

  Map<String, dynamic> toJson() => {
    if (travelEventId case final id?) 'travelEventId': id.toJson(),
    if (discoveryMovesLeft.isNotEmpty)
      'discoveryMovesLeft': {
        for (final MapEntry(:key, :value) in discoveryMovesLeft.entries)
          key.toJson(): value,
      },
    if (masteryBonusesEarned.isNotEmpty)
      'masteryBonusesEarned': {
        for (final MapEntry(:key, :value) in masteryBonusesEarned.entries)
          key.toJson(): value,
      },
  };

  @override
  bool operator ==(Object other) =>
      other is CartographyBonuses &&
      other.travelEventId == travelEventId &&
      const MapEquality<MelvorId, int>().equals(
        other.discoveryMovesLeft,
        discoveryMovesLeft,
      ) &&
      const MapEquality<MelvorId, int>().equals(
        other.masteryBonusesEarned,
        masteryBonusesEarned,
      );

  @override
  int get hashCode => Object.hash(
    travelEventId,
    const MapEquality<MelvorId, int>().hash(discoveryMovesLeft),
    const MapEquality<MelvorId, int>().hash(masteryBonusesEarned),
  );
}

/// A far hex the player is exploring toward: the way there is surveyed and
/// traveled without them.
@immutable
class Exploration {
  const Exploration({required this.goal, required this.allowance, this.target});

  factory Exploration.fromJson(Map<String, dynamic> json) => Exploration(
    goal: json['goal'] as int,
    allowance: json['allowance'] as int,
    target: json['target'] as int?,
  );

  /// The hex to reach, by index in the active map.
  final int goal;

  /// How much more traveling may spend, of whatever the map's hexes cost.
  final int allowance;

  /// The hex being surveyed on the way, by index.
  final int? target;

  Exploration surveying(int target) =>
      Exploration(goal: goal, allowance: allowance, target: target);

  Exploration paying(int cost) =>
      Exploration(goal: goal, allowance: allowance - cost, target: target);

  Map<String, dynamic> toJson() => {
    'goal': goal,
    'allowance': allowance,
    'target': ?target,
  };

  @override
  bool operator ==(Object other) =>
      other is Exploration &&
      other.goal == goal &&
      other.allowance == allowance &&
      other.target == target;

  @override
  int get hashCode => Object.hash(goal, allowance, target);
}

/// Cartography's world map progress: which map the player is on, what they
/// have surveyed and found on each, and which hexes they mean to survey.
@immutable
class CartographyState {
  const CartographyState({
    this.activeMapId,
    this.maps = const {},
    this.surveyQueue = const [],
    this.exploration,
    this.bonuses = CartographyBonuses.none,
  });

  const CartographyState.empty() : this();

  factory CartographyState.fromJson(Map<String, dynamic> json) {
    final maps = json['maps'] as Map<String, dynamic>? ?? const {};
    final active = json['activeMapId'] as String?;
    return CartographyState(
      activeMapId: active == null ? null : MelvorId.fromJson(active),
      maps: {
        for (final MapEntry(:key, :value) in maps.entries)
          MelvorId.fromJson(key): WorldMapState.fromJson(
            value as Map<String, dynamic>,
          ),
      },
      surveyQueue: (json['surveyQueue'] as List<dynamic>? ?? const [])
          .cast<int>(),
      exploration: switch (json['exploration']) {
        final Map<String, dynamic> exploration => Exploration.fromJson(
          exploration,
        ),
        _ => null,
      },
      bonuses: CartographyBonuses.fromJson(json),
    );
  }

  static CartographyState? maybeFromJson(dynamic json) => json == null
      ? null
      : CartographyState.fromJson(json as Map<String, dynamic>);

  /// The world map the player is on; null means the first one.
  final MelvorId? activeMapId;

  /// Progress per world map, only for maps the player has touched.
  final Map<MelvorId, WorldMapState> maps;

  /// Hexes of the active map to survey, by index, in order. When it is
  /// empty, surveying picks the nearest hex it can.
  final List<int> surveyQueue;

  /// The far hex of the active map being explored toward, if any.
  final Exploration? exploration;

  /// What journeys have granted that changes the player's modifiers.
  final CartographyBonuses bonuses;

  bool get isEmpty =>
      activeMapId == null &&
      maps.isEmpty &&
      surveyQueue.isEmpty &&
      exploration == null &&
      bonuses.isEmpty;

  WorldMapState map(MelvorId id) => maps[id] ?? WorldMapState.empty;

  CartographyState withMap(MelvorId id, WorldMapState state) =>
      _copyWith(maps: {...maps, id: state});

  CartographyState withSurveyQueue(List<int> queue) =>
      _copyWith(surveyQueue: queue);

  CartographyState withExploration(Exploration? exploration) =>
      _copyWith(exploration: () => exploration);

  CartographyState withActiveMap(MelvorId id) => _copyWith(
    activeMapId: id,
    surveyQueue: const [],
    exploration: () => null,
  );

  CartographyState withBonuses(CartographyBonuses bonuses) =>
      _copyWith(bonuses: bonuses);

  CartographyState _copyWith({
    MelvorId? activeMapId,
    Map<MelvorId, WorldMapState>? maps,
    List<int>? surveyQueue,
    Exploration? Function()? exploration,
    CartographyBonuses? bonuses,
  }) => CartographyState(
    activeMapId: activeMapId ?? this.activeMapId,
    maps: maps ?? this.maps,
    surveyQueue: surveyQueue ?? this.surveyQueue,
    exploration: exploration == null ? this.exploration : exploration(),
    bonuses: bonuses ?? this.bonuses,
  );

  Map<String, dynamic> toJson() => {
    if (activeMapId case final id?) 'activeMapId': id.toJson(),
    if (maps.isNotEmpty)
      'maps': {
        for (final MapEntry(:key, :value) in maps.entries)
          key.toJson(): value.toJson(),
      },
    if (surveyQueue.isNotEmpty) 'surveyQueue': surveyQueue,
    'exploration': ?exploration?.toJson(),
    ...bonuses.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is CartographyState &&
      other.activeMapId == activeMapId &&
      const MapEquality<MelvorId, WorldMapState>().equals(other.maps, maps) &&
      const ListEquality<int>().equals(other.surveyQueue, surveyQueue) &&
      other.exploration == exploration &&
      other.bonuses == bonuses;

  @override
  int get hashCode => Object.hash(
    activeMapId,
    const MapEquality<MelvorId, WorldMapState>().hash(maps),
    const ListEquality<int>().hash(surveyQueue),
    exploration,
    bonuses,
  );
}
