import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/file_cache.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scoped_deps/scoped_deps.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/screens/township.dart';
import 'package:ui/src/screens/township_trade.dart';
import 'package:ui/src/services/game_persist.dart';
import 'package:ui/src/services/image_cache_service.dart';
import 'package:ui/src/services/logger.dart';
import 'package:ui/src/services/toast_service.dart';
import 'package:ui/src/services/ui_preferences.dart';

/// In-memory [GamePersist] standing in for disk or localStorage.
class _FakePersist implements GamePersist {
  Object? saved;

  @override
  Future<Object?> loadJson() async => saved;

  @override
  Future<void> saveJson(Object? json) async => saved = json;

  @override
  Future<void> delete() async => saved = null;
}

/// Serves no images, so icons show their fallback without touching the
/// asset cache.
class _NoImages extends ImageCacheService {
  _NoImages() : super(FileCache.offline(cacheDir: Directory('.cache')));

  @override
  File? getCachedFile(String assetPath) => null;

  @override
  Future<File?> ensureAsset(String assetPath) async => null;
}

const _tradingPostId = MelvorId('melvorF:Trading_Post');

void main() {
  late Registries registries;
  late TownshipTrade trade;
  final imageCache = _NoImages();

  setUpAll(() async {
    registries = await loadCachedRegistries(cacheDir: Directory('.cache'));
    // Needs Woodcutting 15 and Township 15, granted in [townState].
    trade = registries.township.tradeById(
      const MelvorId('melvorF:Woodcutting_Scroll_Of_XP'),
    )!;
  });

  GlobalState townState({bool tradingPost = true, int resource = 1000}) {
    var township = TownshipState(
      registry: registries.township,
      worshipId: registries.township.deities.first.id,
    ).addResource(trade.resourceId, resource);
    if (tradingPost) {
      township = township.withBiomeState(
        registries.township.biomes.first.id,
        BiomeState(buildings: {_tradingPostId: const BuildingState(count: 1)}),
      );
    }
    return GlobalState.test(
      registries,
      township: township,
      skillStates: const {
        Skill.woodcutting: SkillState(xp: 5000, masteryPoolXp: 0),
        Skill.town: SkillState(xp: 5000, masteryPoolXp: 0),
      },
    );
  }

  Future<Store<GlobalState>> pumpTradeTab(
    WidgetTester tester,
    GlobalState state,
  ) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = Store<GlobalState>(initialState: state);
    await tester.pumpWidget(
      StoreProvider<GlobalState>(
        store: store,
        child: ImageCacheServiceProvider(
          service: imageCache,
          child: const MaterialApp(home: TownshipPage()),
        ),
      ),
    );
    await tester.tap(find.text('Trade'));
    await tester.pumpAndSettle();
    return store;
  }

  testWidgets('explains that a Trading Post is needed', (tester) async {
    await runScoped(() async {
      await pumpTradeTab(tester, townState(tradingPost: false));
      expect(find.textContaining('Build a Trading Post'), findsOneWidget);
    }, values: {uiPreferencesRef, toastServiceRef, loggerRef});
  });

  testWidgets('one tap buys the remembered quantity', (tester) async {
    await runScoped(() async {
      final store = await pumpTradeTab(tester, townState());
      final item = registries.items.byId(trade.itemId);
      final cost = store.state.townshipTradeCost(trade);

      await tester.tap(find.text('Buy 1').first);
      await tester.pumpAndSettle();
      expect(store.state.inventory.countOfItem(item), 1);
      expect(
        store.state.township.resourceAmount(trade.resourceId),
        1000 - cost,
      );

      await tester.tap(find.text('Max'));
      await tester.pumpAndSettle();
      final affordable = store.state.maxTownshipTradeQuantity(trade);
      await tester.tap(find.text('Buy $affordable').first);
      await tester.pumpAndSettle();
      expect(store.state.maxTownshipTradeQuantity(trade), 0);
      expect(store.state.inventory.countOfItem(item), 1 + affordable);
    }, values: {uiPreferencesRef, toastServiceRef, loggerRef});
  });

  testWidgets('remembers the buy quantity after leaving the page', (
    tester,
  ) async {
    final preferences = UiPreferences(persist: _FakePersist());
    await runScoped(
      () async {
        await pumpTradeTab(tester, townState());
        await tester.tap(find.text('10'));
        await tester.pumpAndSettle();

        await tester.pumpWidget(const SizedBox());
        await pumpTradeTab(tester, townState());
        final selected = tester
            .widget<SegmentedButton<TradeQuantity>>(
              find.byType(SegmentedButton<TradeQuantity>),
            )
            .selected;
        expect(selected, {TradeQuantity.ten});
      },
      values: {
        uiPreferencesRef.overrideWith(() => preferences),
        toastServiceRef,
        loggerRef,
      },
    );
  });
}
