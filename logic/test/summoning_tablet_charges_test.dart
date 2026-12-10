import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  Item tablet(String name) => testItems.byName(name);

  GlobalState withTablet(Item item, {int count = 10, GlobalState? state}) {
    final base = state ?? GlobalState.test(testRegistries);
    final (equipment, _) = base.equipment.equipSummonTablet(
      item,
      EquipmentSlot.summon1,
      count,
    );
    return base.copyWith(equipment: equipment);
  }

  int charges(GlobalState state) =>
      state.equipment.summonCountInSlot(EquipmentSlot.summon1);

  // Player.consumeItemQuantities: a skill action's event spends a charge of
  // each familiar whose consumesOn matches it. Cooking and Thieving run
  // their own completion paths, which never spent the Pig's or Leprechaun's.
  test('a cook spends a charge of the Pig and grants Summoning XP', () {
    final shrimp = testRegistries.cookingAction('Shrimp');
    final rawShrimp = testItems.byName('Raw Shrimp');
    final state = withTablet(
      tablet('Pig'),
      state: GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(rawShrimp, count: 10),
        ]),
      ),
    ).startAction(shrimp, random: Random(0));
    final builder = StateUpdateBuilder(state);
    consumeTicks(
      builder,
      ticksFromDuration(shrimp.maxDuration),
      random: Random(0),
    );
    final after = builder.build();
    expect(after.inventory.countOfItem(rawShrimp), 9, reason: 'one cook');
    expect(charges(after), 9);
    expect(after.skillState(Skill.summoning).xp, greaterThan(0));
  });

  // The Leprechaun consumes on a successful pickpocket, the Yak on a failed
  // one (the success condition in their consumesOn).
  test('thieving familiars spend on success or failure only', () {
    final man = testRegistries.thievingAction('Man');
    int spent(Item familiar, {required bool successful}) {
      final builder = StateUpdateBuilder(withTablet(familiar))
        ..consumeSummonChargesForSkill(man, Random(0), successful: successful);
      return 10 - charges(builder.state);
    }

    final leprechaun = tablet('Leprechaun');
    final yak = tablet('Yak');
    expect(spent(leprechaun, successful: true), 1);
    expect(spent(leprechaun, successful: false), 0);
    expect(spent(yak, successful: true), 0);
    expect(spent(yak, successful: false), 1);
  });

  test('a familiar is not spent by another skill', () {
    final builder = StateUpdateBuilder(withTablet(tablet('Pig')))
      ..consumeSummonChargesForSkill(
        testRegistries.woodcuttingAction('Normal Tree'),
        Random(0),
      );
    expect(charges(builder.state), 10);
    expect(builder.state.skillState(Skill.summoning).xp, 0);
  });

  // Summoning.getTabletConsumptionXP: interval × level / ((level + 10) / 10),
  // then the Summoning XP modifiers (Skill.addXP).
  test('tablet XP uses the modified interval and the XP modifiers', () {
    final tree = testRegistries.woodcuttingAction('Normal Tree');
    final ent = tablet('Ent');
    final level = testRegistries.summoning.actionForTablet(ent.id)!.unlockLevel;
    // Halves the 3s tree to 1.5s and adds 20% skill XP.
    const ring = Item(
      id: MelvorId('test:Tablet_Ring'),
      name: 'Tablet ring',
      itemType: 'Equipment',
      sellsFor: 1,
      validSlots: [EquipmentSlot.ring],
      modifiers: ModifierDataSet([
        ModifierData(
          name: 'skillInterval',
          entries: [ModifierEntry(value: -50, scope: ModifierScope())],
        ),
        ModifierData(
          name: 'skillXP',
          entries: [ModifierEntry(value: 20, scope: ModifierScope())],
        ),
      ]),
    );
    final state = withTablet(
      ent,
      state: GlobalState.test(
        testRegistries,
        equipment: const Equipment.empty()
            .equipGear(ring, EquipmentSlot.ring)
            .$1,
      ),
    );
    final builder = StateUpdateBuilder(state)
      ..consumeSummonChargesForSkill(tree, Random(0));
    final seconds = state.displayDurationSeconds(tree);
    expect(seconds, closeTo(1.5, 1e-9));
    expect(
      builder.state.skillState(Skill.summoning).xp,
      closeTo(summoningTabletXp(level, seconds) * 1.2, 1e-9),
    );
  });

  // Player.getSummoningTabletPreservationChance: both preservation
  // modifiers, capped at 80%.
  test('preservation sums both modifiers and caps at 80%', () {
    num chance(Map<String, num> values) => summoningTabletPreservationChance(
      tablet('Ent').id,
      StubModifierProvider(values),
    );
    expect(
      chance({
        'summoningChargePreservationChance': 30,
        'summoningChargePreservationChanceBypass': 20,
      }),
      50,
    );
    expect(chance({'summoningChargePreservationChance': 95}), 80);
  });
}
