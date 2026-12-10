import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Melvor: Farming.canUnlockPlot checks the plot's level and abyssal level,
// then its currency costs.
void main() {
  late FarmingPlot plot;

  setUpAll(() async {
    await loadTestRegistries();
    plot = testRegistries.farming.plots.firstWhere(
      (p) => p.level > 1 && p.currencyCosts.costs.isNotEmpty,
    );
  });

  const farmer = {Skill.farming: SkillState(xp: 13034431, masteryPoolXp: 0)};

  test('the level comes first', () {
    final state = GlobalState.test(testRegistries, gp: 1 << 40);
    expect(
      state.cannotUnlockPlotReason(plot),
      'Need Farming level ${plot.level}',
    );
    expect(state.unlockPlot(plot.id), isNull);
  });

  test('then the cost', () {
    final state = GlobalState.test(testRegistries, skillStates: farmer);
    final cost = plot.currencyCosts.costs.first;
    expect(
      state.cannotUnlockPlotReason(plot),
      'Need ${cost.amount} ${cost.currency.name}',
    );
    expect(state.unlockPlot(plot.id), isNull);
  });

  test('a plot that can be unlocked has no reason and is paid for', () {
    final state = GlobalState.test(
      testRegistries,
      gp: 1 << 40,
      skillStates: farmer,
    );
    expect(state.cannotUnlockPlotReason(plot), isNull);
    final unlocked = state.unlockPlot(plot.id)!;
    expect(unlocked.unlockedPlots, contains(plot.id));
    expect(
      unlocked.currency(Currency.gp),
      state.currency(Currency.gp) - plot.currencyCosts.gpCost,
    );
  });
}
