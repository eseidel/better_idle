import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart';
import 'package:logic/src/data/item_costs.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// A hex's place on a world map, in axial coordinates (`HexCoords`).
///
/// Maps use flat-topped hexes; `s` is the implied third cube coordinate.
@immutable
class HexCoord {
  const HexCoord(this.q, this.r);

  factory HexCoord.fromJson(Map<String, dynamic> json) =>
      HexCoord(json['q'] as int, json['r'] as int);

  final int q;
  final int r;

  int get s => -q - r;

  /// The six neighboring directions, in Melvor's order (`axialDirVectors`).
  static const directions = [
    HexCoord(1, 0),
    HexCoord(1, -1),
    HexCoord(0, -1),
    HexCoord(-1, 0),
    HexCoord(-1, 1),
    HexCoord(0, 1),
  ];

  HexCoord operator +(HexCoord other) => HexCoord(q + other.q, r + other.r);

  HexCoord operator -(HexCoord other) => HexCoord(q - other.q, r - other.r);

  /// Steps between this hex and [other] (`HexCoords.distance`).
  int distanceTo(HexCoord other) {
    final d = this - other;
    return (d.q.abs() + d.r.abs() + d.s.abs()) ~/ 2;
  }

  /// The six hexes around this one, whether or not a map has them.
  Iterable<HexCoord> get neighbors => directions.map((d) => this + d);

  @override
  bool operator ==(Object other) =>
      other is HexCoord && other.q == q && other.r == r;

  @override
  int get hashCode => Object.hash(q, r);

  @override
  String toString() => '($q, $r)';
}

/// The survey XP a hex needs for each survey level
/// (`Cartography.SURVEY_XP_PER_LEVEL`); level 5 is the highest.
const surveyXpForLevel = [0, 24, 108, 264, 504, 864];

/// The survey level [xp] reaches (`Hex.getLevelFromXP`).
int surveyLevelForXp(int xp) {
  var level = 0;
  while (level + 1 < surveyXpForLevel.length &&
      surveyXpForLevel[level + 1] <= xp) {
    level++;
  }
  return level;
}

/// One hex of a world map (`Hex`): what surveying it takes and what
/// traveling onto it costs.
@immutable
class MapHex {
  const MapHex({
    required this.coord,
    required this.index,
    required this.maxSurveyLevel,
    required this.maxMasteryLevel,
    required this.requirements,
    required this.travelCost,
    required this.isWater,
    this.cartographyLevel = 1,
  });

  factory MapHex.fromJson(
    Map<String, dynamic> json, {
    required int index,
    required String namespace,
  }) {
    final requirements = ShopRequirement.parseEntryRequirements(
      json['requirements'] as List<dynamic>?,
      namespace: namespace,
    );
    var level = 1;
    for (final requirement in requirements) {
      if (requirement is SkillLevelRequirement &&
          requirement.skill == Skill.cartography &&
          requirement.level > level) {
        level = requirement.level;
      }
    }
    return MapHex(
      coord: HexCoord.fromJson(json['coordinates'] as Map<String, dynamic>),
      index: index,
      maxSurveyLevel: json['maxSurveyLevel'] as int,
      maxMasteryLevel: json['maxMasteryLevel'] as int,
      requirements: requirements,
      cartographyLevel: level,
      travelCost: ItemCurrencyCosts.fromJson(
        json['travelCost'] as Map<String, dynamic>?,
        namespace: namespace,
      ),
      isWater: json['isWater'] as bool,
    );
  }

  final HexCoord coord;

  /// The hex's position in its map's [WorldMap.hexes], which saves use to
  /// store per-hex progress compactly.
  final int index;

  /// The survey level at which the hex counts as fully surveyed.
  final int maxSurveyLevel;

  /// The survey level at which the hex is mastered, once the whole map is
  /// fully surveyed.
  final int maxMasteryLevel;

  /// What must be met before the hex can be surveyed.
  final List<ShopRequirement> requirements;

  /// The Cartography level the requirements ask for (`Hex.cartographyLevel`),
  /// which also sets survey XP.
  final int cartographyLevel;

