import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Melvor: agility.js `buildPillar`, `buildPillarOnClick`,
// `addSinglePillarBuildCost` and `forEachActiveObstacle`.
void main() {
  late AgilityPillar generosity;
  late AgilityPillar skilling;

  setUpAll(() async {
    await loadTestRegistries();
    generosity = testRegistries.agility.pillars.firstWhere(
      (p) => p.name == 'Pillar of Generosity',
    );
    skilling = testRegistries.agility.pillars.firstWhere(
      (p) => p.name == 'Pillar of Skilling',
    );
  });

  const agility99 = SkillState(xp: 13034431, masteryPoolXp: 0);

  GlobalState richState({SkillState agility = agility99}) => GlobalState.test(
    testRegistries,
    skillStates: {Skill.agility: agility},
    currencies: const {Currency.gp: 100000000},
    inventory: Inventory.fromItems(testItems, [
      ItemStack(testItems.byName('Gold Bar'), count: 20000),
      ItemStack(testItems.byName('Silver Bar'), count: 20000),
    ]),
  );

  /// Every obstacle slot 0-9 built (the passive pillar needs 10).
  GlobalState withTenObstacles(GlobalState state) => state.withObstacleBuilt(
    testRegistries.agility.obstacles.firstWhere((o) => o.category == 9),
  );

  num bankSpace(GlobalState state) => state
      .createGlobalModifierProvider(conditionContext: ConditionContext.empty)
      .bankSpace;

  test('parses the base pillars with their modifiers', () {
    expect(
      testRegistries.agility.pillarsForSlot(0, Realm.melvor),
      hasLength(3),
    );
    expect(
      generosity.modifiers.modifiers.map((m) => m.name),
      contains('bankSpace'),
    );
  });

  test('building pays its costs and fills the slot', () {
    final state = richState();
    final costs = state.agilityPillarBuildCosts(generosity);
    expect(costs.items.values, everyElement(5000));

    final built = state.buildAgilityPillar(generosity);
    expect(built.agility.course(Realm.melvor).pillars, {0: generosity.id});
    for (final MapEntry(key: itemId, value: quantity) in costs.items.entries) {
      expect(
        built.inventory.countById(itemId),
        state.inventory.countById(itemId) - quantity,
      );
    }
    for (final MapEntry(key: currency, value: amount)
        in costs.currencies.entries) {
      expect(built.currency(currency), state.currency(currency) - amount);
    }
  });

  test('needs the slot level (Agility 99)', () {
    final low = richState(
      agility: SkillState(xp: startXpForLevel(98), masteryPoolXp: 0),
    );
    expect(() => low.buildAgilityPillar(generosity), throwsStateError);
  });

  test('is active only with 10 obstacles built in a row', () {
    final pillarOnly = richState().buildAgilityPillar(generosity);
    expect(pillarOnly.isAgilityPillarActive(0, Realm.melvor), isFalse);
    expect(bankSpace(pillarOnly), 0);

    final active = withTenObstacles(pillarOnly);
    expect(active.isAgilityPillarActive(0, Realm.melvor), isTrue);
    expect(bankSpace(active), 10);

    // A gap in the course turns the later obstacles and the pillar off.
    final gap = active.copyWith(
      agility: active.agility.withObstacleDestroyed(Realm.melvor, 4),
    );
    expect(gap.agility.course(Realm.melvor).activeObstacleCount, 4);
    expect(gap.isAgilityPillarActive(0, Realm.melvor), isFalse);
    expect(bankSpace(gap), 0);
  });

  test('building another pillar replaces it; destroying empties the slot', () {
    final state = richState()
        .buildAgilityPillar(generosity)
        .buildAgilityPillar(skilling);
    expect(state.agility.course(Realm.melvor).pillars, {0: skilling.id});
    expect(
      state
          .destroyAgilityPillar(0, realm: Realm.melvor)
          .agility
          .course(Realm.melvor)
          .pillars,
      isEmpty,
    );
  });

  test('pillars round-trip through JSON', () {
    final agility = const AgilityState.empty().withPillar(
      Realm.melvor,
      0,
      generosity.id,
    );
    expect(
      AgilityState.fromJson(agility.toJson()).course(Realm.melvor).pillars,
      {0: generosity.id},
    );
  });
}
