import 'package:material_ui/material_ui.dart';

/// The app's theme.
///
/// Material 3 draws no shadow around dialogs and sheets, and tells them from
/// the page by a slightly lighter background, which the game's gray cells
/// match. Here they cast a shadow, have a light edge (a shadow barely shows on
/// a dark page) and dim the page more.
final ThemeData gameTheme = _buildGameTheme();

ThemeData _buildGameTheme() {
  final base = ThemeData.dark();
  final edge = BorderSide(color: base.colorScheme.outline);
  const radius = Radius.circular(28);
  const elevation = 24.0;
  const barrierColor = Color(0xA6000000); // Black at 65%.
  return base.copyWith(
    dialogTheme: DialogThemeData(
      constraints: const BoxConstraints(maxWidth: 560),
      elevation: elevation,
      shadowColor: Colors.black,
      barrierColor: barrierColor,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(radius),
        side: edge,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      modalElevation: elevation,
      shadowColor: Colors.black,
      modalBarrierColor: barrierColor,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: radius),
        side: edge,
      ),
    ),
  );
}
