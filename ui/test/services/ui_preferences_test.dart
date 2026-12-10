import 'package:flutter_test/flutter_test.dart';
import 'package:scoped_deps/scoped_deps.dart';
import 'package:ui/src/services/game_persist.dart';
import 'package:ui/src/services/logger.dart';
import 'package:ui/src/services/ui_preferences.dart';

enum _Sort { first, second }

/// In-memory [GamePersist] standing in for disk or localStorage.
class _FakePersist implements GamePersist {
  Object? saved;

  @override
  Future<Object?> loadJson() async => saved;

  @override
  Future<void> saveJson(Object? json) async => saved = json;

  @override
  Future<void> delete() async => saved = null;
}

void main() {
  test('remembers a choice across instances', () async {
    final persist = _FakePersist();
    UiPreferences(persist: persist).setEnum('sort', _Sort.second);
    await pumpEventQueue();

    final restored = UiPreferences(persist: persist);
    expect(restored.getEnum('sort', _Sort.values), isNull);
    await restored.load();
    expect(restored.getEnum('sort', _Sort.values), _Sort.second);
  });

  test('remembers flags and numbers', () async {
    final persist = _FakePersist();
    UiPreferences(persist: persist)
      ..setBool('affordable', value: true)
      ..setInt('tab', 2);
    await pumpEventQueue();

    final restored = UiPreferences(persist: persist);
    expect(restored.getBool('affordable'), isNull);
    expect(restored.getInt('tab'), isNull);
    await restored.load();
    expect(restored.getBool('affordable'), isTrue);
    expect(restored.getInt('tab'), 2);
    // A value of another type under the key reads as unset.
    expect(restored.getInt('affordable'), isNull);
    expect(restored.getBool('tab'), isNull);
  });

  test('remembers offsets and string lists', () async {
    final persist = _FakePersist();
    UiPreferences(persist: persist)
      ..setDouble('offset', 120.5)
      ..setStringList('collapsed', ['a', 'b']);
    await pumpEventQueue();

    final restored = UiPreferences(persist: persist);
    await restored.load();
    expect(restored.getDouble('offset'), 120.5);
    expect(restored.getStringList('collapsed'), ['a', 'b']);
    expect(restored.getDouble('collapsed'), isNull);
    expect(restored.getStringList('offset'), isNull);
  });

  test('reads a whole-number offset saved as an int', () async {
    // JSON on the web decodes 300.0 as 300.
    final persist = _FakePersist()..saved = {'offset': 300};
    final preferences = UiPreferences(persist: persist);
    await preferences.load();
    expect(preferences.getDouble('offset'), 300.0);
  });

  test('ignores saved names that are no longer enum values', () async {
    final persist = _FakePersist()..saved = {'sort': 'removed'};
    final preferences = UiPreferences(persist: persist);
    await preferences.load();
    expect(preferences.getEnum('sort', _Sort.values), isNull);
  });

  test('falls back to defaults when the saved data is unreadable', () async {
    final persist = _FakePersist()..saved = 'not a map';
    final preferences = UiPreferences(persist: persist);
    await runScoped(preferences.load, values: {loggerRef});
    expect(preferences.getEnum('sort', _Sort.values), isNull);
  });
}
