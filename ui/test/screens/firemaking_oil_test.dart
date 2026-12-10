import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';

import '../helpers/ui_harness.dart';

/// The Firemaking page's oil card (Into the Abyss, firemakingTicks.js
/// `selectOil`, `oilMyLog`): picking an oil oils the logs in one tap, and
/// the choice is remembered.
void main() {
  Future<Registries> abyss(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.intoTheAbyss},
    ),
  ))!;

  GlobalState abyssalBurner(Registries registries) {
    final oil = registries.items.byName('Abyssal Firemaking Oil');
    return GlobalState.test(
      registries,
      skillStates: {
        Skill.firemaking: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
      },
      dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
      inventory: Inventory.fromItems(registries.items, [
        ItemStack(oil, count: 30),
      ]),
    );
  }

  testScreen('the base game shows no oil', (t) async {
    await t.pumpRoute('/firemaking', t.state());
    expect(find.text('Oil: none chosen'), findsNothing);
  });

  testScreen('picking an oil oils the logs and is remembered', (t) async {
    final registries = await abyss(t);
    final oil = registries.items.byName('Abyssal Firemaking Oil');
    await t.pumpRoute('/firemaking', abyssalBurner(registries));
    await t.tap(find.text('Abyssal Realm'));
    expect(find.text('Oil: none chosen'), findsOneWidget);

    await t.tap(find.text('Choose Oil'));
    await t.tap(find.text('Abyssal Firemaking Oil'));
    final state = t.store.state;
    expect(state.selectedFiremakingOil, oil);
    expect(state.firemakingOil.isOiling, isTrue);
    expect(state.inventory.countOfItem(oil), 20);
    expect(find.text('Oil: Abyssal Firemaking Oil'), findsOneWidget);

    await t.tap(find.text('Stop Oiling'));
    expect(t.store.state.firemakingOil.isOiling, isFalse);

    await t.goTo('/bank');
    await t.goTo('/firemaking');
    expect(find.text('Oil: Abyssal Firemaking Oil'), findsOneWidget);
    await t.tap(find.text('Oil Logs (10)'));
    expect(t.store.state.firemakingOil.isOiling, isTrue);
    expect(t.store.state.inventory.countOfItem(oil), 10);
  });
}
