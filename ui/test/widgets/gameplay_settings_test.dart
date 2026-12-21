import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

void main() {
  /// [state] with every shop purchase that unlocks one of the auto
  /// settings bought.
  GlobalState withUnlocks(UiTester t, GlobalState state) {
    const unlocks = {
      'autoSlayerUnlocked',
      'autoEquipFoodUnlocked',
      'autoSwapFoodUnlocked',
    };
    final purchases = [
      for (final purchase in t.registries.shop.all)
        if (purchase.contains.modifiers.modifiers.any(
          (m) => unlocks.contains(m.name),
        ))
          purchase,
    ];
    expect(purchases, hasLength(unlocks.length));
    return state.copyWith(
      shop: ShopState(purchaseCounts: {for (final p in purchases) p.id: 1}),
    );
  }

  Finder switchFor(GameplaySetting setting) =>
      find.widgetWithText(SwitchListTile, setting.label);

  /// Opens [route]'s settings sheet, then checks each of [settings] is
  /// there and that a tap flips it in the store.
  Future<void> expectToggles(
    UiTester t,
    GlobalState state,
    String route,
    List<GameplaySetting> settings,
  ) async {
    final store = await t.pumpRoute(route, state);
    await t.tap(find.byTooltip('Settings'));
    for (final setting in settings) {
      expect(switchFor(setting), findsOneWidget, reason: '$setting');
      await t.tap(switchFor(setting));
      expect(
        store.state.settings[setting],
        !setting.defaultValue,
        reason: '$setting',
      );
      final tile = t.tester.widget<SwitchListTile>(switchFor(setting));
      expect(tile.value, !setting.defaultValue, reason: '$setting');
    }
  }

  testScreen('combat holds Auto Slayer, food swap and dungeon restart', (
    t,
  ) async {
    await expectToggles(t, withUnlocks(t, t.state()), '/combat', const [
      GameplaySetting.autoSlayer,
      GameplaySetting.autoSwapFood,
      GameplaySetting.autoRestartDungeon,
    ]);
  });

  testScreen('combat hides the auto settings until they are bought', (t) async {
    await t.pumpRoute('/combat', t.state());
    await t.tap(find.byTooltip('Settings'));
    expect(switchFor(GameplaySetting.autoRestartDungeon), findsOneWidget);
    expect(switchFor(GameplaySetting.autoSlayer), findsNothing);
    expect(switchFor(GameplaySetting.autoSwapFood), findsNothing);
  });

  testScreen('cooking holds auto-equip food once unlocked', (t) async {
    await expectToggles(t, withUnlocks(t, t.state()), '/cooking', const [
      GameplaySetting.autoEquipFood,
    ]);
  });

  testScreen('cooking shows no settings button before the unlock', (t) async {
    await t.pumpRoute('/cooking', t.state());
    expect(find.byTooltip('Settings'), findsNothing);
  });

  testScreen('thieving holds keep thieving after a stun', (t) async {
    await expectToggles(t, t.state(), '/thieving', const [
      GameplaySetting.continueThievingOnStun,
    ]);
  });
}
