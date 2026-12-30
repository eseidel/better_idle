import 'dart:math';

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

  // Summoning.addXPForTabletConsumption: a tablet with baseAbyssalExperience
  // grants getTabletConsumptionAXP = (abyssalLevel + 120) * abyssalLevel / 2
  // abyssal XP per charge, whatever the interval. The Abyssal Ent (abyssal
  // level 5, 0 base XP) consumes on Woodcutting actions.
  test('a used-up abyssal tablet grants abyssal Summoning XP', () {
    expect(summoningTabletAbyssalXp(5), 312.5);

    final state = GlobalState.test(
      abyss,
      skillStates: {
        Skill.summoning: SkillState(
          xp: startXpForLevel(99),
          masteryPoolXp: 0,
          abyssalXp: startXpForAbyssalLevel(5),
        ),
      },
      dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
    );
    final (equipment, _) = state.equipment.equipSummonTablet(
      abyss.items.byId(abyssalEnt.productId),
      EquipmentSlot.summon1,
      10,
    );
    final tree = abyss.woodcutting.actions.firstWhere(
      (t) => t.placement.realm == Realm.abyssal,
    );
    final builder = StateUpdateBuilder(state.copyWith(equipment: equipment))
      ..consumeSummonChargesForSkill(tree, Random(0));
    final after = builder.build();

    expect(after.equipment.summonCountInSlot(EquipmentSlot.summon1), 9);
    final summoning = after.skillState(Skill.summoning);
    // 312.5, kept fractional (Skill.addAbyssalXP doesn't round).
    expect(summoning.abyssalXp, startXpForAbyssalLevel(5) + 312.5);
    expect(summoning.xp, startXpForLevel(99), reason: 'no base XP');

    // Player.removeSummonCharge: the charge is spent, but gives no XP, while
    // the player deals Eternal damage.
    final eternal = StateUpdateBuilder(
      state.copyWith(
        equipment: equipment.copyWith(
          gearSlots: {
            ...equipment.gearSlots,
            EquipmentSlot.weapon: Item.test(
              'Eternal Sword',
              gp: 0,
              damageType: DamageType.eternal,
            ),
          },
        ),
      ),
    )..consumeSummonChargesForSkill(tree, Random(0));
    expect(eternal.state.equipment.summonCountInSlot(EquipmentSlot.summon1), 9);
    expect(
      eternal.state.skillState(Skill.summoning).abyssalXp,
      startXpForAbyssalLevel(5),
    );
  });

  // Player.removeSummonCharge fires SummonTabletUsed for each tablet charge
  // used, preserved or not; the Dark Summon Consumables are spent on it.
  test('a used tablet charge spends a Dark Summon Consumable', () {
    final dark = abyss.items.byId(
      const MelvorId('melvorItA:Dark_Summon_Consumable_I'),
    );
    expect(dark.consumesOn.single.type, ConsumesOnType.summonTabletUsed);

    final leprechaun = abyss.items.byName('Leprechaun');
    var state = GlobalState.test(abyss);
    final (withTablet, _) = state.equipment.equipSummonTablet(
      leprechaun,
      EquipmentSlot.summon1,
      10,
    );
    final (equipment, _) = withTablet.equipStackedItem(
      dark,
      EquipmentSlot.consumable,
      5,
    );
    state = state.copyWith(equipment: equipment);

    final man = abyss.thievingAction('Man');
    final builder = StateUpdateBuilder(state)
      ..consumeSummonChargesForSkill(man, Random(0));
    expect(
      builder.state.equipment.stackCountInSlot(EquipmentSlot.consumable),
      4,
    );

    // A tablet use that doesn't happen spends nothing.
    final unused = StateUpdateBuilder(state)
      ..consumeSummonChargesForSkill(man, Random(0), successful: false);
    expect(
      unused.state.equipment.stackCountInSlot(EquipmentSlot.consumable),
      5,
    );
  });
}
