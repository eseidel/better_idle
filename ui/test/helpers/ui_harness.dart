import 'dart:io';
import 'dart:math';

import 'package:async_redux/async_redux.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logic/file_cache.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scoped_deps/scoped_deps.dart';
import 'package:ui/src/logic/game_store.dart';
import 'package:ui/src/services/action_random.dart';
import 'package:ui/src/services/game_persist.dart';
import 'package:ui/src/services/image_cache_service.dart';
import 'package:ui/src/services/logger.dart';
import 'package:ui/src/services/toast_service.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/onboarding.dart';
import 'package:ui/src/widgets/router.dart';
import 'package:ui/src/widgets/toast_overlay.dart';

/// Widget-test harness for the ui package. See "Testing" in CLAUDE.md.
///
/// ```dart
/// void main() {
///   testScreen('tapping Start begins the action', (t) async {
///     await t.pumpRoute('/woodcutting', t.state());
///     await t.tap(find.text('Start').first);
///     expect(t.store.state.activeActivity, isNotNull);
///   });
/// }
/// ```
///
/// Layout overflows are ignored by default (see [_ignoreOverflow]); pass
/// `strictLayout: true` for a test that guards against them, and use a real
/// width (not too narrow) so the placeholder font is not the cause.
///
/// Onboarding tips and the Getting started card are off unless `tips` is
/// true, so they don't cover the screens other tests look at.
///
/// Registries are the base game plus [expansions]. Everything runs
/// offline: registries come from the cache that
/// `dart run ../logic/tool/warm_cache.dart .cache` fills (run from ui/), images
/// never fetch (every CachedImage shows its fallback), and UI preferences are
/// kept in memory.
void testScreen(
  String description,
  Future<void> Function(UiTester t) body, {
  Size size = UiTester.phone,
  bool strictLayout = false,
  Set<Expansion> expansions = const {},
  bool tips = false,
}) {
  testWidgets(description, (tester) async {
    // Real file IO does not complete inside the test's fake-async zone.
    final registries = (await tester.runAsync(() => _registries(expansions)))!;
    final t = UiTester._(tester, registries, size);
    if (!strictLayout) _ignoreOverflow();
    await runScoped(
      () {
        // Onboarding tips cover the screen, so only tests about them see
        // them.
        if (!tips) OnboardingPreferences.setTipsEnabled(enabled: false);
        return body(t);
      },
      values: {
        loggerRef,
        toastServiceRef,
        // Seeded, so taps that roll (a raid offer, a chest) repeat.
        actionRandomRef.overrideWith(() => Random(0)),
        uiPreferencesRef.overrideWith(
          () => UiPreferences(persist: _MemoryPersist()),
        ),
      },
    );
  });
}

/// flutter_test draws text in the Ahem font, whose glyphs are full-width
/// squares, so rows that fit with the real font report a RenderFlex overflow.
/// Drop those reports unless the test asked for `strictLayout`. flutter_test
/// restores the handler itself when the test ends.
void _ignoreOverflow() {
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exception.toString().contains('overflowed')) return;
    previous?.call(details);
  };
}

final _loaded = <String, Registries>{};

/// Loaded once per test file and set of [expansions] (each file runs in its
/// own isolate).
Future<Registries> _registries(Set<Expansion> expansions) async {
  final key = (expansions.map((e) => e.name).toList()..sort()).join(',');
  return _loaded[key] ??= await loadCachedRegistries(
    cacheDir: Directory('.cache'),
    expansions: expansions,
  );
}

/// Drives one screen under test. Created by [testScreen].
class UiTester {
  UiTester._(this.tester, this.registries, this.size);

  /// The default: roomy enough that flutter_test's wide placeholder font
  /// (every glyph is a full-width square) does not overflow rows that are
  /// fine with a real font. Narrow widths still work, but expect overflow
  /// noise from the font rather than from the layout.
  static const phone = Size(800, 1200);

  /// Wide enough for the persistent sidebar.
  static const wide = Size(1200, 900);

  final WidgetTester tester;
  final Registries registries;
  final Size size;

