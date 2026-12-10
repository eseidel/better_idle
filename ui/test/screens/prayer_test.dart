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

  group('Into the Abyss', () {
    /// Abyssal Prayer 1 and an Abyssal weapon in hand (abyssal prayers
    /// need Abyssal, Eternal or Pure damage), or none with [unarmed].
    GlobalState withAbyssalPrayer(
      UiTester t, {
      int soulPoints = 0,
      bool unarmed = false,
    }) => GlobalState.test(
      t.registries,
      equipment: unarmed
          ? const Equipment.empty()
          : const Equipment.empty()
                .equipGear(
                  t.registries.items.byId(
                    const MelvorId('melvorItA:Abyssium_Sword'),
                  ),
                  EquipmentSlot.weapon,
                )
                .$1,
      skillStates: {
        Skill.prayer: SkillState(
          xp: startXpForLevel(99),
          abyssalXp: startXpForAbyssalLevel(1),
          masteryPoolXp: 0,
        ),
      },
      prayer: PrayerState(points: 100, soulPoints: soulPoints),
    );

    testScreen('abyssal prayers show once unlocked and cost soul points', (
      t,
    ) async {
      await t.pump(
        const Scaffold(body: PrayerSelector()),
        withAbyssalPrayer(t, soulPoints: 5),
      );
      expect(find.text('100 points, 5 soul points'), findsOneWidget);
      // Menace needs abyssal level 2.
      expect(_prayerButton('Menace'), findsNothing);

      await t.tap(_prayerButton('Savagery'));
      expect(
        t.store.state.prayer.isActive(const MelvorId('melvorItA:Savagery')),
        isTrue,
      );
    }, expansions: {Expansion.intoTheAbyss});

    testScreen('an abyssal prayer without soul points explains itself', (
      t,
    ) async {
      await t.pump(
        const Scaffold(body: PrayerSelector()),
        withAbyssalPrayer(t),
      );
      await t.tap(_prayerButton('Savagery'));
      expect(t.store.state.prayer.active, isEmpty);
      expect(find.textContaining('Not enough soul points'), findsOneWidget);
    }, expansions: {Expansion.intoTheAbyss});

    testScreen('an abyssal prayer says it needs another damage type', (
      t,
    ) async {
      await t.pump(
        const Scaffold(body: PrayerSelector()),
        withAbyssalPrayer(t, soulPoints: 5, unarmed: true),
      );
      await t.tap(_prayerButton('Savagery'));
      expect(t.store.state.prayer.active, isEmpty);
      expect(
        find.textContaining(PrayerBlocker.wrongDamageType.message),
        findsOneWidget,
      );
    }, expansions: {Expansion.intoTheAbyss});

    testScreen(
      'Release all releases the whole stack for soul points',
      (t) async {
        final soul = t.registries.items.byId(
          const MelvorId('melvorItA:Weak_Soul'),
        );
        await t.pumpRoute(
          '/bank',
          t.state(
            inventory: Inventory.fromItems(t.registries.items, [
              ItemStack(soul, count: 3),
            ]),
          ),
        );
        await t.tap(find.byTooltip('Weak Soul'));
        await t.tap(find.text('Release all (+6)'));
        expect(t.store.state.prayer.soulPoints, 6);
        expect(t.store.state.inventory.countOfItem(soul), 0);
      },
      size: UiTester.wide,
      expansions: {Expansion.intoTheAbyss},
    );
  });

  group('Atlas of Discovery', () {
    GlobalState wearing(UiTester t, List<String> gear) {
      var equipment = const Equipment.empty();
      for (final id in gear) {
        final item = t.registries.items.byId(MelvorId(id));
        equipment = equipment.equipGear(item, item.validSlots.first).$1;
      }
      return GlobalState.test(
        t.registries,
        equipment: equipment,
        skillStates: {
          Skill.prayer: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
        },
        prayer: const PrayerState(points: 100),
      );
    }

    testScreen('unholy prayers show with two unholy items worn', (t) async {
      await t.pump(
        const Scaffold(body: PrayerSelector()),
        wearing(t, ['melvorAoD:Unholy_Amulet']),
      );
      expect(_prayerButton('Grudge'), findsNothing);
    }, expansions: {Expansion.atlasOfDiscovery});

    testScreen('an unholy prayer turns on with its gear', (t) async {
      await t.pump(
        const Scaffold(body: PrayerSelector()),
        wearing(t, ['melvorAoD:Unholy_Amulet', 'melvorAoD:Unholy_Ring']),
      );
      await t.tap(_prayerButton('Grudge'));
      expect(
        t.store.state.prayer.isActive(const MelvorId('melvorAoD:Grudge')),
        isTrue,
      );
    }, expansions: {Expansion.atlasOfDiscovery});
  });
}
