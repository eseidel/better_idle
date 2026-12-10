import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// The interval a completion charges for mastery XP and mark chances
/// (Melvor: `masteryModifiedInterval`). Gathering skills charge their
/// `actionInterval`, after interval modifiers (woodcutting.js,
/// fishing.js `currentActionInterval`, rockTicking.js, thieving2.js,
/// agility.js, astrology.js); artisan skills a fixed time (smithing.js 1700,
/// crafting.js 1650, firemakingTicks.js `baseInterval * 0.6`).
void main() {
  late SkillAction normalTree;
  late SkillAction bronzeBar;
  late FishingAction shrimp;
  late SkillAction normalLogs;

  setUpAll(() async {
    await loadTestRegistries();
    normalTree = testRegistries.woodcuttingAction('Normal Tree');
    bronzeBar = testRegistries.smithingAction('Bronze Bar');
    shrimp = testRegistries.fishingAction('Raw Shrimp') as FishingAction;
    normalLogs = testRegistries.firemaking.actions.first;
  });

  GlobalState withInterval(num percent) => GlobalState.test(
    testRegistries,
    equipment: ringWithModifier('skillInterval', percent),
  );

  test('a gathering action charges its modified interval', () {
    expect(
      GlobalState.test(testRegistries).masteryIntervalSeconds(normalTree),
      3,
    );
    expect(withInterval(-50).masteryIntervalSeconds(normalTree), 1.5);
  });

  test('a faster interval earns less mastery per action', () {
    final plain = GlobalState.test(
      testRegistries,
    ).masteryXpPerAction(normalTree);
    final halved = withInterval(-50).masteryXpPerAction(normalTree);
    expect(halved, closeTo(plain / 2, 1e-9));
  });

  test('an artisan action charges its fixed time', () {
    expect(withInterval(-50).masteryIntervalSeconds(bronzeBar), 1.7);
    expect(withInterval(-50).masteryIntervalSeconds(normalLogs), 1.2);
  });

  test('fishing charges its mean interval', () {
    final mean = ticksFromDuration(shrimp.meanDuration) * msPerTick / 1000;
    expect(
      GlobalState.test(testRegistries).masteryIntervalSeconds(shrimp),
      mean,
    );
    expect(mean, lessThan(shrimp.maxDuration.inMilliseconds / 1000));
  });

  test('a completion gives the modified-interval mastery XP', () {
    final state = withInterval(-50);
    final builder = StateUpdateBuilder(state);
    completeAction(builder, normalTree, random: Random(0));
    expect(
      builder.state.actionState(normalTree.id).masteryXp,
      closeTo(state.masteryXpPerAction(normalTree), 1e-9),
    );
    expect(
      builder.state.actionState(normalTree.id).masteryXp,
      lessThan(GlobalState.test(testRegistries).masteryXpPerAction(normalTree)),
    );
  });
}
