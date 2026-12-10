import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/file_cache.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scoped_deps/scoped_deps.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/screens/bank.dart';
import 'package:ui/src/services/image_cache_service.dart';
import 'package:ui/src/services/logger.dart';
import 'package:ui/src/services/toast_service.dart';

/// Serves no images, so icons show their fallback without touching the
/// asset cache.
class _NoImages extends ImageCacheService {
  _NoImages() : super(FileCache.offline(cacheDir: Directory('.cache')));

  @override
  File? getCachedFile(String assetPath) => null;

  @override
  Future<File?> ensureAsset(String assetPath) async => null;
}

void main() {
  late Registries registries;
  late Item logs;
  late Item lobster;
  final imageCache = _NoImages();

  setUpAll(() async {
    registries = await loadCachedRegistries(cacheDir: Directory('.cache'));
    logs = registries.items.byName('Normal Logs');
    lobster = registries.items.byName('Lobster');
  });

  GlobalState bankState() => GlobalState.test(
    registries,
    inventory: Inventory.fromItems(registries.items, [
      ItemStack(logs, count: 10),
      ItemStack(lobster, count: 4),
    ]),
  ).addBankTab().moveItemsToBankTab([lobster], 1).selectBankTab(0);

  Future<Store<GlobalState>> pumpBank(
    WidgetTester tester,
    GlobalState state,
  ) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = Store<GlobalState>(initialState: state);
    await tester.pumpWidget(
      StoreProvider<GlobalState>(
        store: store,
        child: ImageCacheServiceProvider(
          service: imageCache,
          child: const MaterialApp(home: BankPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return store;
  }

  final scoped = <ScopedRef<dynamic>>{toastServiceRef, loggerRef};

  testWidgets('shows only the selected tab and remembers a tab switch', (
    tester,
  ) async {
    await runScoped(() async {
      final store = await pumpBank(tester, bankState());
      expect(find.byType(StackCell), findsOneWidget);
      expect(find.byTooltip('Normal Logs'), findsOneWidget);

      await tester.tap(find.text('2 (1)'));
      await tester.pumpAndSettle();
      expect(store.state.bankTabs.selectedTab, 1);
      expect(find.byTooltip('Lobster'), findsOneWidget);
      expect(find.byTooltip('Normal Logs'), findsNothing);
    }, values: scoped);
  });

  testWidgets('reopens on the remembered tab', (tester) async {
    await runScoped(() async {
      await pumpBank(tester, bankState().selectBankTab(1));
      expect(find.byTooltip('Lobster'), findsOneWidget);
    }, values: scoped);
  });

  testWidgets('locked items show a lock and are skipped by sell all', (
    tester,
  ) async {
    await runScoped(() async {
      final state = bankState().setItemsLocked([logs], locked: true);
      final store = await pumpBank(tester, state);
      expect(find.byIcon(Icons.lock), findsOneWidget);

      // Everything in the tab is locked, so there is nothing to sell.
      await tester.tap(find.byTooltip('Tab actions'));
      await tester.pumpAndSettle();
      expect(find.text('Sell all unlocked (0)'), findsOneWidget);
      expect(find.text('Unlock all in tab'), findsOneWidget);

      await tester.tap(find.text('Unlock all in tab'));
      await tester.pumpAndSettle();
      expect(store.state.bankTabs.isLocked(logs.id), isFalse);

      await tester.tap(find.byTooltip('Tab actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sell all unlocked (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm Sell'));
      await tester.pumpAndSettle();
      expect(store.state.inventory.countOfItem(logs), 0);
      expect(store.state.inventory.countOfItem(lobster), 4);
    }, values: scoped);
  });

  testWidgets('long press selects, then items can move to another tab', (
    tester,
  ) async {
    await runScoped(() async {
      final store = await pumpBank(tester, bankState());
      await tester.longPress(find.byTooltip('Normal Logs'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Move to tab'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tab 2'));
      await tester.pumpAndSettle();
      expect(store.state.bankTabs.tabOf(logs.id), 1);
      expect(store.state.stacksInTab(1), hasLength(2));
    }, values: scoped);
  });

  testWidgets('adding a tab selects it', (tester) async {
    await runScoped(() async {
      final store = await pumpBank(tester, bankState());
      store.dispatch(AddBankTabAction());
      await tester.pumpAndSettle();
      expect(store.state.bankTabs.tabCount, 3);
      expect(store.state.bankTabs.selectedTab, 2);
    }, values: scoped);
  });
}
