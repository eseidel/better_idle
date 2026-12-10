import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

const _bigRon = MelvorId('melvorF:Big_Ron');
const _bigRonEffect = MelvorId('melvorF:BigOlRon');

Item get _ron => testItems.byId(_bigRon);

/// Character.checkEffectApplicators: gear equipped mid-fight applies its
/// start-of-fight effects (applyEffectWhenMerged) at once, and
/// `EquipmentChanged` behaviors run when gear changes.
void main() {
  setUpAll(loadTestRegistries);

  /// A player with 99 Attack and Big Ron in the bank, fighting a Moss
  /// Giant; spawned unless [spawned] is false.
  GlobalState fighting({bool spawned = true}) {
    final state = GlobalState.test(
      testRegistries,
      skillStates: {
        Skill.attack: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
      inventory: Inventory.fromItems(testItems, [ItemStack(_ron, count: 1)]),
    ).startAction(testRegistries.combatAction('Moss Giant'), random: Random(0));
    if (!spawned) return state;
    final builder = StateUpdateBuilder(state);
    consumeTicks(
      builder,
      builder.state.combatProgress!.spawnTicksRemaining!,
      random: Random(0),
    );
    return builder.build();
  }

  bool hasRonBuff(GlobalState state) =>
      state.combatProgress!.effects.player[_bigRonEffect] != null;

  test('equipping Big Ron mid-fight applies its buff at once', () {
    final before = fighting();
    expect(hasRonBuff(before), isFalse);
    final equipped = before.equipGear(_ron, EquipmentSlot.weapon);
    expect(hasRonBuff(equipped), isTrue);

    // Taking it off ends the buff (its EquipmentChanged RemoveEffect).
    final removed = equipped.unequipGear(EquipmentSlot.weapon)!;
    expect(hasRonBuff(removed), isFalse);
  });

  test('gear changed while the monster spawns waits for the fight', () {
    final equipped = fighting(
      spawned: false,
    ).equipGear(_ron, EquipmentSlot.weapon);
    expect(hasRonBuff(equipped), isFalse);
  });

  test('gear changed outside combat leaves no fight state', () {
    final state = GlobalState.test(
      testRegistries,
      skillStates: {
        Skill.attack: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
      inventory: Inventory.fromItems(testItems, [ItemStack(_ron, count: 1)]),
    ).equipGear(_ron, EquipmentSlot.weapon);
    expect(state.combatProgress, isNull);
  });
}
