import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/thieving_modifiers.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

/// A Random whose nextDouble always returns [_value]; nextInt returns 0.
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

/// A Random whose rolls all come out highest: nextDouble 0.99, and nextInt
/// its largest value.
class _MaxRandom implements Random {
  @override
  double nextDouble() => 0.99;

  @override
  int nextInt(int max) => max - 1;

  @override
  bool nextBool() => true;
}

void main() {
  late ThievingAction man;
  late ThievingAction king;
  late ThievingAction miner;
  late ThievingAction farmer;

  setUpAll(() async {
    await loadTestRegistries();
    man = testRegistries.thievingAction('Man');
    king = testRegistries.thievingAction('King');
    miner = testRegistries.thievingAction('Miner');
    farmer = testRegistries.thievingAction('Bob the Farmer');
  });

  /// Thieving high enough to pickpocket the King.
  const thieving99 = {
    Skill.thieving: SkillState(xp: 13034431, masteryPoolXp: 0),
  };

  GlobalState stateWith(Map<String, num> modifier) {
    final entry = modifier.entries.single;
    return GlobalState.test(
      testRegistries,
      skillStates: thieving99,
      equipment: ringWithModifier(entry.key, entry.value),
    );
  }

  /// Pickpockets [action] once; [roll] drives every random draw.
  StateUpdateBuilder pickpocket(
    ThievingAction action,
    GlobalState state,
    double roll,
  ) {
    final builder = StateUpdateBuilder(
      state.startAction(action, random: Random(0)),
    );
    completeThievingAction(builder, action, _FixedRandom(roll));
    return builder;
  }

  // Melvor (thieving2.js, getMinCurrencyRoll): the gold roll is at least
  // max(1, floor(max * minThievingCurrencyGain / 100)).
  group('minThievingCurrencyGain', () {
    test('raises the floor of the gold roll', () {
      final gp = man.currencyDrops.single;
      int roll({int minPercent = 0}) => ThievingAction.rollCurrency(
        gp,
        _FixedRandom(0),
        minPercent: minPercent,
      );
      expect(roll(), 1);
      expect(roll(minPercent: 50), 50);
      expect(roll(minPercent: 100), gp.amount);
    });

    test('a successful pickpocket pays at least the floor', () {
      final state = stateWith({'minThievingCurrencyGain': 100});
      final builder = pickpocket(man, state, 0);
      expect(
        builder.state.gp,
        greaterThanOrEqualTo(man.maxCurrency(Currency.gp)),
      );
    });
  });

  // Melvor (modifyCurrencyReward): the flat bonus is added before the
  // currencyGain percentage scales the total.
  group('flatThievingCurrencyGain', () {
    test('adds gold to every successful pickpocket', () {
      final base = pickpocket(
        man,
        GlobalState.test(testRegistries, skillStates: thieving99),
        0,
      ).state.gp;
      final state = stateWith({'flatThievingCurrencyGain': 25});
      expect(pickpocket(man, state, 0).state.gp, base + 25);
    });

    test('thievingCurrencyReward applies flat before the percentage', () {
      final modifiers = StubModifierProvider({
        'flatThievingCurrencyGain': 20,
        'currencyGain': 50,
      });
      expect(
        thievingCurrencyReward(modifiers, man, 80, currency: Currency.gp),
        150,
      );
    });
  });

  // Melvor (Skill.modifyCurrencyReward): currencyGain is queried with the
  // rewarded currency's modQuery, so an entry scoped to another currency
  // (an abyssal or slayer bonus) never raises GP.
  group('currency scope', () {
    int goldWith(ModifierScope scope) {
      final state = GlobalState.test(
        testRegistries,
        equipment: ringWithModifier('currencyGain', 100, scope: scope),
      );
      return pickpocket(man, state, 0).state.gp;
    }

    test('a currencyGain for another currency leaves GP alone', () {
      final base = goldWith(const ModifierScope());
      final none = pickpocket(man, GlobalState.test(testRegistries), 0);
      expect(base, greaterThan(none.state.gp));
      expect(
        goldWith(ModifierScope(currencyId: Currency.slayerCoins.id)),
        none.state.gp,
      );
      expect(
        goldWith(ModifierScope(currencyId: Currency.abyssalPieces.id)),
        none.state.gp,
      );
      expect(goldWith(ModifierScope(currencyId: Currency.gp.id)), base);
    });
  });

  // Thieving.addJesterHatGP: with the Jester's Hat worn, each area or NPC
  // unique drop also pays rollInteger(50, 300)% of its GP sale price.
  group("Jester's Hat", () {
    test('pays GP for each unique drop', () {
      final hat = testItems.byId(jestersHatId);
      // Without the hat, a ring gives the same -75 stealth, so only the
      // hat's GP differs.
      final sameStealth = ringWithModifier('thievingStealth', -75);
      GlobalState thief({required bool wearsHat}) => GlobalState.test(
        testRegistries,
        skillStates: thieving99,
        equipment: Equipment(
          foodSlots: const [null, null, null],
          selectedFoodSlot: 0,
          gearSlots: wearsHat
              ? {EquipmentSlot.helmet: hat}
              : sameStealth.gearSlots,
        ),
      );
      // Every draw is 0: the pickpocket succeeds, every unique drops and
      // the hat's roll is its lowest, 50%.
      final without = pickpocket(man, thief(wearsHat: false), 0).state.gp;
      final withHat = pickpocket(man, thief(wearsHat: true), 0).state.gp;
      final uniques = testRegistries.drops
          .allDropsForAction(man, const NoSelectedRecipe())
          .map(
            (drop) => switch (drop) {
              ThievingAreaDrop(:final itemId) => itemId,
              ThievingUniqueDrop(:final itemId) => itemId,
              _ => null,
            },
          )
          .nonNulls
          .map(testItems.byId)
          .where((item) => item.sellsForCurrency == Currency.gp);
      // Each payout goes through Thieving.modifyCurrencyReward.
      final modifiers = thief(wearsHat: true).createActionModifierProvider(
        man,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      );
      final expected = uniques.fold(
        0,
        (sum, item) =>
            sum +
            thievingCurrencyReward(
              modifiers,
              man,
              item.sellsFor * 50 ~/ 100,
              currency: Currency.gp,
            ),
      );
      expect(expected, greaterThan(0));
      expect(withHat - without, expected);
    });
  });

  // Melvor (Thieving.actionRewards, stunned): damage is zeroed but the player
  // is still stunned.
  group('ignoreThievingDamage', () {
    test('a failure deals damage without the modifier', () {
      final state = GlobalState.test(testRegistries, skillStates: thieving99);
      final builder = pickpocket(king, state, 0.99);
      expect(builder.state.playerHp, lessThan(state.playerHp));
      expect(builder.state.isStunned, isTrue);
    });

    test('a failure still stuns but costs no HP', () {
      final state = stateWith({'ignoreThievingDamage': 1});
      final builder = pickpocket(king, state, 0.99);
      expect(builder.state.playerHp, state.playerHp);
      expect(builder.state.isStunned, isTrue);
    });

    // ignoreThievingDamageChance rolls the same way, per failure.
    test('ignoreThievingDamageChance can spare the damage', () {
      // Every draw is 0.99: the failure roll fails and a 100% chance
      // (0.99 * 100 < 100) ignores the damage.
      final spared = stateWith({'ignoreThievingDamageChance': 100});
      final builder = pickpocket(king, spared, 0.99);
      expect(builder.state.playerHp, spared.playerHp);
      expect(builder.state.isStunned, isTrue);

      // A 50% chance misses the 99 roll, so the damage lands.
      final unlucky = stateWith({'ignoreThievingDamageChance': 50});
      expect(
        pickpocket(king, unlucky, 0.99).state.playerHp,
        lessThan(unlucky.playerHp),
      );
    });
  });

  // Melvor (Thieving.actionRewards, stunned): a Melvor-realm NPC's damage is
  // lowered by the player's Normal damage reduction, rounded down.
  group('thievingStunDamage', () {
    test('damage reduction lowers the stun damage', () {
      final plain = GlobalState.test(testRegistries);
      expect(thievingStunDamage(plain, king, _MaxRandom()), king.maxHit(10));
      final armoured = GlobalState.test(
        testRegistries,
        equipment: ringWithModifier('flatResistance', 50),
      );
      expect(
        thievingStunDamage(armoured, king, _MaxRandom()),
        king.maxHit(10) ~/ 2,
      );
    });

    test('a failed pickpocket deals the reduced damage', () {
      // Hitpoints 99, so the hit can't kill.
      final state = GlobalState.test(
        testRegistries,
        skillStates: {
          ...thieving99,
          Skill.hitpoints: const SkillState(xp: 13034431, masteryPoolXp: 0),
        },
        equipment: ringWithModifier('flatResistance', 50),
      );
      final builder = StateUpdateBuilder(
        state.startAction(king, random: Random(0)),
      );
      completeThievingAction(builder, king, _MaxRandom());
      expect(state.playerHp - builder.state.playerHp, king.maxHit(10) ~/ 2);
    });
  });

  // Melvor (Thieving.preAction): a failed attempt can avoid the stun, which
  // means no damage either.
  group('thievingStunAvoidanceChance', () {
    test('a failed pickpocket that avoids the stun does nothing', () {
      final state = stateWith({'thievingStunAvoidanceChance': 100});
      final builder = pickpocket(king, state, 0.99);
      expect(builder.state.playerHp, state.playerHp);
      expect(builder.state.isStunned, isFalse);
    });

    test('a roll above the chance still stuns', () {
      final state = stateWith({'thievingStunAvoidanceChance': 10});
      final builder = pickpocket(king, state, 0.99);
      expect(builder.state.isStunned, isTrue);
    });
  });

  // Melvor (Thieving.getStunInterval): 3000ms scaled by the modifier, rounded
  // down to a tick, at least 250ms.
  group('thievingStunInterval', () {
    test('lengthens and shortens the stun', () {
      const none = StunnedState.fresh();
      expect(none.stun().ticksRemaining, 30);
      expect(none.stun(intervalPercent: 100).ticksRemaining, 60);
      expect(none.stun(intervalPercent: -50).ticksRemaining, 15);
    });

    test('never drops below 250ms', () {
      expect(
        const StunnedState.fresh().stun(intervalPercent: -99).ticksRemaining,
        3,
      );
    });

    test('applies to the stun a failed pickpocket causes', () {
      final state = stateWith({'thievingStunInterval': 100});
      expect(pickpocket(king, state, 0.99).state.stunned.ticksRemaining, 60);
    });
  });

  // Melvor (Thieving.areaUniqueChance): (0.2% + thievingAreaUniqueChance) *
  // (1 + thievingAreaUniqueChancePercent / 100).
  group('area unique drop chance', () {
    const crate = MelvorId('melvorF:Crate_Of_Basic_Supplies');
    late ThievingAction golbin;

    setUpAll(() => golbin = testRegistries.thievingAction('Golbin'));

    int crates(Map<String, num> modifiers, double roll) {
      final builder = StateUpdateBuilder(
        GlobalState.test(testRegistries, skillStates: thieving99),
      );
      rollAndCollectDrops(
        builder,
        golbin,
        StubModifierProvider(modifiers),
        _FixedRandom(roll),
        const NoSelectedRecipe(),
      );
      return builder.state.inventory.countById(crate);
    }

    test('is 0.2% to start with', () {
      expect(crates({}, 0.0019), 1);
      expect(crates({}, 0.0021), 0);
    });

    test('thievingAreaUniqueChance adds percentage points', () {
      expect(crates({'thievingAreaUniqueChance': 1}, 0.011), 1);
      expect(crates({'thievingAreaUniqueChance': 1}, 0.013), 0);
    });

    test('thievingAreaUniqueChancePercent scales the chance', () {
      // 0.2% * (1 + 900 / 100) = 2%.
      expect(crates({'thievingAreaUniqueChancePercent': 900}, 0.019), 1);
      expect(crates({'thievingAreaUniqueChancePercent': 900}, 0.021), 0);
    });
  });

  group('common drop modifiers', () {
    StateUpdateBuilder steal(ThievingAction action, Map<String, num> mods) {
      final builder = StateUpdateBuilder(
        GlobalState.test(testRegistries, skillStates: thieving99),
      );
      rollAndCollectDrops(
        builder,
        action,
        StubModifierProvider(mods),
        _FixedRandom(0),
        const NoSelectedRecipe(),
      );
      return builder;
    }

    // The first loot table entry, which a roll of 0 selects.
    ItemStack firstLoot(ThievingAction action) {
      final loot = action.dropTable! as ThievingLootDrop;
      return loot.roll(testItems, _FixedRandom(0))!;
    }

    test('thievingAutoSellPrice sells the drop instead of giving it', () {
      final loot = firstLoot(miner);
      final plain = steal(miner, {});
      expect(plain.state.inventory.countOfItem(loot.item), 1);
      expect(plain.state.gp, 0);

      final sold = steal(miner, {'thievingAutoSellPrice': 15});
      expect(sold.state.inventory.countOfItem(loot.item), 0);
      expect(sold.state.gp, loot.item.sellsFor * 15);
    });

    // Thieving.actionRewards: (quantity + bonus) * multiplier plus
    // flatAdditionalThievingCommonDropQuantity, unless the drop is sold.
    test('flatAdditionalThievingCommonDropQuantity adds to the drop', () {
      final loot = firstLoot(miner);
      final more = steal(miner, {
        'flatAdditionalThievingCommonDropQuantity': 3,
      });
      expect(more.state.inventory.countOfItem(loot.item), loot.count + 3);

      final sold = steal(miner, {
        'flatAdditionalThievingCommonDropQuantity': 3,
        'thievingAutoSellPrice': 15,
      });
      expect(sold.state.inventory.countOfItem(loot.item), 0);
      expect(sold.state.gp, loot.item.sellsFor * 15);
    });

    test('thievingMinerRandomBarChance adds a bar to the Miner drop', () {
      final bars = testRegistries.smithing.bars;
      final withBar = steal(miner, {'thievingMinerRandomBarChance': 100});
      expect(withBar.state.inventory.countById(bars.first), 1);

      expect(steal(miner, {}).state.inventory.countById(bars.first), 0);
      // Other NPCs never get the bar.
      final goblinLoot = steal(man, {'thievingMinerRandomBarChance': 100});
      expect(goblinLoot.state.inventory.countById(bars.first), 0);
    });

    test('thievingFarmerHerbSackChance adds a Herb Sack to Bob drops', () {
      final withSack = steal(farmer, {'thievingFarmerHerbSackChance': 100});
      expect(withSack.state.inventory.countById(herbSackItemId), 1);
      expect(steal(farmer, {}).state.inventory.countById(herbSackItemId), 0);
      final other = steal(miner, {'thievingFarmerHerbSackChance': 100});
      expect(other.state.inventory.countById(herbSackItemId), 0);
    });
  });

  // Thieving.actionRewards (thieving2.js): the Leprechaun synergies.
  group('Leprechaun synergies', () {
    late ThievingAction lumberjack;
    late ThievingAction fisherman;

    setUpAll(() {
      lumberjack = testRegistries.thievingAction('Lumberjack');
      fisherman = testRegistries.thievingAction('Fisherman');
    });

    PickpocketRewards roll(
      ThievingAction action,
      Map<String, num> mods, {
      int nextInt = 0,
    }) => PickpocketRewards.roll(
      StubModifierProvider(mods),
      action,
      _IntRandom(nextInt),
    );

    test('Leprechaun + Devil: double gold, quadruple items or nothing', () {
      const devil = {'summoningSynergy_Leprechaun_Devil': 1};
      final gold = roll(man, devil, nextInt: 49);
      expect(gold.goldMultiplier, 2);
      expect(gold.itemMultiplier, 1);
      final items = roll(man, devil, nextInt: 50);
      expect(items.goldMultiplier, 1);
      expect(items.itemMultiplier, 4);
      final nothing = roll(man, devil, nextInt: 85);
      expect(nothing.givesGold, isFalse);
      expect(nothing.givesItems, isFalse);
      expect(roll(man, const {}).leavesItems, isTrue);
    });

    test('Ent + Leprechaun: the Lumberjack gives Bird Nests, no gold', () {
      const ent = {'summoningSynergy_Ent_Leprechaun': 3};
      final rewards = roll(lumberjack, ent);
      expect(rewards.birdNests, 3);
      expect(rewards.givesGold, isFalse);
      expect(roll(man, ent).birdNests, 0);
    });

    test('Octopus + Leprechaun: +2 base items from the Fisherman', () {
      const octopus = {'summoningSynergy_Octopus_Leprechaun': 50};
      expect(roll(fisherman, octopus).baseQuantityBonus, 2);
      expect(roll(man, octopus).baseQuantityBonus, 0);
      final stack = ItemStack(testItems.byName('Bird Nest'), count: 1);
      // (1 + 2) * 4 for a Fisherman pickpocket with quadrupled items.
      expect(
        const PickpocketRewards(
          baseQuantityBonus: 2,
          itemMultiplier: 4,
        ).apply(stack).count,
        12,
      );
    });

    test('Octopus + Leprechaun slows the Fisherman by its percent', () {
      final state = GlobalState.test(testRegistries);
      final base = ticksFromDuration(fisherman.meanDuration);
      final mods = StubModifierProvider({
        'summoningSynergy_Octopus_Leprechaun': 50,
      });
      expect(
        state.intervalWithModifiers(fisherman, base, mods),
        (base * 1.5).round(),
      );
      expect(state.intervalWithModifiers(man, base, mods), base);
    });

    test('a pickpocket that rolls nothing gives no gold or items', () {
      final state = stateWith({'summoningSynergy_Leprechaun_Devil': 1});
      final builder = StateUpdateBuilder(
        state.startAction(miner, random: Random(0)),
      );
      // nextDouble 0 succeeds; nextInt 99 is the 15% "nothing".
      completeThievingAction(builder, miner, _IntRandom(99));
      expect(builder.state.gp, 0);
      // Only the skill-wide rewards (Thieving.addCommonRewards) remain:
      // nothing from the Miner's loot table.
      final loot = (miner.dropTable! as ThievingLootDrop).roll(
        testItems,
        _FixedRandom(0),
      )!;
      final plain = StateUpdateBuilder(
        stateWith({
          'ignoreThievingDamage': 0,
        }).startAction(miner, random: Random(0)),
      );
      completeThievingAction(plain, miner, _IntRandom(99));
      expect(plain.state.inventory.countOfItem(loot.item), greaterThan(0));
      expect(builder.state.inventory.countOfItem(loot.item), 0);
      expect(builder.state.skillState(Skill.thieving).xp, greaterThan(0));
    });

    test('the Lumberjack pays Bird Nests for gold', () {
      final state = stateWith({'summoningSynergy_Ent_Leprechaun': 2});
      final builder = StateUpdateBuilder(
        state.startAction(lumberjack, random: Random(0)),
      );
      completeThievingAction(builder, lumberjack, _IntRandom(0));
      expect(builder.state.gp, 0);
      expect(builder.state.inventory.countById(birdNestItemId), 2);
    });
  });
}

/// A Random whose nextDouble is 0 and nextInt is [value] (below max).
class _IntRandom implements Random {
  _IntRandom(this.value);

  final int value;

  @override
  double nextDouble() => 0;

  @override
  int nextInt(int max) => min(value, max - 1);

  @override
  bool nextBool() => false;
}
