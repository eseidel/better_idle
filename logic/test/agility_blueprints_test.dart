import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

// Melvor: agility.js `saveBlueprint`, `getBlueprintCostToBuild` and
// `replaceCourseWithBlueprint`.
void main() {
  late AgilityObstacle first;
  late AgilityObstacle otherFirst;
  late AgilityObstacle second;

  setUpAll(() async {
    await loadTestRegistries();
    List<AgilityObstacle> inSlot(int slot) => testRegistries.agility.obstacles
        .where(
          (o) =>
              o.category == slot &&
              o.requirements.isEmpty &&
              o.placement.realm == Realm.melvor,
        )
        .toList();
    [first, otherFirst] = inSlot(0).take(2).toList();
    second = inSlot(1).first;
  });

  const agility99 = SkillState(xp: 13034431, masteryPoolXp: 0);
  const realm = Realm.melvor;

  /// A player who can afford every obstacle used here many times over.
  GlobalState rich() {
    final items = <MelvorId, int>{};
    for (final obstacle in [first, otherFirst, second]) {
      for (final MapEntry(:key, :value) in obstacle.itemCosts.entries) {
        items[key] = (items[key] ?? 0) + value * 10;
      }
    }
    return GlobalState.test(
      testRegistries,
      skillStates: const {Skill.agility: agility99},
      currencies: const {Currency.gp: 100000000, Currency.slayerCoins: 1000000},
      inventory: Inventory.fromItems(testItems, [
        for (final MapEntry(:key, :value) in items.entries)
          ItemStack(testItems.byId(key), count: value),
      ]),
    );
  }

  GlobalState built(GlobalState state, List<AgilityObstacle> obstacles) {
    var s = state;
    for (final obstacle in obstacles) {
      s = s.buildAgilityObstacle(obstacle.category, obstacle.id);
    }
    return s;
  }

  test('a saved blueprint rebuilds only what is missing', () {
    final saved = built(rich(), [
      first,
      second,
    ]).saveAgilityBlueprint(realm, 0, name: 'Main');
    final changed = saved
        .destroyAgilityObstacle(1, realm: realm)
        .buildAgilityObstacle(0, otherFirst.id);
    final blueprint = changed.agility.blueprint(realm, 0)!;
    expect(blueprint.name, 'Main');

    final costs = changed.agilityBlueprintBuildCosts(realm, blueprint);
    final expected = AgilityBuildCosts.sum([
      changed.agilityObstacleBuildCosts(first),
      changed.agilityObstacleBuildCosts(second),
    ]);
    expect(costs.currencies, expected.currencies);
    expect(costs.items, expected.items);

    final loaded = changed.loadAgilityBlueprint(realm, 0);
    expect(loaded.agility.course(realm).obstacles, {0: first.id, 1: second.id});
    expect(
      loaded.currency(Currency.gp),
      changed.currency(Currency.gp) - (costs.currencies[Currency.gp] ?? 0),
    );
  });

  test('loading destroys obstacles in slots the blueprint leaves empty', () {
    final state = built(rich(), [first])
        .saveAgilityBlueprint(realm, 1, name: 'Short')
        .buildAgilityObstacle(1, second.id);
    final loaded = state.loadAgilityBlueprint(realm, 1);
    expect(loaded.agility.course(realm).obstacles, {0: first.id});
    // Nothing to build, so nothing is paid.
    expect(loaded.currency(Currency.gp), state.currency(Currency.gp));
  });

  test('a blueprint the player cannot afford is not loaded', () {
    final state = built(rich(), [first, second])
        .saveAgilityBlueprint(realm, 0, name: 'Main')
        .destroyAgilityObstacle(1, realm: realm)
        .copyWith(currencies: const {});
    expect(() => state.loadAgilityBlueprint(realm, 0), throwsStateError);
  });

  test('there are five blueprints per course', () {
    expect(maxAgilityBlueprints, 5);
    expect(
      () => rich().saveAgilityBlueprint(realm, 5, name: 'Sixth'),
      throwsRangeError,
    );
  });

  test('blueprints survive a save', () {
    final state = built(rich(), [
      first,
      second,
    ]).saveAgilityBlueprint(realm, 2, name: 'Saved');
    final loaded = GlobalState.fromJson(testRegistries, state.toJson());
    final blueprint = loaded.agility.blueprint(realm, 2)!;
    expect(blueprint.name, 'Saved');
    expect(blueprint.obstacles, {0: first.id, 1: second.id});
    expect(loaded.agility.blueprint(realm, 0), isNull);
  });
}
