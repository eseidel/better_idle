import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:meta/meta.dart';

/// A lifetime counter kept for each skill.
///
/// One generic set rather than Melvor's per-skill enums (`WoodcuttingStats`,
/// `CookingsStats`, ... in statistics.js): every skill counts the same
/// things, and the screen labels them per skill where the meaning differs
/// (a cooking failure is a burnt fish, a thieving failure a failed
/// pickpocket).
enum SkillStat {
  /// Actions completed, successful or not (Melvor `Actions`).
  actions,

  /// Ticks spent doing the skill's actions (Melvor `TimeSpent`).
  ticksSpent,

  /// Items the skill put in the bank, products and drops alike.
  itemsGained,

  /// Input items consumed (Melvor `ItemsUsed`).
  itemsUsed,

  /// Input items kept by a preservation roll (Melvor `ItemsPreserved`).
  itemsPreserved,

  /// Failed actions: burnt food, failed pickpockets.
  failures,

  /// GP the skill earned directly, such as GP stolen while thieving.
  gpEarned,

  /// Veins the skill located: gem veins while mining, meteorites and
  /// starfalls while studying the stars (Melvor `MiningStats.*GemNodesFound`,
  /// `AstrologyStats.MeteoritesLocated`).
  veinsFound,

  /// Rock HP those veins held (Melvor `MiningStats.Total*GemNodeHPFound`,
  /// `AstrologyStats.TotalMeteoriteHP`).
  veinHpFound,

  /// Actions done passively: passive cooks (Melvor
  /// `CookingsStats.PassiveCooks`) and bonfires lit
  /// (`FiremakingStats.BonfiresLit`).
  passiveActions,

  /// Ticks the skill ran passively, which [ticksSpent] leaves out: each
  /// passive cooking area's cooking time and the time a bonfire burned.
  passiveTicks,
}

/// A lifetime counter that is not tied to one skill.
enum GeneralStat {
  /// All GP gained, from actions, combat and sales (Melvor `TotalGPEarned`).
  gpEarned,

  /// GP spent in the shop (Melvor `ShopStats.GPSpent`).
  gpSpentInShop,

  /// All GP spent, in the shop and everywhere else: upgrades, Township,
  /// costs paid by skills (Melvor `CurrencyStats.TotalSpent` for GP).
  gpSpent,

  /// Shop purchases made (Melvor `ShopStats.PurchasesMade`).
  shopPurchases,

  /// Items sold from the bank, counted per item (Melvor `TotalItemsSold`).
  itemsSold,

  /// GP gained from selling items (Melvor `ItemStats.GpFromSale`).
  gpFromSales,

  /// Damage the player dealt to monsters (Melvor `CombatStats.DamageDealt`).
  damageDealt,

  /// Damage monsters dealt to the player (Melvor `CombatStats.DamageTaken`).
  damageTaken,

  /// Player attack rolls that hit.
  attacksHit,

  /// Player attack rolls that missed (Melvor `CombatStats.AttacksMissed`).
  attacksMissed,

  /// Times the player died, in combat or thieving (Melvor `Deaths`).
  deaths,

  /// Food eaten (Melvor `CombatStats.FoodConsumed`).
  foodEaten,

  /// Hitpoints restored by food (Melvor `CombatStats.HPFromFood`).
  hpFromFood,

  /// Slayer Coins earned (Melvor `SlayerCoins` currency stats).
  slayerCoinsEarned,

  /// Monsters killed while they were the slayer task
  /// (Melvor `SlayerStats.MonstersKilledOnTask`).
  slayerTaskKills,

  /// Prayer points gained, from bones and combat
  /// (Melvor `PrayerStats.PrayerPointsEarned`).
  prayerPointsEarned,

  /// Prayer points paid for active prayers
  /// (Melvor `PrayerStats.PrayerPointsSpent`).
  prayerPointsSpent,

  /// Summoning tablet charges spent by familiars
  /// (Melvor `SummoningStats.TabletsUsed`).
  summoningTabletsUsed,

  /// Agility courses run from first obstacle to last
  /// (Melvor `AgilityStats.CoursesCompleted`).
  agilityCoursesCompleted,

  /// Dig site map refinements bought
  /// (Melvor `CartographyStats.RefinementsPurchased`).
  mapRefinementsPurchased,

  /// Seeds planted (Melvor `FarmingStats.SeedsPlanted`).
  seedsPlanted,

  /// Compost applied to plots (Melvor `FarmingStats.CompostUsed`).
  compostUsed,

  /// Weird Gloop applied to plots (Melvor `FarmingStats.GloopUsed`).
  gloopUsed,

