import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Melvor: rockTicking.js `isMasteryActionUnlocked` needs
// totalCurrentMasteryLevel >= totalMasteryRequired; Dragonite's is 270.
void main() {
  late MiningAction dragonite;

  setUpAll(() async {
    await loadTestRegistries();
    dragonite = testRegistries.miningAction('Dragonite');
  });

  const mining99 = SkillState(xp: 13034431, masteryPoolXp: 0);

  GlobalState withMastery(int levelEach) => GlobalState.test(
    testRegistries,
    skillStates: const {Skill.mining: mining99},
    actionStates: {
      for (final action in testRegistries.masteryActionsForSkill(Skill.mining))
        action.id: ActionState(masteryXp: startXpForLevel(levelEach)),
    },
  );

  test('Dragonite needs 270 total Mining mastery', () {
    expect(dragonite.totalMasteryRequired, 270);

    // Every rock at mastery 1 is well under 270.
    final fresh = withMastery(1);
    expect(fresh.totalMasteryLevelForSkill(Skill.mining), lessThan(270));
    expect(fresh.meetsLevelRequirements(dragonite), isFalse);

    final trained = withMastery(99);
    expect(trained.totalMasteryLevelForSkill(Skill.mining), greaterThan(270));
    expect(trained.meetsLevelRequirements(dragonite), isTrue);
  });

  test('other rocks need only their level', () {
    final copper = testRegistries.miningAction('Copper');
    expect(copper.totalMasteryRequired, 0);
    expect(withMastery(1).meetsLevelRequirements(copper), isTrue);
  });
}
