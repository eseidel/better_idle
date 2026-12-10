import 'package:async_redux/async_redux.dart';
import 'package:logic/logic.dart';

/// Creates the app's store.
Store<GlobalState> createGameStore({
  required GlobalState initialState,
  Persistor<GlobalState>? persistor,
}) {
  return Store<GlobalState>(
    initialState: initialState,
    persistor: persistor,
    wrapReduce: StampUserActions(),
  );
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
