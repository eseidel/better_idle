import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Into the Abyss's abyssal Smithing, Fletching, Crafting, Herblore and
/// Runecrafting recipes (artisanSkill.js): realm-scoped, gated on level 99 and an
/// abyssal level, granting abyssal XP and abyssal mastery only.
void main() {
  late Registries abyss;

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  /// One abyssal recipe per skill, and the XP Melvor's data gives it.
  final recipes = {
    Skill.smithing: ('melvorItA:Abyssium_Bar', 302),
    Skill.fletching: ('melvorItA:Abyssium_Arrows', 620),
    Skill.crafting: ('melvorItA:Abyssal_Leather_Boots', 928),
    Skill.herblore: ('melvorItA:Harvesters_Potion', 1340),
    Skill.runecrafting: ('melvorItA:Abyss_Rune', 664),
  };

  SkillAction recipe(Skill skill) =>
      abyss.actionById(ActionId(skill.id, MelvorId(recipes[skill]!.$1)))
          as SkillAction;

  /// A level 99 player in [skill] with the Abyssal realm open.
  GlobalState abyssalArtisan(Skill skill) => GlobalState.test(
    abyss,
    skillStates: {skill: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0)},
    dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
  );

  for (final skill in recipes.keys) {
    group('$skill', () {
      test('abyssal recipes load with Into the Abyss only', () {
        expect(
          testRegistries
              .actionsForSkill(skill)
              .where((a) => a.placement.realm != Realm.melvor),
          isEmpty,
        );
        final action = recipe(skill);
        expect(action.placement.realm, Realm.abyssal);
        expect(action.placement.abyssalLevel, 1);
        expect(action.placement.abyssalXp, recipes[skill]!.$2);
        expect(action.xp, 0);
        expect(action.unlockLevel, 99);
        expect(abyssalArtisan(skill).realmsForSkill(skill), [
          Realm.melvor,
          Realm.abyssal,
        ]);
      });

      test('needs level 99 and its abyssal level', () {
        final action = recipe(skill);
        expect(abyssalArtisan(skill).meetsLevelRequirements(action), isTrue);
        expect(GlobalState.test(abyss).meetsLevelRequirements(action), false);
      });

      test('making one grants abyssal XP and abyssal mastery', () {
        final action = recipe(skill);
        var state = abyssalArtisan(skill);
        for (final MapEntry(key: id, value: count)
            in action.recipe.inputs.entries) {
          state = state.copyWith(
            inventory: state.inventory.adding(
              ItemStack(abyss.items.byId(id), count: count * 5),
            ),
          );
        }
        final random = Random(1);
        state = state.startAction(action, random: random);
        final builder = StateUpdateBuilder(state);
        consumeTicks(
          builder,
          2 * ticksFromDuration(action.maxDuration),
          random: random,
        );
        final after = builder.build();
        final skillState = after.skillState(skill);
        expect(skillState.xp, startXpForLevel(99), reason: 'no normal XP');
        expect(skillState.abyssalXp, greaterThan(0));
        expect(skillState.masteryPoolXpIn(Realm.abyssal), greaterThan(0));
        expect(skillState.masteryPoolXp, 0);
        expect(after.actionState(action.id).masteryXp, greaterThan(0));
      });
    });
  }
}
