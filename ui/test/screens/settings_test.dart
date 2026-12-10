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

  testScreen('the number format reaches the bank and is remembered (#986)', (
    t,
  ) async {
    final logs = t.registries.items.byName('Normal Logs');
    final state = t.state(
      inventory: Inventory.fromItems(t.registries.items, [
        ItemStack(logs, count: 1234567),
      ]),
    );
    await t.pumpRoute('/bank', state);
    // The stack's count and its sale value both read in the chosen style.
    expect(find.text('1M'), findsWidgets);

    await t.goTo('/settings');
    await t.tap(find.text(CountStyle.thousands.label));
    expect(countStyle, CountStyle.thousands);
    await t.goTo('/bank');
    expect(find.text('1,234K'), findsWidgets);
    expect(find.text('1M'), findsNothing);

    await t.goTo('/settings');
    await t.tap(find.text(CountStyle.full.label));
    await t.goTo('/bank');
    expect(find.text('1,234,567'), findsWidgets);
  });
}
