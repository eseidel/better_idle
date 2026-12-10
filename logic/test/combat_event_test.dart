// Impending Darkness, Melvor's combat event (CombatManager.startEvent,
// increaseEventProgress, selectEventArea, onEnemyDeath, stopEvent,
// computePassivesForEnemy in combatManager.js).
import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

const _eventId = MelvorId('melvorF:ImpendingDarkness');
const _dungeonId = MelvorId('melvorF:Impending_Darkness');
const _wastelandId = MelvorId('melvorF:UnhallowedWasteland');
const _peaksId = MelvorId('melvorF:Perilous_Peaks');
const _bane = MelvorId('melvorF:Bane');
const _finalBane = MelvorId('melvorF:BaneInstrumentOfFear');
const _chicken = MelvorId('melvorD:Chicken');
const _afflictionId = MelvorId('melvorF:ControlledAffliction');
const _mistBossId = MelvorId('melvorF:MistBoss');
const _passive1 = MelvorId('melvorF:EventPassive1');

// Level 99 so chickens die fast and never threaten the player.
const _highSkill = SkillState(xp: 13034431, masteryPoolXp: 0);
const Map<Skill, SkillState> _combatSkills = {
  Skill.hitpoints: _highSkill,
  Skill.attack: _highSkill,
  Skill.strength: _highSkill,
  Skill.defence: _highSkill,
  Skill.slayer: _highSkill,
};

/// [state] partway through a fight in event area [areaId] against
/// [monsterIds], at [index].
GlobalState inEventFight(
  GlobalState state,
  MelvorId areaId,
  List<MelvorId> monsterIds, {
  int index = 0,
}) => state.copyWith(
  activeActivity: CombatActivity(
    context: SequenceCombatContext(
      sequenceType: SequenceType.event,
      sequenceId: areaId,
      currentMonsterIndex: index,
      monsterIds: monsterIds,
    ),
    progress: const CombatProgressState(
      monsterHp: 0,
      playerAttackTicksRemaining: 10,
      monsterAttackTicksRemaining: 10,
    ),
    progressTicks: 0,
    totalTicks: 10,
  ),
);

