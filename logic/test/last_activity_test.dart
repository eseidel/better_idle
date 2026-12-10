import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  group('GlobalState.lastActivity', () {
    test('a new game has none', () {
      expect(GlobalState.test(testRegistries).lastActivity, isNull);
    });

    test('remembers the activity the player stopped', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final stopped = GlobalState.test(
        testRegistries,
      ).startAction(tree, random: Random(0)).clearAction();
      expect(stopped.activeActivity, isNull);
      final last = stopped.lastActivity! as SkillActivity;
      expect(last.skill, Skill.woodcutting);
      expect(last.actionId, tree.id.localId);
    });

    test('remembers the activity a new one replaced', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final fish = testRegistries.fishingAction('Raw Shrimp');
      final state = GlobalState.test(testRegistries)
          .startAction(tree, random: Random(0))
          .startAction(fish, random: Random(0));
      expect(
        (state.activeActivity! as SkillActivity).actionId,
        fish.id.localId,
      );
      expect((state.lastActivity! as SkillActivity).actionId, tree.id.localId);
    });

    test('starting the running action again keeps the one before', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final fish = testRegistries.fishingAction('Raw Shrimp');
      final state = GlobalState.test(testRegistries)
          .startAction(tree, random: Random(0))
          .startAction(fish, random: Random(0))
          // The tick loop restarts a fight this way after each kill.
          .startAction(fish, random: Random(1));
      expect((state.lastActivity! as SkillActivity).actionId, tree.id.localId);
    });

    test('keeps the last activity while idle', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final stopped = GlobalState.test(
        testRegistries,
      ).startAction(tree, random: Random(0)).clearAction();
      // Clearing again with nothing running does not forget it.
      expect(stopped.clearAction().lastActivity, stopped.lastActivity);
    });

    test('round-trips through JSON', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final stopped = GlobalState.test(
        testRegistries,
      ).startAction(tree, random: Random(0)).clearAction();
      final restored = GlobalState.fromJson(testRegistries, stopped.toJson());
      final last = restored.lastActivity! as SkillActivity;
      expect(last.actionId, tree.id.localId);
      expect(
        GlobalState.fromJson(
          testRegistries,
          GlobalState.test(testRegistries).toJson(),
        ).lastActivity,
        isNull,
      );
    });
  });
}
