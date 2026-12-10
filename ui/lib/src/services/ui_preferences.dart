import 'dart:async';

import 'package:scoped_deps/scoped_deps.dart';
import 'package:ui/src/services/game_persist.dart';
import 'package:ui/src/services/logger.dart';

/// UI choices (sort orders and the like) remembered across screens and app
/// restarts.
///
/// These are not game state, so they live outside the save slots and are
/// shared between them.
class UiPreferences {
  UiPreferences({GamePersist? persist})
    : _persist = persist ?? createGamePersist('melvor_ui_preferences');

  final GamePersist _persist;
  Map<String, Object?> _values = {};

  /// Loads saved preferences. Until this completes every getter returns
  /// null, so callers fall back to their defaults.
  Future<void> load() async {
    try {
      final json = await _persist.loadJson();
      if (json is Map<String, dynamic>) _values = Map.of(json);
    } on Object catch (e, stackTrace) {
      logger.err('Failed to load UI preferences: $e\n$stackTrace');
    }
  }

  /// Returns the [values] entry saved under [key], or null if none is saved
  /// (or the saved name no longer matches a value).
  T? getEnum<T extends Enum>(String key, List<T> values) {
    final name = _values[key];
    return name is String ? values.asNameMap()[name] : null;
  }

  /// Saves [value] under [key].
  void setEnum(String key, Enum value) => _set(key, value.name);

  /// Returns the flag saved under [key], or null if none is saved.
  bool? getBool(String key) {
    final value = _values[key];
    return value is bool ? value : null;
  }

  /// Saves [value] under [key].
  void setBool(String key, {required bool value}) => _set(key, value);

  /// Returns the number saved under [key], or null if none is saved.
  int? getInt(String key) {
    final value = _values[key];
    return value is int ? value : null;
  }

  /// Saves [value] under [key].
  void setInt(String key, int value) => _set(key, value);

  /// Returns the number saved under [key], or null if none is saved.
  double? getDouble(String key) {
    final value = _values[key];
    return value is num ? value.toDouble() : null;
  }

  /// Saves [value] under [key].
  void setDouble(String key, double value) => _set(key, value);

  /// Returns the strings saved under [key], or null if none are saved.
  List<String>? getStringList(String key) {
    final value = _values[key];
    return value is List ? value.whereType<String>().toList() : null;
  }

  /// Saves [value] under [key].
  void setStringList(String key, List<String> value) => _set(key, value);

  void _set(String key, Object value) {
    _values[key] = value;
    unawaited(_save());
  }

  /// Returns the string saved under [key], or null if none is saved.
  String? getString(String key) {
    final value = _values[key];
    return value is String ? value : null;
  }

  /// Saves [value] under [key].
  void setString(String key, String value) => _set(key, value);

  Future<void> _save() async {
    try {
      await _persist.saveJson(_values);
    } on Object catch (e, stackTrace) {
      logger.err('Failed to save UI preferences: $e\n$stackTrace');
    }
  }
}

final ScopedRef<UiPreferences> uiPreferencesRef = create(UiPreferences.new);
UiPreferences get uiPreferences => read(uiPreferencesRef);
