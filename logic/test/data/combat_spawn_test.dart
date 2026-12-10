import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  late CombatAction cow;

  setUpAll(() async {
    await loadTestRegistries();
    cow = testRegistries.combatAction('Cow');
  });

  group('Combat Spawn Delay', () {
    test('combat starts with spawn timer', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);

      // Start combat
      state = state.startAction(cow, random: random);

      // Verify that the combat state starts in spawning mode
      final combat = state.combatProgress;

      expect(combat, isNotNull);
      expect(combat!.isSpawning, isTrue);
      expect(combat.monsterHp, 0);
      expect(
        combat.spawnTicksRemaining,
        ticksFromDuration(monsterSpawnDuration),
      );
    });

    test('monster spawns after spawn duration', () {
      var state = GlobalState.empty(testRegistries);
      final random = Random(0);

      // Start combat
      state = state.startAction(cow, random: random);

      final builder = StateUpdateBuilder(state);
      // Advance time by the spawn duration (3 seconds = 30 ticks)
      consumeTicks(
        builder,
        ticksFromDuration(monsterSpawnDuration),
        random: random,
      );
      state = builder.build();

      // Verify that the monster has spawned
      final combat = state.combatProgress;

      expect(combat, isNotNull);
      expect(combat!.isSpawning, isFalse);
      expect(combat.monsterHp, cow.maxHp(10));
      expect(combat.spawnTicksRemaining, isNull);
    });

    test('a fight in progress survives a save round trip', () {
      var state = GlobalState.empty(
        testRegistries,
      ).startAction(cow, random: Random(0));
      final builder = StateUpdateBuilder(state);
      consumeTicks(builder, 45, random: Random(0));
      state = builder.build();
      final before = state.combatProgress!;

      final restored = GlobalState.fromJson(testRegistries, state.toJson());
      final after = restored.combatProgress!;

      expect(restored.currentActionId, state.currentActionId);
      expect(after.monsterHp, before.monsterHp);
      expect(
        after.playerAttackTicksRemaining,
        before.playerAttackTicksRemaining,
      );
      expect(
        after.monsterAttackTicksRemaining,
        before.monsterAttackTicksRemaining,
      );
      expect(after.spawnTicksRemaining, before.spawnTicksRemaining);
      // The fight is stored once, on the activity, not on the monster.
      expect(
        (state.toJson()['actionStates'] as Map).values.any(
          (s) => (s as Map).containsKey('combat'),
        ),
        isFalse,
      );
    });
  });
}
