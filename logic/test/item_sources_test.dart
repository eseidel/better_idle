import 'package:logic/logic.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

void main() {
  late ItemSources sources;

  setUpAll(() async {
    await loadTestRegistries();
    sources = ItemSources.of(testRegistries);
  });

  List<String> names(Iterable<Action> actions) =>
      actions.map((a) => a.name).toList();

  test('is built once per registries', () {
    expect(ItemSources.of(testRegistries), same(sources));
  });

  test('producers: outputs before drops, lowest level first', () {
    final oakLogs = testItems.byName('Oak Logs').id;
    final producers = sources.producersOf(oakLogs);
    // The tree outputs Oak Logs; thieving targets only drop them.
    expect(producers.first.name, 'Oak Tree');
    expect(producers.map((a) => a.skill), contains(Skill.thieving));
  });

  test('a skill-wide drop names the skill, not each action', () {
    final ash = testItems.byName('Ash').id;
    expect(sources.wholeSkillsProducing(ash), {
      (Skill.firemaking, Realm.melvor),
    });
    // Only one tree yields Oak Logs, so Woodcutting is not named whole.
    final oakLogs = testItems.byName('Oak Logs').id;
    expect(sources.wholeSkillsProducing(oakLogs), isEmpty);
  });

  test('consumers: actions that use an item up', () {
    final oakLogs = testItems.byName('Oak Logs').id;
    final skills = sources.consumersOf(oakLogs).map((a) => a.skill).toSet();
    expect(skills, containsAll([Skill.firemaking, Skill.fletching]));
  });

  test('consumers include alternative recipes', () {
    // Every input of every alternative recipe maps back to its action.
    final withAlternatives = [
      for (final skill in Skill.values)
        for (final action in testRegistries.actionsForSkill(skill))
          if (action.recipe.hasAlternatives) action,
    ];
    expect(withAlternatives, isNotEmpty);
    final action = withAlternatives.first;
    for (final alternative in action.recipe.alternatives!) {
      for (final itemId in alternative.inputs.keys) {
        expect(sources.consumersOf(itemId), contains(action));
      }
    }
  });

  test('monsters that drop an item, as loot or bones', () {
    final bones = testItems.byName('Bones').id;
    expect(names(sources.monstersDropping(bones)), contains('Chicken'));
  });

  test('chests that can hold an item', () {
    final containers = sources.containersOf(testItems.byName('Oak Logs').id);
    expect(containers.map((i) => i.name), contains('Pile of Logs'));
  });

  test('shop purchases that give an item', () {
    final purchases = sources.shopPurchasesOf(testItems.byName('Feathers').id);
    expect(purchases, isNotEmpty);
  });

  test('an item nothing makes has empty lists', () {
    final id = testItems.byName('Bronze Helmet').id;
    expect(sources.monstersDropping(id), isEmpty);
    expect(sources.shopPurchasesOf(id), isEmpty);
  });

  group('knownSourcesOf', () {
    Inventory found(String name) => Inventory.empty(
      testItems,
    ).adding(ItemStack(testItems.byName(name), count: 1));

    GlobalState stateWith({
      Inventory? inventory,
      Statistics statistics = const Statistics.empty(),
      Map<ActionId, ActionState> actionStates = const {},
    }) => GlobalState.test(
      testRegistries,
      inventory: inventory,
      statistics: statistics,
      actionStates: actionStates,
    );

    List<String> knownNames(KnownItemSources sources) => [
      for (final source in sources.known)
        switch (source) {
          ActionItemSource(:final action) => action.name,
          WholeSkillItemSource(:final skill) => skill.name,
          MonsterItemSource(:final monster) => monster.name,
          ContainerItemSource(:final container) => container.name,
          ShopItemSource(:final purchase) => purchase.name,
        },
    ];

    test('a fresh player knows only outputs and shop purchases', () {
      final oakLogs = testItems.byName('Oak Logs').id;
      final known = sources.knownSourcesOf(stateWith(), oakLogs);
      expect(knownNames(known), ['Oak Tree']);
      // The thieving drops and Pile of Logs are only counted.
      final all =
          sources.producersOf(oakLogs).length +
          sources.containersOf(oakLogs).length +
          sources.monstersDropping(oakLogs).length;
      expect(known.hiddenCount, all - 1);
      expect(known.isEmpty, isFalse);

      final feathers = testItems.byName('Feathers').id;
      final feathersKnown = sources.knownSourcesOf(stateWith(), feathers);
      expect(
        feathersKnown.known.whereType<ShopItemSource>().length,
        sources.shopPurchasesOf(feathers).length,
      );
      expect(feathersKnown.known.whereType<MonsterItemSource>(), isEmpty);
    });

    test('a monster drop is known once killed and the item found', () {
      final feathers = testItems.byName('Feathers').id;
      final chicken = testRegistries.combat.monsters.firstWhere(
        (m) => m.name == 'Chicken',
      );
      final kills = Statistics(monsterKills: {chicken.id.localId: 1});
      bool knowsChicken(GlobalState state) => knownNames(
        sources.knownSourcesOf(state, feathers),
      ).contains('Chicken');

      expect(knowsChicken(stateWith(statistics: kills)), isFalse);
      expect(knowsChicken(stateWith(inventory: found('Feathers'))), isFalse);
      expect(
        knowsChicken(
          stateWith(inventory: found('Feathers'), statistics: kills),
        ),
        isTrue,
      );
    });

    test('a chest content is known once opened and the item found', () {
      final oakLogs = testItems.byName('Oak Logs').id;
      final pile = testItems.byName('Pile of Logs').id;
      final opened = Statistics(
        items: {
          pile: const {ItemStat.timesOpened: 1},
        },
      );
      bool knowsPile(GlobalState state) => knownNames(
        sources.knownSourcesOf(state, oakLogs),
      ).contains('Pile of Logs');

      expect(knowsPile(stateWith(statistics: opened)), isFalse);
      expect(knowsPile(stateWith(inventory: found('Oak Logs'))), isFalse);
      expect(
        knowsPile(stateWith(inventory: found('Oak Logs'), statistics: opened)),
        isTrue,
      );
    });

    test('an action drop is known once that action was done', () {
      final oakLogs = testItems.byName('Oak Logs').id;
      final target = sources
          .producersOf(oakLogs)
          .firstWhere((a) => a.skill == Skill.thieving);
      final done = {target.id: ActionState(masteryXp: 10)};
      bool knowsTarget(GlobalState state) => knownNames(
        sources.knownSourcesOf(state, oakLogs),
      ).contains(target.name);

      // Finding Oak Logs by chopping doesn't reveal the thieving drop.
      expect(knowsTarget(stateWith(inventory: found('Oak Logs'))), isFalse);
      expect(knowsTarget(stateWith(actionStates: done)), isFalse);
      expect(
        knowsTarget(
          stateWith(inventory: found('Oak Logs'), actionStates: done),
        ),
        isTrue,
      );
    });

    test('a skill-wide drop is one source, known after any action', () {
      final ash = testItems.byName('Ash').id;
      final unknown = sources.knownSourcesOf(stateWith(), ash);
      expect(knownNames(unknown), isNot(contains('Firemaking')));

      final burn = testRegistries.actionsForSkill(Skill.firemaking).first;
      final known = sources.knownSourcesOf(
        stateWith(
          inventory: found('Ash'),
          actionStates: {burn.id: ActionState(masteryXp: 10)},
        ),
        ash,
      );
      expect(knownNames(known), contains('Firemaking'));
      // Firemaking counts once, whether hidden or shown.
      expect(
        known.known.length + known.hiddenCount,
        unknown.known.length + unknown.hiddenCount,
      );
      expect(known.hiddenCount, unknown.hiddenCount - 1);
    });
  });
}
