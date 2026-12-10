import 'package:logic/logic.dart';
import 'package:test/test.dart';

void main() {
  final testObstacle1 = ActionId.test(Skill.agility, 'Rope_Swing');
  final testObstacle2 = ActionId.test(Skill.agility, 'Balance_Log');
  final testObstacle3 = ActionId.test(Skill.agility, 'Climb_Wall');

  group('AgilitySlotState', () {
    test('empty state has expected defaults', () {
      const state = AgilitySlotState.empty();
      expect(state.obstacleId, isNull);
      expect(state.isEmpty, true);
      expect(state.hasObstacle, false);
    });

    test('state with obstacle has hasObstacle true', () {
      final state = AgilitySlotState(obstacleId: testObstacle1);
      expect(state.isEmpty, false);
      expect(state.hasObstacle, true);
    });

    test('round-trips through JSON and omits an empty slot', () {
      final original = AgilitySlotState(obstacleId: testObstacle1);
      final loaded = AgilitySlotState.fromJson(original.toJson());
      expect(loaded.obstacleId, testObstacle1);
      expect(const AgilitySlotState.empty().toJson(), isEmpty);
      expect(AgilitySlotState.fromJson(const {}).obstacleId, isNull);
    });
  });

  group('AgilityState', () {
    test('empty state has expected defaults', () {
      const state = AgilityState.empty();
      expect(state.slots, isEmpty);
      expect(state.buildCounts, isEmpty);
      expect(state.isEmpty, true);
      expect(state.hasAnyObstacle, false);
      expect(state.builtObstacleCount, 0);
      expect(state.builtObstacles, isEmpty);
      expect(state.buildCount(testObstacle1), 0);
    });

    test('slotState returns empty state for missing slot', () {
      const state = AgilityState.empty();
      expect(state.slotState(5).isEmpty, true);
    });

    test('hasObstacle and obstacleInSlot', () {
      final state = AgilityState(
        slots: {0: AgilitySlotState(obstacleId: testObstacle1)},
      );
      expect(state.hasObstacle(0), true);
      expect(state.hasObstacle(1), false);
      expect(state.obstacleInSlot(0), testObstacle1);
      expect(state.obstacleInSlot(1), isNull);
    });

    test('builtObstacles returns obstacles in slot order', () {
      final state = AgilityState(
        slots: {
          2: AgilitySlotState(obstacleId: testObstacle3),
          0: AgilitySlotState(obstacleId: testObstacle1),
          1: AgilitySlotState(obstacleId: testObstacle2),
        },
      );
      expect(state.builtObstacles, [
        testObstacle1,
        testObstacle2,
        testObstacle3,
      ]);
      expect(state.builtObstacleCount, 3);
    });

    // Melvor counts builds per obstacle (agility.js obstacleBuildCount), so
    // rebuilding one obstacle never discounts a different one in its slot.
    test('withObstacle counts builds per obstacle, not per slot', () {
      var state = const AgilityState.empty()
          .withObstacle(0, testObstacle1)
          .withObstacleDestroyed(0)
          .withObstacle(0, testObstacle2)
          .withObstacle(0, testObstacle1);

      expect(state.obstacleInSlot(0), testObstacle1);
      expect(state.buildCount(testObstacle1), 2);
      expect(state.buildCount(testObstacle2), 1);

      state = state.withObstacleDestroyed(0);
      expect(state.hasObstacle(0), false);
      expect(state.buildCount(testObstacle1), 2);
    });

    test('withObstacleDestroyed on empty slot returns same state', () {
      const state = AgilityState.empty();
      expect(identical(state, state.withObstacleDestroyed(0)), true);
    });

    group('JSON serialization', () {
      test('empty state serializes to nothing', () {
        expect(const AgilityState.empty().toJson(), isEmpty);
        expect(AgilityState.fromJson(const {}).slots, isEmpty);
      });

      test('slots and build counts round-trip', () {
        final original = const AgilityState.empty()
            .withObstacle(0, testObstacle1)
            .withObstacle(2, testObstacle2)
            .withObstacleDestroyed(2);
        final loaded = AgilityState.fromJson(original.toJson());

        expect(loaded.obstacleInSlot(0), testObstacle1);
        expect(loaded.hasObstacle(2), false);
        expect(loaded.buildCount(testObstacle1), 1);
        expect(loaded.buildCount(testObstacle2), 1);
      });

      test('maybeFromJson returns null for null input', () {
        expect(AgilityState.maybeFromJson(null), isNull);
        final json = AgilityState(
          slots: {0: AgilitySlotState(obstacleId: testObstacle1)},
        ).toJson();
        expect(AgilityState.maybeFromJson(json)!.hasObstacle(0), true);
      });
    });
  });
}
