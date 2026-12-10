import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/ui_preferences.dart';

/// A [ScrollController] that opens at the offset the player last left it at
/// and saves the offset under [preferenceKey] in [UiPreferences] whenever a
/// scroll comes to rest and when the view goes away.
///
/// Dispose it like any other controller. An offset beyond the content (the
/// list got shorter) settles back into range on the first layout.
class RememberedScrollController extends ScrollController {
  RememberedScrollController({required String preferenceKey})
    : this._(preferenceKey, uiPreferences);

  RememberedScrollController._(this.preferenceKey, this._preferences)
    : super(initialScrollOffset: _preferences.getDouble(preferenceKey) ?? 0);

  /// The [UiPreferences] key the offset is saved under.
  final String preferenceKey;

  // Held rather than looked up: the view can be torn down outside the scope
  // that provides it.
  final UiPreferences _preferences;

  @override
  void attach(ScrollPosition position) {
    super.attach(position);
    position.isScrollingNotifier.addListener(_onScrollingChanged);
  }

  @override
  void detach(ScrollPosition position) {
    position.isScrollingNotifier.removeListener(_onScrollingChanged);
    _save(position);
    super.detach(position);
  }

  void _onScrollingChanged() {
    for (final position in positions) {
      if (!position.isScrollingNotifier.value) _save(position);
    }
  }

  void _save(ScrollPosition position) {
    if (!position.hasPixels) return;
    _preferences.setDouble(preferenceKey, position.pixels);
  }
}

/// Builds a scroll view with a [RememberedScrollController] it owns, for
/// views without a [State] of their own to hold one (tab pages, stateless
/// lists).
///
/// A new [preferenceKey] starts a new controller at that key's offset.
class RememberedScroll extends StatelessWidget {
  const RememberedScroll({
    required this.preferenceKey,
    required this.builder,
    super.key,
  });

  /// The [UiPreferences] key the offset is saved under.
  final String preferenceKey;

  /// Builds the scroll view; pass it the controller.
  final Widget Function(BuildContext context, ScrollController controller)
  builder;

  @override
  Widget build(BuildContext context) => _RememberedScrollBody(
    key: ValueKey(preferenceKey),
    preferenceKey: preferenceKey,
    builder: builder,
  );
}

class _RememberedScrollBody extends StatefulWidget {
  const _RememberedScrollBody({
    required this.preferenceKey,
    required this.builder,
    super.key,
  });

  final String preferenceKey;
  final Widget Function(BuildContext context, ScrollController controller)
  builder;

  @override
  State<_RememberedScrollBody> createState() => _RememberedScrollBodyState();
}

class _RememberedScrollBodyState extends State<_RememberedScrollBody> {
  late final RememberedScrollController _controller =
      RememberedScrollController(preferenceKey: widget.preferenceKey);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _controller);
}

/// The sections (categories, areas, biomes) the player has collapsed on one
/// screen, remembered under [preferenceKey] in [UiPreferences].
///
/// Sections are identified by a stable string, usually a `MelvorId`'s JSON
/// form. Listen to it (or call `setState` around [toggle]) to rebuild when
/// the player collapses or expands one.
class CollapsedSections extends ChangeNotifier {
  CollapsedSections({required this.preferenceKey, this.startCollapsed = false})
    : _preferences = uiPreferences,
      _ids = {...?uiPreferences.getStringList(preferenceKey)};

  /// The [UiPreferences] key the toggled sections are saved under.
  final String preferenceKey;

  /// Whether sections the player never touched are collapsed. Long lists of
  /// detail (a museum collection) start collapsed; category lists start
  /// open. The saved ids are the sections toggled away from this.
  final bool startCollapsed;

  final UiPreferences _preferences;

  final Set<String> _ids;

  /// Whether the section [id] is collapsed.
  bool isCollapsed(String id) => _ids.contains(id) != startCollapsed;

  /// Collapses [id] if it is expanded, expands it otherwise, and saves.
  void toggle(String id) {
    if (!_ids.remove(id)) _ids.add(id);
    _preferences.setStringList(preferenceKey, _ids.toList());
    notifyListeners();
  }
}
