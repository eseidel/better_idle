import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/navigation_drawer.dart';

import '../helpers/ui_harness.dart';

/// The sidebar's Shop tile shows the currencies the shop takes: GP, and
/// Abyssal Pieces once Into the Abyss is loaded.
void main() {
  Finder abyssalPiecesIcon() => find.descendant(
    of: find.byType(NavigationContent),
    matching: find.byWidgetPredicate(
      (w) =>
          w is CachedImage && w.assetPath == Currency.abyssalPieces.assetPath,
    ),
  );

  testScreen('a base game shows only GP', (t) async {
    await t.pumpRoute('/bank', t.state());
    expect(abyssalPiecesIcon(), findsNothing);
  }, size: UiTester.wide);

  testScreen('Into the Abyss adds Abyssal Pieces', (t) async {
    final registries = (await t.tester.runAsync(
      () => loadCachedRegistries(
        cacheDir: Directory('.cache'),
        expansions: {Expansion.intoTheAbyss},
      ),
    ))!;
    await t.pumpRoute(
      '/bank',
      GlobalState.test(
        registries,
        currencies: const {Currency.abyssalPieces: 4321},
      ),
    );
    expect(abyssalPiecesIcon(), findsOneWidget);
    expect(find.text('4,321'), findsOneWidget);
  }, size: UiTester.wide);
}
