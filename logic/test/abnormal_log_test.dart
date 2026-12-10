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

// Melvor: thieving2.js gives an Abnormal Log 0.01% of the time on a
// successful pickpocket of the Lumberjack at mastery 99, with a full Melvor
// mastery pool, Clue Chaser's Insignia equipped and a Red Herring in the
// first slot of the first bank tab (`easterEgg`).
void main() {
  late ThievingAction lumberjack;
  late ThievingAction man;
  late Item insignia;
  late Item redHerring;
  late Item abnormalLog;

  setUpAll(() async {
    await loadTestRegistries();
    lumberjack = testRegistries.thieving.byId(ThievingEasterEgg.npcId)!;
    man = testRegistries.thieving.byId(const MelvorId('melvorF:MAN'))!;
    insignia = testItems.byId(const MelvorId('melvorD:Clue_Chasers_Insignia'));
    redHerring = testItems.byId(const MelvorId('melvorD:Red_Herring'));
    abnormalLog = testItems.byId(const MelvorId('melvorF:Abnormal_Log'));
  });

  test('parses the easter egg', () {
    final egg = testRegistries.thieving.easterEgg!;
    expect(egg.equippedId, insignia.id);
    expect(egg.positionedId, redHerring.id);
    expect(egg.rewardId, abnormalLog.id);
  });

  int abnormalLogs({
    ThievingAction? npc,
    bool equipped = true,
    int mastery = 99,
    bool poolFull = true,
    bool herringFirst = true,
  }) {
    final action = npc ?? lumberjack;
    final poolCap = maxMasteryPoolXpForSkill(testRegistries, Skill.thieving);
    final bones = testItems.byName('Bones');
    final state = GlobalState.test(
      testRegistries,
      skillStates: {
        Skill.thieving: SkillState(
          xp: startXpForLevel(99),
          masteryPoolXp: poolFull ? poolCap.toDouble() : 0,
        ),
      },
      actionStates: {
        action.id: ActionState(masteryXp: startXpForLevel(mastery)),
      },
      inventory: Inventory.fromItems(testItems, [
        if (herringFirst) ItemStack(redHerring, count: 1),
        ItemStack(bones, count: 1),
        if (!herringFirst) ItemStack(redHerring, count: 1),
      ]),
      equipment: Equipment(
        foodSlots: const [null, null, null],
        selectedFoodSlot: 0,
        gearSlots: equipped ? {insignia.validSlots.first: insignia} : const {},
      ),
    );
    final builder = StateUpdateBuilder(state);
    completeThievingAction(builder, action, _Lucky());
    return builder.state.inventory.countById(abnormalLog.id);
  }

  test('a lucky Lumberjack pickpocket with every condition gives one', () {
    expect(abnormalLogs(), 1);
  });

  test('needs the Lumberjack, the insignia, mastery 99, a full pool and '
      'the herring first in the bank', () {
    expect(abnormalLogs(npc: man), 0);
    expect(abnormalLogs(equipped: false), 0);
    expect(abnormalLogs(mastery: 98), 0);
    expect(abnormalLogs(poolFull: false), 0);
    expect(abnormalLogs(herringFirst: false), 0);
  });
}