  /// Crops that died (Melvor `FarmingStats.CropsDied`).
  cropsDied,

  /// Allotment harvests (Melvor `FarmingStats.AllotmentsHarvested`).
  allotmentsHarvested,

  /// Herb harvests (Melvor `FarmingStats.HerbsHarvested`).
  herbsHarvested,

  /// Tree harvests (Melvor `FarmingStats.TreesHarvested`).
  treesHarvested,

  /// Food harvested, from allotments and fruit trees
  /// (Melvor `FarmingStats.FoodGained`).
  farmingFoodGained,

  /// Herbs harvested (Melvor `FarmingStats.HerbsGained`).
  herbsGained,

  /// Logs harvested from trees (Melvor `FarmingStats.LogsGained`).
  logsGained,

  /// Ticks crops that were harvested spent growing
  /// (Melvor `FarmingStats.TimeSpentWaitingForCrops`).
  ticksWaitingForCrops,

  /// Ticks crops that died spent growing
  /// (Melvor `FarmingStats.TimeSpentWaitingForDeadCrops`).
  ticksWaitingForDeadCrops,
}

/// A lifetime Golbin Raid counter (Melvor `RaidStats`, statistics.js).
enum RaidStat {
  /// Golbins killed (`GolbinsKilled`).
  golbinsKilled,

  /// Waves completed across every raid (`WavesCompleted`).
  wavesCompleted,

  /// Raids that ended in death (`TotalDeath`).
  deaths,

  /// Raid Coins raids paid out (`RaidCoinsEarned`).
  raidCoinsEarned,

  /// Ticks spent raiding (`TotalTimeSpent`).
  ticksSpent,

  /// The most ticks one raid lasted (`LongestRaid`).
  longestRaidTicks,

  /// The most waves one raid completed (`HighestWave`).
  mostWavesCompleted;

  /// Whether this stat keeps the largest value seen rather than a sum.
  bool get isMaximum =>
      this == RaidStat.longestRaidTicks || this == RaidStat.mostWavesCompleted;
}

/// A lifetime counter kept for each item (Melvor `ItemStats`,
/// statistics.js).
enum ItemStat {
  /// Times sold from the bank, counted per item (`TimesSold`).
  timesSold,

  /// GP its sales paid (`GpFromSale`).
  gpFromSale,

  /// Times eaten (`TimesEaten`).
  timesEaten,

  /// Hitpoints it healed when eaten (`HealedFor`).
  healedFor,

  /// Times opened, for chests and other openables (`TimesOpened`).
  timesOpened,

  /// Times buried, for bones (`TimesBuried`).
  timesBuried,

  /// Times lost to the death penalty (`TimesLostToDeath`).
  lostToDeath,
}

/// A lifetime counter kept for each monster (Melvor `MonsterStats`,
/// statistics.js), named from the player's side of the fight. Kills and
/// deaths per monster are [Statistics.monsterKills] and
/// [Statistics.killedByMonster].
enum MonsterStat {
  /// Damage the player and their familiars dealt to it
  /// (`DamageTakenFromPlayer`).
  damageDealt,

  /// Damage it dealt to the player (`DamageDealtToPlayer`).
  damageTaken,

  /// Player attack rolls that hit it (`HitsFromPlayer`).
  playerHits,

  /// Player attack rolls that missed it (`PlayerMissed`).
  playerMisses,

  /// Its attack rolls that hit the player (`HitsToPlayer`).
  monsterHits,

  /// Its attack rolls that missed the player (`EnemyMissed`).
  monsterMisses,

  /// Times it spawned to fight the player (`Seen`, BaseManager.spawnEnemy).
  seen,

  /// Times the player left a fight with it still alive
  /// (`RanAway`, CombatManager.stop).
  ranAway,
}

/// Lifetime counters about what the player has done, kept across the whole
/// save. Covers the parts of Melvor's `Statistics` (statistics.js) that are
/// meaningful in this game and cheap to keep.
///
/// Items found are counted by `Inventory` (`totalAcquiredCount`), since every
/// item enters the bank through `Inventory.adding`. Everything else is
/// recorded here. Inside the tick loop counters go into a mutable
/// [StatisticsTally] that `StateUpdateBuilder.build` folds in once, so the
/// hot path never copies these maps; one-off player actions (selling,
/// buying) use the `adding...` methods directly.
@immutable
class Statistics {
  const Statistics({
    this.monsterKills = const {},
    this.killedByMonster = const {},
    this.general = const {},
    this.skills = const {},
    this.raid = const {},
    this.items = const {},
    this.monsters = const {},
  });

