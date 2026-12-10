import 'dart:math';

import 'package:logic/logic.dart';
import 'package:test/test.dart';

void main() {
  group('waves', () {
    test('waveLength grows by one golbin every four waves', () {
      // RaidManager.waveLength: floor(2 + wave / 4).
      expect(RaidRules.waveLength(0), 2);
      expect(RaidRules.waveLength(3), 2);
      expect(RaidRules.waveLength(4), 3);
      expect(RaidRules.waveLength(39), 11);
    });

    test('the last golbin of every tenth wave is a boss', () {
      // RaidManager.fightingBoss; wave 9 is the tenth wave, 4 golbins long.
      expect(RaidRules.isBoss(9, 3), isTrue);
      expect(RaidRules.isBoss(9, 2), isFalse);
      expect(RaidRules.isBoss(8, 3), isFalse);
      expect(RaidRules.isBoss(19, RaidRules.waveLength(19) - 1), isTrue);
    });

    test('item brackets change at waves 10 and 20', () {
      expect(RaidRules.waveBracket(0), 0);
      expect(RaidRules.waveBracket(9), 0);
      expect(RaidRules.waveBracket(10), 1);
      expect(RaidRules.waveBracket(20), 2);
      expect(RaidRules.waveBracket(200), 2);
      expect(RaidRules.maxItemLevel(0), 69);
      expect(RaidRules.maxItemLevel(15), 84);
      expect(RaidRules.maxItemLevel(25), 120);
    });
  });

  group('player', () {
    test('levels track the wave; Hitpoints is nine higher', () {
      // RaidPlayer.getSkillLevel.
      expect(RaidRules.playerLevel(0), 1);
      expect(RaidRules.playerHitpointsLevel(0), 10);
      expect(RaidRules.playerLevel(30), 31);
      expect(RaidRules.playerHitpointsLevel(30), 40);
      expect(RaidRules.playerPrayerLevel(0), 1);
      expect(RaidRules.playerPrayerLevel(98), 99);
    });

    test('prayer points per wave', () {
      expect(RaidRules.prayerPointsPerWave(0), 20);
      expect(RaidRules.prayerPointsPerWave(10), 30);
    });
  });

  group('coins', () {
    test('nothing before wave 3', () {
      expect(RaidRules.coinsEarned(2, RaidDifficulty.hard), 0);
    });

    test('RaidManager.coinsEarned', () {
      // 1 * 3.6 * 10 * waveLength(10)=4 * floor(10/15 + 1)=1.
      expect(RaidRules.coinsEarned(10, RaidDifficulty.medium), 144);
      // 1.5 * 3.6 * 30 * 9 * 3.
      expect(RaidRules.coinsEarned(30, RaidDifficulty.hard), 4374);
      // Easy pays half: 0.5 * 3.6 * 3 * 2 * 1.
      expect(RaidRules.coinsEarned(3, RaidDifficulty.easy), 10);
    });

    test('skip cost scales with the wave and its modifier', () {
      expect(RaidRules.waveSkipCost(0, skipCostPercent: 0), 100);
      expect(RaidRules.waveSkipCost(4, skipCostPercent: -50), 250);
    });
  });

  group('golbins', () {
    test('levels roll within 80% to 120% of wave * 2 + 1', () {
      final random = Random(1);
      final levels = {
        for (var i = 0; i < 500; i++)
          RaidRules.rollGolbinLevel(random, 10, isBoss: false),
      };
      // setLevel 21: floor(16.8)..floor(25.2).
      expect(levels.reduce(min), 16);
      expect(levels.reduce(max), 25);
    });

    test('Hitpoints and bosses use their own multipliers', () {
      final random = Random(2);
      final hp = {
        for (var i = 0; i < 500; i++)
          RaidRules.rollGolbinLevel(random, 10, isBoss: false, hitpoints: true),
      };
      // 13 * 0.72 = 9.36, 13 * 0.88 = 11.44.
      expect(hp, {9, 10, 11});
      final boss = {
        for (var i = 0; i < 500; i++)
          RaidRules.rollGolbinLevel(random, 10, isBoss: true),
      };
      // setLevel 41: floor(32.8)..floor(49.2).
      expect(boss.reduce(min), 32);
      expect(boss.reduce(max), 49);
    });

    test('wave 0 golbins are level 1', () {
      expect(RaidRules.rollGolbinLevel(Random(3), 0, isBoss: false), 1);
    });

    test('stat bonus is wave / 4.2, doubled for bosses', () {
      expect(RaidRules.golbinStatBonus(10, isBoss: false), 2);
      expect(RaidRules.golbinStatBonus(10, isBoss: true), 4);
      expect(RaidRules.golbinStatBonus(3, isBoss: false), 0);
    });
  });

  group('offers', () {
    test('equipment is one at a time', () {
      expect(
        RaidRules.rollOfferQuantity(Random(1), RaidItemCategory.armour, 10),
        1,
      );
    });

    test('ammo, runes and food scale with the wave', () {
      final random = Random(4);
      for (var i = 0; i < 100; i++) {
        final ammo = RaidRules.rollOfferQuantity(
          random,
          RaidItemCategory.ammo,
          4,
          maximumPercent: 20,
        );
        // 1 + [0, floor(100 * 1.2)).
        expect(ammo, inInclusiveRange(1, 120));
        final runes = RaidRules.rollOfferQuantity(
          random,
          RaidItemCategory.runes,
          4,
        );
        expect(runes, inInclusiveRange(10, 109));
        final food = RaidRules.rollOfferQuantity(
          random,
          RaidItemCategory.food,
          4,
          minimumFood: 5,
        );
        // [0, 44) + 4 + 5.
        expect(food, inInclusiveRange(9, 52));
      }
    });
  });

  group('crates', () {
    final a = RaidCrateItem(Item.test('A', gp: 0), 1);
    final b = RaidCrateItem(Item.test('B', gp: 0), 3);

    test('roll by weight among the items not owned', () {
      final random = Random(5);
      final rolls = [
        for (var i = 0; i < 400; i++)
          RaidRules.rollCrateItem(random, [a, b], (_) => false),
      ];
      final aCount = rolls.where((c) => c == a).length;
      expect(aCount, inInclusiveRange(70, 130)); // ~100 expected
      expect(RaidRules.rollCrateItem(random, [a, b], (c) => c == b), a);
    });

    test('null once every item is owned', () {
      expect(RaidRules.rollCrateItem(Random(6), [a, b], (_) => true), isNull);
    });
  });

  test('difficulties', () {
    expect(RaidDifficulty.easy.hasModifierPicks, isFalse);
    expect(RaidDifficulty.hard.hasModifierPicks, isTrue);
    expect(RaidDifficulty.hard.combatTriangle, CombatTriangleType.hardcore);
  });
}
