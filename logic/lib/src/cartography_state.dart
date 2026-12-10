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

/// Cartography's world map progress: which map the player is on, what they
/// have surveyed and found on each, and which hexes they mean to survey.
@immutable
class CartographyState {
  const CartographyState({
    this.activeMapId,
    this.maps = const {},
    this.surveyQueue = const [],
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

  bool get isEmpty =>
      activeMapId == null && maps.isEmpty && surveyQueue.isEmpty;

  WorldMapState map(MelvorId id) => maps[id] ?? WorldMapState.empty;

  CartographyState withMap(MelvorId id, WorldMapState state) =>
      _copyWith(maps: {...maps, id: state});

  CartographyState withSurveyQueue(List<int> queue) =>
      _copyWith(surveyQueue: queue);

  CartographyState withActiveMap(MelvorId id) =>
      _copyWith(activeMapId: id, surveyQueue: const []);

  CartographyState _copyWith({
    MelvorId? activeMapId,
    Map<MelvorId, WorldMapState>? maps,
    List<int>? surveyQueue,
  }) => CartographyState(
    activeMapId: activeMapId ?? this.activeMapId,
    maps: maps ?? this.maps,
    surveyQueue: surveyQueue ?? this.surveyQueue,
  );

  Map<String, dynamic> toJson() => {
    if (activeMapId case final id?) 'activeMapId': id.toJson(),
    if (maps.isNotEmpty)
      'maps': {
        for (final MapEntry(:key, :value) in maps.entries)
          key.toJson(): value.toJson(),
      },
    if (surveyQueue.isNotEmpty) 'surveyQueue': surveyQueue,
  };

  @override
  bool operator ==(Object other) =>
      other is CartographyState &&
      other.activeMapId == activeMapId &&
      const MapEquality<MelvorId, WorldMapState>().equals(other.maps, maps) &&
      const ListEquality<int>().equals(other.surveyQueue, surveyQueue);

  @override
  int get hashCode => Object.hash(
    activeMapId,
    const MapEquality<MelvorId, WorldMapState>().hash(maps),
    const ListEquality<int>().hash(surveyQueue),
  );
}
