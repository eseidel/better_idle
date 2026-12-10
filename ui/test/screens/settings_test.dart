import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/display_settings.dart';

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

  testScreen('virtual levels show past the cap once turned on', (t) async {
    final skills = {
      Skill.woodcutting: SkillState(xp: startXpForLevel(105), masteryPoolXp: 0),
    };
    await t.pumpRoute('/settings', t.state(skillStates: skills));
    await t.tap(find.text(DisplaySetting.virtualLevels.label));
    expect(DisplaySetting.virtualLevels.isOn, isTrue);

    await t.goTo('/woodcutting');
    expect(find.text('Level 99 (Max), virtual level 105'), findsOneWidget);

    DisplaySetting.virtualLevels.set(value: false);
    await t.goTo('/settings');
    await t.goTo('/woodcutting');
    expect(find.text('Level 99 (Max)'), findsOneWidget);
  });
}
