import 'package:logic/logic.dart';
import 'package:test/test.dart';

void main() {
  final testObstacle1 = ActionId.test(Skill.agility, 'Rope_Swing');
  final testObstacle2 = ActionId.test(Skill.agility, 'Balance_Log');
  final testObstacle3 = ActionId.test(Skill.agility, 'Climb_Wall');
  const melvor = Realm.melvor;
  const abyssal = Realm.abyssal;

  group('AgilityCourseState', () {
    test('empty state has expected defaults', () {
      const course = AgilityCourseState.empty();
      expect(course.isEmpty, true);
      expect(course.builtObstacles, isEmpty);
      expect(course.activeObstacleCount, 0);
      expect(course.obstacleInSlot(0), isNull);
    });

    test('hasObstacle and obstacleInSlot', () {
      final course = AgilityCourseState(obstacles: {0: testObstacle1});
      expect(course.hasObstacle(0), true);
      expect(course.hasObstacle(1), false);
      expect(course.obstacleInSlot(0), testObstacle1);
      expect(course.obstacleInSlot(1), isNull);
    });

    test('builtObstacles returns obstacles in slot order', () {
      final course = AgilityCourseState(
        obstacles: {2: testObstacle3, 0: testObstacle1, 1: testObstacle2},
      );
      expect(course.builtObstacles, [
        testObstacle1,
        testObstacle2,
        testObstacle3,
      ]);
    });

    test('only obstacles from the first slot without a gap are active', () {
      final course = AgilityCourseState(
        obstacles: {0: testObstacle1, 1: testObstacle2, 3: testObstacle3},
      );
      expect(course.activeObstacleCount, 2);
      expect(
        AgilityCourseState(obstacles: {1: testObstacle1}).activeObstacleCount,
        0,
      );
    });
  });

  group('AgilityState', () {
    test('empty state has expected defaults', () {
      const state = AgilityState.empty();
      expect(state.courses, isEmpty);
      expect(state.buildCounts, isEmpty);
      expect(state.isEmpty, true);
      expect(state.course(melvor).isEmpty, true);
      expect(state.buildCount(testObstacle1), 0);
    });

    // Melvor counts builds per obstacle (agility.js obstacleBuildCount), so
    // rebuilding one obstacle never discounts a different one in its slot.
    test('withObstacle counts builds per obstacle, not per slot', () {
      var state = const AgilityState.empty()
          .withObstacle(melvor, 0, testObstacle1)
          .withObstacleDestroyed(melvor, 0)
          .withObstacle(melvor, 0, testObstacle2)
          .withObstacle(melvor, 0, testObstacle1);

      expect(state.course(melvor).obstacleInSlot(0), testObstacle1);
      expect(state.buildCount(testObstacle1), 2);
      expect(state.buildCount(testObstacle2), 1);

      state = state.withObstacleDestroyed(melvor, 0);
      expect(state.course(melvor).hasObstacle(0), false);
      expect(state.buildCount(testObstacle1), 2);
    });

    test('each realm has its own course', () {
      final state = const AgilityState.empty()
          .withObstacle(melvor, 0, testObstacle1)
          .withObstacle(abyssal, 0, testObstacle2);
      expect(state.course(melvor).builtObstacles, [testObstacle1]);
      expect(state.course(abyssal).builtObstacles, [testObstacle2]);

      final destroyed = state.withObstacleDestroyed(abyssal, 0);
      expect(destroyed.course(abyssal).isEmpty, true);
      expect(destroyed.course(melvor).builtObstacles, [testObstacle1]);
    });

    test('withObstacleDestroyed on empty slot returns same state', () {
      const state = AgilityState.empty();
      expect(identical(state, state.withObstacleDestroyed(melvor, 0)), true);
    });

    group('JSON serialization', () {
      test('empty state serializes to nothing', () {
        expect(const AgilityState.empty().toJson(), isEmpty);
        expect(AgilityState.fromJson(const {}).courses, isEmpty);
      });

      test('courses and build counts round-trip', () {
        final original = const AgilityState.empty()
            .withObstacle(melvor, 0, testObstacle1)
            .withObstacle(melvor, 2, testObstacle2)
            .withObstacleDestroyed(melvor, 2)
            .withObstacle(abyssal, 1, testObstacle3)
            .withPillar(abyssal, 0, const MelvorId('melvorItA:WrathObelisk'));
        final loaded = AgilityState.fromJson(original.toJson());

        expect(loaded.course(melvor).obstacleInSlot(0), testObstacle1);
        expect(loaded.course(melvor).hasObstacle(2), false);
        expect(loaded.course(abyssal).obstacleInSlot(1), testObstacle3);
        expect(loaded.course(abyssal).pillars, {
          0: const MelvorId('melvorItA:WrathObelisk'),
        });
        expect(loaded.buildCount(testObstacle1), 1);
        expect(loaded.buildCount(testObstacle2), 1);
      });

      test('an emptied course is not saved', () {
        final emptied = const AgilityState.empty()
            .withObstacle(melvor, 0, testObstacle1)
            .withObstacleDestroyed(melvor, 0);
        expect(emptied.toJson().keys, ['buildCounts']);
      });

      test('maybeFromJson returns null for null input', () {
        expect(AgilityState.maybeFromJson(null), isNull);
        final json = const AgilityState.empty()
            .withObstacle(melvor, 0, testObstacle1)
            .toJson();
        expect(
          AgilityState.maybeFromJson(json)!.course(melvor).hasObstacle(0),
          true,
        );
      });
    });
  });
}
