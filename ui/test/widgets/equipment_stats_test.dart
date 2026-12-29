import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/equipment_stats.dart';
import 'package:ui/src/widgets/style.dart';

import '../helpers/ui_harness.dart';

/// Item stats show how the worn totals would change (#894; Melvor's
/// `viewItemStats` comparison against the equipment set).
void main() {
  Finder change(EquipmentStatModifier stat) =>
      find.byKey(ValueKey('stat-change-${stat.name}'));

  String changeText(UiTester t, EquipmentStatModifier stat) =>
      t.tester.widget<Text>(change(stat)).data!;

  testScreen('item stats compare against the worn item in one tap', (t) async {
    final items = t.registries.items;
    final ironHelmet = items.byName('Iron Helmet');
    await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(items, [
          ItemStack(ironHelmet, count: 1),
        ]),
        equipment: const Equipment.empty()
            .equipGear(items.byName('Bronze Helmet'), EquipmentSlot.helmet)
            .$1,
      ),
    );

    await t.tap(find.byTooltip('Iron Helmet'));

    expect(find.text('Change if worn'), findsOneWidget);
    // Iron Helmet 6 melee defence against Bronze Helmet's 4.
    expect(changeText(t, EquipmentStatModifier.flatMeleeDefenceBonus), '+2');
    // Both helmets have -6 magic attack: no change shown.
    expect(change(EquipmentStatModifier.flatMagicAttackBonus), findsNothing);
  });

  testScreen('a slower two-handed sword shows lost defence and speed in red', (
    t,
  ) async {
    final items = t.registries.items;
    final twoHandedSword = items.byName('Bronze 2H Sword');
    final equipment = const Equipment.empty()
        .equipGear(items.byName('Bronze Sword'), EquipmentSlot.weapon)
        .$1
        .equipGear(items.byName('Bronze Shield'), EquipmentSlot.shield)
        .$1;
    await t.pumpRoute(
      '/bank',
      t.state(
        inventory: Inventory.fromItems(items, [
          ItemStack(twoHandedSword, count: 1),
        ]),
        equipment: equipment,
      ),
    );

    await t.tap(find.byTooltip('Bronze 2H Sword'));

    // The shield comes off: its melee defence is lost though the sword
    // has none of its own.
    expect(changeText(t, EquipmentStatModifier.flatMeleeDefenceBonus), '-5');
    expect(changeText(t, EquipmentStatModifier.equipmentAttackSpeed), '+1.2s');
    final speed = t.tester.widget<Text>(
      change(EquipmentStatModifier.equipmentAttackSpeed),
    );
    expect(speed.style!.color, Style.textColorError);
  });

  testScreen(
    'stats fit a narrow item sheet',
    size: const Size(500, 1200),
    strictLayout: true,
    (t) async {
      final sword = t.registries.items.byName('Bronze 2H Sword');
      await t.pump(
        Scaffold(
          body: SizedBox(width: 304, child: EquipmentStatsSection(item: sword)),
        ),
        t.state(),
      );
      expect(find.text('Offensive'), findsOneWidget);
    },
  );
}
