import 'dart:math';

import 'package:collection/collection.dart';

import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/ui_preferences.dart';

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
    this.surveying,
  });

  final WorldMapProgress progress;
  final int sightRange;

  /// Queued hexes by index, in queue order.
  final List<int> queued;

  /// Discovered points of interest.
  final Set<MelvorId> discovered;

  /// The hex being surveyed now, if any.
  final MapHex? surveying;

  WorldMap get map => progress.map;

  /// Whether the player knows what [hex] is: surveyed at all, or in sight.
  bool isKnown(MapHex hex) =>
      progress.xp(hex) > 0 ||
      hex.coord.distanceTo(progress.position) <= sightRange;

  // The game rebuilds widgets every tick; only a changed picture repaints.
  @override
  bool operator ==(Object other) =>
      other is WorldMapPicture &&
      other.progress.map == progress.map &&
      other.progress.state == progress.state &&
      other.sightRange == sightRange &&
      other.surveying == surveying &&
      const ListEquality<int>().equals(other.queued, queued) &&
      const SetEquality<MelvorId>().equals(other.discovered, discovered);

  @override
  int get hashCode => Object.hash(
    progress.map,
    progress.state,
    sightRange,
    surveying,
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
                child: CustomPaint(
                  size: _bounds.size,
                  painter: _WorldMapPainter(
                    picture: widget.picture,
                    selected: widget.selected,
                    origin: _bounds.topLeft,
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
  });

  final WorldMapPicture picture;
  final MapHex? selected;
  final Offset origin;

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
    final queuedText = TextPainter(textDirection: TextDirection.ltr);

    for (final hex in picture.map.hexes) {
      final center = hex.coord.center - origin;
      final path = _hexPath(center);
      final base = hex.isWater ? _water : _land;
      if (!picture.isKnown(hex)) {
        fill.color = _fog;
      } else if (progress.isFullySurveyed(hex)) {
        fill.color = base;
      } else {
        // Brighter as the survey nears its end.
        final level = progress.level(hex) / max(1, hex.maxSurveyLevel);
        fill.color = Color.lerp(_fog, base, 0.35 + 0.4 * level)!;
      }
      canvas
        ..drawPath(path, fill)
        ..drawPath(path, edge);

      if (progress.isMapSurveyed && progress.isMastered(hex)) {
        canvas.drawPath(
          _hexPath(center, inset: 3),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = _mastered,
        );
      }
      _paintPoi(canvas, hex, center);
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
      queuedText
        ..text = TextSpan(
          text: '${position + 1}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
        )
        ..layout();
      queuedText.paint(
        canvas,
        center + Offset(-queuedText.width / 2, _hexSize * 0.35),
      );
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

    // The player, on top.
    final player = progress.position.center - origin;
    canvas
      ..drawCircle(player, _hexSize * 0.4, Paint()..color = Colors.red)
      ..drawCircle(
        player,
        _hexSize * 0.4,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white,
      );
  }

  /// A dot for a discovered point of interest, a ring for one found by
  /// surveying but not yet visited.
  void _paintPoi(Canvas canvas, MapHex hex, Offset center) {
    final poi = picture.map.poiAt(hex.coord);
    if (poi == null) return;
    final hidden = poi.hidden;
    final discovered = picture.discovered.contains(poi.id);
    if (!discovered) {
      final surveyed = picture.progress.isFullySurveyed(hex);
      final marked = hidden?.showMarker ?? true;
      if (!surveyed || !marked) return;
    }
    final color = switch (poi.type) {
      PoiType.digSite => Colors.brown.shade300,
      PoiType.portal => Colors.purpleAccent,
      PoiType.other => Colors.white,
    };
    canvas.drawCircle(
      center,
      _hexSize * 0.25,
      Paint()
        ..color = color
        ..style = discovered ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_WorldMapPainter old) =>
      old.picture != picture || old.selected != selected;
}
