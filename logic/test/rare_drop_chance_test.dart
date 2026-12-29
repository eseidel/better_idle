// Rare drop chances scale with the action's level and with total mastery over
// every skill (Skill.getRareDropChance, Skill.rollForRareDrops).
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  const ring = MelvorId('melvorD:Gold_Topaz_Ring');

  // The ring's chance is about 6.06e-8 per level: 6.06e-8 for a level 1
  // action and 4.5e-6 for a level 75 one.
  int ringsFrom(String tree) {
    final action = testRegistries.woodcuttingAction(tree);
    final state = GlobalState.test(
      testRegistries,
      skillStates: {
        Skill.woodcutting: SkillState(
          xp: startXpForLevel(99),
          masteryPoolXp: 0,
        ),
      },
    ).startAction(action, random: Random(0));
    final builder = StateUpdateBuilder(state);
    completeAction(builder, action, random: FixedRandom(1e-6));
    return builder.build().inventory.countById(ring);
  }

  test("level-scaled drops use the action's level, not the player's", () {
    expect(ringsFrom('Normal Tree'), 0);
    expect(ringsFrom('Magic Tree'), greaterThan(0));
  });

  test('mastery-scaled drops count every skill', () {
    RareDrop dropOf(DropChanceCalculator chance) =>
        RareDrop(itemId: ring, chance: chance);
    const scaling = MasteryScalingChance(
      baseChance: 0,
      maxChance: 1,
      scalingFactor: 0.001,
    );
    int total(Map<ActionId, ActionState> actionStates) => StateUpdateBuilder(
      GlobalState.test(testRegistries, actionStates: actionStates),
    ).totalMasteryFor(dropOf(scaling));

    final tree = testRegistries.woodcuttingAction('Normal Tree').id;
    final rock = testRegistries.miningAction('Copper').id;
    final level50 = ActionState(masteryXp: startXpForLevel(50).toDouble());
    final untrained = total({});
    expect(total({tree: level50}), untrained + 49);
    expect(total({tree: level50, rock: level50}), untrained + 98);
    // A fixed chance skips the sum.
    expect(
      StateUpdateBuilder(
        GlobalState.test(testRegistries),
      ).totalMasteryFor(dropOf(const FixedChance(1))),
      0,
    );
  });
}
