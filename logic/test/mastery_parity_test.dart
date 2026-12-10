import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  // Skill.getMasteryXPToAddToPool: a quarter of the action's mastery XP,
  // half once the skill is level 99.
  group('mastery pool share', () {
    test('is 25% before level 99 and 50% at 99', () {
      expect(masteryPoolXpForMasteryXp(100, skillLevel: 98), 25);
      expect(masteryPoolXpForMasteryXp(100, skillLevel: 99), 50);
      expect(masteryPoolXpForMasteryXp(1, skillLevel: 1), 1);
    });

    test('an action at skill level 99 fills the pool twice as fast', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      GlobalState at(int level) => GlobalState.test(
        testRegistries,
        skillStates: {
          Skill.woodcutting: SkillState(
            xp: startXpForLevel(level),
            masteryPoolXp: 0,
          ),
        },
      );
      final low = xpPerAction(at(98), tree, StubModifierProvider());
      final high = xpPerAction(at(99), tree, StubModifierProvider());
      expect(low.masteryPoolXp, max(1, low.masteryXp ~/ 4));
      expect(high.masteryPoolXp, max(1, high.masteryXp ~/ 2));
    });
  });

  // Fishing.applyPrimaryProductMultipliers: fishingMasteryDoublingChance,
  // 0.4% per mastery level plus 60.4% at 99, doubles the fish on its own
  // roll.
  test('a mastery 99 fish is always doubled', () {
    final shrimp = testRegistries.fishingAction('Raw Shrimp') as FishingAction;
    final state = GlobalState.test(
      testRegistries,
      actionStates: {shrimp.id: ActionState(masteryXp: startXpForLevel(99))},
    );
    final modifiers = state.createActionModifierProvider(
      shrimp,
      conditionContext: ConditionContext.empty,
      consumesOnType: null,
    );
    final builder = StateUpdateBuilder(state);
    final fish = testItems.byId(shrimp.productId);
    var caught = 0;
    for (var i = 0; i < 30; i++) {
      final before = builder.state.inventory.countOfItem(fish);
      rollAndCollectDrops(
        builder,
        shrimp,
        modifiers,
        Random(i),
        const NoSelectedRecipe(),
      );
      final gained = builder.state.inventory.countOfItem(fish) - before;
      if (gained > 0) {
        caught++;
        expect(gained.isEven, isTrue, reason: 'roll $i gave $gained');
      }
    }
    expect(caught, greaterThan(0));
  });
}
