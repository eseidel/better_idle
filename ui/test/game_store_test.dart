import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/logic/game_store.dart';
import 'package:ui/src/logic/redux_actions.dart';

void main() {
  final t0 = DateTime.utc(2026);
  final wallClock = DateTime.utc(2026, 1, 2);

  Store<GlobalState> storeWith(GlobalState state) => Store<GlobalState>(
    initialState: state,
    wrapReduce: StampUserActions(clock: () => wallClock),
  );

  group('StampUserActions', () {
    test('stamps the wall clock on a change that runs no ticks', () {
      final registries = Registries.test();
      final store = storeWith(GlobalState.test(registries, updatedAt: t0))
        ..dispatch(DismissWelcomeBackDialogAction());
      expect(store.state.updatedAt, wallClock);
    });

    test('keeps the simulation time of a change that ran ticks', () {
      final action = SkillAction(
        id: ActionId.test(Skill.woodcutting, 'Test Tree'),
        skill: Skill.woodcutting,
        name: 'Test Tree',
        unlockLevel: 1,
        duration: const Duration(seconds: 3),
        xp: 10,
      );
      final registries = Registries.test(actions: [action]);
      final state = GlobalState.test(
        registries,
        updatedAt: t0,
      ).startAction(action, random: Random(0));
      final (timeAway, computed) = consumeManyTicks(
        state,
        50,
        random: Random(0),
      );

      final store = storeWith(state)
        ..dispatch(
          ResumeFromPauseAction.precomputed(
            computedState: computed,
            computedTimeAway: timeAway,
          ),
        );
      expect(store.state.updatedAt, t0.add(durationFromTicks(50)));
    });
  });
}
