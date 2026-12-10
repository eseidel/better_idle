import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/thieving_modifiers.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A Random that returns [intValue] (below max) for every int and
/// [doubleValue] for every double.
class _ConstRandom implements Random {
  _ConstRandom({this.intValue = 0, this.doubleValue = 0});

  final int intValue;
  final double doubleValue;

  @override
  double nextDouble() => doubleValue;

  @override
  int nextInt(int max) => min(intValue, max - 1);

  @override
  bool nextBool() => false;
}

/// A Random that fails the test if anything is drawn.
class _NoDraws implements Random {
  @override
  double nextDouble() => throw StateError('drew a double');

  @override
  int nextInt(int max) => throw StateError('drew an int');

  @override
  bool nextBool() => throw StateError('drew a bool');
}

/// Into the Abyss's Thieving and Harvesting modifiers from Summoning
/// synergies (thieving2.js `Thieving.actionRewards`, harvesting.js
/// `Harvesting.actionRewards`).
void main() {
  late Registries abyss;

  setUpAll(() async {
    abyss = await loadCachedRegistries(expansions: {Expansion.intoTheAbyss});
  });

  ThievingAction npc(String id) => abyss.thieving.byId(MelvorId(id))!;

  group('Abyssal Leprechaun + Devil', () {
    // ABYSSAL_LEPRECHAUN_DEVIL_TABLE: 50 double AP, 35 quadruple items,
    // 15 neither AP nor items. It is checked before Leprechaun + Devil.
    PickpocketRewards roll(int value, {bool alsoPlainDevil = false}) =>
        PickpocketRewards.roll(
          StubModifierProvider({
            'summoningSynergy_Abyssal_Leprechaun_Devil': 1,
            if (alsoPlainDevil) 'summoningSynergy_Leprechaun_Devil': 1,
          }),
          npc('melvorItA:TurnedMan'),
          _ConstRandom(intValue: value),
        );

    test('doubles Abyssal Pieces, not gold', () {
      final rewards = roll(49);
      expect(rewards.currencyMultiplier(Currency.abyssalPieces), 2);
      expect(rewards.currencyMultiplier(Currency.gp), 1);
      expect(rewards.itemMultiplier, 1);
    });

    test('quadruples the items', () {
      final rewards = roll(50);
      expect(rewards.itemMultiplier, 4);
      expect(rewards.currencyMultiplier(Currency.abyssalPieces), 1);
    });

    test('or gives neither Abyssal Pieces nor items, but gold', () {
      final rewards = roll(85);
      expect(rewards.givesItems, isFalse);
      expect(rewards.currencyMultiplier(Currency.abyssalPieces), 0);
      expect(rewards.currencyMultiplier(Currency.gp), 1);
    });

    test('takes the place of Leprechaun + Devil', () {
      final rewards = roll(49, alsoPlainDevil: true);
      expect(rewards.currencyMultiplier(Currency.gp), 1);
      expect(rewards.currencyMultiplier(Currency.abyssalPieces), 2);
    });
  });

  group('abyssal thieving loot', () {
    StateUpdateBuilder builder() => StateUpdateBuilder(GlobalState.test(abyss));

    test('flatDrakeNestsFromThievingTreant adds to the Treant nests', () {
      final treant = npc('melvorItA:BlightedTreant');
      final nest = ItemStack(abyss.items.byId(shadowDrakeNestItemId), count: 1);
      final modifiers = StubModifierProvider({
        'flatDrakeNestsFromThievingTreant': 2,
      });
      expect(
        applyThievingLoot(
          builder(),
          treant,
          nest,
          modifiers,
          _NoDraws(),
        ).item?.count,
        3,
      );
      // Other NPCs' nests are unchanged.
      expect(
        applyThievingLoot(
          builder(),
          npc('melvorItA:BlightedDryad'),
          nest,
          modifiers,
          _NoDraws(),
        ).item?.count,
        1,
      );
    });

    test('randomBarThievingWitheringRuinsChance adds an abyssal bar', () {
      final bars = abyss.smithing.abyssalBars;
      expect(bars, isNotEmpty);
      expect(bars, isNot(contains(abyss.smithing.bars.first)));
      final golem = npc('melvorItA:WitheringGolem');
      final loot = ItemStack(abyss.items.byId(bars.last), count: 1);
      final modifiers = StubModifierProvider({
        'randomBarThievingWitheringRuinsChance': 50,
      });
      final b = builder();
      applyThievingLoot(b, golem, loot, modifiers, _ConstRandom());
      expect(b.state.inventory.countById(bars.first), 1);

      // A missed roll, or another area, gives none.
      final missed = builder();
      applyThievingLoot(
        missed,
        golem,
        loot,
        modifiers,
        _ConstRandom(doubleValue: 0.5),
      );
      expect(missed.state.inventory.countById(bars.first), 0);
      final elsewhere = builder();
      applyThievingLoot(
        elsewhere,
        npc('melvorItA:TurnedMan'),
        loot,
        modifiers,
        _ConstRandom(),
      );
      expect(elsewhere.state.inventory.countById(bars.first), 0);
    });
  });

  group('Imp + Devil', () {
    // Harvesting.IMP_DEVIL_TABLE: 5 unchanged, 25 no items, 30 triple
    // items, 40 Abyssal Pieces.
    ImpDevilResult roll(int value) => ImpDevilResult.roll(
      StubModifierProvider({'summoningSynergy_Imp_Devil': 1}),
      _ConstRandom(intValue: value),
    );

    test('rolls its table', () {
      expect(roll(4), ImpDevilResult.unchanged);
      expect(roll(5), ImpDevilResult.noItems);
      expect(roll(29), ImpDevilResult.noItems);
      expect(roll(30), ImpDevilResult.tripleItems);
      expect(roll(59), ImpDevilResult.tripleItems);
      expect(roll(60), ImpDevilResult.abyssalPieces);
      expect(roll(99), ImpDevilResult.abyssalPieces);
    });

    test('draws nothing without the synergy', () {
      expect(
        ImpDevilResult.roll(StubModifierProvider(), _NoDraws()),
        ImpDevilResult.unchanged,
      );
    });
  });

  group('harvesting rewards', () {
    late HarvestingVein vein;
    setUpAll(() {
      vein = abyss.harvesting.byId(const MelvorId('melvorItA:Abyssal_Vein'))!;
    });

    /// Harvests [vein] once wearing [equipment], every int roll [intValue]
    /// and every double roll 0.99 (no doubling, no unique product).
    GlobalState harvestOnce(Equipment equipment, {int intValue = 0}) {
      final builder = StateUpdateBuilder(
        GlobalState.test(
          abyss,
          equipment: equipment,
          dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
        ),
      );
      completeHarvest(
        builder,
        vein,
        _ConstRandom(intValue: intValue, doubleValue: 0.99),
      );
      return builder.build();
    }

    int products(GlobalState state) => state.inventory.items
        .where((s) => s.item.id != vein.uniqueProductId)
        .fold(0, (sum, s) => sum + s.count);

    test('Imp + Devil can withhold the items but not the XP', () {
      final plain = harvestOnce(const Equipment.empty(), intValue: 10);
      expect(products(plain), vein.baseQuantity);
      final devil = harvestOnce(
        ringWithModifier('summoningSynergy_Imp_Devil', 1),
        intValue: 10,
      );
      expect(products(devil), 0);
      expect(devil.skillState(Skill.harvesting).abyssalXp, greaterThan(0));
    });

    test('Imp + Devil can triple the items', () {
      final devil = harvestOnce(
        ringWithModifier('summoningSynergy_Imp_Devil', 1),
        intValue: 40,
      );
      expect(products(devil), 3 * vein.baseQuantity);
    });

    test('Imp + Devil can pay twice the Harvesting level in AP', () {
      final devil = harvestOnce(
        ringWithModifier('summoningSynergy_Imp_Devil', 1),
        intValue: 70,
      );
      final level = devil.skillState(Skill.harvesting).skillLevel;
      expect(devil.currency(Currency.abyssalPieces), 2 * level);
      expect(products(devil), vein.baseQuantity);
    });

    test('currencyFromHarvestingChanceBasedOnLevel pays 50 per abyssal '
        'level of the vein', () {
      final state = GlobalState.test(
        abyss,
        dungeonCompletions: {const MelvorId('melvorItA:Into_The_Abyss'): 1},
        equipment: ringWithModifier(
          'currencyFromHarvestingChanceBasedOnLevel',
          100,
          scope: ModifierScope(currencyId: Currency.abyssalPieces.id),
        ),
      );
      final builder = StateUpdateBuilder(state);
      completeHarvest(builder, vein, _ConstRandom(doubleValue: 0.99));
      expect(
        builder.state.currency(Currency.abyssalPieces),
        50 * vein.placement.abyssalLevel,
      );
      expect(builder.state.currency(Currency.gp), 0);
    });
  });
}
