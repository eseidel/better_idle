// What ends a fight, and what the player keeps when it does: ammo a ranged
// weapon needs (Player.attack) and the loot container (CombatManager.stop).
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  Item item(String name) => testItems.byName(name);
  final cow = MelvorId('melvorD:Cow');

  GlobalState fighting(GlobalState state) =>
      state.startAction(testRegistries.combatAction('Cow'), random: Random(0));

  (GlobalState, ActionStopReason) run(GlobalState state, {int ticks = 100}) {
    final builder = StateUpdateBuilder(state);
    consumeTicks(builder, ticks, random: Random(0));
    return (builder.build(), builder.stopReason);
  }

  group('ranged ammo', () {
    GlobalState archer(ItemStack? ammo) {
      var equipment = const Equipment.empty()
          .equipGear(item('Normal Shortbow'), EquipmentSlot.weapon)
          .$1;
      if (ammo != null) {
        equipment = equipment
            .equipStackedItem(ammo.item, EquipmentSlot.quiver, ammo.count)
            .$1;
      }
      return fighting(
        GlobalState.test(
          testRegistries,
          equipment: equipment,
          attackStyle: AttackStyle.accurate,
        ),
      );
    }

    void expectNoShot(ItemStack? ammo) {
      final (after, reason) = run(archer(ammo));
      expect(reason, ActionStopReason.outOfAmmo);
      expect(after.activeActivity, isNull);
      expect(after.statistics.monsterStat(cow, MonsterStat.damageDealt), 0);
      expect(
        after.equipment.summonCounts[EquipmentSlot.quiver],
        ammo?.count,
        reason: 'no ammo is spent',
      );
    }

    test('a bow with an empty quiver ends the fight', () {
      expectNoShot(null);
    });

    test('a bow with bolts ends the fight and keeps them', () {
      expectNoShot(ItemStack(item('Diamond Bolts'), count: 9));
    });

    test('a bow with arrows shoots until they run out', () {
      final arrows = ItemStack(item('Bronze Arrows'), count: 3);
      final (early, reason) = run(archer(arrows), ticks: 60);
      expect(reason, ActionStopReason.stillRunning);
      expect(early.equipment.summonCounts[EquipmentSlot.quiver], lessThan(3));
      final (_, later) = run(archer(arrows), ticks: 400);
      expect(later, ActionStopReason.outOfAmmo);
    });
  });

  group('loot', () {
    GlobalState looting() => fighting(
      GlobalState.test(
        testRegistries,
        loot: LootState(stacks: [ItemStack(item('Bones'), count: 5)]),
      ),
    );

    test('stopping a fight banks its loot', () {
      final after = looting().clearAction();
      expect(after.loot.isEmpty, isTrue);
      expect(after.inventory.countOfItem(item('Bones')), 5);
    });

    test('switching from a fight to a skill banks its loot', () {
      final after = looting().startAction(
        testRegistries.woodcuttingAction('Normal Tree'),
        random: Random(0),
      );
      expect(after.loot.isEmpty, isTrue);
      expect(after.inventory.countOfItem(item('Bones')), 5);
    });

    test('dying does not bank it', () {
      final after = looting().clearAction(fled: false);
      expect(after.loot.stacks.single.count, 5);
      expect(after.inventory.countOfItem(item('Bones')), 0);
    });

    test('a fight that ends by itself banks it and records the gain', () {
      final builder = StateUpdateBuilder(looting())
        ..stopAction(ActionStopReason.sequenceComplete);
      expect(builder.build().inventory.countOfItem(item('Bones')), 5);
      expect(builder.build().loot.isEmpty, isTrue);
      expect(builder.changes.inventoryChanges.counts[item('Bones').id], 5);
    });
  });
}
