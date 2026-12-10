import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('lists every gameplay setting at its value', (t) async {
    await t.pumpRoute('/settings', t.state());

    for (final setting in GameplaySetting.values) {
      final tile = t.tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, setting.label),
      );
      expect(tile.value, setting.defaultValue, reason: '$setting');
    }
  });

  testScreen('one tap turns a setting off and it is saved', (t) async {
    final store = await t.pumpRoute('/settings', t.state());

    await t.tap(find.text(GameplaySetting.autoSlayer.label));
    expect(store.state.settings[GameplaySetting.autoSlayer], isFalse);
    final tile = t.tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, GameplaySetting.autoSlayer.label),
    );
    expect(tile.value, isFalse);
  });
}
