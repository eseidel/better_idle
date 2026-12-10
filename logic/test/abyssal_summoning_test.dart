import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// Into the Abyss's abyssal familiars (summoning.js): realm-scoped tablets
/// gated on an abyssal level, some costing ItA currencies, whose marks are
/// found only by actions in their realm.
void main() {
  late Registries abyss;
  late SummoningAction abyssalEnt;
  late SummoningAction ent;

  setUpAll(() async {
    await loadTestRegistries();
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
    abyssalEnt = abyss.summoning.byId(const MelvorId('melvorItA:Abyssal_Ent'))!;
    ent = abyss.summoning.byId(const MelvorId('melvorF:Ent'))!;
  });

  test('abyssal familiars load with Into the Abyss only', () {
    expect(
      testRegistries.summoning.actions.where(
        (a) => a.placement.realm != Realm.melvor,
      ),
      isEmpty,
    );
    expect(abyssalEnt.placement.realm, Realm.abyssal);
    expect(abyssalEnt.placement.abyssalLevel, 5);
    expect(abyssalEnt.unlockLevel, 99);
    expect(abyssalEnt.placement.abyssalXp, greaterThan(0));
    expect(abyssalEnt.xp, 0);
  });

  // The Abyssal Leprechaun's data: currencyCosts [AbyssalPieces 5000].
  test('abyssal tablets can cost ItA currencies', () {
    final leprechaun = abyss.summoning.byId(
      const MelvorId('melvorItA:Abyssal_Leprechaun'),
    )!;
    expect(leprechaun.recipe.currencyCosts.costs, [
      const CurrencyStack(Currency.abyssalPieces, 5000),
    ]);
  });

  // Summoning.rollMarksForSkill(skill, interval, action.realm) rolls only
  // the marks of the action's realm; an abyssal mark needs its abyssal
  // level (rollForMark).
  group('marks are found in their own realm', () {
    GlobalState summoner({int abyssalLevel = 1}) => GlobalState.test(
      abyss,
      skillStates: {
        Skill.summoning: SkillState(
          xp: startXpForLevel(99),
          masteryPoolXp: 0,
          abyssalXp: startXpForAbyssalLevel(abyssalLevel),
        ),
      },
      dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
    );

    Map<String, int> marksAfterOneChop(GlobalState state, Realm realm) {
      final tree = abyss.woodcutting.actions.firstWhere(
        (t) => t.placement.realm == realm,
      );
      final builder = StateUpdateBuilder(state);
      // A roll of 0 finds every mark that may roll.
      completeAction(builder, tree, random: FixedRandom(0));
      final summoning = builder.build().summoning;
      return {
        for (final familiar in [ent, abyssalEnt])
          familiar.id.localId.localId: summoning.marksFor(familiar.productId),
      };
    }

    test('a Melvor tree finds only the Ent mark', () {
      expect(marksAfterOneChop(summoner(abyssalLevel: 5), Realm.melvor), {
        'Ent': 1,
        'Abyssal_Ent': 0,
      });
    });

    test('an abyssal tree finds only the Abyssal Ent mark', () {
      expect(marksAfterOneChop(summoner(abyssalLevel: 5), Realm.abyssal), {
        'Ent': 0,
        'Abyssal_Ent': 1,
      });
    });

    test('below its abyssal level the abyssal mark is not found', () {
      expect(marksAfterOneChop(summoner(), Realm.abyssal), {
        'Ent': 0,
        'Abyssal_Ent': 0,
      });
    });
  });
}
