import 'dart:math';

import 'package:logic/src/data/game_mode.dart';
import 'package:logic/src/golbin_raid/raid_data.dart';

/// A Golbin Raid difficulty and what it changes (RaidManager.difficulties).
enum RaidDifficulty {
  easy(
    displayName: 'Easy',
    combatTriangle: CombatTriangleType.standard,
    coinMultiplier: 0.5,
    enemyHpPercent: -25,
    enemyAccuracyPercent: 0,
    enemyMaxHitPercent: 0,
    enemyEvasionPercent: 0,
    positiveModifierCount: 0,
    negativeModifierCount: 0,
  ),
  medium(
    displayName: 'Medium',
    combatTriangle: CombatTriangleType.standard,
    coinMultiplier: 1,
    enemyHpPercent: 0,
    enemyAccuracyPercent: 0,
    enemyMaxHitPercent: 0,
    enemyEvasionPercent: 0,
    positiveModifierCount: 1,
    negativeModifierCount: 1,
  ),
  hard(
    displayName: 'Hard',
    combatTriangle: CombatTriangleType.hardcore,
    coinMultiplier: 1.5,
    enemyHpPercent: 25,
    enemyAccuracyPercent: 10,
    enemyMaxHitPercent: 10,
    enemyEvasionPercent: 10,
    positiveModifierCount: 1,
    negativeModifierCount: 2,
  );

  const RaidDifficulty({
    required this.displayName,
    required this.combatTriangle,
    required this.coinMultiplier,
    required this.enemyHpPercent,
    required this.enemyAccuracyPercent,
    required this.enemyMaxHitPercent,
    required this.enemyEvasionPercent,
    required this.positiveModifierCount,
    required this.negativeModifierCount,
  });

  final String displayName;
  final CombatTriangleType combatTriangle;

  /// Multiplies the Raid Coins a raid pays out.
  final double coinMultiplier;

  /// Percent changes to every golbin's stats.
  final int enemyHpPercent;
  final int enemyAccuracyPercent;
  final int enemyMaxHitPercent;
  final int enemyEvasionPercent;

  /// Modifiers picked at the start and every tenth wave: positive picks
  /// help the player (or hurt the golbins), negative ones the reverse.
  final int positiveModifierCount;
  final int negativeModifierCount;

  /// Whether modifiers are picked at all.
  bool get hasModifierPicks =>
      positiveModifierCount > 0 || negativeModifierCount > 0;
}

/// Golbin Raid's formulas. `wave` is zero-based, as in Melvor: the first
/// wave is wave 0 and the UI shows it as wave 1.
abstract final class RaidRules {
  /// Golbins in [wave] (RaidManager.waveLength).
  static int waveLength(int wave) => 2 + wave ~/ 4;

  /// Whether golbin [progress] of [wave] is a boss: the last golbin of
  /// every tenth wave (RaidManager.fightingBoss).
  static bool isBoss(int wave, int progress) =>
      (wave + 1) % 10 == 0 && progress == waveLength(wave) - 1;

  /// Which item bracket [wave] offers from: waves 1-10, 11-20, then the
  /// rest (RaidManager.waveBracket).
  static int waveBracket(int wave) => wave < 10
      ? 0
      : wave < 20
      ? 1
      : 2;

  /// The highest item level [wave]'s offers can require.
  static int maxItemLevel(int wave) =>
      GolbinRaidRegistry.itemLevelBrackets[waveBracket(wave)] - 1;

  /// The raid player's level in every combat skill but Hitpoints, which is
  /// nine higher (RaidPlayer.getSkillLevel).
  static int playerLevel(int wave) => wave + 1;

  /// The raid player's Hitpoints level.
  static int playerHitpointsLevel(int wave) => wave + 10;

  /// The raid player's Prayer level.
  static int playerPrayerLevel(int prayerLevelBonus) => 1 + prayerLevelBonus;

  /// Raid Coins it costs to skip [wave], with the `golbinRaidWaveSkipCost`
  /// percent modifier (RaidManager.waveSkipCost).
  static int waveSkipCost(int wave, {required int skipCostPercent}) =>
      ((wave + 1) * 100 * (1 + skipCostPercent / 100)).floor();

