import 'package:async_redux/async_redux.dart';
import 'package:logic/logic.dart';
import 'package:ui/src/logic/redux_actions.dart';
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
      // Before StampUserActions: both tell the player's changes by their
      // unchanged clock.
      LogActivityChanges(),
      StampUserActions(),
      EarnAchievements(),
      AnnounceLevelCapPicks(),
      AnnounceRelics(),
      AnnouncePets(),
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

/// Announces each Ancient Relic a state change found, whatever found it.
///
/// The tick loop records its finds in its Changes, but XP given outside it
/// (farming harvests and plants, Township waves and task rewards, building
/// repairs) finds level-up and rolled relics with no Changes to carry them
/// (#1091). Diffing the found set covers every path. A relic found by a
/// tick is in that tick's toast too; the toast merges the two into one.
/// Finds the welcome-back dialog is about to list are left to it.
class AnnounceRelics extends WrapReduce<GlobalState> {
  AnnounceRelics({void Function(Set<MelvorId>)? onFound}) : _onFound = onFound;

  final void Function(Set<MelvorId>)? _onFound;

  @override
  GlobalState process({
    required GlobalState oldState,
    required GlobalState newState,
  }) {
    if (identical(oldState.foundRelics, newState.foundRelics)) return newState;
    final found = newState.foundRelics
        .difference(oldState.foundRelics)
        .difference(newState.timeAway?.changes.relicsFound ?? const {});
    if (found.isEmpty) return newState;
    final onFound = _onFound;
    if (onFound != null) {
      onFound(found);
    } else {
      toastService.showToast(const Changes.empty().recordingRelicsFound(found));
    }
    return newState;
  }
}

/// Shows the pet found dialog for each pet a state change unlocked,
/// whatever unlocked it: a skill action, a kill, a raid, a farming harvest,
/// an archaeology find or a shop purchase.
///
/// Pets found while away wait for the welcome-back dialog to close (it holds
/// the screen first), then get their dialogs too.
class AnnouncePets extends WrapReduce<GlobalState> {
  AnnouncePets({void Function(MelvorId)? onFound}) : _onFound = onFound;

  final void Function(MelvorId)? _onFound;

  @override
  GlobalState process({
    required GlobalState oldState,
    required GlobalState newState,
  }) {
    final awayBefore = oldState.timeAway;
    final awayAfter = newState.timeAway;
    final unlocked = !identical(oldState.unlockedPets, newState.unlockedPets);
    final dismissed = awayBefore != null && awayAfter == null;
    if (!unlocked && !dismissed) return newState;
    <MelvorId>{
      if (dismissed) ...awayBefore.changes.petsUnlocked,
      if (unlocked)
        ...newState.unlockedPets
            .difference(oldState.unlockedPets)
            .difference(awayAfter?.changes.petsUnlocked ?? const {}),
    }.forEach(_onFound ?? toastService.showPetUnlocked);
    return newState;
  }
}

/// Logs the player starting, switching or stopping an activity, whichever
/// action did it.
///
/// Only the player's changes are logged here, told apart from ticks the way
/// [StampUserActions] does: they leave [GlobalState.updatedAt] alone. The
/// tick loop logs its own stops, with the reason (`StateUpdateBuilder
/// .stopAction`).
class LogActivityChanges extends WrapReduce<GlobalState> {
  LogActivityChanges({DateTime Function()? clock})
    : _clock = clock ?? DateTime.timestamp;

  final DateTime Function() _clock;

  @override
  GlobalState process({
    required GlobalState oldState,
    required GlobalState newState,
  }) {
    if (newState.updatedAt != oldState.updatedAt) return newState;
    if (identical(newState.activeActivity, oldState.activeActivity)) {
      return newState;
    }
    return newState.loggingActivityChange(oldState, at: _clock());
  }
}

/// Stamps the wall-clock time on states changed by the player.
///
/// [GlobalState.updatedAt] is simulation time: the tick loop advances it by
/// exactly the ticks it ran, and copying a state leaves it alone. A
/// [PlayerAction] runs the ticks up to now before its change, so what is left
/// is less than a tick and is kept for the next one. When nothing was
/// ticking the clock is still where the game last stopped; it is moved to
/// now here, or the next game-loop tick would replay the idle time against
/// the changed state.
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
    final now = _clock();
    final behind = now.difference(newState.updatedAt);
    if (!behind.isNegative && ticksFromDuration(behind) == 0) return newState;
    return newState.copyWith(updatedAt: now);
  }
}
