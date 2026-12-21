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
}
