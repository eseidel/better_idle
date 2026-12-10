import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

void main() {
  testScreen('remembers the difficulty and starts a raid', (t) async {
    final store = await t.pumpRoute('/golbin_raid', t.state());

    await t.tap(find.text('Hard'));
    expect(store.state.golbinRaid.selectedDifficulty, RaidDifficulty.hard);

    await t.tap(find.text('Start raid'));
    final run = store.state.golbinRaid.run;
    expect(run?.difficulty, RaidDifficulty.hard);
    // Hard opens with a positive modifier pick.
    expect(find.text('Pick a blessing'), findsOneWidget);
  });

  testScreen('a modifier pick is one tap', (t) async {
    final state = GlobalState.test(
      t.registries,
    ).selectRaidDifficulty(RaidDifficulty.medium).startRaid(Random(1));
    final store = await t.pumpRoute('/golbin_raid', state);

    await t.tap(find.textContaining(RegExp('^(You|Golbins): ')).first);
    expect(find.text('Pick a curse'), findsOneWidget);
    await t.tap(find.textContaining(RegExp('^(You|Golbins): ')).first);
    expect(store.state.golbinRaid.run?.phase, isA<RaidSpawning>());
  });

  testScreen('between waves: category, then item, in two taps', (t) async {
    final started = GlobalState.test(
      t.registries,
    ).selectRaidDifficulty(RaidDifficulty.easy).startRaid(Random(2));
    final run = started.golbinRaid.run!.copyWith(
      wave: 1,
      phase: const RaidChoosingCategory(),
    );
    final state = started.copyWith(golbinRaid: started.golbinRaid.withRun(run));
    final store = await t.pumpRoute('/golbin_raid', state);

    expect(find.text('Wave 2'), findsOneWidget);
    await t.tap(find.text('Weapons'));
    final phase = store.state.golbinRaid.run!.phase as RaidChoosingItem;
    expect(phase.offers, hasLength(3));

    await t.tap(find.text(phase.offers.first.item.name));
    final after = store.state.golbinRaid.run!;
    expect(after.player.weapon, phase.offers.first.item);
    expect(after.phase, isA<RaidSpawning>());
  });

  testScreen('fleeing asks first, then pays out', (t) async {
    final state = GlobalState.test(
      t.registries,
    ).selectRaidDifficulty(RaidDifficulty.easy).startRaid(Random(3));
    final store = await t.pumpRoute('/golbin_raid', state);

    await t.tap(find.widgetWithText(OutlinedButton, 'Flee'));
    await t.tap(find.widgetWithText(FilledButton, 'Flee'));
    expect(store.state.golbinRaid.run, isNull);
    expect(store.state.golbinRaid.history, hasLength(1));
    expect(find.text('Start raid'), findsOneWidget);
  });
}