  late Store<GlobalState> _store;

  /// The store behind the pumped screen; assert on `store.state`.
  Store<GlobalState> get store => _store;

  /// Builds a [GlobalState] over the real registries. Takes the common
  /// arguments of [GlobalState.test]; for anything else call that directly
  /// with [registries].
  GlobalState state({
    Inventory? inventory,
    ActiveActivity? activeActivity,
    Map<Skill, SkillState> skillStates = const {},
    Map<Currency, int>? currencies,
    Equipment equipment = const Equipment.empty(),
  }) => GlobalState.test(
    registries,
    inventory: inventory,
    activeActivity: activeActivity,
    skillStates: skillStates,
    currencies: currencies,
    equipment: equipment,
  );

  /// Pumps the whole app (real router, theme and toast overlay) at [location],
  /// e.g. '/bank'. Use this for a screen that is reached by route, or that
  /// navigates.
  Future<Store<GlobalState>> pumpRoute(
    String location,
    GlobalState initial,
  ) async {
    router.go(location);
    return _pump(
      initial,
      MaterialApp.router(
        routerConfig: router,
        themeMode: ThemeMode.dark,
        darkTheme: _darkTheme,
        builder: (context, child) => ToastOverlay(
          service: toastService,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }

  /// Pumps just [child] (a dialog body, a card, a tab) under the app theme.
  /// Screens that navigate need [pumpRoute] instead.
  Future<Store<GlobalState>> pump(Widget child, GlobalState initial) => _pump(
    initial,
    MaterialApp(themeMode: ThemeMode.dark, darkTheme: _darkTheme, home: child),
  );

  Future<Store<GlobalState>> _pump(GlobalState initial, Widget app) async {
    // The app's own store, so achievements, relics and pets announce
    // themselves as they do in the game.
    await pumpApp(app, createGameStore(initialState: initial));
    await settle();
    return _store;
  }

  /// Pumps [app], a whole MaterialApp, over [store] and draws one frame,
  /// without settling. For tests that need the store before the widget tree,
  /// or that watch what happens frame by frame.
  Future<void> pumpApp(Widget app, Store<GlobalState> store) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    _store = store;
    await tester.pumpWidget(
      StoreProvider<GlobalState>(
        store: _store,
        child: ImageCacheServiceProvider(service: _NoImages(), child: app),
      ),
    );
  }

  /// Pumps [game], the app's own widget tree with its store already in it.
  /// Pumping a second one replaces the first with no empty frame between, as
  /// the app does when it swaps saves on the web.
  Future<void> pumpGame(Widget game) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ImageCacheServiceProvider(service: _NoImages(), child: game),
    );
    await settle();
  }

  /// Navigates the pumped app to [location] (as a drawer tap would), keeping
  /// the same store. Pair with a second call back to test that a screen
  /// remembers its selections, filters and sort across navigation.
  Future<void> goTo(String location) async {
    router.go(location);
    await settle();
  }

  /// Lets frames, dialogs and route transitions finish. Unlike
  /// pumpAndSettle this does not wait for endless animations (progress bars
  /// of a running action), which would time out.
  Future<void> settle() async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Scrolls [finder] into view, taps it and lets dispatched actions and
  /// dialogs settle.
  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder.hitTestable());
    await settle();
  }
}

final ThemeData _darkTheme = ThemeData.dark().copyWith(
  dialogTheme: const DialogThemeData(
    constraints: BoxConstraints(maxWidth: 560),
  ),
);

/// Serves no images, so icons show their fallback without touching the
/// network or the asset cache.
class _NoImages extends ImageCacheService {
  _NoImages() : super(FileCache.offline(cacheDir: Directory('.cache')));

  @override
  File? getCachedFile(String assetPath) => null;

  @override
  Future<File?> ensureAsset(String assetPath) async => null;
}

class _MemoryPersist implements GamePersist {
  Object? saved;

  @override
  Future<Object?> loadJson() async => saved;

  @override
  Future<void> saveJson(Object? json) async => saved = json;

  @override
  Future<void> delete() async => saved = null;
}
