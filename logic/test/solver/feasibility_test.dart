import 'package:logic/logic.dart';
import 'package:logic/src/solver/analysis/feasibility.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/core/solver.dart';
import 'package:logic/src/solver/execution/plan.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  late GlobalState fresh;

  setUpAll(() async {
    await loadTestRegistries();
    fresh = GlobalState.empty(testRegistries);
  });

  GlobalState withLevel(GlobalState state, Skill skill, int level) {
    return state.copyWith(
      skillStates: {
        ...state.skillStates,
        skill: state.skillState(skill).copyWith(xp: startXpForLevel(level)),
      },
    );
  }

  String reasonFor(GlobalState state, Goal goal) {
    final result = checkFeasibility(state, goal);
    expect(result, isA<Infeasible>());
    return (result as Infeasible).reason;
  }

  group('checkFeasibility', () {
    test('gathering and its consumers are feasible from a fresh state', () {
      for (final goal in [
        const ReachSkillLevelGoal(Skill.woodcutting, 50),
        const ReachSkillLevelGoal(Skill.firemaking, 30),
        const ReachSkillLevelGoal(Skill.smithing, 30),
        const ReachSkillLevelGoal(Skill.thieving, 30),
        const ReachGpGoal(1000),
      ]) {
        expect(checkFeasibility(fresh, goal), isA<Feasible>(), reason: '$goal');
      }
    });

    test('a satisfied goal is feasible', () {
      expect(
        checkFeasibility(fresh, const ReachSkillLevelGoal(Skill.attack, 1)),
        isA<Feasible>(),
      );
    });

    test('a skill with no actions the solver plans is unreachable', () {
      expect(
        reasonFor(fresh, const ReachSkillLevelGoal(Skill.attack, 10)),
        'Attack 10 is unreachable: the solver has no actions that train '
        'Attack',
      );
    });

    test('an input only the shop or combat provides is unreachable', () {
      final reason = reasonFor(
        fresh,
        const ReachSkillLevelGoal(Skill.crafting, 10),
      );
      expect(reason, startsWith('Crafting 10 is unreachable: '));
      expect(reason, contains('Leather'));
      expect(reason, contains('which the solver does not plan'));
    });

    test('an input another skill unlocks names where it comes from', () {
      // Herblore's first potion needs Garum Herb; Thieving's Merchant (31)
      // drops it (and Bob the Farmer, 39, the Potato Seed it also needs),
      // but the solver does not train Thieving to get them.
      final reason = reasonFor(
        fresh,
        const ReachSkillLevelGoal(Skill.herblore, 20),
      );
      expect(
        reason,
        startsWith(
          'Herblore 20 needs another skill trained first, which the solver '
          'does not plan: ',
        ),
      );
      expect(reason, contains('Garum Herb'));
      expect(reason, contains('Merchant (Thieving 31)'));
    });

    test('the same goal is feasible once that skill is trained', () {
      final state = withLevel(fresh, Skill.thieving, 39);
      expect(
        checkFeasibility(state, const ReachSkillLevelGoal(Skill.herblore, 20)),
        isA<Feasible>(),
      );
    });

    test('a multi-skill goal fails on its first infeasible subgoal', () {
      final goal = MultiSkillGoal.fromMap(const {
        Skill.thieving: 4,
        Skill.fletching: 3,
        Skill.herblore: 5,
      });
      expect(reasonFor(fresh, goal), startsWith('Herblore 5 '));
    });

    test('a multi-skill goal skips satisfied subgoals', () {
      final state = withLevel(fresh, Skill.herblore, 5);
      final goal = MultiSkillGoal.fromMap(const {
        Skill.thieving: 4,
        Skill.herblore: 5,
      });
      expect(checkFeasibility(state, goal), isA<Feasible>());
    });
  });

  group('Reachability', () {
    test('items in the inventory count as obtainable', () {
      final garum = testItems.byName('Garum Herb');
      final state = fresh.copyWith(
        inventory: fresh.inventory.adding(ItemStack(garum, count: 1)),
      );
      final reach = Reachability(state, atCurrentLevels: true);
      expect(reach.canObtain(garum.id), isTrue);
    });

    test('optimistic levels reach drops behind higher levels', () {
      final garum = testItems.byName('Garum Herb').id;
      expect(
        Reachability(fresh, atCurrentLevels: false).canObtain(garum),
        isTrue,
      );
      expect(
        Reachability(fresh, atCurrentLevels: true).canObtain(garum),
        isFalse,
      );
    });
  });

  group('solve', () {
    test('fails at once, with the reason, on an infeasible goal', () {
      final result = solve(
        fresh,
        MultiSkillGoal.fromMap(const {
          Skill.thieving: 4,
          Skill.fletching: 3,
          Skill.herblore: 5,
        }),
      );
      expect(result, isA<SolverFailed>());
      result as SolverFailed;
      expect(result.failure.reason, contains('Garum Herb'));
      expect(result.profile?.expandedNodes, 0);
    });
  });
}