  /// What moving onto this hex costs.
  final ItemCurrencyCosts travelCost;

  final bool isWater;
}

/// What kind of point of interest a hex holds.
enum PoiType {
  /// An Archaeology dig site, which can't be excavated until discovered.
  digSite,

  /// A gateway to another world map.
  portal,

  /// Anything else: towns, ruins, ports and landmarks.
  other,
}

/// A point of interest that stays hidden until its conditions are met
/// (`PointOfInterest.hidden`).
@immutable
class HiddenPoi {
  const HiddenPoi({
    required this.requirements,
    required this.itemsWorn,
    required this.showMarker,
  });

  factory HiddenPoi.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) => HiddenPoi(
    requirements: ShopRequirement.parseEntryRequirements(
      json['requirements'] as List<dynamic>?,
      namespace: namespace,
    ),
    itemsWorn: [
      for (final id in json['itemsWorn'] as List<dynamic>? ?? const [])
        MelvorId.fromJsonWithNamespace(
          id as String,
          defaultNamespace: namespace,
        ),
    ],
    showMarker: json['showMarker'] as bool? ?? false,
  );

  final List<ShopRequirement> requirements;

  /// Gear that must be worn while standing on the hex.
  final List<MelvorId> itemsWorn;

  /// Whether its hex is marked on the map once the requirements are met.
  final bool showMarker;
}

/// A landmark on a world map, found by surveying its hex
/// (`PointOfInterest` in hexMap.js).
@immutable
class PointOfInterest {
  const PointOfInterest({
    required this.id,
    required this.name,
    required this.description,
    required this.media,
    required this.coord,
    required this.type,
    this.digSiteId,
    this.hidden,
    this.discoveryRewards = ItemCurrencyCosts.empty,
    this.activeModifiers = const ModifierDataSet([]),
    this.activeCombatEffects = const [],
    this.fastTravelGroupId,
    this.fastTravelUnlockCost,
    this.discoveryModifiers = const ModifierDataSet([]),
    this.discoveryModifierMoves = 0,
    this.destinationMapId,
    this.destinationCoord,
  });

  factory PointOfInterest.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
    PoiType? type,
    MelvorId? destinationMapId,
    HexCoord? destinationCoord,
  }) {
    MelvorId id(String key) => MelvorId.fromJsonWithNamespace(
      json[key] as String,
      defaultNamespace: namespace,
    );
    ModifierDataSet modifiers(Map<String, dynamic>? stats) => stats == null
        ? const ModifierDataSet([])
        : ModifierDataSet.fromJson(stats, namespace: namespace);
    final hidden = json['hidden'] as Map<String, dynamic>?;
    final fastTravel = json['fastTravel'] as Map<String, dynamic>?;
    final discovery = json['discoveryModifiers'] as Map<String, dynamic>?;
    final activeStats = json['activeStats'] as Map<String, dynamic>?;
    return PointOfInterest(
      id: id('id'),
      name: json['name'] as String,
      description: switch (json['description']) {
        // The data never got a text for some points.
        final String text when !text.startsWith('TODO') => text,
        _ => '',
      },
      media: json['media'] as String,
      coord: HexCoord.fromJson(json['coords'] as Map<String, dynamic>),
      type:
          type ??
          switch (json['type'] as String?) {
            'DigSite' => PoiType.digSite,
            _ => PoiType.other,
          },
      digSiteId: json['digSiteID'] == null ? null : id('digSiteID'),
      hidden: hidden == null
          ? null
          : HiddenPoi.fromJson(hidden, namespace: namespace),
      discoveryRewards: ItemCurrencyCosts.fromJson(
        json['discoveryRewards'] as Map<String, dynamic>?,
        namespace: namespace,
      ),
      activeModifiers: modifiers(
        activeStats?['modifiers'] as Map<String, dynamic>?,
      ),
      activeCombatEffects: EffectApplicator.listFromJson(
        activeStats?['combatEffects'],
        namespace: namespace,
      ),
      fastTravelGroupId: fastTravel == null
          ? null
          : MelvorId.fromJsonWithNamespace(
              fastTravel['groupID'] as String,
              defaultNamespace: namespace,
            ),
      fastTravelUnlockCost: fastTravel?['unlockCosts'] == null
          ? null
          : ItemCurrencyCosts.fromJson(
              fastTravel!['unlockCosts'] as Map<String, dynamic>,
              namespace: namespace,
            ),
      discoveryModifiers: modifiers(
        discovery?['modifiers'] as Map<String, dynamic>?,
      ),
      discoveryModifierMoves: discovery?['moves'] as int? ?? 0,
      destinationMapId: destinationMapId,
      destinationCoord: destinationCoord,
    );
  }

  final MelvorId id;
  final String name;
  final String description;
  final String media;
  final HexCoord coord;
  final PoiType type;

  /// The dig site this reveals, for a [PoiType.digSite].
  final MelvorId? digSiteId;

  /// Set when the point stays hidden until its conditions are met.
  final HiddenPoi? hidden;

  /// Given once, when the point is discovered.
  final ItemCurrencyCosts discoveryRewards;

  /// Modifiers while the player stands on the point's hex.
  final ModifierDataSet activeModifiers;

  /// Combat effects the player applies while standing on the point's hex
  /// (Molten Peak's chance to Burn).
  final List<EffectApplicator> activeCombatEffects;

  /// The group of ports (or similar) the point fast-travels within.
  final MelvorId? fastTravelGroupId;

  /// What opening fast travel here costs; null when it is open on discovery.
  final ItemCurrencyCosts? fastTravelUnlockCost;

  /// Modifiers granted on discovery, for [discoveryModifierMoves] moves.
  final ModifierDataSet discoveryModifiers;
  final int discoveryModifierMoves;

  /// The world map a [PoiType.portal] leads to.
  final MelvorId? destinationMapId;

  /// Where on [destinationMapId] a [PoiType.portal] leads: the other end.
  final HexCoord? destinationCoord;
}

