import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  // Each skill's masteryModifiedInterval: Fletching 1300ms, Crafting 1650ms,
  // Summoning 4850ms; Smithing, Runecrafting and Herblore 1700ms.
  test('artisan skills count their own mastery action time', () {
    double time(Iterable<SkillAction> actions) =>
        actions.first.masteryActionTime;
    expect(time(testRegistries.fletching.actions), 1.3);
    expect(time(testRegistries.crafting.actions), 1.65);
    expect(time(testRegistries.summoning.actions), 4.85);
    expect(time(testRegistries.smithing.actions), 1.7);
    expect(time(testRegistries.runecrafting.actions), 1.7);
    expect(time(testRegistries.herblore.actions), 1.7);
  });

  // Herblore.actionRewards passes the potion through
  // modifyPrimaryProductQuantity, so additionalPrimaryProductChance (the
  // Superior Herblore Skillcape) adds a potion.
  test('primary product modifiers add potions', () {
    final recipe = testRegistries.herblore.actions.first;
    final builder = StateUpdateBuilder(GlobalState.test(testRegistries));
    rollAndCollectDrops(
      builder,
      recipe,
      StubModifierProvider({'additionalPrimaryProductChance': 100}),
      Random(0),
      const NoSelectedRecipe(),
    );
    final potions = builder.state.inventory.items
        .where((stack) => stack.item.isPotion)
        .fold(0, (sum, stack) => sum + stack.count);
    expect(potions, 2);
  });

  // Firemaking.actionRewards raises the log's base XP by the bonfire's
  // bonus, then Skill.modifyXP multiplies by the XP modifiers.
  test('a bonfire multiplies with the XP modifiers', () {
    final logs = testRegistries.firemaking.actions.first;
    final state = GlobalState.test(testRegistries).copyWith(
      bonfire: BonfireState(
        actionId: logs.id,
        ticksRemaining: 100,
        totalTicks: 100,
        xpBonus: 90,
      ),
    );
    final perAction = xpPerAction(
      state,
      logs,
      StubModifierProvider({'skillXP': 20}),
    );
    expect(perAction.xp, (logs.xp * 1.9 * 1.2).round());
  });
}
