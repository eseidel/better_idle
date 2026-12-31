import 'dart:math';

import 'package:collection/collection.dart';
import 'package:flutter/scheduler.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/cached_image.dart';

/// The hex radius, center to corner, in the map's own pixels.
const double _hexSize = 24;

/// Flat-topped hex geometry (Melvor draws its maps in odd-q columns).
extension HexGeometry on HexCoord {
  /// This hex's center in map pixels.
  Offset get center =>
      Offset(_hexSize * 1.5 * q, _hexSize * sqrt(3) * (r + q / 2));

  /// The hex whose area holds [point], in map pixels.
  static HexCoord at(Offset point) {
    final q = point.dx / (_hexSize * 1.5);
    final r = point.dy / (_hexSize * sqrt(3)) - q / 2;
    return _round(q, r);
  }

  static HexCoord _round(double q, double r) {
    final s = -q - r;
    var rq = q.round();
    var rr = r.round();
    final rs = s.round();
    final dq = (rq - q).abs();
    final dr = (rr - r).abs();
    final ds = (rs - s).abs();
    if (dq > dr && dq > ds) {
      rq = -rr - rs;
    } else if (dr > ds) {
      rr = -rq - rs;
    }
    return HexCoord(rq, rr);
  }
}

/// What the map shows for each hex: worked out once per build so painting
/// stays a lookup.
@immutable
class WorldMapPicture {
  const WorldMapPicture({
    required this.progress,
    required this.sightRange,
    required this.queued,
    required this.discovered,
    required this.marked,
    required this.level,
    this.surveying,
  });

  final WorldMapProgress progress;
  final int sightRange;

  /// Queued hexes by index, in queue order.
  final List<int> queued;

  /// Discovered points of interest.
  final Set<MelvorId> discovered;

  /// Points of interest the map shows, discovered or not.
  final Set<MelvorId> marked;

  /// The player's Cartography level, which some hexes ask for.
  final int level;

  /// The hex being surveyed now, if any.
  final MapHex? surveying;

  WorldMap get map => progress.map;

  /// Whether the player knows what [hex] is: surveyed at all, being
  /// surveyed, or in sight.
  bool isKnown(MapHex hex) =>
      progress.xp(hex) > 0 ||
      hex == surveying ||
      hex.coord.distanceTo(progress.position) <= sightRange;

  /// Whether [hex] can't be surveyed until Cartography reaches its level.
  bool isLevelLocked(MapHex hex) => hex.cartographyLevel > level;

  // The game rebuilds widgets every tick; only a changed picture repaints.
  @override
  bool operator ==(Object other) =>
      other is WorldMapPicture &&
      other.progress.map == progress.map &&
      other.progress.state == progress.state &&
      other.sightRange == sightRange &&
      other.surveying == surveying &&
      other.level == level &&
      const ListEquality<int>().equals(other.queued, queued) &&
      const SetEquality<MelvorId>().equals(other.discovered, discovered) &&
      const SetEquality<MelvorId>().equals(other.marked, marked);

  @override
  int get hashCode => Object.hash(
    progress.map,
    progress.state,
    sightRange,
    surveying,
    level,
    const ListEquality<int>().hash(queued),
  );
}

/// A hex map that pans and zooms, of the player's world map.
///
/// Remembers where it was looking (per map) across visits; taps report the
/// hex under the finger.
class WorldMapView extends StatefulWidget {
  const WorldMapView({
    required this.picture,
    required this.onTapHex,
    this.selected,
    super.key,
  });

  final WorldMapPicture picture;
  final MapHex? selected;
  final ValueChanged<MapHex> onTapHex;

  @override
  State<WorldMapView> createState() => WorldMapViewState();
}

class WorldMapViewState extends State<WorldMapView> {
  final TransformationController _transform = TransformationController();
  Size? _viewport;

  String get _preferenceKey => 'worldMapView:${widget.picture.map.id.toJson()}';

  late final Rect _bounds = _mapBounds(widget.picture.map);

  /// The background tiles looked at so far, in map pixels. They load as
  /// they come into view (the art is about 15 MB) and then stay.
  late final Map<String, Rect> _tiles = _tileRects(widget.picture.map);
  final Set<String> _seenTiles = {};

  /// The markers, rebuilt only for a new picture: the game rebuilds this
  /// widget every tick.
  WorldMapPicture? _markersFor;
  List<Widget> _markers = const [];

