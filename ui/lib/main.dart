import 'dart:async';
import 'dart:math' show min;

import 'package:flutter/foundation.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scoped_deps/scoped_deps.dart';
import 'package:ui/src/logic/chunk_sizer.dart';
import 'package:ui/src/logic/game_loop.dart';
import 'package:ui/src/logic/game_store.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/action_random.dart';
import 'package:ui/src/services/cache_factory.dart';
import 'package:ui/src/services/cache_services.dart';
import 'package:ui/src/services/game_persist.dart';
import 'package:ui/src/services/logger.dart';
import 'package:ui/src/services/registries_loader.dart';
import 'package:ui/src/services/save_slot_service.dart';
import 'package:ui/src/services/toast_service.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/game_mode_widgets.dart' show NewGameChoice;
import 'package:ui/src/widgets/router.dart';
import 'package:ui/src/widgets/toast_overlay.dart';
import 'package:ui/src/widgets/welcome_back_dialog.dart';

void main() {
  runScoped(() {
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      logger.err('FlutterError: ${details.exception}\n${details.stack}');
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      logger.err('Unhandled error: $error\n$stack');
      return true;
    };
    runApp(const MyApp());
  }, values: {loggerRef, toastServiceRef, uiPreferencesRef, actionRandomRef});
}

class MyPersistor extends Persistor<GlobalState> {
  MyPersistor(this.registries, {required this.activeSlot});

  final RegistriesLoader registries;
  final int activeSlot;

  GamePersist get _persist => createGamePersist('melvor_slot_$activeSlot');

  /// The game saved in this slot, read with the game data for the
  /// expansions it plays, or null when the slot is empty.
  Future<GlobalState?> loadSaved() async {
    final json = await _persist.loadJson() as Map<String, dynamic>?;
    if (json == null) return null;
    final data = await registries.forExpansions(
      GlobalState.expansionsInSave(json),
    );
    return GlobalState.fromJson(data, json);
  }

  @override
  Future<GlobalState> readState() async {
    try {
      final state = await loadSaved();
      if (state == null) {
        return GlobalState.empty(await registries.base);
      }
      if (!state.validate()) {
        logger.err('Invalid state.');
        return GlobalState.empty(await registries.base);
      }
      return state;
    } on Object catch (e, stackTrace) {
      logger.err('Failed to load state: $e, stackTrace: $stackTrace');
      return GlobalState.empty(await registries.base);
    }
  }

  @override
  Future<void> persistDifference({
    required GlobalState? lastPersistedState,
    required GlobalState newState,
  }) async {
    await _persist.saveJson(newState);

    // Update slot metadata with last played time
    final meta = await SaveSlotService.loadMeta();
    final newSlots = Map<int, SlotInfo>.from(meta.slots);
    newSlots[activeSlot] = SlotInfo.forState(newState);
    await SaveSlotService.saveMeta(meta.copyWith(slots: newSlots));
  }

  @override
  Future<void> deleteState() async {
    await _persist.delete();
  }
}

/// Catches the game up on time spent away, at startup and when the app
/// returns to the foreground, and shows the welcome back dialog.
@visibleForTesting
class AppLifecycleManager extends StatefulWidget {
  const AppLifecycleManager({
    super.key,
    required this.child,
    required this.store,
    required this.gameLoop,
  });
  final Widget child;
  final Store<GlobalState> store;
  final GameLoop gameLoop;
  @override
  State<AppLifecycleManager> createState() => _AppLifecycleManagerState();
}