/// A reward for mastering enough hexes of a world map
/// (`WorldMapMasteryBonus`).
@immutable
class WorldMapMasteryBonus {
  const WorldMapMasteryBonus({
    required this.id,
    required this.masteredHexes,
    this.items = const {},
    this.modifiers = const ModifierDataSet([]),
    this.petIds = const [],
  });

  factory WorldMapMasteryBonus.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final modifiers = json['modifiers'] as Map<String, dynamic>?;
    return WorldMapMasteryBonus(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      masteredHexes: json['masteredHexes'] as int,
      items: parseItemQuantities(
        json['items'] as List<dynamic>?,
        namespace: namespace,
      ),
      modifiers: modifiers == null
          ? const ModifierDataSet([])
          : ModifierDataSet.fromJson(modifiers, namespace: namespace),
      petIds: [
        for (final id in json['pets'] as List<dynamic>? ?? const [])
          MelvorId.fromJsonWithNamespace(
            id as String,
            defaultNamespace: namespace,
          ),
      ],
    );
  }

  final MelvorId id;

  /// How many mastered hexes earn this.
  final int masteredHexes;

  /// Items given once, when earned.
  final Map<MelvorId, int> items;

  /// Permanent modifiers while earned.
  final ModifierDataSet modifiers;

  /// Pets unlocked when earned.
  final List<MelvorId> petIds;
}

/// A map's painted background: a grid of image tiles, and how its hexes lie
/// on them (`WorldMap.tiles`, `hexScale` and `origin`).
@immutable
class WorldMapArt {
  const WorldMapArt({
    required this.columns,
    required this.rows,
    required this.tileWidth,
    required this.tileHeight,
    required this.tilePath,
    required this.hexScaleX,
    required this.hexScaleY,
    required this.originX,
    required this.originY,
  });

