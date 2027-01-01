import 'package:logic/logic.dart';
import 'package:ui/src/services/ui_preferences.dart';

/// A display choice the player can turn on or off (the display half of
/// Melvor's settings.js `boolData`).
///
/// These change only what the screen shows, never the game, so they live
/// in [UiPreferences] (shared by every save slot) rather than in the save
/// like [GameplaySetting]s.
enum DisplaySetting {
  /// Levels past the cap, from the XP earned (Melvor `showVirtualLevels`,
  /// default off).
  virtualLevels(
    label: 'Show virtual levels',
    description: 'Show the level your XP has earned past the level cap.',
    defaultValue: false,
  ),

  /// Pop-ups for items gained or spent (Melvor `showItemNotifications`).
  itemNotifications(
    label: 'Item notifications',
    description: 'A pop-up for items gained or spent.',
    defaultValue: true,
  ),

  /// The bank total beside an item pop-up's change (Melvor
  /// `showQuantityInItemNotifications`, default off).
  itemQuantityInNotifications(
    label: 'Bank count in item notifications',
    description: 'Show how many you now have beside each item pop-up.',
    defaultValue: false,
  ),

  /// Pop-ups for skill XP gained (Melvor `showSkillXPNotifications`).
  xpNotifications(
    label: 'XP notifications',
    description: 'A pop-up for skill XP gained.',
    defaultValue: true,
  ),

  /// Pop-ups for GP, slayer coins and other currencies (Melvor
  /// `showGPNotifications` and its siblings).
  currencyNotifications(
    label: 'Currency notifications',
    description: 'A pop-up for GP, slayer coins and other currencies.',
    defaultValue: true,
  ),

  /// Animations that are only for fun (see `flourishesOn`).
  flourishes(
    label: 'Playful animations',
    description: 'Items fly to your bank, sorting shuffles, and confetti.',
    defaultValue: true,
  );

  const DisplaySetting({
    required this.label,
    required this.description,
    required this.defaultValue,
  });

  /// A short name to show the player.
  final String label;

  /// One line on what the setting does.
  final String description;

  /// The value before the player changes it.
  final bool defaultValue;

  String get _key => 'display.$name';

  /// Whether this setting is on.
  bool get isOn => uiPreferences.getBool(_key) ?? defaultValue;

  /// Turns this setting on or off, remembered across restarts.
  void set({required bool value}) => uiPreferences.setBool(_key, value: value);
}

/// How [skillState]'s level reads: `level / cap`, with the virtual level in
/// place of the capped one when [DisplaySetting.virtualLevels] is on.
String skillLevelLabel(SkillState skillState, {bool abyssal = false}) {
  final virtual = DisplaySetting.virtualLevels.isOn;
  final level = abyssal
      ? (virtual ? skillState.virtualAbyssalLevel : skillState.abyssalLevel)
      : (virtual ? skillState.virtualLevel : skillState.skillLevel);
  final cap = abyssal ? skillState.abyssalLevelCap : skillState.levelCap;
  return '$level / $cap';
}

const _countStyleKey = 'display.countStyle';

/// How large numbers read across the app (Melvor `formatNumberSetting`),
/// remembered across restarts and shared by every save.
CountStyle get countStyle =>
    uiPreferences.getEnum(_countStyleKey, CountStyle.values) ??
    CountStyle.compact;

set countStyle(CountStyle style) =>
    uiPreferences.setEnum(_countStyleKey, style);

/// [value] as a count in the player's [countStyle]. Every count the UI
/// shows goes through here, so the setting reaches all of them.
String formatCount(int value) =>
    approximateCountString(value, style: countStyle);

/// [value] as a currency amount in the player's [countStyle], without the
/// currency's suffix.
String formatCredits(int value) =>
    approximateCreditString(value, style: countStyle);