class _AppLifecycleManagerState extends State<AppLifecycleManager>
    with WidgetsBindingObserver {
  bool _isDialogShowing = false;
  bool _isProcessingResume = false;
  bool _wasTimeAwayNull = true; // Track if timeAway was null in previous state
  late final StreamSubscription<GlobalState> _storeSubscription;

  // Capture the scoped zone so lifecycle callbacks (which the engine
  // dispatches in the root zone) can access scoped refs like logger.
  late final Zone _scopedZone;

  final _welcomeBackState = WelcomeBackState();

  @override
  void initState() {
    super.initState();
    _scopedZone = Zone.current;
    WidgetsBinding.instance.addObserver(this);
    // Check if we should process time away on first launch (app restart)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = widget.store.state;
      _wasTimeAwayNull = state.timeAway == null;
      // If timeAway is null but we should show dialog (app restart),
      // process it first
      if (state.timeAway == null) {
        final now = DateTime.timestamp();
        final timeSinceUpdate = now.difference(state.updatedAt);
        // Only process if there was an active action and > 1s time passed
        final totalTicks = ticksFromDuration(timeSinceUpdate);
        if (state.isActive && totalTicks > _asyncResumeThreshold) {
          // A long absence (on the web, reopening the tab days later) is
          // caught up in chunks like a long background, so the first frames
          // are never blocked on it.
          widget.gameLoop.suspend();
          _processResumeAsync(timeSinceUpdate, totalTicks, now);
        } else if (state.isActive && timeSinceUpdate.inSeconds > 1) {
          widget.store.dispatch(ResumeFromPauseAction());
          // Check for dialog after action completes
          Future.microtask(_checkAndShowDialog);
        }
      } else {
        // timeAway already exists, check if we should show dialog
        _checkAndShowDialog();
      }
    });

    // Listen to store changes, but only show dialog when timeAway transitions
    // from null to non-null
    _storeSubscription = widget.store.onChange.listen((state) {
      if (mounted) {
        final currentTimeAway = state.timeAway;
        final isTimeAwayNull = currentTimeAway == null;

        // Only show dialog if timeAway transitioned from null to non-null.
        // Skip if async resume processing is in progress (it manages its
        // own dialog).
        if (_wasTimeAwayNull && !isTimeAwayNull) {
          _wasTimeAwayNull = false;
          if (!_isProcessingResume &&
              !currentTimeAway.changes.isEmpty &&
              !_isDialogShowing) {
            _checkAndShowDialog();
          }
        } else if (!_wasTimeAwayNull && isTimeAwayNull) {
          // timeAway cleared - reset flags
          _wasTimeAwayNull = true;
          if (_isDialogShowing) {
            _isDialogShowing = false;
          }
        }
        // If timeAway is non-null and was non-null before, it's just being
        // updated (accumulating changes) so don't show dialog again
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _storeSubscription.cancel();
    _welcomeBackState.dispose();
    super.dispose();
  }

  void _checkAndShowDialog() {
    final state = widget.store.state;
    final timeAway = state.timeAway;

    if (timeAway != null && !timeAway.changes.isEmpty) {
      // _showDialogIfNeeded handles both new dialog and in-place update.
      _showDialogIfNeeded(timeAway);
    } else if (timeAway == null && _isDialogShowing) {
      // timeAway cleared - reset flag
      _isDialogShowing = false;
    }
  }

  /// Shows [timeAway] in the welcome-back dialog, with what the game is
  /// doing now.
  void _showResult(TimeAway timeAway) {
    _welcomeBackState
      ..result.value = timeAway
      ..currently.value = widget.store.state.activityLabel;
  }

  void _showDialogIfNeeded(TimeAway timeAway) {
    // If dialog is already showing, update the result in-place.
    if (_isDialogShowing) {
      _showResult(timeAway);
      return;
    }

    final navigatorContext = navigatorKey.currentContext;
    if (navigatorContext == null) {
      // Navigator not ready yet, try again next frame
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isDialogShowing) {
          _showDialogIfNeeded(timeAway);
        }
      });
      return;
    }

    // Check if Navigator already has a route (dialog might already be showing)
    final navigator = Navigator.maybeOf(navigatorContext);
    if (navigator == null) {
      return;
    }
    // If Navigator can pop, there's already a route (possibly our dialog)
    if (navigator.canPop()) {
      _isDialogShowing = true;
      _showResult(timeAway);
      return;
    }

    _showResult(timeAway);
    _isDialogShowing = true;
    _showWelcomeBackDialog(navigatorContext);
  }

  void _showWelcomeBackDialog(BuildContext navigatorContext) {
    showDialog<void>(
      context: navigatorContext,
      barrierDismissible: false,
      builder: (context) => WelcomeBackDialog(state: _welcomeBackState),
    ).then((_) {
      // Dialog dismissed - clear timeAway state and reset tracking
      widget.store.dispatch(DismissWelcomeBackDialogAction());
      _welcomeBackState.reset();
      if (mounted) {
        setState(() {
          _isDialogShowing = false;
        });
      }
    });
  }

  /// Threshold in ticks above which we use async chunked processing
  /// with a progress dialog (~5 minutes of game time).
  static const _asyncResumeThreshold = 3000;

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    // The engine dispatches lifecycle callbacks in the root zone, but we
    // need access to scoped refs (e.g. logger). Run in the captured zone.
    _scopedZone.run(() => _handleLifecycleChange(lifecycle));
  }

  void _handleLifecycleChange(AppLifecycleState lifecycle) {
    logger.info('Lifecycle: $lifecycle');
    switch (lifecycle) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        // Suspend game loop - must handle hidden for iOS which sends
        // inactive → hidden → paused when backgrounding.
        // suspend() prevents auto-restart from state change listeners.
        _isProcessingResume = false; // Cancel any in-progress async resume
        widget.gameLoop.suspend();
        widget.store.dispatch(
          ProcessLifecycleChangeAction(LifecycleChange.pause),
        );
      case AppLifecycleState.resumed:
        final now = DateTime.timestamp();
        final duration = now.difference(widget.store.state.updatedAt);
        final totalTicks = ticksFromDuration(duration);
        logger.info('Resuming: time since update=$duration, ticks=$totalTicks');

        if (totalTicks > _asyncResumeThreshold) {
          _processResumeAsync(duration, totalTicks, now);
        } else {
          // Short absence - process synchronously
          widget.store.dispatch(ResumeFromPauseAction());
          widget.gameLoop.resume();
          Future.microtask(_checkAndShowDialog);
          widget.store.dispatch(
            ProcessLifecycleChangeAction(LifecycleChange.resume),
          );
        }
      case AppLifecycleState.inactive:
        // Just resume, don't process time away (app might be transitioning)
        widget.store.dispatch(
          ProcessLifecycleChangeAction(LifecycleChange.resume),
        );
    }
  }

  Future<void> _processResumeAsync(
    Duration duration,
    Tick totalTicks,
    DateTime now,
  ) async {
    // The game loop must stay suspended for the entire async processing.
    // It was suspended when the app went to background, and we must not
    // resume it until we've applied the computed state — otherwise the
    // loop could process ticks that get overwritten.
    assert(
      widget.gameLoop.isSuspended,
      'Game loop must be suspended during async resume',
    );
    _isProcessingResume = true;

    // Transition shared notifiers to loading state.
    _welcomeBackState.reset();
    _welcomeBackState.awayDuration.value = duration;

    // Show dialog if not already showing (if already showing, it transitions
    // in-place via the notifiers above).
    logger.info(
      'Async resume: ticks=$totalTicks, dialogShowing=$_isDialogShowing',
    );
    if (!_isDialogShowing) {
      final navigatorContext = navigatorKey.currentContext;
      if (navigatorContext == null) {
        _isProcessingResume = false;
        // Fall back to synchronous processing
        widget.store.dispatch(ResumeFromPauseAction());
        widget.gameLoop.resume();
        widget.store.dispatch(
          ProcessLifecycleChangeAction(LifecycleChange.resume),
        );
        return;
      }

      _isDialogShowing = true;
      _showWelcomeBackDialog(navigatorContext);
    }

    // Process ticks in chunks, yielding between each so frames keep
    // drawing. Chunks are sized by wall time, since a tick costs hundreds of
    // times more on a late-game save on the web than on a new save natively.
    // On the web there are no isolates, so this is what keeps the tab alive.
    // This runs outside the store to avoid blocking the UI — the game loop
    // is suspended so no other ticks can race with this computation.
    try {
      var currentState = widget.store.state;
      var remaining = totalTicks;
      TimeAway? mergedTimeAway;
      final random = actionRandom;
      final sizer = ChunkSizer();
      final stopwatch = Stopwatch();

      while (remaining > 0 && _isProcessingResume) {
        final chunk = min(remaining, sizer.ticks);
        stopwatch
          ..reset()
          ..start();
        final (timeAway, newState) = consumeManyTicks(
          currentState,
          chunk,
          endTime: now,
          random: random,
        );
        sizer.record(chunk, stopwatch.elapsed);
        currentState = newState;
        mergedTimeAway = timeAway.maybeMergeInto(mergedTimeAway);
        remaining -= chunk;
        _welcomeBackState.progress.value = 1 - (remaining / totalTicks);
        if (remaining > 0) {
          await Future<void>.delayed(Duration.zero);
        }
      }

      final wasCancelled = !_isProcessingResume;
      final processed = totalTicks - remaining;
      final hasChanges =
          mergedTimeAway != null && !mergedTimeAway.changes.isEmpty;
      logger.info(
        'Async resume ${wasCancelled ? "cancelled" : "done"}: '
        'hasChanges=$hasChanges, processed=$processed, remaining=$remaining',
      );

      // consumeManyTicks advanced updatedAt by the ticks it processed, so a
      // cancelled resume leaves the rest for the next one.
      widget.store.dispatch(
        ResumeFromPauseAction.precomputed(
          computedState: currentState,
          computedTimeAway: mergedTimeAway,
        ),
      );

      if (wasCancelled) {
        // Cancelled — state is committed with partial updatedAt, so
        // the next resume processes the remaining + any new ticks.
        return;
      }

      final storeTimeAway = widget.store.state.timeAway;
      logger.info(
        'Async resume dispatched: '
        'storeTimeAway=${storeTimeAway != null ? "present" : "null"}',
      );
      _welcomeBackState.result.value = storeTimeAway;
      // If no changes occurred, dismiss the dialog since there's nothing
      // to show. The pop triggers the .then() callback which resets
      // _isDialogShowing and dispatches DismissWelcomeBackDialogAction.
      if (storeTimeAway == null && _isDialogShowing) {
        navigatorKey.currentState?.pop();
      }
    } on Object catch (e, stackTrace) {
      logger.err('Async resume failed: $e\n$stackTrace');
      // Fall back to synchronous processing so the dialog can show results.
      widget.store.dispatch(ResumeFromPauseAction());
      _welcomeBackState.result.value = widget.store.state.timeAway;
    } finally {
      _isProcessingResume = false;
    }

    // Now safe to resume the game loop and persistor.
    widget.gameLoop.resume();
    widget.store.dispatch(ProcessLifecycleChangeAction(LifecycleChange.resume));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

enum LifecycleChange { resume, pause }

class ProcessLifecycleChangeAction extends ReduxAction<GlobalState> {
  ProcessLifecycleChangeAction(this.lifecycle);
  final LifecycleChange lifecycle;

  @override
  Future<GlobalState?> reduce() async {
    switch (lifecycle) {
      case LifecycleChange.resume:
        store.resumePersistor();
      case LifecycleChange.pause:
        store.persistAndPausePersistor();
    }
    return null;
  }
}

/// The main application widget.
class MyApp extends StatefulWidget {
  /// Constructs a [MyApp]
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  bool _isDataLoaded = false;
  late final CacheServices _cacheServices;
  late final RegistriesLoader _registries;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    _cacheServices = await createCacheServices();
    _registries = RegistriesLoader(
      (expansions) =>
          loadRegistriesFromCache(_cacheServices.cache, expansions: expansions),
    );
    await _registries.base;
    await uiPreferences.load();

    setState(() {
      _isDataLoaded = true;
    });
  }

  @override
  void dispose() {
    _cacheServices.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isDataLoaded) {
      return MaterialApp(
        themeMode: ThemeMode.dark,
        darkTheme: ThemeData.dark().copyWith(
          dialogTheme: const DialogThemeData(
            constraints: BoxConstraints(maxWidth: 560),
          ),
        ),
        home: const Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }
    return _cacheServices.wrapChild(_GameApp(registries: _registries));
  }
}