  factory WorldMapArt.fromJson(Map<String, dynamic> json) {
    final tiles = json['bgTiles'] as Map<String, dynamic>;
    ({num x, num y}) point(Map<String, dynamic> from, String key) {
      final value = from[key] as Map<String, dynamic>;
      return (x: value['x'] as num, y: value['y'] as num);
    }

    final dimensions = point(tiles, 'dimensions');
    final tileSize = point(tiles, 'tileSize');
    final hexScale = point(json, 'hexScale');
    final origin = point(json, 'origin');
    return WorldMapArt(
      columns: dimensions.x.toInt(),
      rows: dimensions.y.toInt(),
      tileWidth: tileSize.x.toDouble(),
      tileHeight: tileSize.y.toDouble(),
      tilePath: tiles['tilePath'] as String,
      hexScaleX: hexScale.x.toDouble(),
      hexScaleY: hexScale.y.toDouble(),
      originX: origin.x.toDouble(),
      originY: origin.y.toDouble(),
    );
  }

  final int columns;
  final int rows;

  /// Each tile's size in art pixels.
  final double tileWidth;
  final double tileHeight;

  /// The CDN folder the tiles are in.
  final String tilePath;

  /// A hex's radius, center to corner, in art pixels. The art is stretched,
  /// so it differs by axis.
  final double hexScaleX;
  final double hexScaleY;

  /// Where the center of hex (0, 0) is, in art pixels.
  final double originX;
  final double originY;

  /// The image of the tile in [column] and [row]
  /// (`WorldMap.getTileTexturePath`).
  String tileMedia(int column, int row) =>
      '${tilePath}tile_${column}_$row@1x.png';
}

/// A world map of hexes (`WorldMap` in hexMap.js).
@immutable
class WorldMap {
  WorldMap({
    required this.id,
    required this.name,
    required this.startingLocation,
    required this.hexes,
    required this.pointsOfInterest,
    required List<WorldMapMasteryBonus> masteryBonuses,
    this.art,
    this.fastTravelMedia = const {},
  }) : masteryBonuses = [...masteryBonuses]
         ..sort((a, b) => a.masteredHexes.compareTo(b.masteredHexes));

  factory WorldMap.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
    List<PointOfInterest> portals = const [],
  }) {
    List<Map<String, dynamic>> list(String key) =>
        (json[key] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
    final hexJson = list('hexes');
    return WorldMap(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      startingLocation: HexCoord.fromJson(
        json['startingLocation'] as Map<String, dynamic>,
      ),
      hexes: [
        for (final (index, hex) in hexJson.indexed)
          MapHex.fromJson(hex, index: index, namespace: namespace),
      ],
      pointsOfInterest: [
        for (final poi in list('pointsOfInterest'))
          PointOfInterest.fromJson(poi, namespace: namespace),
        ...portals,
      ],
      masteryBonuses: [
        for (final bonus in list('masteryBonuses'))
          WorldMapMasteryBonus.fromJson(bonus, namespace: namespace),
      ],
      art: json['bgTiles'] == null ? null : WorldMapArt.fromJson(json),
      fastTravelMedia: {
        for (final group in list('fastTravelGroups'))
          MelvorId.fromJsonWithNamespace(
            group['id'] as String,
            defaultNamespace: namespace,
          ): group['media'] as String,
      },
    );
  }

  final MelvorId id;
  final String name;

  /// Where a new player stands.
  final HexCoord startingLocation;

  /// Every hex, in data order; a hex's [MapHex.index] is its place here.
  final List<MapHex> hexes;

  final List<PointOfInterest> pointsOfInterest;

  /// Mastery rewards from the fewest mastered hexes needed to the most.
  final List<WorldMapMasteryBonus> masteryBonuses;

  /// The painted background, if the map has one.
  final WorldMapArt? art;

  /// The map marker of each fast travel group's points.
  final Map<MelvorId, String> fastTravelMedia;

  late final Map<HexCoord, MapHex> _byCoord = {
    for (final hex in hexes) hex.coord: hex,
  };

  late final Map<HexCoord, PointOfInterest> _poiByCoord = {
    for (final poi in pointsOfInterest) poi.coord: poi,
  };

  late final Map<MelvorId, PointOfInterest> _poiById = {
    for (final poi in pointsOfInterest) poi.id: poi,
  };

  /// The hex at [coord], or null where the map has none.
  MapHex? hexAt(HexCoord coord) => _byCoord[coord];

  /// The point of interest on [coord]'s hex, if any.
  PointOfInterest? poiAt(HexCoord coord) => _poiByCoord[coord];

  PointOfInterest? poiById(MelvorId id) => _poiById[id];

  /// The point of interest that reveals the dig site [digSiteId], if any.
  PointOfInterest? poiForDigSite(MelvorId digSiteId) {
    for (final poi in pointsOfInterest) {
      if (poi.digSiteId == digSiteId) return poi;
    }
    return null;
  }

  late final Map<MelvorId, List<PointOfInterest>> _fastTravelGroups = () {
    final groups = <MelvorId, List<PointOfInterest>>{};
    for (final poi in pointsOfInterest) {
      if (poi.fastTravelGroupId case final group?) {
        groups.putIfAbsent(group, () => []).add(poi);
      }
    }
    return groups;
  }();

  /// The points of interest in fast travel group [groupId], such as Ports.
  List<PointOfInterest> fastTravelGroup(MelvorId groupId) =>
      _fastTravelGroups[groupId] ?? const [];

  /// The map's hexes next to [coord].
  Iterable<MapHex> neighborsOf(HexCoord coord) =>
      coord.neighbors.map(hexAt).nonNulls;
}

