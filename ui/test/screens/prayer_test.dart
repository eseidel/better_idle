import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/prayer_selector.dart';

import '../helpers/ui_harness.dart';

const _prayer99 = SkillState(xp: 13034431, masteryPoolXp: 0);

GlobalState _withPrayer(UiTester t, {int points = 100, int level = 99}) =>
    GlobalState.test(
      t.registries,
      skillStates: {
        Skill.prayer: level == 99
            ? _prayer99
            : SkillState(xp: startXpForLevel(level), masteryPoolXp: 0),
      },
      prayer: PrayerState(points: points),
    );

Finder _prayerButton(String name) => find.bySemanticsLabel(name);

void main() {
  testScreen('tapping a prayer turns it on and off', (t) async {
    await t.pump(const Scaffold(body: PrayerSelector()), _withPrayer(t));
    final thickSkin = t.registries.prayers.byId(
      const MelvorId('melvorF:Thick_Skin'),
    );

    await t.tap(_prayerButton('Thick Skin'));
    expect(t.store.state.prayer.isActive(thickSkin.id), isTrue);

    await t.tap(_prayerButton('Thick Skin'));
    expect(t.store.state.prayer.isActive(thickSkin.id), isFalse);
  });

  testScreen('All off, then Restore brings the set back', (t) async {
    await t.pump(const Scaffold(body: PrayerSelector()), _withPrayer(t));
    await t.tap(_prayerButton('Thick Skin'));
    await t.tap(_prayerButton('Burst of Strength'));
    final chosen = t.store.state.prayer.active;
    expect(chosen, hasLength(2));

    await t.tap(find.text('All off'));
    expect(t.store.state.prayer.active, isEmpty);

    await t.tap(find.text('Restore'));
    expect(t.store.state.prayer.active, chosen);
  });

  testScreen('a blocked prayer explains itself instead of toggling', (t) async {
    await t.pump(
      const Scaffold(body: PrayerSelector()),
      _withPrayer(t, points: 0),
    );
    await t.tap(_prayerButton('Thick Skin'));
    expect(t.store.state.prayer.active, isEmpty);
    expect(find.textContaining('Not enough prayer points'), findsOneWidget);
  });

  testScreen('Bury all buries the whole stack from the bank', (t) async {
    final bones = t.registries.items.byId(const MelvorId('melvorD:Big_Bones'));
    await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(t.registries.items, [
          ItemStack(bones, count: 4),
        ]),
      ),
    );
    await t.tap(find.byTooltip('Big Bones'));
    await t.tap(find.text('Bury all (+12)'));
    expect(t.store.state.prayerPoints, 12);
    expect(t.store.state.inventory.countOfItem(bones), 0);
  }, size: UiTester.wide);

  testScreen('shows only unlocked prayers and the next unlock', (t) async {
    await t.pump(
      const Scaffold(body: PrayerSelector()),
      _withPrayer(t, level: 5),
    );
    expect(_prayerButton('Thick Skin'), findsOneWidget);
    expect(_prayerButton('Piety'), findsNothing);
    expect(find.text('Next: Clarity of Thought at level 7'), findsOneWidget);
  });
}