class _GameApp extends StatefulWidget {
  const _GameApp({required this.registries});

  final RegistriesLoader registries;

  @override
  State<_GameApp> createState() => _GameAppState();
}

class _GameAppState extends State<_GameApp> {
  MyPersistor? _persistor;
  bool _isInitialized = false;
  Store<GlobalState>? _store;
  GameLoop? _gameLoop;
  int _activeSlot = 0;

  @override
  void initState() {
    super.initState();
    _initializeWithSlot();
  }

  Future<void> _initializeWithSlot() async {
    // Run migration first (only does work on first launch after update)
    await SaveSlotService.migrateIfNeeded();

    // Load meta to get active slot
    final meta = await SaveSlotService.loadMeta();
    _activeSlot = meta.activeSlot;

    _persistor = MyPersistor(widget.registries, activeSlot: _activeSlot);
    final initialState = await _persistor!.readState();

    setState(() {
      _store = createGameStore(
        initialState: initialState,
        persistor: _persistor,
      );
      _gameLoop = GameLoop(_store!);
      _isInitialized = true;
    });
  }

  /// Switch to a different save slot. This rebuilds the entire game state.
  Future<void> switchSlot(int newSlot) async {
    if (newSlot == _activeSlot) return;

    // Persist current state before switching
    _store?.persistAndPausePersistor();

    // Dispose current game loop
    _gameLoop?.dispose();

    setState(() {
      _isInitialized = false;
    });

    // Update meta with new active slot
    final meta = await SaveSlotService.loadMeta();
    await SaveSlotService.saveMeta(meta.copyWith(activeSlot: newSlot));

    _activeSlot = newSlot;
    _persistor = MyPersistor(widget.registries, activeSlot: newSlot);
    final newState = await _persistor!.readState();

    setState(() {
      _store = createGameStore(initialState: newState, persistor: _persistor);
      _gameLoop = GameLoop(_store!);
      _isInitialized = true;
    });
  }

