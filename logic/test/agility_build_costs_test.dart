import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Melvor: agility.js `addSingleObstacleBuildCost`,
// `getObstacleItemCostModifier` and `buildObstacleOnClick`.
void main() {
  late AgilityObstacle pipeClimb;
  late Item ironBar;

  setUpAll(() async {
    await loadTestRegistries();
    // 150,000 GP, 1,000 Slayer Coins and 300 Iron Bars; Strength and
    // Defence 10.
    pipeClimb = testRegistries.agilityObstacle('Pipe Climb');
    ironBar = testItems.byName('Iron Bar');
  });

  const agility99 = SkillState(xp: 13034431, masteryPoolXp: 0);
  const level10 = SkillState(xp: 1154, masteryPoolXp: 0);

  GlobalState richState({
    Map<Skill, SkillState> skills = const {
      Skill.agility: agility99,
      Skill.strength: level10,
      Skill.defence: level10,
    },
  }) => GlobalState.test(
    testRegistries,
    skillStates: skills,
    currencies: const {Currency.gp: 1000000, Currency.slayerCoins: 10000},
    inventory: Inventory.fromItems(testItems, [
      ItemStack(ironBar, count: 3000),
    ]),
  );

  test('charges every currency at full price and every item', () {
    final costs = richState().agilityObstacleBuildCosts(pipeClimb);
    expect(
      costs.currencies,
      const CurrencyCosts([
        CurrencyStack(Currency.gp, 150000),
        CurrencyStack(Currency.slayerCoins, 1000),
      ]),
    );
    expect(costs.items, {ironBar.id: 300});

    final built = richState().buildAgilityObstacle(
      pipeClimb.category,
      pipeClimb.id,
    );
    expect(built.currency(Currency.gp), 1000000 - 150000);
    expect(built.currency(Currency.slayerCoins), 10000 - 1000);
    expect(built.inventory.countById(ironBar.id), 3000 - 300);
    expect(built.agility.buildCount(pipeClimb.id), 1);
  });

  test('each earlier build takes 4% off items only, up to 40%', () {
    final once = richState().buildAgilityObstacle(
      pipeClimb.category,
      pipeClimb.id,
    );
    expect(once.agilityObstacleBuildCosts(pipeClimb).items, {ironBar.id: 288});

    var state = richState();
    for (var i = 0; i < 12; i++) {
      state = state.withObstacleBuilt(pipeClimb);
    }
    final costs = state.agilityObstacleBuildCosts(pipeClimb);
    // floor(300 * 0.6) = 180; GP and Slayer Coins are not discounted.
    expect(costs.items, {ironBar.id: 180});
    expect(costs.currencies.gpCost, 150000);
  });

  test('building another obstacle in the slot does not discount this one', () {
    final other = testRegistries.agility.obstacles.firstWhere(
      (o) =>
          o.category == pipeClimb.category &&
          o.id != pipeClimb.id &&
          o.requirements.isEmpty,
    );
    final state = richState().withObstacleBuilt(other).withObstacleBuilt(other);
    expect(state.agilityObstacleBuildCosts(pipeClimb).items, {ironBar.id: 300});
  });

  test('requires the slot level and the skill requirements', () {
    final unmet = richState(
      skills: const {Skill.agility: agility99},
    ).unmetAgilityRequirements(pipeClimb);
    expect(unmet, const [
      SkillLevelRequirement(skill: Skill.strength, level: 10),
      SkillLevelRequirement(skill: Skill.defence, level: 10),
    ]);
    expect(richState().unmetAgilityRequirements(pipeClimb), isEmpty);
    expect(
      () => richState(
        skills: const {Skill.agility: agility99},
      ).buildAgilityObstacle(pipeClimb.category, pipeClimb.id),
      throwsStateError,
    );

    final lowAgility = richState(
      skills: const {Skill.strength: level10, Skill.defence: level10},
    );
    expect(lowAgility.unmetAgilityRequirements(pipeClimb), const [
      SkillLevelRequirement(skill: Skill.agility, level: 20),
    ]);
  });

  test('cannot build without every currency', () {
    final noCoins = richState().copyWith(
      currencies: const {Currency.gp: 1000000},
    );
    final costs = noCoins.agilityObstacleBuildCosts(pipeClimb);
    expect(noCoins.canAfford(costs), isFalse);
    expect(
      () => noCoins.buildAgilityObstacle(pipeClimb.category, pipeClimb.id),
      throwsStateError,
    );
  });

  // #1002: the build cost is paid once; the course runs on nothing.
  test('an obstacle has no recipe inputs; its items are a build cost', () {
    expect(pipeClimb.recipe.inputs, isEmpty);
    expect(pipeClimb.itemCosts, {ironBar.id: 300});
  });

  test('running the course spends no items', () {
    final built = richState().buildAgilityObstacle(
      pipeClimb.category,
      pipeClimb.id,
    );
    final running = built.startAgilityCourse(
      random: Random(0),
      realm: Realm.melvor,
    )!;
    final builder = StateUpdateBuilder(running);
    consumeTicks(builder, 1000, random: Random(0));
    final after = builder.build();
    expect(after.inventory.countById(ironBar.id), 3000 - 300);
    expect(after.skillState(Skill.agility).xp, greaterThan(agility99.xp));
  });

  test('startAction rejects an obstacle: Agility runs the course', () {
    final built = richState().buildAgilityObstacle(
      pipeClimb.category,
      pipeClimb.id,
    );
    expect(
      () => built.startAction(pipeClimb, random: Random(0)),
      throwsArgumentError,
    );
    expect(
      () => built.startActionDeterministic(pipeClimb),
      throwsArgumentError,
    );
  });
}
