import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A Random whose nextDouble always returns [_value]; nextInt returns 0.
class _FixedRandom implements Random {
  _FixedRandom(this._value);

  final double _value;

  @override
  double nextDouble() => _value;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

void main() {
  late RunecraftingAction airRune;
  late RunecraftingAction staffOfAir;
  late Item airRuneItem;
  late Item runeEssence;

  setUpAll(() async {
    await loadTestRegistries();
    airRune = testRegistries.runecraftingAction('Air Rune');
    staffOfAir = testRegistries.runecraftingAction('Staff of Air');
    airRuneItem = testItems.byName('Air Rune');
    runeEssence = testItems.byName('Rune Essence');
  });

  group('mastery filter restricts bonuses by category', () {
    test('flatBasePrimaryProductQuantity only applies to rune category', () {
      final random = Random(42);

      // Air Rune is in StandardRunes category - filter "Rune" should apply.
      var state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(runeEssence, count: 100),
        ]),
        actionStates: {airRune.id: ActionState(masteryXp: startXpForLevel(15))},
        skillStates: {
          Skill.runecrafting: SkillState(
            xp: startXpForLevel(99),
            masteryPoolXp: 0,
          ),
        },
      );

      state = state.startAction(airRune, random: random);
      final builder = StateUpdateBuilder(state);
      completeAction(builder, airRune, random: random);
      state = builder.build();

      // At mastery 15, +1 bonus rune → 2 total.
      expect(state.inventory.countOfItem(airRuneItem), 2);
    });

