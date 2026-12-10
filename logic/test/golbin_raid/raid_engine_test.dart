import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

import '../test_helper.dart';

void main() {
  setUpAll(loadTestRegistries);

  GlobalState fresh({RaidDifficulty difficulty = RaidDifficulty.easy}) =>
      GlobalState.test(testRegistries).selectRaidDifficulty(difficulty);

  /// Plays [state]'s raid, taking the first offer at every choice, until it
  /// ends or [maxTicks] pass.
  GlobalState play(GlobalState state, Random random, {int maxTicks = 200000}) {
    var s = state;
    var ticks = 0;
    while (s.golbinRaid.run != null && ticks < maxTicks) {
      final run = s.golbinRaid.run!;
      switch (run.phase) {
        case RaidChoosingModifier():
          s = s.pickRaidModifier(0, random);
        case RaidChoosingCategory():
          s = s.chooseRaidCategory(RaidItemCategory.food, random);
        case RaidChoosingItem():
          s = s.takeRaidOffer(0);
        case RaidSpawning() || RaidFighting():
          s = s.advanceRaid(100, random);
          ticks += 100;
      }
    }
    return s;
  }

  group('starting a raid', () {
    test('equips the starting kit (RaidPlayer.setEquipmentToDefault)', () {
      final state = fresh().startRaid(Random(1));
      final run = state.golbinRaid.run!;
      final player = run.player;
      expect(player.weapon?.id, const MelvorId('melvorD:Bronze_Scimitar'));
      expect(
        player.gear[EquipmentSlot.quiver]?.id,
        const MelvorId('melvorD:Bronze_Arrows'),
      );
      expect(player.quiverCount, 200);
      expect(player.food?.item.id, const MelvorId('melvorD:Shrimp'));
      expect(player.food?.count, 10);
      expect(player.runes.values, everyElement(500));
      expect(run.difficulty, RaidDifficulty.easy);
      // Easy has no modifier picks, so the first golbin is on its way.
      expect(run.phase, isA<RaidSpawning>());
    });

    test('remembers the chosen difficulty', () {
      final state = fresh(difficulty: RaidDifficulty.hard);
      expect(state.golbinRaid.selectedDifficulty, RaidDifficulty.hard);
      final json = state.golbinRaid.toJson();
      expect(
        GolbinRaidState.fromJson(testItems, json).selectedDifficulty,
        RaidDifficulty.hard,
      );
    });

    test('attack style and spell carry over to later raids', () {
      final staff = testItems.byName('Staff of Air');
      final windStrike = testRegistries.spells.attackSpells.firstWhere(
        (spell) => spell.name == 'Wind Strike',
      );
      var state = fresh().startRaid(Random(1));
      state = state
          .setRaidAttackStyle(AttackStyle.block)
          .setRaidAttackSpell(windStrike);
      expect(state.raidAttackStyle(state.golbinRaid.run!), AttackStyle.block);

      // The next raid starts with both choices.
      state = state.fleeRaid().startRaid(Random(2));
      final run = state.golbinRaid.run!;
      expect(state.raidAttackStyle(run), AttackStyle.block);
      final magic = run.copyWith(player: run.player.equip(staff));
      expect(state.raidCastableSpells(magic), contains(windStrike));
      expect(state.raidAttackSpell(magic), windStrike);
      expect(state.raidCanAffordSpell(magic, windStrike), isTrue);

      final loaded = GolbinRaidState.fromJson(
        testItems,
        state.golbinRaid.toJson(),
      );
      expect(loaded.attackSpellId, windStrike.id);
      expect(loaded.attackStyleFor(CombatType.melee), AttackStyle.block);
      expect(loaded.attackStyleFor(CombatType.magic), AttackStyle.standard);
    });

    test('cannot start twice', () {
      final state = fresh().startRaid(Random(1));
      expect(() => state.startRaid(Random(1)), throwsStateError);
    });
  });

  group('modifier picks (RaidManager.selectRandomModifier)', () {
    test('medium opens with one positive then one negative pick', () {
      final random = Random(2);
      var state = fresh(difficulty: RaidDifficulty.medium).startRaid(random);
      var phase = state.golbinRaid.run!.phase as RaidChoosingModifier;
      expect(phase.isPositive, isTrue);
      expect(phase.offers, hasLength(3));
      bool harmful(RaidModifierOffer offer) => testRegistries.modifierMetadata
          .byId(offer.modifier.name)!
          .isHarmful(offer.modifier.value);
      for (final offer in phase.offers) {
        // A positive pick helps the player: player benefits, golbin harms.
        expect(offer.toGolbins, harmful(offer));
      }
      final first = phase.offers.first;
      state = state.pickRaidModifier(0, random);
      final run = state.golbinRaid.run!;
      expect(first.toGolbins ? run.golbinModifiers : run.playerModifiers, [
        first.modifier,
      ]);
      phase = run.phase as RaidChoosingModifier;
      expect(phase.isPositive, isFalse);
      for (final offer in phase.offers) {
        expect(offer.toGolbins, !harmful(offer));
      }
      state = state.pickRaidModifier(0, random);
      expect(state.golbinRaid.run!.phase, isA<RaidSpawning>());
    });
  });

  group('fighting', () {
    test('spawns a golbin and fights it', () {
      final random = Random(3);
      var state = fresh().startRaid(random);
      state = state.advanceRaid(100, random);
      final run = state.golbinRaid.run!;
      expect(run.ticks, greaterThan(0));
      final fight = run.phase;
      if (fight is RaidFighting) {
        expect(fight.golbin.levels.attack, inInclusiveRange(1, 1));
        expect(fight.golbin.attackType, isNot(AttackType.random));
      }
    });

    test('a wave ends in an item choice', () {
      final random = Random(4);
      var state = fresh().startRaid(random);
      for (var i = 0; i < 2000; i++) {
        state = state.advanceRaid(50, random);
        final run = state.golbinRaid.run;
        if (run == null || run.isChoosing) break;
      }
      final run = state.golbinRaid.run!;
      expect(run.phase, isA<RaidChoosingCategory>());
      expect(run.wave, 1);
      expect(run.kills, RaidRules.waveLength(0));
      expect(
        state.raidCategories(),
        isNot(contains(RaidItemCategory.passives)),
      );
    });

    test('death ends the raid with coins and history', () {
      final random = Random(5);
      final state = play(fresh().startRaid(random), random);
      final raid = state.golbinRaid;
      expect(raid.run, isNull);
      expect(raid.history, hasLength(1));
      final entry = raid.history.single;
      expect(entry.died, isTrue);
      // RaidManager.stop records RaidStats.
      final stats = state.statistics;
      expect(stats.raidStat(RaidStat.mostWavesCompleted), entry.wavesCompleted);
      expect(stats.raidStat(RaidStat.wavesCompleted), entry.wavesCompleted);
      expect(stats.raidStat(RaidStat.golbinsKilled), entry.kills);
      expect(stats.raidStat(RaidStat.deaths), 1);
      expect(stats.raidStat(RaidStat.raidCoinsEarned), entry.coinsEarned);
      expect(stats.raidStat(RaidStat.ticksSpent), entry.ticks);
      expect(stats.raidStat(RaidStat.longestRaidTicks), entry.ticks);
      expect(
        state.currency(Currency.raidCoins),
        RaidRules.coinsEarned(entry.wavesCompleted, RaidDifficulty.easy),
      );
      expect(entry.wavesCompleted, greaterThan(2));
    });

    test('history keeps the last five raids', () {
      var state = fresh();
      for (var i = 0; i < 7; i++) {
        state = state.startRaid(Random(i)).fleeRaid();
      }
      expect(state.golbinRaid.history, hasLength(5));
      final stats = state.statistics;
      expect(stats.raidStat(RaidStat.deaths), 0);
      expect(
        stats.raidStat(RaidStat.ticksSpent),
        // Fleeing before the first spawn spends no time.
        greaterThanOrEqualTo(stats.raidStat(RaidStat.longestRaidTicks)),
      );
    });

    test('a raid saved mid-fight loads and keeps going', () {
      final random = Random(6);
      var state = fresh().startRaid(random);
      state = state.advanceRaid(40, random);
      final json = state.golbinRaid.toJson();
      final loaded = GolbinRaidState.fromJson(testItems, json);
      expect(loaded.toJson(), json);
      final resumed = state
          .copyWith(golbinRaid: loaded)
          .advanceRaid(1000, random);
      expect(resumed.golbinRaid.run?.ticks ?? 1, greaterThan(0));
    });
  });

  group('between waves', () {
    GlobalState atCategory(int seed) {
      final random = Random(seed);
      var state = fresh().startRaid(random);
      while (state.golbinRaid.run!.phase is! RaidChoosingCategory) {
        state = state.advanceRaid(100, random);
      }
      return state;
    }

    test('weapons offer three unequipped weapons', () {
      final state = atCategory(
        7,
      ).chooseRaidCategory(RaidItemCategory.weapons, Random(1));
      final phase = state.golbinRaid.run!.phase as RaidChoosingItem;
      expect(phase.offers, hasLength(3));
      expect(phase.topUp, isNull);
      final weapon = state.golbinRaid.run!.player.weapon;
      expect(phase.offers.map((o) => o.item), isNot(contains(weapon)));
      final taken = state.takeRaidOffer(1);
      final run = taken.golbinRaid.run!;
      expect(run.player.weapon, phase.offers[1].item);
      expect(run.phase, isA<RaidSpawning>());
    });

    test('runes offer two runes and a top-up of every held rune', () {
      final state = atCategory(
        8,
      ).chooseRaidCategory(RaidItemCategory.runes, Random(2));
      final phase = state.golbinRaid.run!.phase as RaidChoosingItem;
      expect(phase.offers, hasLength(2));
      final topUp = phase.topUp!;
      final before = state.golbinRaid.run!.player.runes;
      final after = state.takeRaidOffer(null).golbinRaid.run!.player.runes;
      for (final MapEntry(:key, :value) in before.entries) {
        expect(after[key], value + topUp);
      }
    });

    test('food adds to the slot or replaces it', () {
      final state = atCategory(
        9,
      ).chooseRaidCategory(RaidItemCategory.food, Random(3));
      final phase = state.golbinRaid.run!.phase as RaidChoosingItem;
      final offer = phase.offers.first;
      final food = state.takeRaidOffer(0).golbinRaid.run!.player.food!;
      expect(food.item, offer.item);
    });

    test('skipping the offer moves on', () {
      final state = atCategory(
        10,
      ).chooseRaidCategory(RaidItemCategory.armour, Random(4)).skipRaidOffer();
      expect(state.golbinRaid.run!.phase, isA<RaidSpawning>());
    });
  });

  group('wave skip (RaidManager.skipWave)', () {
    test('costs Raid Coins and completes the wave', () {
      final random = Random(11);
      final started = fresh()
          .addCurrency(Currency.raidCoins, 1000)
          .startRaid(random);
      expect(started.raidWaveSkipCost, 100);
      final skipped = started.skipRaidWave();
      expect(skipped.currency(Currency.raidCoins), 900);
      expect(skipped.golbinRaid.run!.wave, 1);
      expect(skipped.golbinRaid.run!.phase, isA<RaidChoosingCategory>());
      expect(() => fresh().startRaid(random).skipRaidWave(), throwsStateError);
    });
  });

  group('raid shop', () {
    test('raid upgrades reach only the raid player', () {
      final state = GlobalState.test(
        testRegistries,
        shop: ShopState(
          purchaseCounts: {const MelvorId('melvorD:FoodBonus'): 2},
        ),
      );
      expect(state.raidModifiers.golbinRaidMinimumFood, 10);
    });

    test('a Golbin Crate unlocks an item for the raid offers', () {
      final state = GlobalState.test(
        testRegistries,
      ).addCurrency(Currency.raidCoins, 1000);
      final (opened, item) = state.openGolbinCrate(Random(1));
      expect(item, isNotNull);
      expect(item!.golbinRaidExclusive, isTrue);
      expect(opened.golbinRaid.ownedCrateItems, {item.id});
      expect(opened.currency(Currency.raidCoins), 0);
      // Linear cost: each crate costs 1000 more (Shop.getCurrencyCost).
      final second = opened.addCurrency(Currency.raidCoins, 2000);
      final (twice, _) = second.openGolbinCrate(Random(2));
      expect(twice.currency(Currency.raidCoins), 0);
      expect(twice.golbinRaid.ownedCrateItems, hasLength(2));
      expect(
        () => GlobalState.test(testRegistries).openGolbinCrate(Random(1)),
        throwsStateError,
      );
    });
  });

  group('GlobalState', () {
    test('saves and loads the raid', () {
      final random = Random(12);
      final state = fresh().startRaid(random).advanceRaid(500, random);
      final loaded = GlobalState.fromJson(testRegistries, state.toJson());
      expect(loaded.golbinRaid.toJson(), state.golbinRaid.toJson());
    });

    test('offline ticks never advance a raid', () {
      final random = Random(13);
      final state = fresh().startRaid(random);
      final (_, after) = consumeManyTicks(state, 10000, random: random);
      expect(after.golbinRaid.toJson(), state.golbinRaid.toJson());
    });
  });
}