  const Statistics.empty()
    : monsterKills = const {},
      killedByMonster = const {},
      general = const {},
      skills = const {},
      raid = const {},
      items = const {},
      monsters = const {};

  factory Statistics.fromJson(Map<String, dynamic> json) {
    Map<MelvorId, int> idCounts(String key) {
      final map = json[key] as Map<String, dynamic>? ?? const {};
      return map.map(
        (key, value) => MapEntry(MelvorId.fromJson(key), value as int),
      );
    }

    Map<E, int> enumCounts<E extends Enum>(
      Map<String, dynamic>? map,
      List<E> values,
    ) {
      if (map == null) return const {};
      return {
        for (final entry in map.entries)
          ?values.asNameMap()[entry.key]: entry.value as int,
      };
    }

    final skillsJson = json['skills'] as Map<String, dynamic>? ?? const {};
    final itemsJson = json['items'] as Map<String, dynamic>? ?? const {};
    final monstersJson = json['monsters'] as Map<String, dynamic>? ?? const {};
    return Statistics(
      monsterKills: idCounts('monsterKills'),
      killedByMonster: idCounts('killedByMonster'),
      general: enumCounts(
        json['general'] as Map<String, dynamic>?,
        GeneralStat.values,
      ),
      skills: {
        for (final entry in skillsJson.entries)
          ?Skill.maybeFromId(MelvorId.fromJson(entry.key)): enumCounts(
            entry.value as Map<String, dynamic>,
            SkillStat.values,
          ),
      },
      raid: enumCounts(json['raid'] as Map<String, dynamic>?, RaidStat.values),
      items: {
        for (final entry in itemsJson.entries)
          MelvorId.fromJson(entry.key): enumCounts(
            entry.value as Map<String, dynamic>,
            ItemStat.values,
          ),
      },
      monsters: {
        for (final entry in monstersJson.entries)
          MelvorId.fromJson(entry.key): enumCounts(
            entry.value as Map<String, dynamic>,
            MonsterStat.values,
          ),
      },
    );
  }

  /// Deserializes [Statistics] from a dynamic JSON value, or null if absent.
  static Statistics? maybeFromJson(dynamic json) {
    if (json == null) return null;
    return Statistics.fromJson(json as Map<String, dynamic>);
  }

  /// Monster ID to the number of times the player has killed it.
  ///
  /// Melvor's `MonsterStats.KilledByPlayer`.
  final Map<MelvorId, int> monsterKills;

  /// Monster ID to the number of times it killed the player.
  ///
  /// Melvor's `MonsterStats.KilledPlayer`.
  final Map<MelvorId, int> killedByMonster;

  /// Counters not tied to a skill. Missing entries are zero.
  final Map<GeneralStat, int> general;

  /// Per-skill counters. Missing entries are zero.
  final Map<Skill, Map<SkillStat, int>> skills;

  /// Golbin Raid counters. Missing entries are zero.
  final Map<RaidStat, int> raid;

  /// Per-item counters. Missing entries are zero.
  final Map<MelvorId, Map<ItemStat, int>> items;

  /// Per-monster counters. Missing entries are zero.
  final Map<MelvorId, Map<MonsterStat, int>> monsters;

  /// How many times the player has killed [monsterId].
  int monsterKillCount(MelvorId monsterId) => monsterKills[monsterId] ?? 0;

  /// The kills counted toward [monsterId]'s kill pet: its kills, plus, for
  /// the Golbin, every golbin killed in the Golbin Raid
  /// (BaseManager.onEnemyDeath adds `RaidStats.GolbinsKilled`).
  int killPetCount(MelvorId monsterId) =>
      monsterKillCount(monsterId) +
      (monsterId == golbinMonsterId ? raidStat(RaidStat.golbinsKilled) : 0);

  /// The Golbin, whose kill pet raid golbins count toward.
  static const golbinMonsterId = MelvorId('melvorD:Golbin');

  /// How many times [monsterId] has killed the player.
  int killedByCount(MelvorId monsterId) => killedByMonster[monsterId] ?? 0;

  /// Total monsters killed (Melvor `CombatStats.MonstersKilled`).
  int get totalMonsterKills =>
      monsterKills.values.fold(0, (sum, count) => sum + count);

  /// The value of general counter [stat].
  int generalStat(GeneralStat stat) => general[stat] ?? 0;

  /// The value of [stat] for [skill].
  int skillStat(Skill skill, SkillStat stat) => skills[skill]?[stat] ?? 0;

  /// The value of Golbin Raid counter [stat].
  int raidStat(RaidStat stat) => raid[stat] ?? 0;

