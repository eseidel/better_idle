import 'package:logic/logic.dart';
import 'package:logic/src/solver/analysis/measured_rates.dart';
import 'package:logic/src/solver/analysis/planned_action.dart';
import 'package:logic/src/solver/analysis/stage_lp.dart';
import 'package:logic/src/solver/core/goal.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  late GlobalState fresh;
  late RateOracle oracle;

  setUpAll(() async {
    await loadTestRegistries();
    fresh = GlobalState.empty(testRegistries);
    oracle = RateOracle.of(testRegistries);
  });

  GlobalState atLevel(GlobalState state, Skill skill, int level) =>
      state.addSkillXp(skill, startXpForLevel(level));

  test('one skill: all its time on the best unlocked action', () {
    final tree = testRegistries.woodcuttingAction('Normal Tree');
    final xp = xpNeededFor(
      fresh,
      const ReachSkillLevelGoal(Skill.woodcutting, 10),
    );
    final solution = solveStageLp(fresh, xpNeeded: xp)!;
    expect(solution.ticksByAction.keys, [PlannedSkillAction(tree)]);
    final rate = oracle
        .ratesFor(fresh, tree)
        .xpPerTickBySkill[Skill.woodcutting]!;
    expect(solution.ticks, closeTo(xp[Skill.woodcutting]! / rate, 1));
    expect(solution.ticksPerXp[Skill.woodcutting], closeTo(1 / rate, 1e-9));
  });

  test('a consuming skill gets time for its producer too', () {
    final solution = solveStageLp(
      fresh,
      xpNeeded: xpNeededFor(
        fresh,
        const ReachSkillLevelGoal(Skill.firemaking, 10),
      ),
    )!;
    expect(
      solution.ticksByAction.keys.map((a) => a.name),
      containsAll(['Normal Tree', 'Burn Normal Logs']),
    );
  });

  test('XP in the millions solves like XP in the thousands', () {
    // The covering LP's tolerances are absolute; unscaled, pivoting noise
    // at 13M XP once read as an unbounded dual and Fletching 99 came back
    // infeasible.
    double ticksTo(int level) => solveStageLp(
      fresh,
      xpNeeded: {Skill.fletching: startXpForLevel(level).toDouble()},
    )!.ticks;
    final perXp = ticksTo(10) / startXpForLevel(10);
    expect(ticksTo(99) / startXpForLevel(99), closeTo(perXp, perXp * 0.01));
  });

  test('banked inputs need no producer time', () {
    final logs = testItems.byName('Normal Logs');
    final xp = xpNeededFor(
      fresh,
      const ReachSkillLevelGoal(Skill.firemaking, 2),
    );
    final banked = fresh.copyWith(
      inventory: fresh.inventory.adding(ItemStack(logs, count: 1000)),
    );
    final solution = solveStageLp(banked, xpNeeded: xp)!;
    expect(solution.ticksByAction.keys.map((a) => a.name), [
      'Burn Normal Logs',
    ]);
  });

  test('the GP row sells what actions make to raise GP', () {
    final solution = solveStageLp(fresh, gpNeeded: 1000)!;
    expect(solution.ticks, greaterThan(0));
    expect(solution.ticksPerGp, greaterThan(0));
    // GP already in hand counts against what is needed.
    final rich = fresh.copyWith(
      currencies: {...fresh.currencies, Currency.gp: 1000},
    );
    expect(solveStageLp(rich, gpNeeded: 1000)!.ticks, 0);
  });

  test('XP and GP together cost more than XP alone', () {
    final xp = xpNeededFor(
      fresh,
      const ReachSkillLevelGoal(Skill.woodcutting, 10),
    );
    final alone = solveStageLp(fresh, xpNeeded: xp)!;
    final withGp = solveStageLp(fresh, xpNeeded: xp, gpNeeded: 100000)!;
    expect(withGp.ticks, greaterThan(alone.ticks));
    // Selling the logs the XP makes pays for some of it.
    expect(withGp.sold, isNotEmpty);
  });

  test('drops count as sources: Herblore from thieving drops (#305)', () {
    // Bird Nests Potion, Herblore's first, takes Garum Herb (the Merchant
    // drops it, Thieving 31) and Potato Seeds (Bob the Farmer, Thieving 39).
    // At fresh levels nothing unlocked makes them.
    final xp = xpNeededFor(fresh, const ReachSkillLevelGoal(Skill.herblore, 5));
    expect(solveStageLp(fresh, xpNeeded: xp), isNull);
    final thief = atLevel(fresh, Skill.thieving, 39);
    final solution = solveStageLp(thief, xpNeeded: xp)!;
    expect(
      solution.ticksByAction.keys.map((a) => a.name),
      containsAll(['Bird Nests Potion', 'Merchant', 'Bob the Farmer']),
    );
  });

  test('buys inputs the shop sells: Crafting from Leather (#787)', () {
    // Crafting's first recipe takes Leather, which no skill makes; the shop
    // sells it for GP, and the GP comes from whatever pays fastest.
    final xp = xpNeededFor(fresh, const ReachSkillLevelGoal(Skill.crafting, 5));
    final solution = solveStageLp(fresh, xpNeeded: xp)!;
    final leather = testItems.byName('Leather');
    final bought = solution.bought.entries.single;
    expect(bought.key.contains.items.single.itemId, leather.id);
    expect(solution.ticksPerGp, greaterThan(0));
    // Something other than Crafting earns the GP.
    expect(
      solution.ticksByAction.keys.where((a) => a.skill != Skill.crafting),
      isNotEmpty,
    );
    // With the GP in hand, only the crafting is left.
    final rich = fresh.copyWith(
      currencies: {...fresh.currencies, Currency.gp: 10000000},
    );
    final paid = solveStageLp(rich, xpNeeded: xp)!;
    expect(paid.ticksByAction.keys.map((a) => a.skill).toSet(), {
      Skill.crafting,
    });
    expect(paid.ticks, lessThan(solution.ticks));
  });

  test('buys Summoning shards once a mark allows the tablet (#787)', () {
    // Golbin Thief tablets take Red Shards (shop only) and Bronze Daggers
    // (Smithing). Crafting a tablet needs the familiar's mark first.
    final thief = testRegistries
        .actionsForSkill(Skill.summoning)
        .whereType<SummoningAction>()
        .firstWhere((a) => a.name.contains('Golbin Thief'));
    final xp = xpNeededFor(
      fresh,
      const ReachSkillLevelGoal(Skill.summoning, 2),
    );
    expect(solveStageLp(fresh, xpNeeded: xp), isNull);
    final marked = fresh.copyWith(
      summoning: fresh.summoning.withMarks(thief.productId, 1),
    );
    final solution = solveStageLp(marked, xpNeeded: xp)!;
    expect(solution.bought.keys.map((p) => p.name), ['Summoning Shard Red']);
    expect(
      solution.ticksByAction.keys.map((a) => a.name),
      containsAll([thief.name, 'Bronze Dagger']),
    );
  });

  test('itemsNeeded makes items to hold, counting the bank (#889)', () {
    final oak = testItems.byName('Oak Logs');
    final chopper = fresh.addSkillXp(Skill.woodcutting, startXpForLevel(10));
    final solution = solveStageLp(chopper, itemsNeeded: {oak.id: 250})!;
    expect(solution.ticksByAction.keys.map((a) => a.name), ['Oak Tree']);
    final tree = solution.ticksByAction.keys.single;
    final perTick = tree.rates(chopper).itemFlowsPerTick[oak.id]!;
    expect(solution.ticks, closeTo(250 / perTick, 1));
    // With 200 banked, it makes the other 50.
    final banked = chopper.copyWith(
      inventory: chopper.inventory.adding(ItemStack(oak, count: 200)),
    );
    final rest = solveStageLp(banked, itemsNeeded: {oak.id: 250})!;
    expect(rest.ticks, closeTo(50 / perTick, 1));
    // Nothing unlocked makes Oak Logs at Woodcutting 1.
    expect(solveStageLp(fresh, itemsNeeded: {oak.id: 250}), isNull);
  });
}
