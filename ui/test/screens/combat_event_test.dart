import 'package:flutter_test/flutter_test.dart';
import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/ui_harness.dart';

const _eventId = MelvorId('melvorF:ImpendingDarkness');
const _dungeonId = MelvorId('melvorF:Impending_Darkness');
const _wastelandId = MelvorId('melvorF:UnhallowedWasteland');
const _peaksId = MelvorId('melvorF:Perilous_Peaks');
const _strongerAreas = MelvorId('melvorF:EventPassive12');
const _passive1 = MelvorId('melvorF:EventPassive1');
const _passive2 = MelvorId('melvorF:EventPassive2');

void main() {
  /// A save with [eventState] running and the wasteland open to fight.
  GlobalState withEvent(UiTester t, CombatEventState eventState) =>
      GlobalState.test(
        t.registries,
        combatEvent: eventState,
      ).meetingEntryRequirementsOf(
        t.registries.slayer.areas.byId(_wastelandId)!,
      );

  Finder inDialog(Finder finder) =>
      find.descendant(of: find.byType(AlertDialog), matching: finder);

  testScreen('entering the event dungeon asks first', (t) async {
    final dungeon = t.registries.dungeons.byId(_dungeonId);
    await t.pumpRoute('/combat', t.state().meetingEntryRequirementsOf(dungeon));
    await t.tap(find.text('Dungeon'));
    const enter = ValueKey('enter-Impending_Darkness');
    await t.tester.scrollUntilVisible(
      find.byKey(enter),
      200,
      scrollable: find.byType(Scrollable).last,
    );

    await t.tap(find.byKey(enter));
    expect(find.text('Start the Event'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    expect(t.store.state.combatEvent, isNull);

    await t.tap(find.byKey(enter));
    await t.tap(find.text('Start'));
    final started = t.store.state.combatEvent!;
    expect(started.eventId, _eventId);
    expect(started.stage, 0);
    expect(started.offeredPassiveIds, hasLength(3));
    // The event starts no fight; its panel shows instead.
    expect(t.store.state.activeActivity, isNull);
    expect(find.text('Select an Enemy Passive'), findsOneWidget);
  });

  // CombatManager.fireEventStageCompletionModal: the stage's reward shows
  // before the next stage's passive is picked.
  testScreen('a cleared stage shows its reward until a passive is picked', (
    t,
  ) async {
    final rewards = t.registries.combat.eventById(_eventId).itemRewardIds;
    final firstReward = t.registries.items.byId(rewards[0]);
    await t.pumpRoute(
      '/combat',
      withEvent(
        t,
        CombatEventState(
          eventId: _eventId,
          stage: 1,
          passiveIds: const [_strongerAreas],
          offeredPassiveIds: const [_passive1, _passive2],
          areaLengths: {_wastelandId: 5},
        ),
      ),
    );

    expect(find.text('Bane has fled!'), findsOneWidget);
    expect(find.text(firstReward.name), findsOneWidget);
    expect(find.text(firstReward.description!), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('event-passive-EventPassive1')));
    expect(find.text('Bane has fled!'), findsNothing);
  });

  testScreen('the first stage has no cleared-stage notice', (t) async {
    await t.pumpRoute(
      '/combat',
      withEvent(
        t,
        CombatEventState(
          eventId: _eventId,
          stage: 0,
          offeredPassiveIds: const [_passive1, _passive2],
          areaLengths: {_wastelandId: 5},
        ),
      ),
    );

    expect(find.text('Select an Enemy Passive'), findsOneWidget);
    expect(find.text('Bane has fled!'), findsNothing);
  });

  // BANE_EVENT_START_TEXT: the event locks all other Combat content.
  testScreen('a running event locks the other combat buttons', (t) async {
    await t.pumpRoute(
      '/combat',
      withEvent(
        t,
        CombatEventState(
          eventId: _eventId,
          stage: 0,
          passiveIds: const [_passive1],
          areaLengths: {_wastelandId: 5},
        ),
      ),
    );

    for (final label in [
      'Combat Area',
      'Dungeon',
      'Stronghold',
      'Slayer Area',
    ]) {
      final button = t.tester.widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text(label),
          matching: find.bySubtype<ButtonStyleButton>(),
        ),
      );
      expect(button.onPressed, isNull, reason: label);
    }
    // The event's own areas stay open.
    expect(find.text('Fight'), findsOneWidget);
  });

  testScreen('the event dungeon says it starts an event, not 0 monsters', (
    t,
  ) async {
    await t.pumpRoute('/combat', t.state());
    await t.tap(find.text('Dungeon'));
    await t.tester.scrollUntilVisible(
      find.byKey(const ValueKey('enter-Impending_Darkness')),
      200,
      scrollable: find.byType(Scrollable).last,
    );

    expect(
      find.textContaining('An event of 5 stages • Completed: 0'),
      findsOneWidget,
    );
    expect(find.textContaining(RegExp('^0 monsters')), findsNothing);
  });

  testScreen('the passive picker must be answered before fighting', (t) async {
    await t.pumpRoute(
      '/combat',
      withEvent(
        t,
        CombatEventState(
          eventId: _eventId,
          stage: 0,
          offeredPassiveIds: const [_strongerAreas, _passive1, _passive2],
          areaLengths: {_wastelandId: 5},
        ),
      ),
    );

    expect(find.text('Select an Enemy Passive'), findsOneWidget);
    expect(find.byKey(const ValueKey('event-passive-EventPassive1')), findsOne);
    expect(find.byKey(const ValueKey('event-passive-EventPassive2')), findsOne);
    expect(find.text('Slayer Area Effects are +5% Stronger'), findsOneWidget);
    expect(find.text('Fight'), findsNothing);

    await t.tap(find.byKey(const ValueKey('event-passive-EventPassive12')));

    final picked = t.store.state.combatEvent!;
    expect(picked.passiveIds, [_strongerAreas]);
    expect(picked.isChoosingPassive, isFalse);
    expect(find.text('Select an Enemy Passive'), findsNothing);
    expect(find.text('Event Enemy Passives'), findsOneWidget);
    expect(find.text('Slayer Area Effects are +5% Stronger'), findsOneWidget);
    expect(find.text('Fight'), findsOneWidget);
  });

  testScreen('the panel lists the stage and its areas, and Fight enters one', (
    t,
  ) async {
    await t.pumpRoute(
      '/combat',
      withEvent(
        t,
        CombatEventState(
          eventId: _eventId,
          stage: 2,
          passiveIds: const [_passive1],
          areaLengths: {_wastelandId: 5, _peaksId: 7},
        ),
      ),
    );

    final reward = t.registries.items.byId(
      t.registries.combat.eventById(_eventId).itemRewardIds[2],
    );
    expect(find.text('Stage 3 of 5'), findsOneWidget);
    expect(find.text(reward.name), findsOneWidget);
    expect(find.text('5 monsters'), findsOneWidget);
    expect(find.text('7 monsters'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('event-area-UnhallowedWasteland')));

    final fight =
        (t.store.state.activeActivity! as CombatActivity).context
            as SequenceCombatContext;
    expect(fight.sequenceType, SequenceType.event);
    expect(fight.sequenceId, _wastelandId);
    expect(fight.monsterIds, hasLength(5));
  });

  testScreen('the last area names the boss that closes it', (t) async {
    await t.pumpRoute(
      '/combat',
      withEvent(
        t,
        CombatEventState(
          eventId: _eventId,
          stage: 0,
          passiveIds: const [_passive1],
          areaLengths: {_wastelandId: 6},
        ),
      ),
    );
    expect(find.text('6 monsters, then Bane'), findsOneWidget);
  });

  testScreen('Stop Event asks before ending the event', (t) async {
    await t.pumpRoute(
      '/combat',
      withEvent(
        t,
        CombatEventState(
          eventId: _eventId,
          stage: 1,
          passiveIds: const [_passive1],
          areaLengths: {_wastelandId: 5},
        ),
      ),
    );

    await t.tap(find.widgetWithText(OutlinedButton, 'Stop Event'));
    expect(inDialog(find.textContaining('lose all')), findsOneWidget);
    await t.tap(find.text('Cancel'));
    expect(t.store.state.combatEvent, isNotNull);

    await t.tap(find.widgetWithText(OutlinedButton, 'Stop Event'));
    await t.tap(inDialog(find.widgetWithText(ElevatedButton, 'Stop Event')));
    expect(t.store.state.combatEvent, isNull);
    expect(find.text('Event Areas'), findsNothing);
  });
}