    test(
      'flatBasePrimaryProductQuantity does not apply to equipment category',
      () {
        // Staff of Air is in StavesWands category - filter "Rune" should NOT
        // apply, so no flat product bonus even at high mastery.
        final normalLogs = testItems.byName('Normal Logs');
        final staffItem = testItems.byName('Staff of Air');

        var state = GlobalState.test(
          testRegistries,
          inventory: Inventory.fromItems(testItems, [
            ItemStack(normalLogs, count: 100),
            ItemStack(airRuneItem, count: 10000),
          ]),
          actionStates: {
            staffOfAir.id: ActionState(masteryXp: startXpForLevel(90)),
          },
          skillStates: {
            Skill.runecrafting: SkillState(
              xp: startXpForLevel(99),
              masteryPoolXp: 0,
            ),
          },
        );

        final random = Random(42);
        state = state.startAction(staffOfAir, random: random);
        final builder = StateUpdateBuilder(state);
        completeAction(builder, staffOfAir, random: random);
        state = builder.build();

        // Without the filter fix, mastery 90 would give +6 staves per craft.
        // With the filter fix, no bonus → exactly 1 staff.
        expect(state.inventory.countOfItem(staffItem), 1);
      },
    );
  });

  group('runecraftingRuneCostReduction', () {
    test('reduces rune costs for equipment actions', () {
      final normalLogs = testItems.byName('Normal Logs');
      final staffItem = testItems.byName('Staff of Air');

      // Staff of Air costs: 1 Normal Logs + 100 Air Runes.
      // At mastery 90, cost reduction = 9 tiers * 5% = 45%.
      // Reduced Air Rune cost: ceil(100 * 0.55) = 55.
      var state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 100),
          ItemStack(airRuneItem, count: 10000),
        ]),
        actionStates: {
          staffOfAir.id: ActionState(masteryXp: startXpForLevel(90)),
        },
        skillStates: {
          Skill.runecrafting: SkillState(
            xp: startXpForLevel(99),
            masteryPoolXp: 0,
          ),
        },
      );

      final random = Random(42);
      state = state.startAction(staffOfAir, random: random);
      final builder = StateUpdateBuilder(state);
      completeAction(builder, staffOfAir, random: random);
      state = builder.build();

      expect(state.inventory.countOfItem(staffItem), 1);
      // 10000 - 55 = 9945 Air Runes remaining (not 10000 - 100 = 9900).
      expect(state.inventory.countOfItem(airRuneItem), 9945);
      // An equipment recipe's logs take it too, but never go below 1.
      expect(state.inventory.countOfItem(normalLogs), 99);
    });

    test('adds to skillCostReduction', () {
      final state = GlobalState.test(
        testRegistries,
        equipment: ringWithModifier('skillCostReduction', 10),
        actionStates: {
          staffOfAir.id: ActionState(masteryXp: startXpForLevel(90)),
        },
      );
      // 45% from mastery plus 10%: 100 Air Runes -> 45.
      expect(state.effectiveInputs(staffOfAir)[airRuneItem.id], 45);
    });

    test('does not reduce costs for standard rune actions', () {
      // Air Rune is in StandardRunes category, filter "Equipment" should NOT
      // apply cost reduction.
      var state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(runeEssence, count: 100),
        ]),
        actionStates: {airRune.id: ActionState(masteryXp: startXpForLevel(90))},
        skillStates: {
          Skill.runecrafting: SkillState(
            xp: startXpForLevel(99),
            masteryPoolXp: 0,
          ),
        },
      );

      final random = Random(42);
      state = state.startAction(airRune, random: random);
      final builder = StateUpdateBuilder(state);
      completeAction(builder, airRune, random: random);
      state = builder.build();

      // Still consumes exactly 1 Rune Essence.
      expect(state.inventory.countOfItem(runeEssence), 99);
    });

    test('canStartAction uses reduced costs', () {
      final normalLogs = testItems.byName('Normal Logs');

      // With 45% cost reduction, Staff of Air needs 55 Air Runes.
      // Give exactly 55 runes - should be able to start.
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 1),
          ItemStack(airRuneItem, count: 55),
        ]),
        actionStates: {
          staffOfAir.id: ActionState(masteryXp: startXpForLevel(90)),
        },
        skillStates: {
          Skill.runecrafting: SkillState(
            xp: startXpForLevel(99),
            masteryPoolXp: 0,
          ),
        },
      );

      expect(state.canStartAction(staffOfAir), isTrue);
    });

    test('canStartAction fails when below reduced cost', () {
      final normalLogs = testItems.byName('Normal Logs');

      // With 45% reduction needs 55, give only 54.
      final state = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(normalLogs, count: 1),
          ItemStack(airRuneItem, count: 54),
        ]),
        actionStates: {
          staffOfAir.id: ActionState(masteryXp: startXpForLevel(90)),
        },
        skillStates: {
          Skill.runecrafting: SkillState(
            xp: startXpForLevel(99),
            masteryPoolXp: 0,
          ),
        },
      );

      expect(state.canStartAction(staffOfAir), isFalse);
    });
  });

  // Melvor (runecrafting.js, Runecrafting.actionRewards): elementalRuneChance
  // is a separate roll for elementalRuneQuantity (at least 1) of a random
  // elemental rune; a second roll gives a random combination rune when
  // giveRandomComboRunesRunecrafting is set. doubleRuneProvision does not
  // touch runecrafting; it doubles the runes gear supplies in combat.
  group('bonus runes', () {
    late Set<MelvorId> elemental;
    late Set<MelvorId> combo;

    setUpAll(() {
      elemental = testRegistries.runecrafting.elementalRuneIds;
      combo = testRegistries.runecrafting.comboRuneIds;
    });

    StateUpdateBuilder craft(
      RunecraftingAction action,
      Map<String, num> modifiers, {
      double roll = 0,
    }) {
      final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
      rollAndCollectDrops(
        builder,
        action,
        StubModifierProvider(modifiers),
        _FixedRandom(roll),
        const NoSelectedRecipe(),
      );
      return builder;
    }

    int runesOf(StateUpdateBuilder builder, Set<MelvorId> ids) =>
        ids.fold(0, (sum, id) => sum + builder.state.inventory.countById(id));

    test('elementalRuneChance adds a random elemental rune', () {
      // Air Rune itself is elemental, so one comes from the craft already.
      final plain = craft(airRune, {});
      expect(runesOf(plain, elemental), 1);
      final bonus = craft(airRune, {'elementalRuneChance': 100});
      expect(runesOf(bonus, elemental), 2);
    });

    test('a failed roll adds nothing', () {
      final builder = craft(airRune, {'elementalRuneChance': 10}, roll: 0.5);
      expect(runesOf(builder, elemental), 1);
    });

    test('elementalRuneQuantity sets how many, at least one', () {
      final bonus = craft(airRune, {
        'elementalRuneChance': 100,
        'elementalRuneQuantity': 4,
      });
      expect(runesOf(bonus, elemental), 5);
    });

    test('no combination rune without giveRandomComboRunesRunecrafting', () {
      final builder = craft(airRune, {'elementalRuneChance': 100});
      expect(runesOf(builder, combo), 0);
    });

    test('giveRandomComboRunesRunecrafting adds a combination rune', () {
      final builder = craft(airRune, {
        'elementalRuneChance': 100,
        'giveRandomComboRunesRunecrafting': 1,
        'elementalRuneQuantity': 2,
      });
      expect(runesOf(builder, combo), 2);
    });

    test('other recipes get no bonus runes', () {
      final builder = craft(staffOfAir, {'elementalRuneChance': 100});
      expect(runesOf(builder, elemental), 0);
    });

    test('doubleRuneProvision no longer doubles crafted runes', () {
      final builder = craft(airRune, {'doubleRuneProvision': 100});
      expect(builder.state.inventory.countOfItem(airRuneItem), 1);
    });
  });

  // Melvor (Runecrafting.actionXP): runecraftingBaseXPForRunes scales the
  // base XP of runes, not of other recipes.
  group('runecraftingBaseXPForRunes', () {
    double xpFor(RunecraftingAction action, Equipment equipment) {
      final state = GlobalState.test(testRegistries, equipment: equipment);
      final modifiers = state.createActionModifierProvider(
        action,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      );
      return xpPerAction(state, action, modifiers).xp;
    }

    test('raises the XP of a rune craft', () {
      final base = xpFor(airRune, const Equipment.empty());
      final boosted = xpFor(
        airRune,
        ringWithModifier('runecraftingBaseXPForRunes', 100),
      );
      expect(boosted, base * 2);
    });

    test('leaves other recipes alone', () {
      final base = xpFor(staffOfAir, const Equipment.empty());
      final boosted = xpFor(
        staffOfAir,
        ringWithModifier('runecraftingBaseXPForRunes', 100),
      );
      expect(boosted, base);
    });
  });

  // Runecrafting.getUncappedCostReduction and Skill.modifyItemCost.
  group('applyCostReduction', () {
    const airRune = MelvorId('melvorD:Air_Rune');
    const logs = MelvorId('melvorD:Normal_Logs');
    Map<MelvorId, int> reduce(
      Map<MelvorId, int> inputs, {
      num skill = 0,
      num rune = 0,
      bool makesEquipment = false,
    }) => testRegistries.runecrafting.applyCostReduction(
      inputs,
      skillCostReduction: skill,
      runeCostReduction: rune,
      makesEquipment: makesEquipment,
    );

    test('runes take both reductions, added, rounded up', () {
      final result = reduce({airRune: 33, logs: 33}, skill: 10, rune: 35);
      // 33 * 0.55 = 18.15 -> 19; 33 * 0.9 = 29.7 -> 30.
      expect(result[airRune], 19);
      expect(result[logs], 30);
    });

    test('every input of an equipment recipe takes the rune reduction', () {
      final result = reduce(
        {airRune: 10, logs: 10},
        rune: 45,
        makesEquipment: true,
      );
      expect(result[airRune], 6);
      expect(result[logs], 6);
    });

    test('caps the sum at 80% and never goes below 1', () {
      expect(reduce({airRune: 100}, skill: 50, rune: 50)[airRune], 20);
      expect(reduce({airRune: 1}, rune: 99)[airRune], 1);
    });

    test('no-op without reductions', () {
      final inputs = {airRune: 100};
      expect(reduce(inputs), inputs);
    });
  });
}