  /// Erases [slot], makes it active, and starts a new game there with
  /// [choice]'s mode and expansions. The expansions are remembered for the
  /// next new game.
  Future<void> startNewGame(int slot, NewGameChoice choice) async {
    _store?.persistAndPausePersistor();
    _gameLoop?.dispose();
    setState(() {
      _isInitialized = false;
    });

    await SaveSlotService.deleteSlot(slot);
    final meta = await SaveSlotService.loadMeta();
    await SaveSlotService.saveMeta(
      meta.copyWith(activeSlot: slot, newGameExpansions: choice.expansions),
    );

    _activeSlot = slot;
    _persistor = MyPersistor(widget.registries, activeSlot: slot);
    final newState = GlobalState.empty(
      await widget.registries.forExpansions(choice.expansions),
      gameMode: choice.mode,
    );
    // Write it now so the slot shows as used with its mode right away.
    await _persistor!.persistDifference(
      lastPersistedState: null,
      newState: newState,
    );

    setState(() {
      _store = createGameStore(initialState: newState, persistor: _persistor);
      _gameLoop = GameLoop(_store!);
      _isInitialized = true;
    });
  }

  /// Delete a save slot and reset it to empty state.
  Future<void> deleteSlot(int slot) async {
    await SaveSlotService.deleteSlot(slot);

    // If deleting the active slot, reset to empty state
    if (slot == _activeSlot) {
      _gameLoop?.dispose();
      setState(() {
        _isInitialized = false;
      });

      final newState = GlobalState.empty(await widget.registries.base);
      _persistor = MyPersistor(widget.registries, activeSlot: _activeSlot);

      setState(() {
        _store = createGameStore(initialState: newState, persistor: _persistor);
        _gameLoop = GameLoop(_store!);
        _isInitialized = true;
      });
    }
  }

