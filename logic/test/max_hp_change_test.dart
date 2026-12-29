// Changing max hit points keeps the current ones, capped at the new max
// (Character.computeMaxHP).
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  // +50 max hit points a ring; 10 base hit points at level 10.
  final ring = ringWithModifier(
    'flatMaxHitpoints',
    5,
  ).gearSlots[EquipmentSlot.ring]!;

  GlobalState holdingRing({int lostHp = 0}) => GlobalState.test(
    testRegistries,
    inventory: Inventory.fromItems(testItems, [ItemStack(ring, count: 1)]),
    skillStates: {
      Skill.hitpoints: SkillState(xp: startXpForLevel(40), masteryPoolXp: 0),
    },
    health: HealthState(lostHp: lostHp),
  );

  late int bare;
  late int ringed;
  setUpAll(() {
    final state = holdingRing();
    bare = state.maxPlayerHp;
    ringed = state.equipGear(ring, EquipmentSlot.ring).maxPlayerHp;
    expect(ringed, greaterThan(bare));
  });

  test('gear that raises max HP does not heal', () {
    final worn = holdingRing(
      lostHp: bare - 7,
    ).equipGear(ring, EquipmentSlot.ring);
    expect(worn.playerHp, 7);
  });

  test('taking it off keeps current HP rather than reaching 0', () {
    var state = holdingRing(
      lostHp: bare - 7,
    ).equipGear(ring, EquipmentSlot.ring);
    // As hurt as the ring's hit points or more.
    expect(state.health.lostHp, greaterThanOrEqualTo(bare - 7));
    state = state.unequipGear(EquipmentSlot.ring)!;
    expect(state.playerHp, 7);
  });

  test('taking it off caps current HP at the new max', () {
    final state = holdingRing()
        .equipGear(ring, EquipmentSlot.ring)
        .copyWith(health: const HealthState(lostHp: 1))
        .unequipGear(EquipmentSlot.ring)!;
    expect(state.playerHp, bare);
    expect(state.health.isFullHealth, isTrue);
  });

  test('swapping gear off and on is not a heal', () {
    var state = holdingRing()
        .equipGear(ring, EquipmentSlot.ring)
        .copyWith(health: HealthState(lostHp: ringed - bare));
    expect(state.playerHp, bare);
    state = state
        .unequipGear(EquipmentSlot.ring)!
        .equipGear(ring, EquipmentSlot.ring);
    expect(state.playerHp, bare);
  });

  test('HP missing after a raise regenerates', () {
    final worn = holdingRing().equipGear(ring, EquipmentSlot.ring);
    expect(worn.playerHp, bare);
    final builder = StateUpdateBuilder(worn);
    consumeTicks(builder, 5 * hpRegenTickInterval, random: Random(0));
    expect(builder.build().playerHp, greaterThan(bare));
  });
}
