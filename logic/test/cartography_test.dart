import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/data/registries_io.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

late Registries aod;

PaperRecipe recipe(String localId) =>
    aod.actionById(
          ActionId(Skill.cartography.id, MelvorId('melvorAoD:$localId')),
        )
        as PaperRecipe;

void main() {
  setUpAll(() async {
    await loadTestRegistries();
    aod = await loadCachedRegistries(expansions: {Expansion.atlasOfDiscovery});
  });

  group('paper making', () {
    test('loads a recipe per log', () {
      final recipes = aod.cartography.paperRecipes;
      expect(recipes, hasLength(greaterThanOrEqualTo(11)));
      expect(aod.actionsForSkill(Skill.cartography), containsAll(recipes));
      expect(testRegistries.cartography.paperRecipes, isEmpty);

      // cartography.js BASE_PAPER_MAKING_INTERVAL and paperRecipes data.
      final willow = recipe('Paper_Willow_Logs');
      expect(willow.name, 'Willow Logs');
      expect(willow.maxDuration, const Duration(seconds: 5));
      expect(willow.xp, 4);
      expect(willow.unlockLevel, 1);
      expect(willow.recipe.inputs, {const MelvorId('melvorD:Willow_Logs'): 1});
      expect(willow.recipe.outputs, {const MelvorId('melvorAoD:Paper'): 4});
    });

    test('turns logs into paper and Cartography XP', () {
      // Cartography.paperMakingAction: baseQuantity Paper, baseExperience XP.
      final normal = recipe('Paper_Normal_Logs');
      final logs = aod.items.byId(const MelvorId('melvorD:Normal_Logs'));
      final paper = aod.items.byId(const MelvorId('melvorAoD:Paper'));
      final random = Random(1);
      final state = GlobalState.test(
        aod,
        inventory: Inventory.fromItems(aod.items, [ItemStack(logs, count: 3)]),
      ).startAction(normal, random: random);
      final builder = StateUpdateBuilder(state);
      // Long enough for every log, and then some.
      consumeTicks(builder, 5 * 50, random: random);
      final end = builder.build();

      expect(end.inventory.countOfItem(logs), 0);
      expect(end.inventory.countOfItem(paper), 6);
      expect(end.skillState(Skill.cartography).xp, 6);
      expect(end.activeActivity, isNull);
    });

    test('needs Atlas of Discovery', () {
      final base = GlobalState.test(testRegistries);
      expect(base.isSkillUnlocked(Skill.cartography), isFalse);
    });
  });
}
