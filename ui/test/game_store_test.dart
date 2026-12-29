import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:scoped_deps/scoped_deps.dart';
import 'package:ui/src/logic/game_store.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/toast_service.dart';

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

    test('keeps less than a tick for the next one', () {
      final updatedAt = wallClock.subtract(const Duration(milliseconds: 99));
      final store = storeWith(
        GlobalState.test(Registries.test(), updatedAt: updatedAt),
      )..dispatch(DismissWelcomeBackDialogAction());
      expect(store.state.updatedAt, updatedAt);
    });

    test('moves a clock that is ahead back to now', () {
      final store = storeWith(
        GlobalState.test(
          Registries.test(),
          updatedAt: wallClock.add(const Duration(milliseconds: 50)),
        ),
      )..dispatch(DismissWelcomeBackDialogAction());
      expect(store.state.updatedAt, wallClock);
    });
  });

  group('PlayerAction', () {
    void withToasts(void Function() body) =>
        runScoped(body, values: {toastServiceRef});

    final tree = SkillAction(
      id: ActionId.test(Skill.woodcutting, 'Test Tree'),
      skill: Skill.woodcutting,
      name: 'Test Tree',
      unlockLevel: 1,
      duration: const Duration(seconds: 10),
      xp: 10,
    );
    final registries = Registries.test(actions: [tree]);

    // The loop sleeps until the next event, so the state can be behind when
    // the player acts (#342).
    test(
      'plays out the time since the last tick first',
      () => withToasts(() {
        final state = GlobalState.test(
          registries,
          updatedAt: DateTime.timestamp().subtract(const Duration(seconds: 25)),
        ).startAction(tree, random: Random(0));
        final store = createGameStore(initialState: state)
          ..dispatch(ToggleActionAction(action: tree, random: Random(0)));
        expect(store.state.activeActivity, isNull);
        expect(store.state.skillState(Skill.woodcutting).xp, 20);
      }),
    );

    test(
      'does not play idle time out against the change',
      () => withToasts(() {
        final state = GlobalState.test(
          registries,
          updatedAt: DateTime.timestamp().subtract(const Duration(hours: 1)),
        );
        final store = createGameStore(initialState: state)
          ..dispatch(ToggleActionAction(action: tree, random: Random(0)))
          ..dispatch(UpdateActivityProgressAction(now: DateTime.timestamp()));
        expect(store.state.activeActivity, isNotNull);
        expect(store.state.skillState(Skill.woodcutting).xp, 0);
      }),
    );
  });

  group('LogActivityChanges', () {
    final tree = SkillAction(
      id: ActionId.test(Skill.woodcutting, 'Test Tree'),
      skill: Skill.woodcutting,
      name: 'Test Tree',
      unlockLevel: 1,
      duration: const Duration(seconds: 3),
      xp: 10,
    );

    Store<GlobalState> logging(GlobalState state) => Store<GlobalState>(
      initialState: state,
      wrapReduce: LogActivityChanges(clock: () => wallClock),
    );

    test('logs the player starting and stopping an action', () {
      final registries = Registries.test(actions: [tree]);
      final store = logging(GlobalState.test(registries))
        ..dispatch(ToggleActionAction(action: tree, random: Random(0)));
      expect(
        store.state.activityLog.entries.single.message,
        'Started Woodcutting – Test Tree',
      );
      expect(store.state.activityLog.entries.single.time, wallClock);

      store.dispatch(ToggleActionAction(action: tree, random: Random(0)));
      expect(
        store.state.activityLog.entries.last.message,
        'Stopped Woodcutting – Test Tree',
      );
    });

    test('leaves ticks to the tick loop', () {
      final registries = Registries.test(actions: [tree]);
      final state = GlobalState.test(
        registries,
        updatedAt: t0,
      ).startAction(tree, random: Random(0));
      final (timeAway, computed) = consumeManyTicks(
        state.copyWith(),
        50,
        random: Random(0),
      );
      final store = logging(state)
        ..dispatch(
          ResumeFromPauseAction.precomputed(
            computedState: computed.clearAction(),
            computedTimeAway: timeAway,
          ),
        );
      expect(store.state.activityLog.isEmpty, isTrue);
    });
  });

  group('AnnounceRelics', () {
    const relicA = MelvorId('melvorAoD:Relic_A');
    const relicB = MelvorId('melvorAoD:Relic_B');

    ({Store<GlobalState> store, List<Set<MelvorId>> announced}) storeFor(
      GlobalState state,
    ) {
      final announced = <Set<MelvorId>>[];
      final store = Store<GlobalState>(
        initialState: state,
        wrapReduce: AnnounceRelics(onFound: announced.add),
      );
      return (store: store, announced: announced);
    }

    test('announces a relic found outside the tick loop', () {
      // Farming, Township and task rewards add XP straight to the state.
      final (:store, :announced) = storeFor(
        GlobalState.test(Registries.test(), foundRelics: {relicA}),
      );
      store.dispatch(
        _SetState((s) => s.copyWith(foundRelics: {relicA, relicB})),
      );
      expect(announced, [
        {relicB},
      ]);
    });

    test('says nothing when no relic was found', () {
      final (:store, :announced) = storeFor(
        GlobalState.test(Registries.test(), foundRelics: {relicA}),
      );
      store.dispatch(DismissWelcomeBackDialogAction());
      expect(announced, isEmpty);
    });

    test('leaves finds the welcome-back dialog lists to it', () {
      final registries = Registries.test();
      final (:store, :announced) = storeFor(GlobalState.test(registries));
      store.dispatch(
        _SetState(
          (s) => s.copyWith(
            foundRelics: {relicA, relicB},
            timeAway: TimeAway.test(
              registries,
              changes: const Changes.empty().recordingRelicsFound({relicA}),
            ),
          ),
        ),
      );
      expect(announced, [
        {relicB},
      ]);
    });
  });

  group('AnnouncePets', () {
    const petA = MelvorId('melvorD:Beavis');
    const petB = MelvorId('melvorD:Ty');

    ({Store<GlobalState> store, List<MelvorId> announced}) storeFor(
      GlobalState state,
    ) {
      final announced = <MelvorId>[];
      final store = Store<GlobalState>(
        initialState: state,
        wrapReduce: AnnouncePets(onFound: announced.add),
      );
      return (store: store, announced: announced);
    }

    test('announces a pet found outside the tick loop', () {
      final (:store, :announced) = storeFor(
        GlobalState.test(Registries.test()),
      );
      store.dispatch(_SetState((s) => s.copyWith(unlockedPets: {petA})));
      expect(announced, [petA]);
    });

    test('holds pets found while away until the welcome back closes', () {
      final registries = Registries.test();
      final (:store, :announced) = storeFor(GlobalState.test(registries));
      store.dispatch(
        _SetState(
          (s) => s.copyWith(
            unlockedPets: {petA, petB},
            timeAway: TimeAway.test(
              registries,
              changes: const Changes.empty().recordingPetUnlocked(petA),
            ),
          ),
        ),
      );
      expect(announced, [petB]);

      store.dispatch(DismissWelcomeBackDialogAction());
      expect(announced, [petB, petA]);

      // Each pet is announced once.
      store.dispatch(DismissWelcomeBackDialogAction());
      expect(announced, [petB, petA]);
    });
  });
}

/// Replaces the state through [change], as any non-tick action does.
class _SetState extends ReduxAction<GlobalState> {
  _SetState(this.change);
  final GlobalState Function(GlobalState) change;

  @override
  GlobalState reduce() => change(state);
}
