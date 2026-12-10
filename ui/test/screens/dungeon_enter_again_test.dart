import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';

import '../helpers/ui_harness.dart';

void main() {
  // Before: Dungeon, the dungeon, Start (and its tab for other realms):
  // 3 to 4 taps. After: 1.
  testScreen('the last dungeon is one tap from the combat page', (t) async {
    final coop = t.registries.dungeons.byId(
      const MelvorId('melvorD:Chicken_Coop'),
    );
    final left = t.state().startDungeon(coop, random: Random(0)).clearAction();
    await t.pumpRoute('/combat', left);

    await t.tap(find.text('Enter Chicken Coop again'));
    final context = (t.store.state.activeActivity! as CombatActivity).context;
    expect(context, isA<SequenceCombatContext>());
    expect((context as SequenceCombatContext).sequenceId, coop.id);
    // Running now, so the button gives way to the fight.
    expect(find.text('Enter Chicken Coop again'), findsNothing);
  });

  testScreen('no Enter again after a plain fight', (t) async {
    final chicken = t.registries.combat.monsters.firstWhere(
      (m) => m.name == 'Chicken',
    );
    await t.pumpRoute(
      '/combat',
      t.state().startAction(chicken, random: Random(0)).clearAction(),
    );
    expect(find.textContaining('again'), findsNothing);
  });
}
