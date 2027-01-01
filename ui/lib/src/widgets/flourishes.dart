import 'dart:math';

import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/page_image.dart';
import 'package:ui/src/widgets/style.dart';

/// Whether to play flourishes: animations that are only for fun. Off when the
/// player turned them off, or asked the device for less motion.
bool flourishesOn(BuildContext context) =>
    DisplaySetting.flourishes.isOn && !MediaQuery.disableAnimationsOf(context);

/// Where a [FlightLayer] finds the place tagged [tag] on screen. It bounces
/// when something lands on it.
class FlightAnchor extends StatefulWidget {
  const FlightAnchor({required this.tag, required this.child, super.key});

  /// The bank's place in the sidebar.
  static const bank = 'bank';

  final Object tag;
  final Widget child;

  @override
  State<FlightAnchor> createState() => _FlightAnchorState();
}

class _FlightAnchorState extends State<FlightAnchor>
    with SingleTickerProviderStateMixin {
  FlightLayerState? _layer;

  // Made when something first lands; most anchors never need it.
  AnimationController? _bounce;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _unregister();
    _layer = FlightLayer.maybeOf(context);
    _register();
  }

  @override
  void didUpdateWidget(FlightAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tag == widget.tag) return;
    _unregister(oldWidget.tag);
    _register();
  }

  @override
  void dispose() {
    _unregister();
    _bounce?.dispose();
    super.dispose();
  }

  void _register() => _layer?._anchors[widget.tag] = this;

  void _unregister([Object? tag]) {
    final anchors = _layer?._anchors;
    final key = tag ?? widget.tag;
    // Another anchor may have taken the tag since.
    if (anchors?[key] == this) anchors!.remove(key);
  }

  void _land() {
    final bounce = _bounce ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
    setState(() {
      bounce.forward(from: 0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bounce = _bounce;
    if (bounce == null) return widget.child;
    return ScaleTransition(scale: _bounceScale(bounce), child: widget.child);
  }
}

/// Grows by a third and settles back.
Animation<double> _bounceScale(Animation<double> animation) => TweenSequence([
  TweenSequenceItem(tween: Tween<double>(begin: 1, end: 1.35), weight: 1),
  TweenSequenceItem(tween: Tween<double>(begin: 1.35, end: 1), weight: 2),
]).animate(animation);

/// Draws items flying to the bank over the app. They land on the sidebar's
/// bank; where there is no sidebar, a bank pops up in the corner to catch
/// them.
class FlightLayer extends StatefulWidget {
  const FlightLayer({required this.child, super.key});

  final Widget child;

  static FlightLayerState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<FlightLayerState>();

  /// The most images in the air from one launch.
  static const maxImages = 24;

  /// The most images one place sends up.
  static const maxImagesPerSource = 4;

  @override
  State<FlightLayer> createState() => FlightLayerState();
}

class FlightLayerState extends State<FlightLayer>
    with TickerProviderStateMixin {
  final _anchors = <Object, _FlightAnchorState>{};
  final _launches = <_Launch>[];
  final _random = Random();

  @override
  void dispose() {
    for (final launch in _launches) {
      launch.controller.dispose();
    }
    super.dispose();
  }

  /// The items on their way to the bank, one for each image.
  @visibleForTesting
  List<Item> get inFlight => [
    for (final launch in _launches)
      for (final flight in launch.flights) flight.item,
  ];

  /// The middle of the anchor tagged [tag], or null when it isn't on screen.
  Offset? _centerOf(Object tag) {
    final box = _anchors[tag]?.context.findRenderObject() as RenderBox?;
    final layer = context.findRenderObject()! as RenderBox;
    if (box == null || !box.hasSize) return null;
    final center = box.localToGlobal(
      box.size.center(Offset.zero),
      ancestor: layer,
    );
    return (Offset.zero & layer.size).contains(center) ? center : null;
  }

  /// Sends each item from the [FlightAnchor] with its tag to the bank. Call
  /// this right after the state change, before the next frame can take the
  /// anchors away.
  void flyToBank(Iterable<(Object tag, Item item)> cargo) {
    if (!flourishesOn(context)) return;
    final sources = [
      for (final (tag, item) in cargo)
        if (_centerOf(tag) case final from?) (from, item),
    ];
    if (sources.isEmpty) return;

    final bank = _centerOf(FlightAnchor.bank);
    final target = bank ?? _corner;
    final perSource = (FlightLayer.maxImages ~/ sources.length).clamp(
      1,
      FlightLayer.maxImagesPerSource,
    );
    final flights = [
      for (var n = 0; n < perSource; n++)
        for (final (from, item) in sources)
          _Flight(
            item: item,
            from: from,
            // Up and a little to one side before heading for the bank.
            via: from + Offset(_random.nextDouble() * 160 - 80, -140),
            to: target,
          ),
    ].take(FlightLayer.maxImages).toList();

    final launch = _Launch(
      flights: flights,
      toCorner: bank == null,
      vsync: this,
    );
    launch.controller
      ..addListener(() => _bounceOnLanding(launch))
      ..forward().whenComplete(() {
        if (!mounted) return;
        setState(() => _launches.remove(launch));
        launch.controller.dispose();
      });
    setState(() => _launches.add(launch));
  }

  void _bounceOnLanding(_Launch launch) {
    final landed = launch.landed;
    if (landed == launch.seenLanded) return;
    launch.seenLanded = landed;
    if (launch.toCorner) return;
    _anchors[FlightAnchor.bank]?._land();
  }

  /// Over the app bar's menu button, which leads to the bank.
  Offset get _corner => Offset(
    kToolbarHeight / 2,
    MediaQuery.paddingOf(context).top + kToolbarHeight / 2,
  );

  @override
  Widget build(BuildContext context) {
    final catching = _launches.where((launch) => launch.toCorner).lastOrNull;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        if (catching != null)
          Positioned.fromRect(
            rect: Rect.fromCircle(center: _corner, radius: 22),
            child: IgnorePointer(
              child: ScaleTransition(
                scale: catching.catcherScale,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    color: Style.toastBackgroundDefault,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: PageImage(
                      pageId: 'bank',
                      fallbackIcon: Icons.inventory_2,
                      size: 28,
                    ),
                  ),
                ),
              ),
            ),
          ),
        for (final launch in _launches)
          for (var i = 0; i < launch.flights.length; i++)
            _FlyingItem(
              key: ObjectKey(launch.flights[i]),
              flight: launch.flights[i],
              progress: launch.progressOf(i),
            ),
      ],
    );
  }
}

