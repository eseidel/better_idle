import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  final t0 = DateTime.utc(2026, 12, 22, 9);

  List<String> messages(GlobalState state) => [
    for (final entry in state.activityLog.entries)
      switch (entry.reason) {
        null => entry.message,
        final reason => '${entry.message}: ${stopReasonLabel(reason)}',
      },
  ];

  group('ActivityLog', () {
    test('adds entries oldest first and lists them newest first', () {
      final log = const ActivityLog.empty()
          .adding(ActivityLogEntry(time: t0, message: 'a'))
          .adding(ActivityLogEntry(time: t0, message: 'b'));
      expect([for (final e in log.entries) e.message], ['a', 'b']);
      expect([for (final e in log.newestFirst) e.message], ['b', 'a']);
    });

    test('keeps only the last 100 entries', () {
      var log = const ActivityLog.empty();
      for (var i = 0; i < 150; i++) {
        log = log.adding(
          ActivityLogEntry(
            time: t0.add(Duration(seconds: i)),
            message: '$i',
          ),
        );
      }
      expect(log.entries, hasLength(ActivityLog.maxEntries));
      expect(log.entries.first.message, '50');
      expect(log.entries.last.message, '149');
    });

    test('entries compare by time and message', () {
      final a = ActivityLogEntry(time: t0, message: 'a');
      expect(a, ActivityLogEntry(time: t0, message: 'a'));
      expect(a.hashCode, ActivityLogEntry(time: t0, message: 'a').hashCode);
      expect(a, isNot(ActivityLogEntry(time: t0, message: 'b')));
      expect(a.toString(), contains('a'));
    });

    test('round-trips through the save', () {
      final state = GlobalState.test(testRegistries).logActivity(
        'Started Woodcutting – Normal Tree',
        at: t0,
        kind: ActivityLogKind.started,
      );
      final loaded = GlobalState.fromJson(testRegistries, state.toJson());
      expect(loaded.activityLog.entries, state.activityLog.entries);
    });

    test('images, amounts and reasons round-trip through the save', () {
      final state = GlobalState.test(testRegistries).logActivity(
        'Stopped Summoning – Ent',
        at: t0,
        kind: ActivityLogKind.stopped,
        skill: Skill.summoning,
        media: 'ent.png',
        amounts: const [ActivityLogAmount(-5, media: 'coins.png')],
        reason: ActionStopReason.outOfInputs,
      );
      final entry = state.activityLog.entries.single;
      final loaded = GlobalState.fromJson(
        testRegistries,
        state.toJson(),
      ).activityLog.entries.single;
      expect(loaded, entry);
      expect(loaded.hashCode, entry.hashCode);
      expect('$entry', contains('out of inputs'));
      expect(loaded.amounts.single.hashCode, entry.amounts.single.hashCode);
    });

    test('an entry saved before kinds were gets its kind from its words', () {
      ActivityLogKind? kindOf(String message) => ActivityLogEntry.fromJson({
        'time': t0.toIso8601String(),
        'message': message,
      }).kind;
      expect(kindOf('Bought 2 Ruby'), ActivityLogKind.bought);
      expect(kindOf('Potion: Bird Nest Potion I'), ActivityLogKind.potion);
      expect(kindOf('Something else'), isNull);
    });

    test('an empty log is left out of the save', () {
      final json = GlobalState.test(testRegistries).toJson();
      expect(json.containsKey('activityLog'), isFalse);
      final loaded = GlobalState.fromJson(testRegistries, json);
      expect(loaded.activityLog.isEmpty, isTrue);
    });
  });

  group('activityLabel', () {
    test('names the skill and action', () {
      final state = GlobalState.test(testRegistries).startAction(
        testRegistries.woodcuttingAction('Normal Tree'),
        random: Random(0),
      );
      expect(state.activityLabel, 'Woodcutting – Normal Tree');
    });

    test('names the monster or dungeon fought', () {
      final fight = GlobalState.test(
        testRegistries,
      ).startAction(testRegistries.combatAction('Chicken'), random: Random(0));
      expect(fight.activityLabel, 'Combat – Chicken');

      final coop = testRegistries.combat.dungeons.byId(
        const MelvorId('melvorD:Chicken_Coop'),
      );
      final dungeon = GlobalState.test(
        testRegistries,
      ).startDungeon(coop, random: Random(0));
      expect(dungeon.activityLabel, 'Dungeon – Chicken Coop');
    });

    test('names both trees of multi-tree woodcutting', () {
      final state =
          GlobalState.test(
            testRegistries,
            skillStates: {
              Skill.woodcutting: SkillState(
                xp: startXpForLevel(10),
                masteryPoolXp: 0,
              ),
            },
          ).startMultiTreeWoodcutting(
            testRegistries.woodcuttingAction('Normal Tree') as WoodcuttingTree,
            testRegistries.woodcuttingAction('Oak Tree') as WoodcuttingTree,
            random: Random(0),
          );
      expect(
        state.activityLabel,
        allOf(contains('Normal Tree'), contains('Oak Tree')),
      );
    });

    test('names cooking and agility', () {
      final shrimp = testRegistries.cookingAction('Shrimp');
      final cooking = GlobalState.test(
        testRegistries,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(testItems.byName('Raw Shrimp'), count: 10),
        ]),
      ).startAction(shrimp, random: Random(0));
      expect(cooking.activityLabel, 'Cooking – Shrimp');

      final agility = GlobalState.test(
        testRegistries,
        activeActivity: const AgilityActivity(
          obstacleIds: [],
          currentObstacleIndex: 0,
          progressTicks: 0,
          totalTicks: 1,
        ),
      );
      expect(agility.activityLabel, 'Agility course');
    });

    test('names strongholds, event areas and slayer area fights', () {
      const progress = CombatProgressState(
        monsterHp: 0,
        playerAttackTicksRemaining: 1,
        monsterAttackTicksRemaining: 1,
      );
      final chicken = testRegistries.combatAction('Chicken').id.localId;
      String? labelOf(CombatContext context) => GlobalState.test(
        testRegistries,
        activeActivity: CombatActivity(
          context: context,
          progress: progress,
          progressTicks: 0,
          totalTicks: 1,
        ),
      ).activityLabel;

      final stronghold = testRegistries.combat.strongholds.all.first;
      expect(
        labelOf(
          SequenceCombatContext(
            sequenceType: SequenceType.stronghold,
            sequenceId: stronghold.id,
            currentMonsterIndex: 0,
            monsterIds: [chicken],
          ),
        ),
        'Stronghold – ${stronghold.name}',
      );
      final area = testRegistries.slayer.areas.all.first;
      expect(
        labelOf(
          SequenceCombatContext(
            sequenceType: SequenceType.event,
            sequenceId: area.id,
            currentMonsterIndex: 0,
            monsterIds: [chicken],
          ),
        ),
        'Combat event – ${area.name}',
      );
      expect(
        labelOf(
          SlayerAreaCombatContext(slayerAreaId: area.id, monsterId: chicken),
        ),
        'Combat – Chicken',
      );
    });

    test('is null when idle', () {
      expect(GlobalState.test(testRegistries).activityLabel, isNull);
    });
  });

  test('amountsSince lists what was gained, then what was spent', () {
    final ruby = testItems.byName('Ruby');
    final before = GlobalState.test(testRegistries, gp: 100);
    final after = before
        .addCurrency(Currency.gp, -40)
        .copyWith(
          inventory: before.inventory.adding(ItemStack(ruby, count: 3)),
        );
    expect(after.amountsSince(before), [
      ActivityLogAmount(3, media: ruby.media),
      ActivityLogAmount(-40, media: Currency.gp.assetPath),
    ]);
    expect(before.amountsSince(before), isEmpty);
  });

  group('loggingActivityChange', () {
    late GlobalState idle;
    setUp(() => idle = GlobalState.test(testRegistries));

    test('logs starting, switching and stopping', () {
      final tree = idle.startAction(
        testRegistries.woodcuttingAction('Normal Tree'),
        random: Random(0),
      );
      final started = tree.loggingActivityChange(idle, at: t0);
      expect(messages(started), ['Started Woodcutting – Normal Tree']);
      final entry = started.activityLog.entries.single;
      expect(entry.time, t0);
      expect(entry.kind, ActivityLogKind.started);
      expect(entry.skill, Skill.woodcutting);
      expect(entry.media, contains('normal'));

      final fish = started.startAction(
        testRegistries.fishingAction('Raw Shrimp'),
        random: Random(0),
      );
      final switched = fish.loggingActivityChange(started, at: t0);
      expect(messages(switched).last, 'Started Fishing – Raw Shrimp');

      final stopped = switched.clearAction().loggingActivityChange(
        switched,
        at: t0,
      );
      expect(messages(stopped).last, 'Stopped Fishing – Raw Shrimp');
    });

    test('leaving a fight is fleeing', () {
      final fight = idle.startAction(
        testRegistries.combatAction('Chicken'),
        random: Random(0),
      );
      final fled = fight.clearAction().loggingActivityChange(fight, at: t0);
      expect(messages(fled), ['Fled Combat – Chicken']);
    });

    test('logs nothing when the activity is unchanged', () {
      expect(
        idle.loggingActivityChange(idle, at: t0).activityLog.isEmpty,
        true,
      );
    });
  });

  group('stop reasons', () {
    test('running out of inputs logs why and when', () {
      final airRune = testRegistries.runecraftingAction('Air Rune');
      final state = GlobalState.test(
        testRegistries,
        updatedAt: t0,
        inventory: Inventory.fromItems(testItems, [
          ItemStack(testItems.byName('Rune Essence'), count: 2),
        ]),
      ).startAction(airRune, random: Random(0));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 10000, random: Random(0));
      final after = builder.build();

      expect(builder.stopReason, ActionStopReason.outOfInputs);
      expect(messages(after), [
        'Stopped Runecrafting – Air Rune: out of inputs',
      ]);
      // Logged at the time it stopped, not when the run began or ended.
      final time = after.activityLog.entries.single.time;
      expect(time.isAfter(t0), isTrue);
      expect(time.isBefore(after.updatedAt), isTrue);
    });

    test('a full bank logs why', () {
      final fillers = [
        for (var i = 0; i < 20; i++)
          ItemStack(Item.test('Filler $i', gp: 1), count: 1),
      ];
      final state = GlobalState.empty(testRegistries)
          .copyWith(
            inventory: Inventory.fromItems(testRegistries.items, fillers),
          )
          .startAction(
            testRegistries.woodcuttingAction('Normal Tree'),
            random: Random(0),
          );
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 90, random: Random(0));
      expect(messages(builder.build()), [
        'Stopped Woodcutting – Normal Tree: bank full',
      ]);
    });

    test('dying logs why', () {
      final fight = GlobalState.test(
        testRegistries,
      ).startAction(testRegistries.combatAction('Chicken'), random: Random(0));
      final builder = StateUpdateBuilder(fight)
        ..stopAction(ActionStopReason.playerDied);
      expect(messages(builder.build()), ['Stopped Combat – Chicken: died']);
    });

    test('every stop reason has a label', () {
      for (final reason in ActionStopReason.values) {
        expect(stopReasonLabel(reason), isNotEmpty);
      }
    });
  });
}
