import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Throne of the Herald's Legendary and Mythical slayer tiers, and the
/// "or higher" completion counting (`SlayerTaskCategory.previousCategory`).
void main() {
  late Registries throne;

  const master = MelvorId('melvorF:Master');
  const legendary = MelvorId('melvorTotH:Legendary');
  const mythical = MelvorId('melvorTotH:Mythical');

  setUpAll(() async {
    await loadTestRegistries();
    throne = await loadCachedRegistries(
      expansions: {Expansion.throneOfTheHerald},
    );
  });

  test('Legendary and Mythical follow Master', () {
    final categories = throne.slayer.taskCategories;
    expect(categories.byId(legendary).previousCategoryId, master);
    expect(categories.byId(mythical).previousCategoryId, legendary);
    expect(categories.byId(mythical).level, 110);
  });

  test('a Mythical task is a monster of combat level 1000 or more', () {
    final level120 = SkillState(xp: startXpForLevel(120), masteryPoolXp: 0);
    final state = GlobalState.test(
      throne,
      skillStates: {Skill.slayer: level120},
      dungeonCompletions: {
        for (final dungeon in throne.combat.dungeons.all) dungeon.id: 1,
      },
    );
    final category = throne.slayer.taskCategories.byId(mythical);
    final task = state.rollSlayerTask(category: category, random: Random(0))!;
    expect(task.categoryId, mythical);
    final monster = throne.combat.monsterById(task.monsterId);
    expect(monster.combatLevel, greaterThanOrEqualTo(1000));
  });

  test('higher tiers count toward lower ones along the chain', () {
    final state = GlobalState.test(
      throne,
      slayerTaskCompletions: {mythical: 2, legendary: 3, master: 5},
    );
    expect(state.completedSlayerTaskCount(mythical), 2);
    expect(state.completedSlayerTaskCount(legendary), 5);
    expect(state.completedSlayerTaskCount(master), 10);
    expect(state.completedSlayerTaskCount(const MelvorId('melvorF:Easy')), 10);
  });

  test('a tier chain that starts afresh counts on its own', () {
    // Into the Abyss's tiers start their own chain (Woe has no previous
    // category), so they must not count toward Easy, however they are
    // ordered in the registry.
    SlayerTaskCategory tier(String id, [String? previous]) =>
        SlayerTaskCategory.fromJson({
          'id': id,
          'name': id,
          'level': 1,
          'extensionMultiplier': 1,
          'monsterSelection': const {'type': 'CombatLevel', 'minLevel': 1},
          'baseTaskLength': 10,
          'previousCategory': ?previous,
        }, namespace: 'test');
    final registries = Registries.test(
      slayer: SlayerRegistry(
        taskCategories: SlayerTaskCategoryRegistry([
          tier('Easy'),
          tier('Woe'),
          tier('Decay', 'test:Woe'),
        ]),
        areas: SlayerAreaRegistry(const []),
      ),
    );
    final state = GlobalState.test(
      registries,
      slayerTaskCompletions: {
        const MelvorId('test:Decay'): 4,
        const MelvorId('test:Easy'): 1,
      },
    );
    expect(state.completedSlayerTaskCount(const MelvorId('test:Easy')), 1);
    expect(state.completedSlayerTaskCount(const MelvorId('test:Woe')), 4);
  });
}
