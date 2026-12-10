import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/data/modifier_items.dart';
import 'package:logic/src/modifier_rewards.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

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
  late SkillAction silverBar;

  setUpAll(() async {
    await loadTestRegistries();
    silverBar = testRegistries.smithingAction('Silver Bar');
  });

  const smithing = MelvorId('melvorD:Smithing');
  const goldBar = MelvorId('melvorD:Gold_Bar');

  // The scope an item-granting modifier carries in the game data, as the
  // Seeing Gold Potion has it.
  ModifierScope goldFromSilver() => ModifierScope(
    skillId: smithing,
    actionId: silverBar.id.localId,
    itemId: goldBar,
  );

  int goldBarsAfter(Equipment equipment, {double roll = 0.5}) {
    final state = GlobalState.test(testRegistries, equipment: equipment);
    final builder = StateUpdateBuilder(state);
    rollModifierRewards(
      builder,
      silverBar,
      state.createActionModifierProvider(
        silverBar,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      ),
      _FixedRandom(roll),
    );
    return builder.state.inventory.countById(goldBar);
  }

  group('ModifierItemScopes', () {
    test('lists the items the game data names, by skill', () {
      final scopes = testRegistries.drops.modifierItems;
      expect(
        scopes.itemsFor(additionalRandomSkillItemChanceName, smithing),
        contains(goldBar),
      );
      expect(
        scopes.itemsFor(additionalRandomSkillItemChanceName, Skill.thieving.id),
        isEmpty,
      );
    });

    test('leaves out subcategory-scoped entries', () {
      // The Fire Rune synergy is scoped to a runecrafting subcategory.
      expect(
        testRegistries.drops.modifierItems.itemsFor(
          flatAdditionalSkillItemName,
          Skill.runecrafting.id,
        ),
        isEmpty,
      );
    });
  });

  // Melvor (Skill.rollForAdditionalItems): each named item is rolled at its
  // own chance and gives one on success.
  group('additionalRandomSkillItemChance', () {
    test('rolls for the item the modifier names', () {
      final seeing = ringWithModifier(
        'additionalRandomSkillItemChance',
        40,
        scope: goldFromSilver(),
      );
      expect(goldBarsAfter(seeing, roll: 0.3), 1);
      expect(goldBarsAfter(seeing), 0);
    });

    test('does nothing without the modifier', () {
      expect(goldBarsAfter(const Equipment.empty()), 0);
    });

    test('does not apply to other actions of the skill', () {
      final other = ringWithModifier(
        'additionalRandomSkillItemChance',
        100,
        scope: const ModifierScope(
          skillId: smithing,
          actionId: MelvorId('melvorD:Iron_Bar'),
          itemId: goldBar,
        ),
      );
      expect(goldBarsAfter(other, roll: 0), 0);
    });
  });

  // Melvor (Skill.rollForAdditionalItems): flatAdditionalSkillItem always adds
  // that many of the item.
  group('flatAdditionalSkillItem', () {
    test('adds the named item every time', () {
      final miner = testRegistries.thievingAction('Miner');
      const essence = MelvorId('melvorD:Rune_Essence');
      final state = GlobalState.test(
        testRegistries,
        equipment: ringWithModifier(
          'flatAdditionalSkillItem',
          3,
          scope: ModifierScope(
            skillId: Skill.thieving.id,
            actionId: miner.id.localId,
            itemId: essence,
          ),
        ),
      );
      final builder = StateUpdateBuilder(state);
      rollModifierRewards(
        builder,
        miner,
        state.createActionModifierProvider(
          miner,
          conditionContext: ConditionContext.empty,
          consumesOnType: null,
        ),
        _FixedRandom(0.99),
      );
      expect(builder.state.inventory.countById(essence), 3);
    });
  });
}
