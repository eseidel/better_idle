import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/settings.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/services/save_slot_service.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('holds only the gameplay setting for every skill', (t) async {
    final store = await t.pumpRoute('/settings', t.state());

    for (final setting in GameplaySetting.values) {
      final found = find.widgetWithText(SwitchListTile, setting.label);
      expect(
        found,
        setting == GameplaySetting.continueIfBankFull
            ? findsOneWidget
            : findsNothing,
        reason: '$setting',
      );
    }

    await t.tap(find.text(GameplaySetting.continueIfBankFull.label));
    expect(store.state.settings[GameplaySetting.continueIfBankFull], isTrue);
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

  Widget withSlots(
    Widget child, {
    void Function(int slot, Expansion expansion)? onEnable,
  }) => SaveSlotManager(
    activeSlot: 2,
    switchSlot: (_) async {},
    deleteSlot: (_) async {},
    startNewGame: (_, _) async {},
    enableExpansion: (slot, expansion) async => onEnable?.call(slot, expansion),
    child: child,
  );

  testScreen('a base-game save can add an expansion after confirming', (
    t,
  ) async {
    final added = <(int, Expansion)>[];
    await t.pump(
      withSlots(
        const SettingsPage(),
        onEnable: (slot, expansion) => added.add((slot, expansion)),
      ),
      t.state(),
    );
    expect(find.text('Throne of the Herald'), findsOneWidget);
    for (final expansion in Expansion.playable) {
      final name = expansion.displayName;
      await t.tap(
        find.descendant(
          of: find.widgetWithText(ListTile, name),
          matching: find.widgetWithText(FilledButton, 'Add'),
        ),
      );
      expect(find.text('Add $name to this save?'), findsOneWidget);
      await t.tap(find.text('Add expansion'));
    }
    expect(added, [for (final expansion in Expansion.playable) (2, expansion)]);
  });

  testScreen('a save playing an expansion shows it on, with nothing to add', (
    t,
  ) async {
    await t.pump(withSlots(const SettingsPage()), t.state());
    expect(
      find.widgetWithText(Chip, 'On'),
      findsNWidgets(Expansion.playable.length),
    );
    expect(find.widgetWithText(FilledButton, 'Add'), findsNothing);
  }, expansions: {...Expansion.playable});
}