void main() {
  setUpAll(loadTestRegistries);

  late CombatEvent event;
  late Dungeon eventDungeon;
  late SlayerArea wasteland;

  setUp(() {
    event = testRegistries.combat.eventById(_eventId);
    eventDungeon = testRegistries.combat.dungeons.byId(_dungeonId);
    wasteland = testRegistries.slayer.areas.byId(_wastelandId)!;
  });

  /// An event at [stage] with [passiveIds] picked and [areas] left.
  CombatEventState eventAt({
    int stage = 0,
    List<MelvorId> passiveIds = const [_passive1],
    Map<MelvorId, int>? areas,
  }) => CombatEventState(
    eventId: _eventId,
    stage: stage,
    passiveIds: passiveIds,
    areaLengths: areas ?? {_wastelandId: 5},
  );

  GlobalState stateWith(CombatEventState eventState, {GameMode? gameMode}) =>
      GlobalState.test(
        testRegistries,
        skillStates: _combatSkills,
        combatEvent: eventState,
        gameMode: gameMode,
      ).meetingEntryRequirementsOf(wasteland);

  /// [state] fighting the wasteland event area, its monsters swapped for
  /// [monsterCount] chickens so the fight can be won.
  GlobalState fightingChickens(GlobalState state, int monsterCount) {
    final started = state.startCombatEventArea(wasteland, random: Random(0));
    final activity = started.activeActivity! as CombatActivity;
    final context = activity.context as SequenceCombatContext;
    return started.copyWith(
      activeActivity: activity.copyWith(
        context: context.copyWith(
          monsterIds: List.filled(monsterCount, _chicken),
        ),
      ),
    );
  }

  group('data', () {
    test('parses Impending Darkness', () {
      expect(event.itemRewardIds, hasLength(5));
      expect(event.stageCount, 5);
      expect(
        event.itemRewardIds.last,
        const MelvorId('melvorF:Impending_Darkness'),
      );
      expect(event.petId, const MelvorId('melvorF:Bone'));
      expect(event.slayerAreaIds, hasLength(4));
      expect(event.slayerAreaIds, contains(_wastelandId));
      expect(event.passiveSelectionIds, hasLength(12));
      expect(event.enemyPassiveIds, [_afflictionId]);
      expect(event.bossPassiveIds, [_mistBossId]);
      expect(event.firstBossMonsterId, _bane);
      expect(event.finalBossMonsterId, _finalBane);
      expect(event.bossForStage(0), _bane);
      expect(event.bossForStage(4), _finalBane);
    });

    test('the Impending Darkness dungeon starts the event', () {
      expect(eventDungeon.eventId, _eventId);
      expect(testRegistries.combat.dungeonForEvent(event), eventDungeon);
      final chickenCoop = testRegistries.combat.dungeons.byId(
        const MelvorId('melvorD:Chicken_Coop'),
      );
      expect(chickenCoop.eventId, isNull);
    });
  });

  group('starting', () {
    test('selecting the dungeon starts the event, not a fight', () {
      final state = GlobalState.test(
        testRegistries,
      ).meetingEntryRequirementsOf(eventDungeon);
      final started = state.startDungeon(eventDungeon, random: Random(3));

      expect(started.activeActivity, isNull);
      final eventState = started.combatEvent!;
      expect(eventState.eventId, _eventId);
      expect(eventState.stage, 0);
      expect(eventState.passiveIds, isEmpty);
      expect(eventState.areaLengths.keys, event.slayerAreaIds);
      for (final length in eventState.areaLengths.values) {
        expect(length, inInclusiveRange(5, 8));
      }
      expect(eventState.offeredPassiveIds, hasLength(3));
      expect(eventState.offeredPassiveIds.toSet(), hasLength(3));
      expect(
        event.passiveSelectionIds,
        containsAll(eventState.offeredPassiveIds),
      );
      expect(eventState.isChoosingPassive, isTrue);
    });

    test('the dungeon entry requirements gate the event', () {
      expect(
        () => GlobalState.test(
          testRegistries,
        ).startDungeon(eventDungeon, random: Random(0)),
        throwsStateError,
      );
    });

    test('area lengths span 5 to 8', () {
      final lengths = <int>{};
      for (var seed = 0; seed < 50; seed++) {
        lengths.addAll(
          CombatEventState.start(event, Random(seed)).areaLengths.values,
        );
      }
      expect(lengths, {5, 6, 7, 8});
    });
  });

  group('passive choice', () {
    test('picking a passive keeps it and clears the offer', () {
      var state = GlobalState.test(
        testRegistries,
      ).startCombatEvent(event, random: Random(1));
      final offered = state.combatEvent!.offeredPassiveIds;
      state = state.chooseCombatEventPassive(offered[1]);
      expect(state.combatEvent!.passiveIds, [offered[1]]);
      expect(state.combatEvent!.isChoosingPassive, isFalse);
    });

    test('a passive not on offer is refused', () {
      final state = GlobalState.test(
        testRegistries,
      ).startCombatEvent(event, random: Random(1));
      final notOffered = event.passiveSelectionIds.firstWhere(
        (id) => !state.combatEvent!.offeredPassiveIds.contains(id),
      );
      expect(
        () => state.chooseCombatEventPassive(notOffered),
        throwsArgumentError,
      );
      expect(
        () => GlobalState.test(
          testRegistries,
        ).chooseCombatEventPassive(notOffered),
        throwsStateError,
      );
    });

    test('no area can be fought until a passive is picked', () {
      final state = stateWith(
        eventAt().copyWith(offeredPassiveIds: [_passive1]),
      );
      expect(
        () => state.startCombatEventArea(wasteland, random: Random(0)),
        throwsStateError,
      );
    });

    test('a later stage never offers a passive already picked', () {
      final picked = event.passiveSelectionIds.take(9).toList();
      for (var seed = 0; seed < 20; seed++) {
        final next = eventAt(passiveIds: picked).nextStage(event, Random(seed));
        expect(next.offeredPassiveIds, hasLength(3));
        expect(next.offeredPassiveIds, isNot(anyElement(isIn(picked))));
      }
    });
  });

  group('event areas', () {
    test('an area outside this stage cannot be fought', () {
      final state = stateWith(eventAt(areas: {_peaksId: 5}));
      expect(
        () => state.startCombatEventArea(wasteland, random: Random(0)),
        throwsStateError,
      );
    });

    test('a fight is the area length in monsters from the area', () {
      final state = stateWith(
        eventAt(areas: {_wastelandId: 6, _peaksId: 5}),
      ).startCombatEventArea(wasteland, random: Random(0));
      final context =
          (state.activeActivity! as CombatActivity).context
              as SequenceCombatContext;
      expect(context.sequenceType, SequenceType.event);
      expect(context.sequenceId, _wastelandId);
      expect(context.monsterIds, hasLength(6));
      expect(context.monsterIds, everyElement(isIn(wasteland.monsterIds)));
      expect(state.activeSlayerAreaId, _wastelandId);
    });

    test('the last area ends with Bane', () {
      final state = stateWith(
        eventAt(areas: {_wastelandId: 5}),
      ).startCombatEventArea(wasteland, random: Random(0));
      final context =
          (state.activeActivity! as CombatActivity).context
              as SequenceCombatContext;
      expect(context.monsterIds, hasLength(6));
      expect(context.monsterIds.last, _bane);
      expect(
        context.monsterIds.take(5),
        everyElement(isIn(wasteland.monsterIds)),
      );
    });

    test('the last stage ends with Bane, Instrument of Fear', () {
      final state = stateWith(
        eventAt(stage: 4),
      ).startCombatEventArea(wasteland, random: Random(0));
      final context =
          (state.activeActivity! as CombatActivity).context
              as SequenceCombatContext;
      expect(context.monsterIds.last, _finalBane);
    });

    test('clearing an area stops combat and drops nothing', () {
      final state = fightingChickens(
        stateWith(eventAt(areas: {_wastelandId: 2, _peaksId: 5})),
        2,
      );
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 3000, random: Random(42));
      final after = builder.build();

      expect(builder.stopReason, ActionStopReason.combatEventAreaComplete);
      expect(after.activeActivity, isNull);
      expect(after.combatEvent!.areaLengths, {_peaksId: 5});
      expect(after.combatEvent!.stage, 0);
      expect(builder.changes.currenciesGained[Currency.gp], isNull);
      expect(after.loot.stacks, isEmpty);
      expect(after.inventory.items, isEmpty);
      expect(after.statistics.monsterKillCount(_chicken), 2);
    });

    // CombatManager.onEnemyDeath calls loot.lootAll() when an area clears.
    test('clearing an area collects the loot container', () {
      final bones = testRegistries.items.byName('Bones');
      final state = fightingChickens(
        stateWith(
          eventAt(areas: {_wastelandId: 1, _peaksId: 5}),
        ).copyWith(loot: LootState(stacks: [ItemStack(bones, count: 3)])),
        1,
      );
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 3000, random: Random(42));
      final after = builder.build();

      expect(builder.stopReason, ActionStopReason.combatEventAreaComplete);
      expect(after.loot.stacks, isEmpty);
      expect(after.inventory.countOfItem(bones), 3);
    });

    test('clearing the last area grants the stage reward and a new stage', () {
      final state = fightingChickens(stateWith(eventAt()), 1);
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 3000, random: Random(42));
      final after = builder.build();

      expect(after.activeActivity, isNull);
      final reward = testRegistries.items.byId(event.itemRewardIds[0]);
      expect(after.inventory.countOfItem(reward), 1);
      final eventState = after.combatEvent!;
      expect(eventState.stage, 1);
      expect(eventState.passiveIds, [_passive1]);
      expect(eventState.areaLengths.keys, event.slayerAreaIds);
      expect(eventState.offeredPassiveIds, hasLength(3));
      expect(eventState.offeredPassiveIds, isNot(contains(_passive1)));
      expect(after.unlockedPets, isEmpty);
    });

    test('clearing the last stage unlocks the pet and completes the '
        'dungeon', () {
      final state = fightingChickens(stateWith(eventAt(stage: 4)), 1);
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 3000, random: Random(42));
      final after = builder.build();

      final reward = testRegistries.items.byId(event.itemRewardIds[4]);
      expect(after.inventory.countOfItem(reward), 1);
      expect(after.combatEvent, isNull);
      expect(after.unlockedPets, contains(event.petId));
      expect(after.dungeonCompletionCount(_dungeonId), 1);
    });
  });

  // BANE_EVENT_START_TEXT: "This event will lock all Combat content until
  // it is either finished, you die, or ended by you".
  group('combat lock', () {
    test('no other fight starts while the event runs', () {
      final state = stateWith(eventAt());
      expect(state.isCombatLockedByEvent, isTrue);
      final chicken = testRegistries.combat.monsterById(_chicken);
      expect(
        () => state.startAction(chicken, random: Random(0)),
        throwsStateError,
      );
      final coop = testRegistries.combat.dungeons.byId(
        const MelvorId('melvorD:Chicken_Coop'),
      );
      expect(
        () => state.startDungeon(coop, random: Random(0)),
        throwsStateError,
      );
      // Re-entering the event dungeon would restart the event.
      expect(
        () => state
            .meetingEntryRequirementsOf(eventDungeon)
            .startDungeon(eventDungeon, random: Random(0)),
        throwsStateError,
      );
      final undead = testRegistries.strongholds.byId(
        const MelvorId('melvorF:StrongholdOfTheUndead'),
      );
      expect(
        () => state
            .meetingEntryRequirementsOf(undead)
            .startStronghold(undead, random: Random(0)),
        throwsStateError,
      );
      expect(
        () => state.startSlayerAreaCombat(
          area: wasteland,
          monster: testRegistries.combat.monsterById(
            wasteland.monsterIds.first,
          ),
          random: Random(0),
        ),
        throwsStateError,
      );
    });

    test('the event areas can still be fought', () {
      final started = stateWith(
        eventAt(),
      ).startCombatEventArea(wasteland, random: Random(0));
      expect(started.activeActivity, isA<CombatActivity>());
    });

    test('stopping the event lifts the lock', () {
      final state = stateWith(eventAt()).stopCombatEvent();
      expect(state.isCombatLockedByEvent, isFalse);
      final chicken = testRegistries.combat.monsterById(_chicken);
      expect(
        state.startAction(chicken, random: Random(0)).activeActivity,
        isA<CombatActivity>(),
      );
    });
  });

  group('stopping', () {
    test('stopping the event ends it and leaves its fight', () {
      final state = stateWith(
        eventAt(),
      ).startCombatEventArea(wasteland, random: Random(0));
      final stopped = state.stopCombatEvent();
      expect(stopped.combatEvent, isNull);
      expect(stopped.activeActivity, isNull);
      expect(stopped.inventory.items, isEmpty);
    });

    test('stopping the event leaves other activities running', () {
      final tree = testRegistries.woodcuttingAction('Normal Tree');
      final state = stateWith(eventAt()).startAction(tree, random: Random(0));
      final stopped = state.stopCombatEvent();
      expect(stopped.combatEvent, isNull);
      expect(stopped.activeActivity, isNotNull);
    });

    test('dying ends the event', () {
      final builder = StateUpdateBuilder(stateWith(eventAt()))
        ..killPlayer(Random(0), killedBy: 'Bane');
      expect(builder.state.combatEvent, isNull);
    });

    test('dying in the event does not end a permadeath save', () {
      final hardcore = testRegistries.gameModes.byId(
        const MelvorId('melvorF:Hardcore'),
      );
      final builder = StateUpdateBuilder(
        stateWith(eventAt(), gameMode: hardcore),
      )..killPlayer(Random(0), killedBy: 'Bane');
      expect(builder.state.combatEvent, isNull);
      expect(builder.state.isGameOver, isFalse);
    });
  });

  group('enemy passives', () {
    /// The passive IDs the event gives the monster at [index] of a
    /// wasteland fight against [monsterIds].
    List<MelvorId> passivesAt(
      CombatEventState eventState,
      List<MelvorId> monsterIds,
      int index,
    ) {
      final fighting = inEventFight(
        stateWith(eventState),
        _wastelandId,
        monsterIds,
        index: index,
      );
      final monster = testRegistries.combat.monsterById(monsterIds[index]);
      return [for (final p in fighting.enemyAreaPassives(monster)) p.id];
    }

    final regular = List.filled(5, _chicken);

    test('regular monsters get the picked passives and the event '
        'passives', () {
      final ids = passivesAt(
        eventAt(areas: {_wastelandId: 5, _peaksId: 5}),
        regular,
        0,
      );
      expect(ids, [_passive1, _afflictionId]);
    });

    test('the last monster of an area Bane does not close gets the boss '
        'passives', () {
      final ids = passivesAt(
        eventAt(areas: {_wastelandId: 5, _peaksId: 5}),
        regular,
        4,
      );
      expect(ids, [_passive1, _afflictionId, _mistBossId]);
    });

    test('in the last area the monster before Bane gets the boss passives, '
        'Bane only the picked ones', () {
      final run = [...regular, _bane];
      expect(passivesAt(eventAt(), run, 4), [
        _passive1,
        _afflictionId,
        _mistBossId,
      ]);
      expect(passivesAt(eventAt(), run, 5), [_passive1]);
    });

    test('EventPassive12 makes slayer area effects 5 stronger', () {
      final peaks = testRegistries.slayer.areas.byId(_peaksId)!;
      num evasion(List<MelvorId> passiveIds) {
        final state = inEventFight(
          GlobalState.test(
            testRegistries,
            combatEvent: eventAt(passiveIds: passiveIds),
          ),
          _peaksId,
          peaks.monsterIds,
        );
        return state
            .createCombatModifierProvider(
              conditionContext: ConditionContext.empty,
            )
            .getModifier('evasion');
      }

      expect(evasion(const [_passive1]), -60);
      expect(evasion(const [CombatEvent.strongerAreaEffectsPassiveId]), -65);
    });

    test('Controlled Affliction grows with the stage', () {
      final stage0 = CombatEvent.controlledAffliction(0);
      final stage4 = CombatEvent.controlledAffliction(4);
      expect(identical(stage0, CombatEvent.controlledAffliction(0)), isTrue);
      expect(stage0.modifiers.modifiers.single.name, 'flatMaxHitpoints');
      expect(stage0.modifiers.modifiers.single.entries.single.value, 50);
      expect(stage4.modifiers.modifiers.single.entries.single.value, 250);
      expect(stage0.applicators.single.chance, 30);
      expect(stage4.applicators.single.chance, 50);
    });
  });

  group('json', () {
    test('the event and its fight survive a save', () {
      final state = stateWith(
        eventAt(
          stage: 2,
          areas: {_wastelandId: 7, _peaksId: 5},
        ).copyWith(offeredPassiveIds: const []),
      ).startCombatEventArea(wasteland, random: Random(0));
      final restored = GlobalState.fromJson(testRegistries, state.toJson());
      expect(restored.combatEvent, state.combatEvent);
      final context =
          (restored.activeActivity! as CombatActivity).context
              as SequenceCombatContext;
      expect(context.sequenceType, SequenceType.event);
      expect(context.sequenceId, _wastelandId);
      expect(
        context.monsterIds,
        ((state.activeActivity! as CombatActivity).context
                as SequenceCombatContext)
            .monsterIds,
      );
    });

    test('a pending passive offer survives a save', () {
      final state = GlobalState.test(
        testRegistries,
      ).startCombatEvent(event, random: Random(5));
      final restored = GlobalState.fromJson(testRegistries, state.toJson());
      expect(restored.combatEvent, state.combatEvent);
      expect(restored.combatEvent!.isChoosingPassive, isTrue);
    });

    test('no event writes no key', () {
      expect(
        GlobalState.test(testRegistries).toJson(),
        isNot(contains('combatEvent')),
      );
    });
  });
}
