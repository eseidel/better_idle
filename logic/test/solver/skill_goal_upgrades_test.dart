/// Skill goals sell what training makes to buy upgrades that pay back over
/// the rest of the goal (#399).
library;

import 'package:logic/logic.dart';
import 'package:logic/src/solver/candidates/enumerate_candidates.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:logic/src/solver/core/solver.dart';
import 'package:logic/src/solver/execution/plan.dart';
import 'package:logic/src/solver/interactions/interaction.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  const ironAxe = MelvorId('melvorD:Iron_Axe');
  const goal = ReachSkillLevelGoal(Skill.woodcutting, 30);
  late GlobalState chopping;

  setUpAll(() async {
    await loadTestRegistries();
    chopping = GlobalState.empty(
      testRegistries,
    ).startActionDeterministic(testRegistries.woodcuttingAction('Normal Tree'));
  });

  GlobalState withLogs(GlobalState state, int count) => state.copyWith(
    inventory: state.inventory.adding(
      ItemStack(testRegistries.items.byName('Normal Logs'), count: count),
    ),
  );

  test('ranks the axe as a candidate for a woodcutting goal', () {
    final candidates = enumerateCandidates(chopping, goal);
    expect(candidates.buyUpgrades, contains(ironAxe));
  });

  test('sells when the sale pays for a candidate upgrade', () {
    final candidates = enumerateCandidates(withLogs(chopping, 200), goal);
    expect(candidates.shouldEmitSellCandidate, isTrue);
  });

  test('does not sell when the items would not cover any upgrade', () {
    final candidates = enumerateCandidates(withLogs(chopping, 5), goal);
    expect(candidates.shouldEmitSellCandidate, isFalse);
  });

  test('does not sell when GP alone already pays', () {
    final rich = withLogs(
      chopping,
      200,
    ).copyWith(currencies: {...chopping.currencies, Currency.gp: 10000});
    final candidates = enumerateCandidates(rich, goal);
    expect(candidates.shouldEmitSellCandidate, isFalse);
  });

  test('a woodcutting plan sells logs and buys the iron axe', () {
    final result = solve(
      GlobalState.empty(testRegistries),
      const ReachSkillLevelGoal(Skill.woodcutting, 10),
    );
    expect(result, isA<SolverSuccess>());
    final interactions = (result as SolverSuccess).plan.steps
        .whereType<InteractionStep>()
        .map((s) => s.interaction);
    expect(interactions.whereType<SellItems>(), isNotEmpty);
    expect(
      interactions.whereType<BuyShopItem>().map((b) => b.purchaseId),
      contains(ironAxe),
    );
  });
}
