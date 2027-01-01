import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/flourishes.dart';

/// Wraps the cell at [index] of a [ShuffleSlide]'s grid so that it can slide.
typedef SlideCell = Widget Function(int index, Widget child);

/// Slides a grid's cells from their old places to their new ones when
/// [order] changes: when the bank is sorted, or a stack is sold and the rest
/// close the gap. The grid has [columns] columns, [stride] apart.
class ShuffleSlide extends StatefulWidget {
  const ShuffleSlide({
    required this.order,
    required this.columns,
    required this.stride,
    required this.builder,
    super.key,
  });

  /// What each cell shows, in order, without repeats.
  final List<Object> order;
  final int columns;

  /// From one cell's corner to the next one's, across and down.
  final Offset stride;

  /// Builds the grid; it passes each cell through the [SlideCell].
  final Widget Function(BuildContext context, SlideCell slide) builder;

  @override
  State<ShuffleSlide> createState() => _ShuffleSlideState();
}

class _ShuffleSlideState extends State<ShuffleSlide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
    value: 1,
  );

  /// Where each thing was before the slide.
  var _before = const <Object, int>{};

  /// The farthest a cell slides, so one from far off comes in from just out
  /// of sight.
  static const _farthest = 600.0;

  @override
  void didUpdateWidget(ShuffleSlide oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.order;
    final after = widget.order;
    final shared = before.length < after.length ? before.length : after.length;
    var same = 0;
    while (same < shared && before[same] == after[same]) {
      same++;
    }
    // Only added to or cut short: nothing has moved.
    if (same == shared || !flourishesOn(context)) return;
    _before = {for (var i = 0; i < before.length; i++) before[i]: i};
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Offset _placeOf(int index) => Offset(
    (index % widget.columns) * widget.stride.dx,
    (index ~/ widget.columns) * widget.stride.dy,
  );

  Widget _slide(int index, Widget child) => AnimatedBuilder(
    animation: _controller,
    builder: (context, child) => Transform.translate(
      offset: _offsetOf(index),
      // The cell keeps its state, and its place in the tree, after the slide.
      child: child,
    ),
    child: child,
  );

  Offset _offsetOf(int index) {
    if (_controller.isCompleted) return Offset.zero;
    final before = _before[widget.order[index]];
    if (before == null || before == index) return Offset.zero;
    final moved = _placeOf(before) - _placeOf(index);
    // Cells set off at slightly different times.
    final delay = (index * 7 % 10) * 0.03;
    final t = Interval(
      delay,
      0.7 + delay,
      curve: Curves.easeOutBack,
    ).transform(_controller.value);
    return Offset(moved.dx, moved.dy.clamp(-_farthest, _farthest)) * (1 - t);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _slide);
}
