import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Into the Abyss's abyssal Cooking recipes (cooking.js): realm-scoped,
/// gated on level 99 and an abyssal level, granting abyssal XP only.
void main() {
  late Registries abyss;
  late CookingAction crimsonBiter;

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    crimsonBiter =
        abyss.actionById(
              ActionId(
                Skill.cooking.id,
                const MelvorId('melvorItA:Crimson_Biter'),
              ),
            )
            as CookingAction;
  });

  /// A cook at level 99 with the Abyssal realm open.
  GlobalState abyssalCook() => GlobalState.test(
    abyss,
    skillStates: {
      Skill.cooking: SkillState(xp: startXpForLevel(99), masteryPoolXp: 0),
    },
    dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
  );

  test('abyssal recipes load with Into the Abyss only', () {
    expect(
      testRegistries.cooking.actions.where(
        (a) => a.placement.realm != Realm.melvor,
      ),
      isEmpty,
    );
    expect(crimsonBiter.placement.realm, Realm.abyssal);
    expect(crimsonBiter.placement.abyssalLevel, 1);
    expect(crimsonBiter.placement.abyssalXp, 3710);
    expect(crimsonBiter.xp, 0);
    expect(crimsonBiter.unlockLevel, 99);
    expect(abyssalCook().realmsForSkill(Skill.cooking), [
      Realm.melvor,
      Realm.abyssal,
    ]);
  });

  test('needs level 99 and its abyssal level', () {
    expect(abyssalCook().meetsLevelRequirements(crimsonBiter), isTrue);
    expect(GlobalState.test(abyss).meetsLevelRequirements(crimsonBiter), false);
  });

  test('cooking one grants abyssal XP and abyssal mastery', () {
    final raw = abyss.items.byId(const MelvorId('melvorItA:Raw_Crimson_Biter'));
    var state = abyssalCook();
    state = state.copyWith(
      cooking: state.cooking.withAreaState(
        CookingArea.fire,
        CookingAreaState(recipeId: crimsonBiter.id),
      ),
      inventory: state.inventory.adding(ItemStack(raw, count: 20)),
    );
    final random = Random(1);
    state = state.startAction(crimsonBiter, random: random);
    final builder = StateUpdateBuilder(state);
    consumeTicks(
      builder,
      3 * ticksFromDuration(crimsonBiter.maxDuration),
      random: random,
    );
    final after = builder.build();
    final skill = after.skillState(Skill.cooking);
    expect(skill.xp, startXpForLevel(99), reason: 'no normal XP');
    expect(skill.abyssalXp, greaterThan(0));
    expect(skill.masteryPoolXpIn(Realm.abyssal), greaterThan(0));
    expect(skill.masteryPoolXp, 0);
    expect(after.actionState(crimsonBiter.id).masteryXp, greaterThan(0));
  });
}