  /// Returns a copy with a finished raid recorded: it killed [kills]
  /// golbins, completed [waves] waves, lasted [ticks] and paid [coins]
  /// Raid Coins (RaidManager.stop and recordRaidHistory).
  Statistics recordingRaid({
    required int kills,
    required int waves,
    required int ticks,
    required int coins,
    required bool died,
  }) {
    int amount(RaidStat stat) => switch (stat) {
      RaidStat.golbinsKilled => kills,
      RaidStat.wavesCompleted || RaidStat.mostWavesCompleted => waves,
      RaidStat.deaths => died ? 1 : 0,
      RaidStat.raidCoinsEarned => coins,
      RaidStat.ticksSpent || RaidStat.longestRaidTicks => ticks,
    };
    final next = Map<RaidStat, int>.of(raid);
    for (final stat in RaidStat.values) {
      final value = amount(stat);
      final old = raidStat(stat);
      final updated = stat.isMaximum
          ? (value > old ? value : old)
          : old + value;
      if (updated != 0) next[stat] = updated;
    }
    return _copyWith(raid: next);
  }

  Statistics _copyWith({Map<RaidStat, int>? raid}) => Statistics(
    monsterKills: monsterKills,
    killedByMonster: killedByMonster,
    general: general,
    skills: skills,
    items: items,
    monsters: monsters,
    raid: raid ?? this.raid,
  );

  /// The value of [stat] for item [itemId].
  int itemStat(MelvorId itemId, ItemStat stat) => items[itemId]?[stat] ?? 0;

  /// The value of [stat] for monster [monsterId].
  int monsterStat(MelvorId monsterId, MonsterStat stat) =>
      monsters[monsterId]?[stat] ?? 0;

  /// Whether any counter has been recorded for [skill].
  bool hasSkillStats(Skill skill) => skills[skill]?.isNotEmpty ?? false;

  /// Returns a copy with one more kill of [monsterId].
  Statistics recordingMonsterKill(MelvorId monsterId) =>
      adding(StatisticsTally()..recordMonsterKill(monsterId));

  /// Returns a copy with [amount] added to general counter [stat].
  Statistics addingGeneral(GeneralStat stat, int amount) =>
      adding(StatisticsTally()..addGeneral(stat, amount));

  /// Returns a copy with every counter in [tally] added.
  Statistics adding(StatisticsTally tally) {
    if (tally.isEmpty) return this;
    Map<K, int> merged<K>(Map<K, int> base, Map<K, int> delta) {
      if (delta.isEmpty) return base;
      final result = Map<K, int>.of(base);
      for (final MapEntry(:key, :value) in delta.entries) {
        result[key] = (result[key] ?? 0) + value;
      }
      return result;
    }

    final newGeneral = Map<GeneralStat, int>.of(general);
    for (final stat in GeneralStat.values) {
      final delta = tally._general[stat.index];
      if (delta != 0) newGeneral[stat] = (newGeneral[stat] ?? 0) + delta;
    }

    return Statistics(
      monsterKills: merged(monsterKills, tally._monsterKills),
      killedByMonster: merged(killedByMonster, tally._killedByMonster),
      general: newGeneral,
      skills: _mergedNested(skills, tally._skills, SkillStat.values),
      items: _mergedNested(items, tally._items, ItemStat.values),
      monsters: _mergedNested(monsters, tally._monsters, MonsterStat.values),
      raid: raid,
    );
  }

  /// [base] with each key's flat [deltas] (indexed by [stats]) added.
  static Map<K, Map<E, int>> _mergedNested<K, E extends Enum>(
    Map<K, Map<E, int>> base,
    Map<K, List<int>> deltas,
    List<E> stats,
  ) {
    if (deltas.isEmpty) return base;
    final result = Map<K, Map<E, int>>.of(base);
    for (final MapEntry(:key, value: delta) in deltas.entries) {
      final counts = Map<E, int>.of(base[key] ?? const {});
      for (final stat in stats) {
        final amount = delta[stat.index];
        if (amount != 0) counts[stat] = (counts[stat] ?? 0) + amount;
      }
      result[key] = counts;
    }
    return result;
  }

  Map<String, dynamic> toJson() {
    Map<String, int> idCounts(Map<MelvorId, int> map) =>
        map.map((key, value) => MapEntry(key.toJson(), value));
    Map<String, int> enumCounts<E extends Enum>(Map<E, int> map) =>
        map.map((key, value) => MapEntry(key.name, value));

    return {
      'monsterKills': idCounts(monsterKills),
      if (killedByMonster.isNotEmpty)
        'killedByMonster': idCounts(killedByMonster),
      if (general.isNotEmpty) 'general': enumCounts(general),
      if (skills.isNotEmpty)
        'skills': {
          for (final MapEntry(:key, :value) in skills.entries)
            key.id.toJson(): enumCounts(value),
        },
      if (raid.isNotEmpty) 'raid': enumCounts(raid),
      if (items.isNotEmpty)
        'items': {
          for (final MapEntry(:key, :value) in items.entries)
            key.toJson(): enumCounts(value),
        },
      if (monsters.isNotEmpty)
        'monsters': {
          for (final MapEntry(:key, :value) in monsters.entries)
            key.toJson(): enumCounts(value),
        },
    };
  }
}

