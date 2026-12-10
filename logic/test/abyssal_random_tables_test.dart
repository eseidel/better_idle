import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A Random whose nextDouble always returns [_value].
class _FixedRandom implements Random {
  _FixedRandom(this._value);

  final double _value;

  @override
  double nextDouble() => _value;

  @override
  int nextInt(int max) => 0;

  @override
  bool nextBool() => false;
}

/// Into the Abyss's random item tables: abyssal gems, fragments and
/// firemaking oils. Abyssal rocks roll the abyssal gem table
/// (rockTicking.js, `Mining.getRockAbyssalGemChance`,
/// `addRandomAbyssalGemReward`) and every skill action rolls all three on
/// their modifiers (skill.js, `Skill.rollForAdditionalItems`).
void main() {
  late Registries abyss;
  late Set<MelvorId> abyssalGems;
  late Set<MelvorId> fragments;
  late Set<MelvorId> oils;

  Set<MelvorId> idsOf(DropTable? table) => {
    for (final entry in table!.entries) entry.itemID,
  };

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    abyssalGems = idsOf(abyss.drops.randomAbyssalGems);
    fragments = idsOf(abyss.drops.randomFragments);
    oils = idsOf(abyss.drops.randomFiremakingOils);
  });

  MiningAction rock(String id) => abyss.mining.byId(MelvorId(id))!;

  /// Completes [action] once with [modifiers] and every roll at [roll].
  StateUpdateBuilder complete(
    SkillAction action,
    ModifierAccessors modifiers, {
    double roll = 0.5,
  }) {
    final builder = StateUpdateBuilder(GlobalState.test(abyss));
    rollAndCollectDrops(
      builder,
      action,
      modifiers,
      _FixedRandom(roll),
      const NoSelectedRecipe(),
    );
    return builder;
  }

  int countOf(StateUpdateBuilder builder, Set<MelvorId> ids) =>
      ids.fold(0, (sum, id) => sum + builder.state.inventory.countById(id));

  test('the tables load from the Into the Abyss data', () {
    expect(abyssalGems, {
      const MelvorId('melvorItA:Nightopal'),
      const MelvorId('melvorItA:Shadowpearl'),
      const MelvorId('melvorItA:Moonstone'),
      const MelvorId('melvorItA:Voidheart'),
    });
    expect(fragments, contains(const MelvorId('melvorItA:Obsidian_Fragment')));
    expect(oils, contains(const MelvorId('melvorItA:Abyssal_Firemaking_Oil')));
  });

  test('the base game has none of them', () async {
    await loadTestRegistries();
    expect(testDrops.randomAbyssalGems, isNull);
    expect(testDrops.randomFragments, isNull);
    expect(testDrops.randomFiremakingOils, isNull);
  });

  group('an abyssal rock', () {
    test('abyssal ores and outcrops have a 1% abyssal gem chance', () {
      expect(rock('melvorItA:Abyssium_Ore').abyssalGemChancePercent, 1);
      expect(rock('melvorItA:Obsidian_Outcrop').abyssalGemChancePercent, 1);
      expect(rock('melvorItA:Nightopal').abyssalGemChancePercent, isNull);
      expect(rock('melvorD:Copper_Ore').abyssalGemChancePercent, isNull);
    });

    test('rarely gives an abyssal gem without modifiers', () {
      final abyssium = rock('melvorItA:Abyssium_Ore');
      expect(
        countOf(complete(abyssium, StubModifierProvider()), abyssalGems),
        0,
      );
      // A roll under the 1% chance finds one.
      expect(
        countOf(
          complete(abyssium, StubModifierProvider(), roll: 0.005),
          abyssalGems,
        ),
        1,
      );
    });

    test('abyssalGemChance adds percentage points to the rock chance', () {
      final abyssium = rock('melvorItA:Abyssium_Ore');
      // 1% + 49% is under a 0.5 roll; 1% + 50% is over it.
      expect(
        countOf(
          complete(abyssium, StubModifierProvider({'abyssalGemChance': 49})),
          abyssalGems,
        ),
        0,
      );
      expect(
        countOf(
          complete(abyssium, StubModifierProvider({'abyssalGemChance': 50})),
          abyssalGems,
        ),
        1,
      );
    });

    test('additionalAbyssalGemChance makes it two gems', () {
      final builder = complete(
        rock('melvorItA:Abyssium_Ore'),
        StubModifierProvider({
          'abyssalGemChance': 99,
          'additionalAbyssalGemChance': 100,
        }),
      );
      expect(countOf(builder, abyssalGems), 2);
    });

    test('a Melvor rock never gives one', () {
      expect(
        countOf(
          complete(
            rock('melvorD:Copper_Ore'),
            StubModifierProvider({'abyssalGemChance': 100}),
          ),
          abyssalGems,
        ),
        0,
      );
    });
  });

  group('additional random items on any skill action', () {
    late SkillAction oak;
    setUpAll(() => oak = abyss.woodcuttingAction('Oak Tree'));

    test('nothing without the modifiers', () {
      final builder = complete(oak, StubModifierProvider(), roll: 0);
      expect(countOf(builder, abyssalGems), 0);
      expect(countOf(builder, fragments), 0);
      expect(countOf(builder, oils), 0);
    });

    test('additionalRandomAbyssalGemChance gives one abyssal gem', () {
      final builder = complete(
        oak,
        StubModifierProvider({'additionalRandomAbyssalGemChance': 60}),
      );
      expect(countOf(builder, abyssalGems), 1);
    });

    test('the per-interval chance scales with the action interval', () {
      final seconds = GlobalState.test(abyss).displayDurationSeconds(oak);
      // Just over and just under the 50% the roll needs.
      final over = 51 / seconds;
      final under = 49 / seconds;
      expect(
        countOf(
          complete(
            oak,
            StubModifierProvider({
              'additionalRandomAbyssalGemChancePerInterval': over,
            }),
          ),
          abyssalGems,
        ),
        1,
      );
      expect(
        countOf(
          complete(
            oak,
            StubModifierProvider({
              'additionalRandomAbyssalGemChancePerInterval': under,
            }),
          ),
          abyssalGems,
        ),
        0,
      );
    });

    test('additionalRandomFragmentChance gives one fragment', () {
      final builder = complete(
        oak,
        StubModifierProvider({'additionalRandomFragmentChance': 60}),
      );
      expect(countOf(builder, fragments), 1);
    });

    test('additionalRandomFiremakingOilChance gives one oil', () {
      final builder = complete(
        oak,
        StubModifierProvider({'additionalRandomFiremakingOilChance': 60}),
      );
      expect(countOf(builder, oils), 1);
    });

    // The Shadow Firemaking Oil and the abyssal mastery pool bonus scope the
    // chance to the Abyssal realm: an action in Melvor doesn't get it.
    test('a realm-scoped chance applies only in that realm', () {
      final state = GlobalState.test(
        abyss,
        equipment: ringWithModifier(
          'additionalRandomAbyssalGemChance',
          100,
          scope: ModifierScope(
            skillId: Skill.woodcutting.id,
            realmId: Realm.abyssal.id,
          ),
        ),
      );
      int gemsFrom(SkillAction tree) => countOf(
        complete(
          tree,
          state.createActionModifierProvider(
            tree,
            conditionContext: ConditionContext.empty,
            consumesOnType: null,
          ),
        ),
        abyssalGems,
      );
      expect(gemsFrom(oak), 0);
      expect(gemsFrom(abyss.woodcuttingAction('Abyssia Tree')), 1);
    });
  });
}