/// Something that may happen on a journey (`RandomTravelEvent`).
@immutable
class TravelEvent {
  const TravelEvent({
    required this.id,
    required this.weight,
    required this.description,
    this.rewards = ItemCurrencyCosts.empty,
    this.itemsRequired = const {},
    this.tempModifiers = const ModifierDataSet([]),
  });

  factory TravelEvent.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    // Unlike other modifier sets, tempBonuses holds the modifiers directly
    // (`RandomTravelEvent.registerSoftDependencies`).
    final tempModifiers = json['tempBonuses'] as Map<String, dynamic>?;
    return TravelEvent(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      weight: json['weight'] as int,
      description: json['description'] as String,
      rewards: ItemCurrencyCosts.fromJson(
        json['rewards'] as Map<String, dynamic>?,
        namespace: namespace,
      ),
      itemsRequired: parseItemQuantities(
        json['itemsRequired'] as List<dynamic>?,
        namespace: namespace,
      ),
      tempModifiers: tempModifiers == null
          ? const ModifierDataSet([])
          : ModifierDataSet.fromJson(tempModifiers, namespace: namespace),
    );
  }

  final MelvorId id;
  final int weight;
  final String description;

  /// Given when the event happens.
  final ItemCurrencyCosts rewards;

  /// Items the event needs (and takes) to happen at all.
  final Map<MelvorId, int> itemsRequired;

  /// Modifiers the event grants until the next journey.
  final ModifierDataSet tempModifiers;
}

/// Parses `worldMaps` and `mapPortals`: each portal end is a point of
/// interest on its origin map leading to the other end's map.
List<WorldMap> parseWorldMaps(
  List<Map<String, dynamic>> maps,
  List<Map<String, dynamic>> portals, {
  required String namespace,
}) {
  final portalsByMap = <MelvorId, List<PointOfInterest>>{};
  for (final pair in portals) {
    final a = pair['portalA'] as Map<String, dynamic>;
    final b = pair['portalB'] as Map<String, dynamic>;
    MelvorId origin(Map<String, dynamic> end) => MelvorId.fromJsonWithNamespace(
      end['originWorldMap'] as String,
      defaultNamespace: namespace,
    );
    for (final (end, other) in [(a, b), (b, a)]) {
      portalsByMap
          .putIfAbsent(origin(end), () => [])
          .add(
            PointOfInterest.fromJson(
              end,
              namespace: namespace,
              type: PoiType.portal,
              destinationMapId: origin(other),
              destinationCoord: HexCoord.fromJson(
                other['coords'] as Map<String, dynamic>,
              ),
            ),
          );
    }
  }
  return [
    for (final json in maps)
      WorldMap.fromJson(
        json,
        namespace: namespace,
        portals:
            portalsByMap[MelvorId.fromJsonWithNamespace(
              json['id'] as String,
              defaultNamespace: namespace,
            )] ??
            const [],
      ),
  ];
}