  /// Raid Coins a raid that ended on [wave] pays: nothing before wave 3
  /// (RaidManager.coinsEarned).
  static int coinsEarned(int wave, RaidDifficulty difficulty) {
    if (wave <= 2) return 0;
    return (difficulty.coinMultiplier *
            3.6 *
            wave *
            waveLength(wave) *
            (wave / 15 + 1).floor())
        .floor();
  }

  /// Prayer points granted on finishing a wave (RaidPlayer.
  /// prayerPointsOnWaveCompletion).
  static int prayerPointsPerWave(int bonus) => 20 + bonus;

  /// A golbin's level in one skill, rolled between 80% and 120% of
  /// `wave * 2 + 1` (Hitpoints: 72% to 88% of `wave * 1.2 + 1`), with the
  /// wave multiplier doubled for a boss (Golbin.getLevel).
  static int rollGolbinLevel(
    Random random,
    int wave, {
    required bool isBoss,
    bool hitpoints = false,
  }) {
    var minMultiplier = 0.8;
    var maxMultiplier = 1.2;
    var waveMultiplier = 2.0;
    if (hitpoints) {
      minMultiplier = 0.9 * 0.8;
      maxMultiplier = 1.1 * 0.8;
      waveMultiplier = 1.2;
    }
    if (isBoss) waveMultiplier *= 2;
    final setLevel = wave * waveMultiplier + 1;
    final minLevel = max((setLevel * minMultiplier).floor(), 1);
    final maxLevel = (setLevel * maxMultiplier).floor();
    return _rollInteger(random, minLevel, maxLevel);
  }

  /// Every attack, strength and defence bonus a golbin has
  /// (Golbin.getStatValue).
  static int golbinStatBonus(int wave, {required bool isBoss}) =>
      (wave / 4.2 * (isBoss ? 2 : 1)).floor();

  /// A golbin's attack interval before modifiers, in milliseconds.
  static const golbinAttackIntervalMs = 3000;

  /// Normal-damage resistance a boss golbin has.
  static const bossResistance = 20;

  /// How many of [category] an item offer grants (RaidManager.
  /// getCategoryQuantity). [maximumPercent] is `golbinRaidMaximumAmmo` or
  /// `golbinRaidMaximumRunes`; [minimumFood] is `golbinRaidMinimumFood`.
  static int rollOfferQuantity(
    Random random,
    RaidItemCategory category,
    int wave, {
    int maximumPercent = 0,
    int minimumFood = 0,
  }) {
    int scaled(int base) => (base * (1 + maximumPercent / 100)).floor();
    return switch (category) {
      RaidItemCategory.ammo => _randomBelow(random, scaled(wave * 25)) + 1,
      RaidItemCategory.runes => _randomBelow(random, scaled(wave * 25)) + 10,
      RaidItemCategory.food =>
        _randomBelow(random, wave * 11) + wave + minimumFood,
      RaidItemCategory.weapons ||
      RaidItemCategory.armour ||
      RaidItemCategory.passives => 1,
    };
  }

  /// Chance in percent that an equipment offer comes with random special
  /// attacks in place of its own (RaidManager.getItemChoices).
  static const altAttackChance = 25;

  /// Golbin Crate rewards are rolled among the items not yet owned, by
  /// weight (RaidManager.rollForCrateItem). Null once every item is owned.
  static RaidCrateItem? rollCrateItem(
    Random random,
    List<RaidCrateItem> crateItems,
    bool Function(RaidCrateItem) isOwned,
  ) {
    final remaining = crateItems.where((c) => !isOwned(c)).toList();
    final total = remaining.fold(0, (sum, c) => sum + c.weight);
    if (total <= 0) return null;
    var roll = random.nextInt(total);
    for (final crate in remaining) {
      if (roll < crate.weight) return crate;
      roll -= crate.weight;
    }
    return remaining.last;
  }

  /// `Math.floor(Math.random() * n)`: 0 when n <= 0.
  static int _randomBelow(Random random, int n) =>
      n <= 0 ? 0 : random.nextInt(n);

  /// Melvor's rollInteger: uniform over [min, max] inclusive.
  static int _rollInteger(Random random, int min, int max) =>
      max <= min ? min : min + random.nextInt(max - min + 1);
}