/// One image's way through the air.
class _Flight {
  const _Flight({
    required this.item,
    required this.from,
    required this.via,
    required this.to,
  });

  final Item item;
  final Offset from;
  final Offset via;
  final Offset to;

  /// The point [t] of the way along the curve from [from] to [to].
  Offset at(double t) {
    final a = Offset.lerp(from, via, t)!;
    final b = Offset.lerp(via, to, t)!;
    return Offset.lerp(a, b, t)!;
  }
}

/// Flights that left together, one shortly after another.
class _Launch {
  _Launch({
    required this.flights,
    required this.toCorner,
    required TickerProvider vsync,
  }) : controller = AnimationController(
         vsync: vsync,
         duration: _flightTime + _gap * (flights.length - 1) + _farewell,
       );

  static const _flightTime = Duration(milliseconds: 750);
  static const _gap = Duration(milliseconds: 30);

  /// How long the corner's bank stays after the last item lands.
  static const _farewell = Duration(milliseconds: 250);

  final List<_Flight> flights;
  final bool toCorner;
  final AnimationController controller;
  int seenLanded = 0;

  double _fraction(Duration time) =>
      time.inMicroseconds / controller.duration!.inMicroseconds;

  Interval _interval(int index) =>
      Interval(_fraction(_gap * index), _fraction(_gap * index + _flightTime));

  Animation<double> progressOf(int index) =>
      controller.drive(CurveTween(curve: _interval(index)));

  int get landed => [
    for (var i = 0; i < flights.length; i++)
      if (controller.value >= _interval(i).end) i,
  ].length;

  /// Pops in, then shrinks away after the last landing.
  late final Animation<double> catcherScale = TweenSequence([
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 0,
        end: 1,
      ).chain(CurveTween(curve: Curves.easeOutBack)),
      weight: _fraction(_farewell),
    ),
    TweenSequenceItem(
      tween: ConstantTween<double>(1),
      weight: 1 - 2 * _fraction(_farewell),
    ),
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 1,
        end: 0,
      ).chain(CurveTween(curve: Curves.easeIn)),
      weight: _fraction(_farewell),
    ),
  ]).animate(controller);
}

class _FlyingItem extends StatelessWidget {
  const _FlyingItem({required this.flight, required this.progress, super.key});

  final _Flight flight;
  final Animation<double> progress;

  static const double _size = 40;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: -_size / 2,
      top: -_size / 2,
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: progress,
          builder: (context, child) {
            final t = progress.value;
            // Not taken off yet, or landed.
            if (t == 0 || t == 1) return const SizedBox.shrink();
            return Transform.translate(
              offset: flight.at(Curves.easeIn.transform(t)),
              child: Transform.scale(scale: 1 - 0.5 * t * t, child: child),
            );
          },
          child: ItemImage(item: flight.item, size: _size),
        ),
      ),
    );
  }
}

/// Throws confetti over [child], a dialog with good news.
class Confetti extends StatefulWidget {
  const Confetti({required this.child, super.key});

  final Widget child;

  @override
  State<Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<Confetti>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2500),
  );
  final List<_Scrap> _scraps = [
    for (var i = 0; i < _count; i++) _Scrap.random(Random()),
  ];

  static const _count = 90;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isDismissed && flourishesOn(context)) _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _ConfettiPainter(_controller, _scraps),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A piece of confetti, thrown from the middle of the screen. Distances are
/// fractions of the screen's shorter side.
class _Scrap {
  _Scrap.random(Random random)
    : velocity = Offset.fromDirection(
        // Mostly upward.
        -pi / 2 + (random.nextDouble() - 0.5) * pi * 1.2,
        0.5 + random.nextDouble() * 1.1,
      ),
      spin = (random.nextDouble() - 0.5) * 20,
      size = 6 + random.nextDouble() * 6,
      color = Colors.primaries[random.nextInt(Colors.primaries.length)];

  final Offset velocity;
  final double spin;
  final double size;
  final Color color;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.animation, this.scraps) : super(repaint: animation);

  final Animation<double> animation;
  final List<_Scrap> scraps;

  static const _gravity = 2.2;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    if (t == 0 || t == 1) return;
    final seconds = t * 2;
    final opacity = ((1 - t) * 3).clamp(0.0, 1.0);
    final paint = Paint();
    for (final scrap in scraps) {
      final moved =
          scrap.velocity * seconds +
          Offset(0, _gravity * seconds * seconds / 2);
      final at = size.center(Offset.zero) + moved * size.shortestSide;
      final angle = scrap.spin * seconds;
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(angle)
        // Seen edge-on as it tumbles.
        ..scale(1, cos(angle * 1.5))
        ..drawRect(
          Rect.fromCenter(
            center: Offset.zero,
            width: scrap.size,
            height: scrap.size * 0.6,
          ),
          paint..color = scrap.color.withValues(alpha: opacity),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter oldDelegate) =>
      oldDelegate.animation != animation || oldDelegate.scraps != scraps;
}
