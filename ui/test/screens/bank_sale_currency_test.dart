import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:ui/src/screens/bank.dart';
import 'package:ui/src/widgets/currency_display.dart';

import '../helpers/ui_harness.dart';

/// Items sell for their own currency (bank2.js `getItemSalePrice`): most of
/// Into the Abyss's items sell for Abyssal Pieces.
void main() {
  Future<Registries> abyss(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.intoTheAbyss},
    ),
  ))!;

  Finder currency(Currency currency, int amount) => find.byWidgetPredicate(
    (w) => w is CurrencyDisplay && w.currency == currency && w.amount == amount,
  );

  testScreen('an abyssal item is valued and priced in AP', (t) async {
    final registries = await abyss(t);
    final fish = registries.items.byId(
      const MelvorId('melvorItA:Raw_Crimson_Biter'),
    );
    final logs = registries.items.byName('Normal Logs');
    final state = GlobalState.test(
      registries,
      inventory: Inventory.fromItems(registries.items, [
        ItemStack(fish, count: 5),
        ItemStack(logs, count: 3),
      ]),
    );
    await t.pumpRoute('/bank', state);

    // The bank's value keeps each currency apart.
    expect(currency(Currency.gp, 3), findsWidgets);
    expect(currency(Currency.abyssalPieces, 100), findsWidgets);

    await t.tap(
      find.byWidgetPredicate((w) => w is StackCell && w.stack.item == fish),
    );
    expect(find.text('Sale Value:'), findsOneWidget);
    expect(currency(Currency.abyssalPieces, 20), findsOneWidget);
  }, size: UiTester.wide);
}