  @override
  void initState() {
    super.initState();
    _transform.addListener(_seeTiles);
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  /// Restores the saved view, or centers on the player the first time.
  void _restoreOrCenter(Size viewport) {
    final first = _viewport == null;
    // Kept current (a phone turns) so Find me centers correctly.
    _viewport = viewport;
    if (!first) return;
    final saved = uiPreferences.getString(_preferenceKey);
    final parts = saved?.split(',').map(double.tryParse).toList();
    if (parts != null && parts.length == 3 && !parts.contains(null)) {
      _set(parts[0]!, Offset(parts[1]!, parts[2]!));
    } else {
      centerOn(widget.picture.progress.position, scale: 1.5);
    }
  }

  /// Notes the tiles now in view, showing the new ones.
  void _seeTiles() {
    final viewport = _viewport;
    if (viewport == null) return;
    final view = Rect.fromPoints(
      _transform.toScene(Offset.zero),
      _transform.toScene(viewport.bottomRight(Offset.zero)),
    ).shift(_bounds.topLeft);
    final before = _seenTiles.length;
    for (final MapEntry(key: media, value: rect) in _tiles.entries) {
      if (rect.overlaps(view)) _seenTiles.add(media);
    }
    if (_seenTiles.length == before) return;
    // The first view is set while building, which shows its tiles anyway.
    if (WidgetsBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      setState(() {});
    }
  }

  List<Widget> _markersOf(WorldMapPicture picture) {
    if (_markersFor == picture) return _markers;
    _markersFor = picture;
    return _markers = [
      for (final poi in picture.map.pointsOfInterest)
        if (picture.marked.contains(poi.id))
          Positioned.fromRect(
            key: ValueKey(poi.id),
            rect: Rect.fromCircle(
              center: poi.coord.center - _bounds.topLeft,
              radius: _markerSize / 2,
            ),
            child: CachedImage(
              assetPath: _markerMedia(
                picture.map,
                poi,
                discovered: picture.discovered.contains(poi.id),
              ),
              size: _markerSize,
              placeholder: const SizedBox(),
              fallback: const Icon(Icons.place, size: _markerSize),
            ),
          ),
      Positioned.fromRect(
        rect: Rect.fromCenter(
          // The pin's tip is at its bottom.
          center:
              picture.progress.position.center -
              _bounds.topLeft -
              const Offset(0, _pinSize / 2),
          width: _pinSize,
          height: _pinSize,
        ),
        child: const CachedImage(
          assetPath: '$_sprites/location_pin.png',
          size: _pinSize,
          placeholder: SizedBox(),
          fallback: Icon(Icons.location_pin, size: _pinSize),
        ),
      ),
    ];
  }

  void _set(double scale, Offset translation) {
    _transform.value = Matrix4.identity()
      ..translateByDouble(translation.dx, translation.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  /// Moves the view so [coord] is in the middle.
  void centerOn(HexCoord coord, {double? scale}) {
    final viewport = _viewport;
    if (viewport == null) return;
    final zoom = scale ?? _transform.value.getMaxScaleOnAxis();
    final point = coord.center - _bounds.topLeft;
    _set(zoom, viewport.center(Offset.zero) - point * zoom);
    _save();
  }

  void _save() {
    final m = _transform.value;
    uiPreferences.setString(
      _preferenceKey,
      '${m.getMaxScaleOnAxis()},${m.getTranslation().x},'
      '${m.getTranslation().y}',
    );
  }

  void _onTapUp(TapUpDetails details) {
    final coord = HexGeometry.at(details.localPosition + _bounds.topLeft);
    final hex = widget.picture.map.hexAt(coord);
    if (hex != null) widget.onTapHex(hex);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _restoreOrCenter(constraints.biggest);
        return ClipRect(
          child: InteractiveViewer(
            transformationController: _transform,
            constrained: false,
            minScale: 0.2,
            maxScale: 4,
            boundaryMargin: const EdgeInsets.all(400),
            onInteractionEnd: (_) => _save(),
            child: GestureDetector(
              onTapUp: _onTapUp,
              child: RepaintBoundary(
                child: SizedBox.fromSize(
                  size: _bounds.size,
                  child: Stack(
                    children: [
                      for (final media in _seenTiles)
                        Positioned.fromRect(
                          key: ValueKey(media),
                          rect: _tiles[media]!.shift(-_bounds.topLeft),
                          child: FittedBox(
                            fit: BoxFit.fill,
                            child: CachedImage(
                              assetPath: media,
                              fit: BoxFit.fill,
                              cacheWidth: _tileCacheWidth,
                              placeholder: const SizedBox.square(dimension: 32),
                              fallback: const SizedBox.square(dimension: 32),
                            ),
                          ),
                        ),
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _WorldMapPainter(
                            picture: widget.picture,
                            selected: widget.selected,
                            origin: _bounds.topLeft,
                            hasArt: _tiles.isNotEmpty,
                          ),
                        ),
                      ),
                      ..._markersOf(widget.picture),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The map's extent in map pixels, with a hex of margin.
Rect _mapBounds(WorldMap map) {
  var bounds = Rect.zero;
  for (final (i, hex) in map.hexes.indexed) {
    final rect = Rect.fromCircle(center: hex.coord.center, radius: _hexSize);
    bounds = i == 0 ? rect : bounds.expandToInclude(rect);
  }
  return bounds.inflate(_hexSize);
}

/// Where Melvor keeps the map's markers.
const _sprites = 'assets/media/skills/cartography/sprites';

const double _markerSize = _hexSize * 1.1;
const double _pinSize = _hexSize * 1.5;

/// A tile is 2000 pixels wide, more than a screen shows of it.
const _tileCacheWidth = 1000;

/// The marker of [poi]: what it is once discovered, a question before.
String _markerMedia(
  WorldMap map,
  PointOfInterest poi, {
  required bool discovered,
}) {
  final digSite = poi.type == PoiType.digSite;
  if (!discovered) {
    // cspell:ignore undisc
    return '$_sprites/${digSite ? 'undisc_dig_site' : 'undisc_POI'}.png';
  }
  if (digSite) return '$_sprites/dig_site.png';
  return map.fastTravelMedia[poi.fastTravelGroupId] ??
      (poi.activeModifiers.modifiers.isNotEmpty
          ? '$_sprites/active_poi.png'
          : '$_sprites/point_of_interest.png');
}

/// Each background tile's image and where it lies, in map pixels.
Map<String, Rect> _tileRects(WorldMap map) {
  final art = map.art;
  if (art == null) return const {};
  double x(double artX) => (artX - art.originX) / art.hexScaleX * _hexSize;
  double y(double artY) => (artY - art.originY) / art.hexScaleY * _hexSize;
  return {
    for (var i = 0; i < art.columns; i++)
      for (var j = 0; j < art.rows; j++)
        art.tileMedia(i, j): Rect.fromLTRB(
          x(i * art.tileWidth),
          y(j * art.tileHeight),
          x((i + 1) * art.tileWidth),
          y((j + 1) * art.tileHeight),
        ),
  };
}

/// Hex corners around the origin, flat-topped.
final List<Offset> _corners = [
  for (var i = 0; i < 6; i++)
    Offset(_hexSize * cos(pi / 3 * i), _hexSize * sin(pi / 3 * i)),
];

class _WorldMapPainter extends CustomPainter {
  _WorldMapPainter({
    required this.picture,
    required this.selected,
    required this.origin,
    required this.hasArt,
  });

  final WorldMapPicture picture;
  final MapHex? selected;
  final Offset origin;

  /// Whether the map is painted beneath, so hexes only shade it.
  final bool hasArt;

  static final Color _fog = Colors.grey.shade900;
  static final Color _water = Colors.blue.shade700;
  static final Color _land = Colors.green.shade700;
  static const Color _mastered = Colors.amber;

  Path _hexPath(Offset center, {double inset = 0}) {
    final scale = (_hexSize - inset) / _hexSize;
    return Path()
      ..addPolygon([for (final c in _corners) center + c * scale], true);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final progress = picture.progress;
    final fill = Paint();
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.black26;
    final label = TextPainter(textDirection: TextDirection.ltr);

    for (final hex in picture.map.hexes) {
      final center = hex.coord.center - origin;
      final path = _hexPath(center);
      final known = picture.isKnown(hex);
      final surveyed = known && progress.isFullySurveyed(hex);
      // How much is still in the dark: all of an unknown hex, less of one
      // as its survey nears its end.
      final dark = !known
          ? 1.0
          : surveyed
          ? 0.0
          : 0.65 - 0.4 * progress.level(hex) / max(1, hex.maxSurveyLevel);
      fill.color = hasArt
          ? _fog.withValues(alpha: 0.72 * dark)
          : Color.lerp(hex.isWater ? _water : _land, _fog, dark)!;
      canvas.drawPath(path, fill);
      if (known || !hasArt) canvas.drawPath(path, edge);
      if (known && !surveyed && picture.isLevelLocked(hex)) {
        label
          ..text = TextSpan(
            text: 'Lv. ${hex.cartographyLevel}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          )
          ..layout()
          ..paint(canvas, center + Offset(-label.width / 2, _hexSize * 0.35));
      }

      if (progress.isMapSurveyed && progress.isMastered(hex)) {
        canvas.drawPath(
          _hexPath(center, inset: 3),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = _mastered,
        );
      }
    }

    for (final (position, index) in picture.queued.indexed) {
      final hex = picture.map.hexes[index];
      final center = hex.coord.center - origin;
      canvas.drawPath(
        _hexPath(center, inset: 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.orangeAccent,
      );
      label
        ..text = TextSpan(
          text: '${position + 1}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
        )
        ..layout();
      label.paint(canvas, center + Offset(-label.width / 2, _hexSize * 0.35));
    }

    if (picture.surveying case final hex?) {
      canvas.drawPath(
        _hexPath(hex.coord.center - origin, inset: 4),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Colors.orange,
      );
    }
    if (selected case final hex?) {
      canvas.drawPath(
        _hexPath(hex.coord.center - origin, inset: 1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(_WorldMapPainter old) =>
      old.picture != picture || old.selected != selected;
}
