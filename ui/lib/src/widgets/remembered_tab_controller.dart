import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/ui_preferences.dart';

/// A [TabController] that opens on the tab the player last used and saves
/// every change under [preferenceKey] in [UiPreferences].
///
/// Dispose it like any other controller. A saved index beyond [length] (the
/// tabs changed) falls back to the first tab.
TabController createRememberedTabController({
  required TickerProvider vsync,
  required int length,
  required String preferenceKey,
}) {
  final saved = uiPreferences.getInt(preferenceKey) ?? 0;
  final controller = TabController(
    length: length,
    initialIndex: saved >= 0 && saved < length ? saved : 0,
    vsync: vsync,
  );
  controller.addListener(() {
    if (controller.indexIsChanging) return;
    uiPreferences.setInt(preferenceKey, controller.index);
  });
  return controller;
}
