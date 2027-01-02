import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Lays [tiles] out in rows of [columns], left to right, for a list that
/// builds its rows lazily. Elsewhere [TileColumns] is simpler. [spacing] goes
/// between columns.
List<Widget> tileRows(List<Widget> tiles, int columns, {double spacing = 0}) {
  if (columns <= 1) return tiles;
  return [
    for (var start = 0; start < tiles.length; start += columns)
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: spacing,
        children: [
          for (var i = start; i < start + columns; i++)
            Expanded(child: i < tiles.length ? tiles[i] : const SizedBox()),
        ],
      ),
  ];
}

/// How many columns of tiles at least [minTileWidth] wide fit in [width].
int tileColumnsIn(double width, {double minTileWidth = 340}) =>
    math.max(1, width ~/ minTileWidth);

/// A list of tiles that uses a wide screen: one column on a phone, more
/// wherever each can be at least [minTileWidth] wide.
class TileColumns extends StatelessWidget {
  const TileColumns({
    required this.children,
    this.minTileWidth = 340,
    this.spacing = 0,
    super.key,
  });

  final List<Widget> children;
  final double minTileWidth;

  /// The gap between columns, for tiles with no margin of their own.
  final double spacing;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: tileRows(
        children,
        tileColumnsIn(constraints.maxWidth, minTileWidth: minTileWidth),
        spacing: spacing,
      ),
    ),
  );
}

/// The body of a page that picks from a list: what is picked ([detail])
/// above the [list] on a phone, and beside it on a wide screen, where it
/// stays in view as the list scrolls.
class DetailAndList extends StatelessWidget {
  const DetailAndList({
    required this.detail,
    required this.list,
    required this.controller,
    super.key,
  });

  /// Null when nothing is picked.
  final Widget? detail;
  final Widget list;

  /// Scrolls the list, and the detail with it on a phone.
  final ScrollController controller;

  static const double _detailWidth = 400;

  /// Whether the detail is beside the list rather than above it.
  static bool isBeside(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 1180;

  @override
  Widget build(BuildContext context) {
    final detail = this.detail;
    if (detail == null || !isBeside(context)) {
      return SingleChildScrollView(
        controller: controller,
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            if (detail != null) ...[detail, const SizedBox(height: 24)],
            list,
          ],
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: SingleChildScrollView(
            controller: controller,
            padding: const EdgeInsets.all(16),
            child: list,
          ),
        ),
        SizedBox(
          width: _detailWidth,
          child: SingleChildScrollView(
            primary: false,
            // Room at the bottom for the page's floating button.
            padding: const EdgeInsets.fromLTRB(0, 16, 16, 80),
            child: detail,
          ),
        ),
      ],
    );
  }
}