  /// Turns [expansion] on for the save in [slot], keeping its progress.
  /// There is no turning it off again.
  Future<void> enableExpansion(int slot, Expansion expansion) async {
    final persistor = MyPersistor(widget.registries, activeSlot: slot);
    final isActive = slot == _activeSlot;
    // The active game is newer in memory than on disk.
    final saved = isActive ? _store?.state : await persistor.loadSaved();
    if (saved == null) return;
    final data = await widget.registries.forExpansions({
      ...saved.registries.expansions,
      expansion,
    });
    final upgraded = saved.withRegistries(data);

    if (isActive) {
      _store?.persistAndPausePersistor();
      _gameLoop?.dispose();
      setState(() {
        _isInitialized = false;
      });
    }
    await persistor.persistDifference(
      lastPersistedState: null,
      newState: upgraded,
    );
    if (!isActive) return;

    _persistor = persistor;
    setState(() {
      _store = createGameStore(initialState: upgraded, persistor: persistor);
      _gameLoop = GameLoop(_store!);
      _isInitialized = true;
    });
  }

  int get activeSlot => _activeSlot;

  @override
  void dispose() {
    _gameLoop?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isInitialized) {
      return const SizedBox.shrink();
    }
    return SaveSlotManager(
      activeSlot: _activeSlot,
      switchSlot: switchSlot,
      deleteSlot: deleteSlot,
      startNewGame: startNewGame,
      enableExpansion: enableExpansion,
      child: GameView(store: _store!, gameLoop: _gameLoop!),
    );
  }
}

/// The whole game's UI over [store].
@visibleForTesting
class GameView extends StatelessWidget {
  const GameView({required this.store, required this.gameLoop, super.key});

  final Store<GlobalState> store;
  final GameLoop gameLoop;

  @override
  Widget build(BuildContext context) {
    return StoreProvider<GlobalState>(
      // StoreProvider listens only to the first store it is given. The key
      // builds a new one when the store is replaced (adding an expansion,
      // switching saves), which on the web can happen within one frame.
      key: ObjectKey(store),
      store: store,
      child: AppLifecycleManager(
        store: store,
        gameLoop: gameLoop,
        child: MaterialApp.router(
          routerConfig: router,
          themeMode: ThemeMode.dark,
          darkTheme: ThemeData.dark().copyWith(
            dialogTheme: const DialogThemeData(
              constraints: BoxConstraints(maxWidth: 560),
            ),
          ),
          builder: (context, child) {
            return ToastOverlay(
              service: toastService,
              child: child ?? const SizedBox.shrink(),
            );
          },
        ),
      ),
    );
  }
}
