import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Wins every roll.
class _Lucky implements Random {
  @override
  double nextDouble() => 0;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

// Melvor: fishing.js swaps Raw Herring for Red Herring 0.01% of the time
// with Clue Chaser's Insignia equipped, a full mastery pool and the fish at
// mastery 99 (`easterEgg`).
void main() {
  late FishingAction herring;
  late Item insignia;
  late Item redHerring;

  setUpAll(() async {
    await loadTestRegistries();
    herring = testRegistries.fishing.actions.firstWhere(
      (a) => a.productId == const MelvorId('melvorD:Raw_Herring'),
    );
    insignia = testItems.byId(const MelvorId('melvorD:Clue_Chasers_Insignia'));
    redHerring = testItems.byId(const MelvorId('melvorD:Red_Herring'));
  });

  test('parses the easter egg', () {
    final egg = testRegistries.fishing.easterEgg!;
    expect(egg.originalId, herring.productId);
    expect(egg.equippedId, insignia.id);
    expect(egg.rewardId, redHerring.id);
  });

  int redHerrings({
    bool equipped = true,
    int mastery = 99,
    bool poolFull = true,
  }) {
    final poolCap = maxMasteryPoolXpForSkill(testRegistries, Skill.fishing);
    final state = GlobalState.test(
      testRegistries,
      skillStates: {
        Skill.fishing: SkillState(
          xp: startXpForLevel(99),
          masteryPoolXp: poolFull ? poolCap.toDouble() : 0,
        ),
      },
      actionStates: {
        herring.id: ActionState(masteryXp: startXpForLevel(mastery)),
      },
      equipment: Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: equipped ? {insignia.validSlots.first: insignia} : const {},
      ),
    );
    final builder = StateUpdateBuilder(state);
    rollAndCollectDrops(
      builder,
      herring,
      StubModifierProvider(),
      _Lucky(),
      const NoSelectedRecipe(),
    );
    return builder.state.inventory.countById(redHerring.id);
  }

  test('a lucky catch with every condition gives a Red Herring', () {
    expect(redHerrings(), greaterThan(0));
  });

  test('needs the insignia, mastery 99 and a full pool', () {
    expect(redHerrings(equipped: false), 0);
    expect(redHerrings(mastery: 98), 0);
    expect(redHerrings(poolFull: false), 0);
  });
}