/// Mutable counters gathered while ticks are processed, folded into
/// [Statistics] once per batch with [Statistics.adding].
///
/// Counters live in flat lists indexed by enum so recording one is an
/// add, not a map copy.
class StatisticsTally {
  final List<int> _general = List.filled(GeneralStat.values.length, 0);
  final Map<Skill, List<int>> _skills = {};
  final Map<MelvorId, List<int>> _items = {};
  final Map<MelvorId, List<int>> _monsters = {};
  final Map<MelvorId, int> _monsterKills = {};
  final Map<MelvorId, int> _killedByMonster = {};
  bool _isEmpty = true;

  /// Whether nothing has been recorded since the last [clear].
  bool get isEmpty => _isEmpty;

  /// Adds [amount] to general counter [stat].
  void addGeneral(GeneralStat stat, int amount) {
    if (amount == 0) return;
    _general[stat.index] += amount;
    _isEmpty = false;
  }

  /// Adds [amount] to [stat] for [skill].
  void addSkill(Skill skill, SkillStat stat, int amount) {
    if (amount == 0) return;
    (_skills[skill] ??= List.filled(SkillStat.values.length, 0))[stat.index] +=
        amount;
    _isEmpty = false;
  }

  /// Kills of [monsterId] recorded since the last [clear].
  int monsterKillCount(MelvorId monsterId) => _monsterKills[monsterId] ?? 0;

  /// Adds [amount] to [stat] for item [itemId].
  void addItem(MelvorId itemId, ItemStat stat, int amount) {
    if (amount == 0) return;
    (_items[itemId] ??= List.filled(ItemStat.values.length, 0))[stat.index] +=
        amount;
    _isEmpty = false;
  }

  /// Adds [amount] to [stat] for monster [monsterId].
  void addMonster(MelvorId monsterId, MonsterStat stat, [int amount = 1]) {
    if (amount == 0) return;
    (_monsters[monsterId] ??= List.filled(
      MonsterStat.values.length,
      0,
    ))[stat.index] += amount;
    _isEmpty = false;
  }

  /// Records [damage] dealt to [monsterId] by the player or a familiar,
  /// in the general and the per-monster counters.
  void recordDamageToMonster(MelvorId monsterId, int damage) {
    addGeneral(GeneralStat.damageDealt, damage);
    addMonster(monsterId, MonsterStat.damageDealt, damage);
  }

  /// Records a player attack roll against [monsterId] that hit for
  /// [damage].
  void recordPlayerHit(MelvorId monsterId, int damage) {
    addGeneral(GeneralStat.attacksHit, 1);
    addMonster(monsterId, MonsterStat.playerHits);
    recordDamageToMonster(monsterId, damage);
  }

  /// Records a player attack roll against [monsterId] that missed.
  void recordPlayerMiss(MelvorId monsterId) {
    addGeneral(GeneralStat.attacksMissed, 1);
    addMonster(monsterId, MonsterStat.playerMisses);
  }

  /// Records an attack roll by [monsterId] that hit the player for
  /// [damage].
  void recordMonsterHit(MelvorId monsterId, int damage) {
    addGeneral(GeneralStat.damageTaken, damage);
    addMonster(monsterId, MonsterStat.monsterHits);
    addMonster(monsterId, MonsterStat.damageTaken, damage);
  }

  /// Records a player kill of [monsterId].
  void recordMonsterKill(MelvorId monsterId) {
    _monsterKills[monsterId] = (_monsterKills[monsterId] ?? 0) + 1;
    _isEmpty = false;
  }

  /// Records [monsterId] killing the player.
  void recordKilledBy(MelvorId monsterId) {
    _killedByMonster[monsterId] = (_killedByMonster[monsterId] ?? 0) + 1;
    _isEmpty = false;
  }

  /// Resets every counter to zero.
  void clear() {
    if (_isEmpty) return;
    _general.fillRange(0, _general.length, 0);
    _skills.clear();
    _items.clear();
    _monsters.clear();
    _monsterKills.clear();
    _killedByMonster.clear();
    _isEmpty = true;
  }
}
