import 'package:async_redux/async_redux.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/services/toast_service.dart';

/// Creates the app's store.
///
/// Achievements the loaded save already meets are earned here, silently:
/// nothing is listening for toasts yet, and a save from before achievements
/// existed would otherwise announce dozens at once.
Store<GlobalState> createGameStore({
  required GlobalState initialState,
  Persistor<GlobalState>? persistor,
}) {
  return Store<GlobalState>(
    initialState: checkAchievements(initialState).state,
    persistor: persistor,
    wrapReduce: ProcessEachChange([
      StampUserActions(),
      EarnAchievements(),
      AnnounceLevelCapPicks(),
    ]),
  );
}

/// Runs several [WrapReduce] steps, in order, on every state change.
class ProcessEachChange extends WrapReduce<GlobalState> {
  ProcessEachChange(this.steps);

  final List<WrapReduce<GlobalState>> steps;

  @override
  GlobalState process({
    required GlobalState oldState,
    required GlobalState newState,
  }) {
    var state = newState;
    for (final step in steps) {
      state = step.process(oldState: oldState, newState: state);
    }
    return state;
  }
}

/// Earns the achievements a state change could have earned, and announces
/// each one.
///
/// Runs after every action, ticks included, but only re-checks achievements
/// whose triggers fired (see [achievementTriggersBetween]); a tick that
/// changes nothing relevant costs a few identity comparisons.
class EarnAchievements extends WrapReduce<GlobalState> {
  EarnAchievements({void Function(Achievement)? onEarned})
    : _onEarned = onEarned;

  final void Function(Achievement)? _onEarned;

  @override
  GlobalState process({
    required GlobalState oldState,
    required GlobalState newState,
  }) {
    final (:state, :earned) = checkAchievementsAfter(oldState, newState);
    earned.forEach(_onEarned ?? toastService.showAchievement);
    return state;
  }
}

/// Says so when a state change earns level cap picks (Ancient Relics mode),
/// which wait on the combat and Ancient Relics pages rather than
/// interrupting play with Melvor's modal.
class AnnounceLevelCapPicks extends WrapReduce<GlobalState> {
  AnnounceLevelCapPicks({void Function(String)? onMessage})
    : _onMessage = onMessage;

  final void Function(String)? _onMessage;

  /// What the toast says.
  static const message = 'Level cap increase earned: pick a skill';

  @override
  GlobalState process({
    required GlobalState oldState,
    required GlobalState newState,
  }) {
    final before = oldState.levelCaps.pending;
    final after = newState.levelCaps.pending;
    if (identical(before, after)) return newState;
    final earned = after.entries.any(
      (e) => e.value.left > (before[e.key]?.left ?? 0),
    );
    if (earned) (_onMessage ?? toastService.showMessage)(message);
    return newState;
  }
}

/// Stamps the wall-clock time on states changed by the player.
///
/// [GlobalState.updatedAt] is simulation time: the tick loop advances it by
/// exactly the ticks it ran, and copying a state leaves it alone. An action
/// that changes the state without running ticks (equipping an item, starting
/// an action) leaves it unchanged, so it is stamped here with the current
/// time, as the game has always done; otherwise the next game-loop tick would
/// replay the time before the change against the changed state.
class StampUserActions extends WrapReduce<GlobalState> {
  StampUserActions({DateTime Function()? clock})
    : _clock = clock ?? DateTime.timestamp;

  final DateTime Function() _clock;

  @override
  GlobalState process({
    required GlobalState oldState,
    required GlobalState newState,
  }) {
    if (newState.updatedAt != oldState.updatedAt) return newState;
    return newState.copyWith(updatedAt: _clock());
  }
}
