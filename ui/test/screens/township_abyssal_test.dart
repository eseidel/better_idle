import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

/// Into the Abyss's Township on the Town tab: soul storage and
/// fortification (township.js `computeSoulStorage`, `currentFortification`).
void main() {
  Future<Registries> abyss(UiTester t) async => (await t.tester.runAsync(
    () => loadCachedRegistries(
      cacheDir: Directory('.cache'),
      expansions: {Expansion.intoTheAbyss},
    ),
  ))!;

  const plains = MelvorId('melvorItA:Abyssal_Plains');

  testScreen('the base game shows no soul storage or fortification', (t) async {
    await t.pumpRoute(
      '/township',
      GlobalState.test(
        t.registries,
        township: TownshipState(
          registry: t.registries.township,
          worshipId: t.registries.township.deities.first.id,
        ),
      ),
    );
    expect(find.textContaining('Storage ('), findsOneWidget);
    expect(find.textContaining('Soul storage'), findsNothing);
    expect(find.textContaining('Fortification'), findsNothing);
  });

  testScreen('an abyssal town shows its soul storage and fortification', (
    t,
  ) async {
    final registries = await abyss(t);
    final state = GlobalState.test(
      registries,
      township: TownshipState(
        registry: registries.township,
        worshipId: registries.township.deities.first.id,
        health: 50,
        resources: {const MelvorId('melvorItA:Obsidian'): 1200},
        biomes: {
          plains: BiomeState(
            buildings: {
              const MelvorId('melvorItA:Abyssal_Gateway'): const BuildingState(
                count: 1,
              ),
              const MelvorId('melvorItA:Wooden_Walls'): const BuildingState(
                count: 20,
              ),
            },
          ),
        },
      ),
    );
    await t.pumpRoute('/township', state);
    expect(find.text('Soul storage (1,200 / 50K)'), findsOneWidget);
    // 20 walls at 0.05% each, halved by 50% health.
    expect(find.text('0.5% (of 1%)'), findsOneWidget);
  });

  testScreen('fighting an abyssal wave is one tap', (t) async {
    final registries = await abyss(t);
    const armour = MelvorId('melvorItA:ArmourWeaponry');
    final state = GlobalState.test(
      registries,
      township: TownshipState(
        registry: registries.township,
        worshipId: registries.township.deities.first.id,
        resources: {armour: 25000},
        biomes: {
          plains: BiomeState(
            buildings: {
              const MelvorId('melvorItA:Abyssal_Gateway'): const BuildingState(
                count: 1,
              ),
            },
          ),
        },
      ),
    );
    await t.pumpRoute('/township', state);
    final fight = find.widgetWithText(ElevatedButton, 'Fight Wave');
    await t.tester.dragUntilVisible(
      fight,
      find.byType(ListView).first,
      const Offset(0, -300),
    );
    expect(find.text('1M AXP'), findsOneWidget);
    await t.tap(fight);
    expect(t.store.state.township.resourceAmount(armour), 15000);
    expect(t.store.state.skillState(Skill.town).abyssalXp, 1000000);

    // After a second wave the 5,000 left can't meet the next.
    await t.tap(fight);
    expect(t.store.state.township.resourceAmount(armour), 5000);
    expect(find.text('Not enough Armour & Weaponry to win'), findsOneWidget);
  });
}
