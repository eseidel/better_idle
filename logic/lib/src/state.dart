import 'dart:math';

import 'package:collection/collection.dart';
import 'package:logic/src/action_lock.dart';
import 'package:logic/src/action_media.dart';
import 'package:logic/src/action_state.dart';
import 'package:logic/src/activity/active_activity.dart';
import 'package:logic/src/activity/combat_context.dart';
import 'package:logic/src/activity/mining_persistent_state.dart';
import 'package:logic/src/activity_log.dart';
import 'package:logic/src/agility_modifiers.dart';
import 'package:logic/src/agility_state.dart';
import 'package:logic/src/ancient_relics_state.dart';
import 'package:logic/src/archaeology.dart';
import 'package:logic/src/archaeology_state.dart';
import 'package:logic/src/astrology_state.dart';
import 'package:logic/src/batching/sampler.dart';
import 'package:logic/src/bonfire_state.dart';
import 'package:logic/src/data/item_costs.dart';
import 'package:logic/src/firemaking_oil_state.dart';
import 'package:logic/src/cartography.dart';
import 'package:logic/src/cartography_state.dart';
import 'package:logic/src/combat_effects/combat_round.dart';
import 'package:logic/src/combat_effects/effect_contributions.dart';
import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/combat_magic.dart';
import 'package:logic/src/combat_stats.dart';
import 'package:logic/src/completion.dart';
import 'package:logic/src/consume_ticks.dart' show offItemMultiplier;
import 'package:logic/src/cooking_state.dart';
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart'
    show CombatPassive, EffectApplicator;
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/expansion.dart';
import 'package:logic/src/data/game_mode.dart';
import 'package:logic/src/data/item_synergies.dart';
import 'package:logic/src/data/item_upgrades.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/pets.dart';
import 'package:logic/src/data/prayer.dart';
import 'package:logic/src/data/readables.dart' show LoreBook;
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/data/slayer.dart';
import 'package:logic/src/data/summoning_synergy.dart';
import 'package:logic/src/data/township.dart';
import 'package:logic/src/data/xp.dart';
import 'package:logic/src/golbin_raid/raid_state.dart';
import 'package:logic/src/harvesting_state.dart';
import 'package:logic/src/item_currency_payments.dart';
import 'package:logic/src/json.dart';
import 'package:logic/src/level_caps_state.dart';
import 'package:logic/src/passive_cooking.dart';
import 'package:logic/src/plot_state.dart';
import 'package:logic/src/prayer_state.dart';
import 'package:logic/src/skill_tree_state.dart';
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/strings.dart'
    show approximateCreditString, compactPercentString, preciseNumberString;
import 'package:logic/src/summoning_state.dart';
import 'package:logic/src/tick.dart';
import 'package:logic/src/township_state.dart';
import 'package:logic/src/township_update.dart';
import 'package:logic/src/types/bank_tabs.dart';
import 'package:logic/src/types/combat_event_state.dart';
import 'package:logic/src/types/drop.dart' show MasteryTokenDrop;
import 'package:logic/src/types/enemy_modifiers.dart';
import 'package:logic/src/types/equipment.dart';
import 'package:logic/src/types/equipment_sets.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/gameplay_settings.dart';
import 'package:logic/src/types/gravestone.dart';
import 'package:logic/src/types/health.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/loot_state.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:logic/src/types/modifier_provider.dart';
import 'package:logic/src/types/modifier_table.dart';
import 'package:logic/src/types/modifier_value_cache.dart';
import 'package:logic/src/types/open_result.dart';
import 'package:logic/src/types/potion_upgrade_result.dart';
import 'package:logic/src/types/slayer_task.dart';
import 'package:logic/src/types/spell_selection.dart';
import 'package:logic/src/types/statistics.dart';
import 'package:logic/src/types/stunned.dart';
import 'package:logic/src/types/time_away.dart';
import 'package:meta/meta.dart';

/// The share of a skill's max mastery pool one mastery token fills, in
/// percent (each token's `percent` in the data).
const double masteryTokenPoolPercent = 0.1;

/// Raw Magic Fish sells as raw fish though its type is not Raw Fish
/// (Melvor: `Bank.getItemSalePrice`).
const rawMagicFishId = MelvorId('melvorD:Raw_Magic_Fish');

/// The novelty item "8", which can be used for a 1 in 8 chance of eight more
/// (Melvor: `Bank.useEightOnClick`).
const eightItemId = MelvorId('melvorD:Eight');

/// The type of combat the player is using.
///
/// Determines which skill levels affect combat calculations and which
/// equipment bonuses apply.
enum CombatType {
  /// Melee combat using Attack, Strength, Defence skills.
  melee,

  /// Ranged combat using Ranged skill.
  ranged,

  /// Magic combat using Magic skill.
  magic;

  factory CombatType.fromJson(String value) {
    return CombatType.values.firstWhere((e) => e.name == value);
  }

  String toJson() => name;

  /// Returns the valid attack styles for this combat type.
  List<AttackStyle> get attackStyles {
    return switch (this) {
      CombatType.melee => [
        AttackStyle.stab,
        AttackStyle.slash,
        AttackStyle.block,
      ],
      CombatType.ranged => [
        AttackStyle.accurate,
        AttackStyle.rapid,
        AttackStyle.longRange,
      ],
      CombatType.magic => [AttackStyle.standard, AttackStyle.defensive],
    };
  }
}

/// The player's selected melee attack style for combat XP distribution.
///
/// Each style determines which combat skill receives XP from damage dealt:
/// - [stab]: Attack XP (4 XP per damage)
/// - [slash]: Strength XP (4 XP per damage)
/// - [block]: Defence XP (4 XP per damage)
///
/// Hitpoints always receives XP regardless of style (1.33 XP per damage).
enum AttackStyle {
  // Melee styles
  stab,
  slash,
  block,

  // Ranged styles
  /// Accurate: Ranged XP, +3 effective Ranged level for accuracy.
  accurate,

  /// Rapid: Ranged XP, faster attack speed.
  rapid,

  /// LongRange: Ranged + Defence XP, +3 effective Defence level.
  longRange,

  // Magic styles
  /// Standard: Magic XP, balanced magic combat.
  standard,

  /// Defensive: Magic + Defence XP, +3 effective Defence level.
  defensive;

  factory AttackStyle.fromJson(String value) {
    return switch (value) {
      // Melee styles
      'stab' => AttackStyle.stab,
      'slash' => AttackStyle.slash,
      'block' => AttackStyle.block,
      // Ranged styles
      'accurate' => AttackStyle.accurate,
      'rapid' => AttackStyle.rapid,
      // Melvor Idle uses "longrange" for longRange.
      // cspell:ignore longrange
      'longrange' || 'longRange' => AttackStyle.longRange,
      // Magic styles
      'standard' => AttackStyle.standard,
      'defensive' => AttackStyle.defensive,
      _ => throw ArgumentError('Invalid attack style: $value'),
    };
  }

  String toJson() => name;

  /// Returns the combat type for this attack style.
  CombatType get combatType {
    return switch (this) {
      stab || slash || block => CombatType.melee,
      accurate || rapid || longRange => CombatType.ranged,
      standard || defensive => CombatType.magic,
    };
  }

  /// Returns the primary skill trained by this attack style.
  ///
  /// For hybrid styles (longRange, defensive) that train two skills,
  /// returns the offensive skill (Ranged or Magic) rather than Defence.
  Skill get primarySkill {
    return switch (this) {
      stab => Skill.attack,
      slash => Skill.strength,
      block => Skill.defence,
      accurate || rapid || longRange => Skill.ranged,
      standard || defensive => Skill.magic,
    };
  }
}

/// Result of spreading mastery pool XP across actions.
@immutable
class SpreadMasteryResult {
  const SpreadMasteryResult({
    required this.state,
    required this.levelsAdded,
    required this.xpSpent,
  });

  final GlobalState state;
  final int levelsAdded;
  final double xpSpent;
}

/// Per-skill serialized state.
///
/// A skill has up to two progression tracks: its normal level and, with Into
/// the Abyss, an abyssal level earned only in the Abyssal and Eternal realms.
/// Mastery pools are per realm, since each realm's actions share their own
/// pool (`Skill._masteryPoolXP` in skill.js). The Melvor realm's pool and the
/// normal XP keep their original keys, and the abyssal track is written only
/// once it has progress, so a base-game save is unchanged.
@immutable
class SkillState {
  /// Takes any number for [xp] (a level's start XP is an int) and stays
  /// const; [xp] reads it back as a double.
  const SkillState({
    required num xp,
    required this.masteryPoolXp,
    num abyssalXp = 0,
    this.otherRealmPoolXp = const {},
    this.levelCap = baseSkillLevelCap,
    this.abyssalLevelCap = 1,
  }) : _xp = xp,
       _abyssalXp = abyssalXp;

  const SkillState.empty({
    this.levelCap = baseSkillLevelCap,
    this.abyssalLevelCap = 1,
  }) : _xp = 0.0,
       masteryPoolXp = 0.0,
       _abyssalXp = 0.0,
       otherRealmPoolXp = const {};

  factory SkillState.fromJson(
    Map<String, dynamic> json, {
    int levelCap = baseSkillLevelCap,
    int abyssalLevelCap = 1,
  }) {
    final pools = json['realmMasteryPoolXp'] as Map<String, dynamic>?;
    return SkillState(
      xp: (json['xp'] as num).toDouble(),
      masteryPoolXp: (json['masteryPoolXp'] as num).toDouble(),
      abyssalXp: (json['abyssalXp'] as num?)?.toDouble() ?? 0.0,
      otherRealmPoolXp: {
        if (pools != null)
          for (final MapEntry(:key, :value) in pools.entries)
            ?Realm.maybeFromId(MelvorId.fromJson(key)): (value as num)
                .toDouble(),
      },
      levelCap: levelCap,
      abyssalLevelCap: abyssalLevelCap,
    );
  }

  /// Skill xp accumulated for this Skill, determines skill level.
  /// Fractional, like Melvor's (`Skill._xp`, written with `writeFloat64`).
  double get xp => _xp.toDouble();
  final num _xp;

  /// Abyssal XP, which determines [abyssalLevel]. Zero for a skill without
  /// abyssal levels or before Into the Abyss. Fractional, like Melvor's
  /// (`Skill._abyssalXP`, written with `writeFloat64`).
  double get abyssalXp => _abyssalXp.toDouble();
  final num _abyssalXp;

  /// The highest level this skill can reach (`Skill.currentLevelCap` in
  /// skill.js): 99, or 120 with Throne of the Herald. Not saved; it follows
  /// from the game data the save is loaded with.
  final int levelCap;

  /// The highest abyssal level this skill can reach
  /// (`Skill.currentAbyssalLevelCap`): 1, or 60 with Into the Abyss. Not
  /// saved, like [levelCap].
  final int abyssalLevelCap;

  /// The level for this skill, derived from XP and capped at [levelCap].
  /// XP keeps accruing past the cap, so raising the cap (enabling Throne of
  /// the Herald) lifts the level straight to what the XP has earned.
  int get skillLevel => min(levelForXp(xp), levelCap);

  /// The level [xp] has earned ignoring [levelCap] (`Skill.virtualLevel`).
  int get virtualLevel => virtualLevelForXp(xp);

  /// The abyssal level [abyssalXp] has earned ignoring [abyssalLevelCap]
  /// (`Skill.virtualAbyssalLevel`).
  int get virtualAbyssalLevel => virtualAbyssalLevelForXp(abyssalXp);

  /// Progress toward the next level, or full at [levelCap].
  XpProgress get progress => skillProgressForXp(xp, levelCap: levelCap);

  /// The abyssal level, derived from [abyssalXp] and capped at
  /// [abyssalLevelCap].
  int get abyssalLevel => min(abyssalLevelForXp(abyssalXp), abyssalLevelCap);

  /// Progress toward the next abyssal level, or full at [abyssalLevelCap].
  XpProgress get abyssalProgress =>
      abyssalProgressForXp(abyssalXp, levelCap: abyssalLevelCap);

  /// This state with [levelCap] and [abyssalLevelCap] as its caps.
  SkillState withCaps({required int levelCap, required int abyssalLevelCap}) =>
      levelCap == this.levelCap && abyssalLevelCap == this.abyssalLevelCap
      ? this
      : SkillState(
          xp: xp,
          masteryPoolXp: masteryPoolXp,
          abyssalXp: abyssalXp,
          otherRealmPoolXp: otherRealmPoolXp,
          levelCap: levelCap,
          abyssalLevelCap: abyssalLevelCap,
        );

  /// Mastery pool xp of the Melvor realm, accumulated for this skill.
  /// Can be spent to gain mastery levels for actions within this skill.
  /// Fractional, like Melvor's (`Skill._masteryPoolXP`).
  final double masteryPoolXp;

  /// Mastery pool XP of each realm other than Melvor that has any.
  final Map<Realm, double> otherRealmPoolXp;

  /// The mastery pool XP of [realm].
  double masteryPoolXpIn(Realm realm) =>
      realm == Realm.melvor ? masteryPoolXp : otherRealmPoolXp[realm] ?? 0;

  /// Returns the mastery pool percentage (0-100) for this skill.
  ///
  /// Requires registries to calculate max pool XP (based on action count).
  double masteryPoolPercent(
    Registries registries,
    Skill skill, {
    Realm realm = Realm.melvor,
  }) {
    final maxPoolXp = maxMasteryPoolXpForSkill(registries, skill, realm: realm);
    if (maxPoolXp <= 0) return 0;
    // Checkpoints are measured against the base cap and top out at 100%, even
    // when the masteryPoolCap modifier lets the pool grow past it.
    final poolXp = masteryPoolXpIn(realm);
    return ((poolXp / maxPoolXp) * 100).clamp(0.0, 100.0);
  }

  SkillState copyWith({num? xp, num? masteryPoolXp, num? abyssalXp}) {
    return SkillState(
      xp: xp ?? this.xp,
      masteryPoolXp: masteryPoolXp?.toDouble() ?? this.masteryPoolXp,
      abyssalXp: abyssalXp ?? this.abyssalXp,
      otherRealmPoolXp: otherRealmPoolXp,
      levelCap: levelCap,
      abyssalLevelCap: abyssalLevelCap,
    );
  }

  /// This state with [realm]'s mastery pool holding [poolXp].
  SkillState withMasteryPoolXpIn(Realm realm, num poolXp) {
    if (realm == Realm.melvor) return copyWith(masteryPoolXp: poolXp);
    return SkillState(
      xp: xp,
      masteryPoolXp: masteryPoolXp,
      abyssalXp: abyssalXp,
      otherRealmPoolXp: {...otherRealmPoolXp, realm: poolXp.toDouble()},
      levelCap: levelCap,
      abyssalLevelCap: abyssalLevelCap,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'xp': xp,
      'masteryPoolXp': masteryPoolXp,
      if (abyssalXp != 0) 'abyssalXp': abyssalXp,
      if (otherRealmPoolXp.values.any((xp) => xp != 0))
        'realmMasteryPoolXp': {
          for (final MapEntry(:key, :value) in otherRealmPoolXp.entries)
            if (value != 0) key.id.toJson(): value,
        },
    };
  }
}

/// Used for serializing the state of the Shop (what has been purchased).
@immutable
class ShopState {
  const ShopState({required this.purchaseCounts});

  factory ShopState.fromJson(Map<String, dynamic> json) {
    final countsJson = json['purchaseCounts'] as Map<String, dynamic>? ?? {};
    final counts = <MelvorId, int>{};
    for (final entry in countsJson.entries) {
      counts[MelvorId.fromJson(entry.key)] = entry.value as int;
    }
    return ShopState(purchaseCounts: counts);
  }

  const ShopState.empty() : purchaseCounts = const {};

  static ShopState? maybeFromJson(dynamic json) {
    if (json == null) return null;
    return ShopState.fromJson(json as Map<String, dynamic>);
  }

  /// Map of purchase ID to count purchased.
  final Map<MelvorId, int> purchaseCounts;

  /// Returns how many times a purchase has been made.
  int purchaseCount(MelvorId purchaseId) => purchaseCounts[purchaseId] ?? 0;

  /// Returns true if the player owns at least one of this purchase.
  bool owns(MelvorId purchaseId) => purchaseCount(purchaseId) > 0;

  /// Returns the number of bank slots purchased (Extra_Bank_Slot purchase).
  int get bankSlotsPurchased =>
      purchaseCount(const MelvorId('melvorD:Extra_Bank_Slot'));

  /// Returns a new ShopState with the given purchase incremented.
  ShopState withPurchase(MelvorId purchaseId, {int count = 1}) {
    final newCounts = Map<MelvorId, int>.from(purchaseCounts);
    newCounts[purchaseId] = (newCounts[purchaseId] ?? 0) + count;
    return ShopState(purchaseCounts: newCounts);
  }

  Map<String, dynamic> toJson() {
    final countsJson = <String, dynamic>{};
    for (final entry in purchaseCounts.entries) {
      countsJson[entry.key.toJson()] = entry.value;
    }
    return {'purchaseCounts': countsJson};
  }

  /// Total skill interval modifier for a skill from owned purchases.
  /// Uses the shop registry to look up which purchases affect this skill.
  int totalSkillIntervalModifier(Skill skill, ShopRegistry registry) {
    return registry.totalSkillIntervalModifier(skill, purchaseCounts);
  }

  /// Returns the cost for the next bank slot purchase.
  @visibleForTesting
  int nextBankSlotCost() => calculateBankSlotCost(bankSlotsPurchased);
}

/// The initial number of free bank slots.
const int initialBankSlots = 20;

/// Primary state object serialized to disk and used in memory.
@immutable
class GlobalState {
  const GlobalState({
    required this.inventory,
    required this.activeActivity,
    required this.skillStates,
    required this.actionStates,
    required this.updatedAt,
    required this.currencies,
    required this.shop,
    required this.health,
    required this.equipment,
    required this.registries,
    this.miningState = const MiningPersistentState.empty(),
    this.plotStates = const {},
    this.unlockedPlots = const {},
    this.unlockedPets = const {},
    this.foundRelics = const {},
    this.levelCaps = const LevelCapState.empty(),
    this.earnedAchievements = const {},
    this.dungeonCompletions = const {},
    this.strongholdCompletions = const {},
    this.claimedTokens = const {},
    this.slayerTaskCompletions = const {},
    this.slayerTask,
    this.itemCharges = const {},
    this.selectedPotions = const {},
    this.potionChargesLeft = const {},
    this.potionAutoReuseOff = const {},
    this.timeAway,
    this.stunned = const StunnedState.fresh(),
    this.selectedAttackStyles = const {},
    this.spellSelection = const SpellSelection.empty(),
    this.readItems = const <MelvorId>{},
    this.readLoreBooks = const <MelvorId>{},
    this.bankTabs = const BankTabs.empty(),
    this.golbinRaid = const GolbinRaidState(),
    this.prayer = const PrayerState.empty(),
    this.equipmentSets = const EquipmentSets(),
    this.agility = const AgilityState.empty(),
    this.cooking = const CookingState.empty(),
    this.summoning = const SummoningState.empty(),
    this.township = const TownshipState.empty(),
    this.bonfire = const BonfireState.empty(),
    this.firemakingOil = const FiremakingOilState.empty(),
    this.harvesting = const HarvestingState.empty(),
    this.loot = const LootState.empty(),
    this.astrology = const AstrologyState.empty(),
    this.archaeology = const ArchaeologyState.empty(),
    this.cartography = const CartographyState.empty(),
    this.skillTrees = const SkillTreeState.empty(),
    this.selectedSkillActions = const {},
    this.lastActivity,
    this.statistics = const Statistics.empty(),
    this.settings = const GameplaySettings(),
    this.gameMode = GameMode.defaultStandard,
    this.gravestone,
    this.purchasedSkills = const {},
    this.abyssalLevelCapsBought = const {},
    this.unlockedCorruptions = const {},
    this.combatEvent,
    this.activityLog = const ActivityLog.empty(),
  });

  /// A brand new save playing [gameMode] (Standard if omitted), with the
  /// mode's starting items in the bank.
  factory GlobalState.empty(Registries registries, {GameMode? gameMode}) {
    final mode = gameMode ?? registries.gameModes.standard;
    var inventory = Inventory.empty(registries.items);
    for (final start in mode.startingItems) {
      inventory = inventory.adding(
        ItemStack(registries.items.byId(start.itemId), count: start.quantity),
      );
    }
    return GlobalState._newGame(
      registries,
      mode,
      inventory,
    ).withLevelCapsApplied();
  }

  GlobalState._newGame(
    Registries registries,
    GameMode gameMode,
    Inventory inventory,
  ) : this(
        gameMode: gameMode,
        inventory: inventory,
        activeActivity: null,
        // Start with level 10 Hitpoints (1154 XP) for 100 HP
        skillStates: {
          Skill.hitpoints: SkillState(
            xp: 1154,
            masteryPoolXp: 0,
            levelCap: registries.skillLevelCap,
            abyssalLevelCap: _abyssalLevelCap(
              registries,
              gameMode,
              const {},
              Skill.hitpoints,
            ),
          ),
        },
        actionStates: {},
        updatedAt: DateTime.timestamp(),
        currencies: const {},
        timeAway: null,
        shop: const ShopState.empty(),
        health: const HealthState.full(),
        equipment: const Equipment.empty(),
        registries: registries,
        dungeonCompletions: const {},
        strongholdCompletions: const {},
        itemCharges: const {},
        selectedPotions: const {},
        potionChargesLeft: const {},
        potionAutoReuseOff: const {},
        // Unlock all free starter plots (level 1, 0 GP cost)
        unlockedPlots: registries.farming.initialPlots(),
        // Initialize township resources with starting amounts
        township: TownshipState.initial(registries.township),
        selectedSkillActions: const {},
      );

  @visibleForTesting
  factory GlobalState.test(
    Registries registries, {
    Inventory? inventory,
    ActiveActivity? activeActivity,
    Map<Skill, SkillState> skillStates = const {},
    Map<ActionId, ActionState> actionStates = const {},
    MiningPersistentState miningState = const MiningPersistentState.empty(),
    Map<MelvorId, PlotState> plotStates = const {},
    Set<MelvorId> unlockedPlots = const {},
    Set<MelvorId> unlockedPets = const {},
    Set<MelvorId> foundRelics = const {},
    LevelCapState levelCaps = const LevelCapState.empty(),
    Set<MelvorId> earnedAchievements = const {},
    Map<MelvorId, int> dungeonCompletions = const {},
    Map<MelvorId, int> strongholdCompletions = const {},
    Map<MelvorId, int> claimedTokens = const {},
    Map<MelvorId, int> slayerTaskCompletions = const {},
    SlayerTask? slayerTask,
    Map<MelvorId, int> itemCharges = const {},
    Map<MelvorId, MelvorId> selectedPotions = const {},
    Map<MelvorId, int> potionChargesLeft = const {},
    Set<MelvorId> potionAutoReuseOff = const {},
    DateTime? updatedAt,
    int gp = 0,
    Map<Currency, int>? currencies,
    TimeAway? timeAway,
    ShopState shop = const ShopState.empty(),
    HealthState health = const HealthState.full(),
    Equipment equipment = const Equipment.empty(),
    StunnedState stunned = const StunnedState.fresh(),
    AttackStyle? attackStyle,
    SpellSelection spellSelection = const SpellSelection.empty(),
    SummoningState summoning = const SummoningState.empty(),
    TownshipState? township,
    BonfireState bonfire = const BonfireState.empty(),
    FiremakingOilState firemakingOil = const FiremakingOilState.empty(),
    HarvestingState harvesting = const HarvestingState.empty(),
    LootState loot = const LootState.empty(),
    AstrologyState astrology = const AstrologyState.empty(),
    ArchaeologyState archaeology = const ArchaeologyState.empty(),
    CartographyState cartography = const CartographyState.empty(),
    SkillTreeState skillTrees = const SkillTreeState.empty(),
    Map<Skill, MelvorId> selectedSkillActions = const {},
    ActiveActivity? lastActivity,
    Set<MelvorId> readItems = const {},
    Set<MelvorId> readLoreBooks = const {},
    Statistics statistics = const Statistics.empty(),
    GameplaySettings settings = const GameplaySettings(),
    BankTabs bankTabs = const BankTabs.empty(),
    GolbinRaidState golbinRaid = const GolbinRaidState(),
    PrayerState prayer = const PrayerState.empty(),
    EquipmentSets equipmentSets = const EquipmentSets(),
    GameMode? gameMode,
    Gravestone? gravestone,
    Set<Skill> purchasedSkills = const {},
    Map<Skill, int> abyssalLevelCapsBought = const {},
    Set<MelvorId> unlockedCorruptions = const {},
    CombatEventState? combatEvent,
    ActivityLog activityLog = const ActivityLog.empty(),
  }) {
    // Support both gp parameter (for existing tests) and currencies map
    final currenciesMap = currencies ?? (gp > 0 ? {Currency.gp: gp} : const {});
    final mode = gameMode ?? registries.gameModes.standard;

    return GlobalState(
      registries: registries,
      inventory: inventory ?? Inventory.empty(registries.items),
      activeActivity: activeActivity,
      skillStates: {
        for (final MapEntry(:key, :value) in skillStates.entries)
          key: value.withCaps(
            levelCap: registries.skillLevelCap,
            abyssalLevelCap: _abyssalLevelCap(
              registries,
              mode,
              abyssalLevelCapsBought,
              key,
            ),
          ),
      },
      actionStates: actionStates,
      miningState: miningState,
      plotStates: plotStates,
      unlockedPlots: unlockedPlots,
      unlockedPets: unlockedPets,
      foundRelics: foundRelics,
      earnedAchievements: earnedAchievements,
      dungeonCompletions: dungeonCompletions,
      strongholdCompletions: strongholdCompletions,
      claimedTokens: claimedTokens,
      slayerTaskCompletions: slayerTaskCompletions,
      slayerTask: slayerTask,
      itemCharges: itemCharges,
      selectedPotions: selectedPotions,
      potionChargesLeft: potionChargesLeft,
      potionAutoReuseOff: potionAutoReuseOff,
      updatedAt: updatedAt ?? DateTime.timestamp(),
      currencies: currenciesMap,
      timeAway: timeAway,
      shop: shop,
      health: health,
      equipment: equipment,
      stunned: stunned,
      selectedAttackStyles: {
        if (attackStyle != null) attackStyle.combatType: attackStyle,
      },
      spellSelection: spellSelection,
      summoning: summoning,
      township: township ?? TownshipState.initial(registries.township),
      bonfire: bonfire,
      firemakingOil: firemakingOil,
      harvesting: harvesting,
      loot: loot,
      astrology: astrology,
      archaeology: archaeology,
      cartography: cartography,
      skillTrees: skillTrees,
      selectedSkillActions: selectedSkillActions,
      lastActivity: lastActivity,
      readItems: readItems,
      readLoreBooks: readLoreBooks,
      statistics: statistics,
      settings: settings,
      bankTabs: bankTabs,
      golbinRaid: golbinRaid,
      prayer: prayer,
      equipmentSets: equipmentSets,
      gameMode: mode,
      gravestone: gravestone,
      purchasedSkills: purchasedSkills,
      abyssalLevelCapsBought: abyssalLevelCapsBought,
      unlockedCorruptions: unlockedCorruptions,
      combatEvent: combatEvent,
      activityLog: activityLog,
      levelCaps: levelCaps,
    ).withLevelCapsApplied();
  }

  /// Reads a save written by [toJson]. [registries] must include every
  /// expansion the save was played with ([expansionsInSave]).
  factory GlobalState.fromJson(
    Registries registries,
    Map<String, dynamic> json,
  ) {
    final missing = expansionsInSave(json).difference(registries.expansions);
    if (missing.isNotEmpty) {
      throw ArgumentError.value(
        missing.map((e) => e.displayName).join(', '),
        'json',
        'Save needs expansions the game data was loaded without',
      );
    }
    return GlobalState._fromJson(registries, json).withLevelCapsApplied();
  }

  GlobalState._fromJson(this.registries, Map<String, dynamic> json)
    : gameMode = _gameModeFromJson(registries, json['gameMode']),
      gravestone = Gravestone.maybeFromJson(json['gravestone']),
      combatEvent = CombatEventState.maybeFromJson(json['combatEvent']),
      activityLog = ActivityLog.fromJson(json['activityLog']),
      purchasedSkills = _purchasedSkillsFromJson(json['purchasedSkills']),
      abyssalLevelCapsBought = _abyssalLevelCapsBoughtFromJson(
        json['abyssalLevelCapsBought'],
      ),
      unlockedCorruptions = {
        for (final id in json['unlockedCorruptions'] as List<dynamic>? ?? [])
          MelvorId.fromJson(id as String),
      },
      updatedAt = DateTime.parse(json['updatedAt'] as String),
      inventory = Inventory.fromJson(
        registries.items,
        json['inventory'] as Map<String, dynamic>,
      ),
      // Read new format first, fall back to old format for backward compat
      activeActivity = _activityFromJson(json['activeActivity']),
      lastActivity = _activityFromJson(json['lastActivity']),
      skillStates = _skillStatesFromJson(registries, json),
      actionStates =
          maybeMap(
            json['actionStates'],
            toKey: ActionId.fromJson,
            toValue: (value) =>
                ActionState.fromJson(value as Map<String, dynamic>),
          ) ??
          const {},
      miningState = _parseMiningState(json),
      plotStates =
          maybeMap(
            json['plotStates'],
            toKey: MelvorId.fromJson,
            toValue: (value) => PlotState.fromJson(
              registries.items,
              value as Map<String, dynamic>,
            ),
          ) ??
          const {},
      unlockedPlots =
          (json['unlockedPlots'] as List<dynamic>?)
              ?.map((e) => MelvorId.fromJson(e as String))
              .toSet() ??
          const {},
      dungeonCompletions = _dungeonCompletionsFromJson(json),
      strongholdCompletions = _strongholdCompletionsFromJson(json),
      claimedTokens = {
        for (final MapEntry(:key, :value)
            in (json['claimedTokens'] as Map<String, dynamic>? ?? {}).entries)
          MelvorId(key): value as int,
      },
      slayerTaskCompletions = _slayerTaskCompletionsFromJson(json),
      slayerTask = _slayerTaskFromJson(json),
      itemCharges = _itemChargesFromJson(json),
      selectedPotions = _selectedPotionsFromJson(json),
      potionChargesLeft = _potionChargesLeftFromJson(json),
      potionAutoReuseOff = {
        for (final id in json['potionAutoReuseOff'] as List<dynamic>? ?? [])
          MelvorId.fromJson(id as String),
      },
      currencies = _currenciesFromJson(json),
      timeAway = TimeAway.maybeFromJson(registries, json['timeAway']),
      shop = ShopState.maybeFromJson(json['shop']) ?? const ShopState.empty(),
      health =
          HealthState.maybeFromJson(json['health']) ?? const HealthState.full(),
      equipment =
          Equipment.maybeFromJson(registries.items, json['equipment']) ??
          const Equipment.empty(),
      stunned =
          StunnedState.maybeFromJson(json['stunned']) ??
          const StunnedState.fresh(),
      selectedAttackStyles = {
        for (final MapEntry(:key, :value)
            in ((json['attackStyles'] as Map<String, dynamic>?) ?? {}).entries)
          CombatType.fromJson(key): AttackStyle.fromJson(value as String),
      },
      spellSelection =
          SpellSelection.maybeFromJson(json['spellSelection']) ??
          const SpellSelection.empty(),
      agility =
          AgilityState.maybeFromJson(json['agility']) ??
          const AgilityState.empty(),
      cooking =
          CookingState.maybeFromJson(json['cooking']) ??
          const CookingState.empty(),
      summoning =
          SummoningState.maybeFromJson(json['summoning']) ??
          const SummoningState.empty(),
      township =
          TownshipState.maybeFromJson(registries.township, json['township']) ??
          TownshipState.initial(registries.township),
      harvesting =
          HarvestingState.maybeFromJson(json['harvesting']) ??
          const HarvestingState.empty(),
      bonfire =
          BonfireState.maybeFromJson(json['bonfire']) ??
          const BonfireState.empty(),
      firemakingOil =
          FiremakingOilState.maybeFromJson(json['firemakingOil']) ??
          const FiremakingOilState.empty(),
      loot =
          LootState.maybeFromJson(registries.items, json['loot']) ??
          const LootState.empty(),
      astrology =
          _astrologyFromJson(json['astrology']) ?? const AstrologyState.empty(),
      archaeology =
          ArchaeologyState.maybeFromJson(json['archaeology']) ??
          const ArchaeologyState.empty(),
      cartography =
          CartographyState.maybeFromJson(json['cartography']) ??
          const CartographyState.empty(),
      skillTrees =
          SkillTreeState.maybeFromJson(json['skillTrees']) ??
          const SkillTreeState.empty(),
      selectedSkillActions = _selectedSkillActionsFromJson(json),
      readItems = _readItemsFromJson(json),
      readLoreBooks = {
        for (final id in json['readLoreBooks'] as List<dynamic>? ?? const [])
          MelvorId.fromJson(id as String),
      },
      statistics =
          Statistics.maybeFromJson(json['statistics']) ??
          const Statistics.empty(),
      settings =
          GameplaySettings.maybeFromJson(json['settings']) ??
          const GameplaySettings(),
      bankTabs =
          BankTabs.maybeFromJson(json['bankTabs']) ?? const BankTabs.empty(),
      golbinRaid =
          GolbinRaidState.maybeFromJson(registries.items, json['golbinRaid']) ??
          const GolbinRaidState(),
      prayer =
          PrayerState.maybeFromJson(json['prayer']) ??
          const PrayerState.empty(),
      equipmentSets =
          EquipmentSets.maybeFromJson(
            registries.items,
            json['equipmentSets'],
          ) ??
          const EquipmentSets(),
      unlockedPets = _unlockedPetsFromJson(json),
      foundRelics = _idSetFromJson(json['foundRelics']),
      levelCaps = LevelCapState.fromJson(
        json['levelCaps'] as Map<String, dynamic>? ?? const {},
      ),
      earnedAchievements = _idSetFromJson(json['earnedAchievements']);

  /// Parses an activity from [json], or null if none is saved.
  static ActiveActivity? _activityFromJson(Object? json) => switch (json) {
    final Map<String, dynamic> activity => ActiveActivity.fromJson(activity),
    _ => null,
  };

  static Map<Currency, int> _currenciesFromJson(Map<String, dynamic> json) {
    final currenciesJson = json['currencies'] as Map<String, dynamic>? ?? {};
    return currenciesJson.map((key, value) {
      final currency = Currency.fromIdString(key);
      return MapEntry(currency, value as int);
    });
  }

  static Map<MelvorId, int> _dungeonCompletionsFromJson(
    Map<String, dynamic> json,
  ) {
    final completionsJson =
        json['dungeonCompletions'] as Map<String, dynamic>? ?? {};
    return completionsJson.map((key, value) {
      return MapEntry(MelvorId.fromJson(key), value as int);
    });
  }

  static Map<MelvorId, int> _strongholdCompletionsFromJson(
    Map<String, dynamic> json,
  ) {
    final completionsJson =
        json['strongholdCompletions'] as Map<String, dynamic>? ?? {};
    return completionsJson.map((key, value) {
      return MapEntry(MelvorId.fromJson(key), value as int);
    });
  }

  static Map<MelvorId, int> _slayerTaskCompletionsFromJson(
    Map<String, dynamic> json,
  ) {
    final completionsJson =
        json['slayerTaskCompletions'] as Map<String, dynamic>? ?? {};
    return completionsJson.map((key, value) {
      return MapEntry(MelvorId.fromJson(key), value as int);
    });
  }

  static SlayerTask? _slayerTaskFromJson(Map<String, dynamic> json) {
    final taskJson = json['slayerTask'] as Map<String, dynamic>?;
    if (taskJson != null) return SlayerTask.fromJson(taskJson);
    return null;
  }

  static Map<MelvorId, int> _itemChargesFromJson(Map<String, dynamic> json) {
    final chargesJson = json['itemCharges'] as Map<String, dynamic>? ?? {};
    return chargesJson.map((key, value) {
      return MapEntry(MelvorId.fromJson(key), value as int);
    });
  }

  static Map<MelvorId, MelvorId> _selectedPotionsFromJson(
    Map<String, dynamic> json,
  ) {
    final potionsJson = json['selectedPotions'] as Map<String, dynamic>? ?? {};
    return potionsJson.map((key, value) {
      return MapEntry(
        MelvorId.fromJson(key),
        MelvorId.fromJson(value as String),
      );
    });
  }

  static Map<MelvorId, int> _potionChargesLeftFromJson(
    Map<String, dynamic> json,
  ) {
    final chargesJson =
        json['potionChargesLeft'] as Map<String, dynamic>? ?? {};
    return chargesJson.map((key, value) {
      return MapEntry(MelvorId.fromJson(key), value as int);
    });
  }

  /// Parses mining state from JSON.
  static MiningPersistentState _parseMiningState(Map<String, dynamic> json) {
    final miningJson = json['miningState'] as Map<String, dynamic>?;
    if (miningJson != null) {
      return MiningPersistentState.fromJson(miningJson);
    }
    return const MiningPersistentState.empty();
  }

  /// Parses astrology state from JSON.
  static AstrologyState? _astrologyFromJson(dynamic json) {
    if (json == null) return null;
    return AstrologyState.fromJson(json as Map<String, dynamic>);
  }

  static Map<Skill, MelvorId> _selectedSkillActionsFromJson(
    Map<String, dynamic> json,
  ) {
    final actionsJson =
        json['selectedSkillActions'] as Map<String, dynamic>? ?? {};
    return actionsJson.map((key, value) {
      return MapEntry(Skill.fromName(key), MelvorId.fromJson(value as String));
    });
  }

  static Map<Skill, SkillState> _skillStatesFromJson(
    Registries registries,
    Map<String, dynamic> json,
  ) {
    final mode = _gameModeFromJson(registries, json['gameMode']);
    final bought = _abyssalLevelCapsBoughtFromJson(
      json['abyssalLevelCapsBought'],
    );
    final states = json['skillStates'] as Map<String, dynamic>? ?? const {};
    return {
      for (final MapEntry(:key, :value) in states.entries)
        Skill.fromName(key): SkillState.fromJson(
          value as Map<String, dynamic>,
          levelCap: registries.skillLevelCap,
          abyssalLevelCap: _abyssalLevelCap(
            registries,
            mode,
            bought,
            Skill.fromName(key),
          ),
        ),
    };
  }

  static Map<Skill, int> _abyssalLevelCapsBoughtFromJson(Object? json) => {
    for (final MapEntry(:key, :value)
        in (json as Map<String, dynamic>? ?? const {}).entries)
      Skill.fromName(key): value as int,
  };

  /// [skill]'s abyssal level cap (`Skill.currentAbyssalLevelCap`): the most
  /// the data allows ([Registries.abyssalLevelCap], 60 with Into the Abyss),
  /// or less in a mode that starts it lower, raised by the mode's level cap
  /// increases ([raised], `LevelCapState.abyssal`) and each increase bought.
  static int _abyssalLevelCap(
    Registries registries,
    GameMode mode,
    Map<Skill, int> bought,
    Skill skill, {
    Map<Skill, int> raised = const {},
  }) {
    final most = registries.abyssalLevelCap;
    final initial = raised[skill] ?? mode.initialAbyssalLevelCap(skill);
    if (initial == null) return most;
    final increase = mode.abyssalLevelCapCost?.increase ?? 0;
    return min(most, initial + (bought[skill] ?? 0) * increase);
  }

  static Set<Skill> _purchasedSkillsFromJson(Object? json) {
    final list = json as List<dynamic>? ?? const [];
    return list.map((e) => Skill.fromName(e as String)).toSet();
  }

  static Set<MelvorId> _readItemsFromJson(Map<String, dynamic> json) {
    final readItemsJson = json['readItems'] as List<dynamic>? ?? [];
    return readItemsJson.map((e) => MelvorId.fromJson(e as String)).toSet();
  }

  /// Saves made before game modes existed are Standard.
  static GameMode _gameModeFromJson(Registries registries, Object? json) {
    if (json == null) return registries.gameModes.standard;
    return registries.gameModes.byId(MelvorId.fromJson(json as String));
  }

  static Set<MelvorId> _idSetFromJson(dynamic json) => {
    for (final id in json as List<dynamic>? ?? const [])
      MelvorId.fromJson(id as String),
  };

  static Set<MelvorId> _unlockedPetsFromJson(Map<String, dynamic> json) {
    final petsJson = json['unlockedPets'] as List<dynamic>? ?? [];
    return petsJson.map((e) => MelvorId.fromJson(e as String)).toSet();
  }

  /// The expansions a save written by [toJson] was played with. Load the
  /// game data with these before calling [GlobalState.fromJson].
  static Set<Expansion> expansionsInSave(Map<String, dynamic> json) => {
    for (final id in json['expansions'] as List<dynamic>? ?? const [])
      Expansion.fromJson(id as String),
  };

  /// This game re-read with [registries], which must include every expansion
  /// it is played with. Turning an expansion on for a save is this with game
  /// data that adds it; it can't be turned off again, since the save may
  /// then hold the expansion's items and progress.
  GlobalState withRegistries(Registries registries) =>
      GlobalState.fromJson(registries, toJson());

  bool validate() {
    // Confirm that the active action id is a valid action.
    final actionId = currentActionId;
    if (actionId != null) {
      // This will throw a StateError if the action is missing.
      registries.actionById(actionId);
    }
    return true;
  }

  Map<String, dynamic> toJson() {
    return {
      if (registries.expansions.isNotEmpty)
        'expansions': [
          for (final expansion in Expansion.values)
            if (registries.expansions.contains(expansion)) expansion.toJson(),
        ],
      'updatedAt': updatedAt.toIso8601String(),
      'inventory': inventory.toJson(),
      'activeActivity': activeActivity?.toJson(),
      'skillStates': skillStates.map(
        (key, value) => MapEntry(key.name, value.toJson()),
      ),
      'actionStates': actionStates.map(
        (key, value) => MapEntry(key.toJson(), value.toJson()),
      ),
      'miningState': miningState.toJson(),
      'plotStates': plotStates.map(
        (key, value) => MapEntry(key.toJson(), value.toJson()),
      ),
      'unlockedPlots': unlockedPlots.map((e) => e.toJson()).toList(),
      'unlockedPets': unlockedPets.map((e) => e.toJson()).toList(),
      if (!levelCaps.isEmpty) 'levelCaps': levelCaps.toJson(),
      if (foundRelics.isNotEmpty)
        'foundRelics': foundRelics.map((e) => e.toJson()).toList(),
      'earnedAchievements': earnedAchievements.map((e) => e.toJson()).toList(),
      'dungeonCompletions': dungeonCompletions.map(
        (key, value) => MapEntry(key.toJson(), value),
      ),
      'strongholdCompletions': strongholdCompletions.map(
        (key, value) => MapEntry(key.toJson(), value),
      ),
      if (claimedTokens.isNotEmpty)
        'claimedTokens': claimedTokens.map(
          (key, value) => MapEntry(key.toJson(), value),
        ),
      'slayerTaskCompletions': slayerTaskCompletions.map(
        (key, value) => MapEntry(key.toJson(), value),
      ),
      'slayerTask': slayerTask?.toJson(),
      'itemCharges': itemCharges.map(
        (key, value) => MapEntry(key.toJson(), value),
      ),
      'selectedPotions': selectedPotions.map(
        (key, value) => MapEntry(key.toJson(), value.toJson()),
      ),
      'potionChargesLeft': potionChargesLeft.map(
        (key, value) => MapEntry(key.toJson(), value),
      ),
      'potionAutoReuseOff': [for (final id in potionAutoReuseOff) id.toJson()],
      'currencies': currencies.map(
        (key, value) => MapEntry(key.id.toJson(), value),
      ),
      'timeAway': timeAway?.toJson(),
      'shop': shop.toJson(),
      'health': health.toJson(),
      'equipment': equipment.toJson(),
      'stunned': stunned.toJson(),
      'attackStyles': {
        for (final MapEntry(:key, :value) in selectedAttackStyles.entries)
          key.toJson(): value.toJson(),
      },
      'spellSelection': spellSelection.toJson(),
      'agility': agility.toJson(),
      'cooking': cooking.toJson(),
      'summoning': summoning.toJson(),
      'township': township.toJson(),
      'bonfire': bonfire.toJson(),
      if (!firemakingOil.isEmpty) 'firemakingOil': firemakingOil.toJson(),
      if (!harvesting.isEmpty) 'harvesting': harvesting.toJson(),
      'loot': loot.toJson(),
      'astrology': astrology.toJson(),
      if (!archaeology.isEmpty) 'archaeology': archaeology.toJson(),
      if (!cartography.isEmpty) 'cartography': cartography.toJson(),
      if (!skillTrees.isEmpty) 'skillTrees': skillTrees.toJson(),
      'selectedSkillActions': selectedSkillActions.map(
        (key, value) => MapEntry(key.name, value.toJson()),
      ),
      if (lastActivity case final last?) 'lastActivity': last.toJson(),
      'readItems': readItems.map((e) => e.toJson()).toList(),
      if (readLoreBooks.isNotEmpty)
        'readLoreBooks': [for (final id in readLoreBooks) id.toJson()],
      'statistics': statistics.toJson(),
      if (!settings.isDefault) 'settings': settings.toJson(),
      'bankTabs': bankTabs.toJson(),
      if (!golbinRaid.isEmpty) 'golbinRaid': golbinRaid.toJson(),
      'prayer': prayer.toJson(),
      'equipmentSets': equipmentSets.toJson(),
      'gameMode': gameMode.id.toJson(),
      'gravestone': gravestone?.toJson(),
      'purchasedSkills': purchasedSkills.map((s) => s.name).toList(),
      if (abyssalLevelCapsBought.isNotEmpty)
        'abyssalLevelCapsBought': {
          for (final MapEntry(:key, :value) in abyssalLevelCapsBought.entries)
            key.name: value,
        },
      if (unlockedCorruptions.isNotEmpty)
        'unlockedCorruptions': [
          for (final id in unlockedCorruptions) id.toJson(),
        ],
      if (combatEvent != null) 'combatEvent': combatEvent!.toJson(),
      if (!activityLog.isEmpty) 'activityLog': activityLog.toJson(),
    };
  }

  /// The last time the state was updated (created since it's immutable).
  final DateTime updatedAt;

  /// The inventory of items.
  final Inventory inventory;

  /// The active activity (primary stored field).
  final ActiveActivity? activeActivity;

  /// Returns the ActionId of the currently active action, or null if none.
  ActionId? get currentActionId {
    final activity = activeActivity;
    if (activity == null) return null;
    return switch (activity) {
      SkillActivity(:final skill, :final actionId) => ActionId(
        skill.id,
        actionId,
      ),
      CookingActivity(:final activeRecipeId) => activeRecipeId,
      CombatActivity(:final context) => ActionId(
        Skill.combat.id,
        context.currentMonsterId,
      ),
      AgilityActivity(:final currentObstacleId) => currentObstacleId,
    };
  }

  /// Returns true if the given action is currently active (primary or
  /// secondary in multi-tree woodcutting).
  bool isActionActive(Action action) {
    if (currentActionId == action.id) return true;
    final activity = activeActivity;
    if (activity is SkillActivity && activity.secondaryActionId != null) {
      return ActionId(activity.skill.id, activity.secondaryActionId!) ==
          action.id;
    }
    return false;
  }

  /// The fight in progress (HP, timers, effects), or null when not in
  /// combat. Stored only on [CombatActivity].
  CombatProgressState? get combatProgress => switch (activeActivity) {
    CombatActivity(:final progress) => progress,
    _ => null,
  };

  /// Returns the secondary woodcutting action ID, if multi-tree is active.
  ActionId? get secondaryWoodcuttingActionId {
    final activity = activeActivity;
    if (activity is SkillActivity && activity.secondaryActionId != null) {
      return ActionId(activity.skill.id, activity.secondaryActionId!);
    }
    return null;
  }

  /// The accumulated skill states.
  final Map<Skill, SkillState> skillStates;

  /// The accumulated action states.
  final Map<ActionId, ActionState> actionStates;

  /// Persistent mining rock state (HP, respawn timers).
  final MiningPersistentState miningState;

  /// The farming plot states (plot ID -> plot state).
  final Map<MelvorId, PlotState> plotStates;

  /// The set of unlocked farming plots.
  final Set<MelvorId> unlockedPlots;

  /// The set of unlocked pets (from dungeon completions).
  final Set<MelvorId> unlockedPets;

  /// The Ancient Relics found (Ancient Relics mode). A set's master relic
  /// is never listed: it applies once the rest of its set is here.
  final Set<MelvorId> foundRelics;

  /// The game mode's per-skill level caps and their pending raises
  /// (Ancient Relics mode). See [LevelCapRules].
  final LevelCapState levelCaps;

  /// Achievements this save has earned. Earning is permanent: an
  /// achievement stays earned even if its condition later stops holding.
  final Set<MelvorId> earnedAchievements;

  /// Map of dungeon ID to number of completions.
  final Map<MelvorId, int> dungeonCompletions;

  /// Returns how many times a dungeon has been completed.
  int dungeonCompletionCount(MelvorId dungeonId) =>
      dungeonCompletions[dungeonId] ?? 0;

  /// Map of stronghold ID to number of completions.
  final Map<MelvorId, int> strongholdCompletions;

  /// How many of each token item (such as the Bank Slot Token) have been
  /// claimed. Each claim adds the token's modifiers again (Melvor: game.js
  /// `computeTokenItemStats`).
  final Map<MelvorId, int> claimedTokens;

  /// Map of slayer task category ID to number of completions.
  final Map<MelvorId, int> slayerTaskCompletions;

  /// The active slayer task, or null if no task is assigned.
  /// Persists independently of the current combat activity.
  final SlayerTask? slayerTask;

  /// Whether the monster being fought is the slayer task's, in an area that
  /// counts slayer kills (CombatManager.onSlayerTask). Dungeons, Abyss
  /// depths and strongholds set allowSlayerKills false, so the task's
  /// monster there is off task.
  bool get isOnSlayerTask {
    final task = slayerTask;
    final activity = activeActivity;
    return task != null &&
        activity is CombatActivity &&
        activity.context is! SequenceCombatContext &&
        activity.context.currentMonsterId == task.monsterId;
  }

  /// Returns true if the given equipment slot is unlocked.
  /// Most slots are always unlocked. The Passive slot requires completing
  /// the "Into the Mist" dungeon.
  bool isSlotUnlocked(EquipmentSlot slot) {
    final slotDef = registries.equipmentSlots[slot];
    if (slotDef == null || !slotDef.requiresUnlock) return true;
    return dungeonCompletionCount(slotDef.unlockDungeonId!) >= 1;
  }

  /// Map of item ID to number of charges for items with charge mechanics.
  /// Used for items like Thieving Gloves that have consumable charges.
  final Map<MelvorId, int> itemCharges;

  /// Returns the number of charges for an item.
  int itemChargeCount(MelvorId itemId) => itemCharges[itemId] ?? 0;

  /// The potion in use per skill: skill id (e.g. melvorD:Woodcutting) to
  /// potion item id (e.g. melvorF:Bird_Nest_Potion_I). Using a potion takes
  /// a bottle out of the bank (Melvor: `PotionManager.activePotions`).
  final Map<MelvorId, MelvorId> selectedPotions;

  /// Charges left on the potion in use per skill. Absent is none left: the
  /// next charge spent drinks another bottle, if auto-reuse allows.
  final Map<MelvorId, int> potionChargesLeft;

  /// Skills whose potion is not drunk again from the bank when it runs out
  /// (Melvor: `PotionManager.autoReuseActions`, inverted so re-use is the
  /// default).
  final Set<MelvorId> potionAutoReuseOff;

  /// The player's progress through the completion log.
  Completion get completion => Completion.of(this);

  /// Overall game completion, 0 to 100.
  double get completionPercent => completion.percent;

  /// How many Slayer tasks of [category] or a higher tier were completed.
  ///
  /// A tier is higher when its `previousCategory` chain leads back to
  /// [category] ("Requires 20 Legendary or higher Slayer Task completions"),
  /// so Mythical counts toward Legendary and Master, but Into the Abyss's
  /// tiers, which start their own chain, count toward none of the base ones.
  int completedSlayerTaskCount(MelvorId category) {
    final categories = registries.slayer.taskCategories;
    bool isAtOrAbove(MelvorId start) {
      MelvorId? id = start;
      for (var seen = 0; id != null; seen++) {
        if (id == category) return true;
        // Guards against a cycle in modded data.
        if (seen > categories.all.length) return false;
        id = categories.maybeById(id)?.previousCategoryId;
      }
      return false;
    }

    var count = 0;
    for (final MapEntry(:key, :value) in slayerTaskCompletions.entries) {
      if (isAtOrAbove(key)) count += value;
    }
    return count;
  }

  /// The player's currencies (GP, Slayer Coins, etc.).
  final Map<Currency, int> currencies;

  /// The current gold pieces (GP) the player has, convenience getter.
  /// Callers need to be careful not to ignore other currencies.
  int get gp => currency(Currency.gp);

  /// Gets the amount of a specific currency.
  int currency(Currency type) => currencies[type] ?? 0;

  /// Time away represents the accumulated changes since the last time the
  /// user interacted with the app.  It is persisted to disk, for the case in
  /// which the user kills the app with the "welcome back" dialog open.
  final TimeAway? timeAway;

  /// The shop state.
  final ShopState shop;

  /// The agility state (tracks built obstacles in course slots).
  final AgilityState agility;

  /// The cooking state (tracks all 3 cooking areas).
  final CookingState cooking;

  /// The summoning state (tracks discovered marks per familiar).
  final SummoningState summoning;

  /// The township state (town management skill).
  final TownshipState township;

  /// The bonfire state (active bonfire for firemaking XP bonus).
  final BonfireState bonfire;

  /// The chosen Firemaking oil and how long the logs stay coated in it.
  final FiremakingOilState firemakingOil;

  /// Harvesting veins' intensities (Into the Abyss).
  final HarvestingState harvesting;

  /// The combat loot container (items dropped but not yet collected).
  final LootState loot;

  /// The astrology modifier purchase state.
  final AstrologyState astrology;

  /// Archaeology's maps, tool choices and museum donations.
  final ArchaeologyState archaeology;

  /// Cartography's world map progress.
  final CartographyState cartography;

  /// The skill tree nodes unlocked (Into the Abyss).
  final SkillTreeState skillTrees;

  /// The last selected action per skill for UI navigation.
  /// Used to remember which action (e.g., which log type in firemaking) the
  /// player was viewing when they navigate away and back to a skill screen.
  final Map<Skill, MelvorId> selectedSkillActions;

  /// The activity that ran before the current one (or before the player
  /// went idle), so the player can go back to it in one tap. Recorded each
  /// time an activity stops or is replaced; only what it was doing matters,
  /// not its progress.
  final ActiveActivity? lastActivity;

  /// Set of item IDs that have been read (e.g., Message in a Bottle).
  /// Reading certain items unlocks content like secret fishing areas.
  final Set<MelvorId> readItems;

  /// The Lore page's books the player has opened, so new ones stand out.
  final Set<MelvorId> readLoreBooks;

  /// Lifetime counters (monster kills, ...) read by the completion log.
  final Statistics statistics;

  /// The player's gameplay toggles (thieving after a stun, dungeon
  /// restart, Auto Slayer).
  final GameplaySettings settings;

  /// A copy with gameplay [setting] set to [value].
  GlobalState withGameplaySetting(
    GameplaySetting setting, {
    required bool value,
  }) => copyWith(settings: settings.withValue(setting, value: value));

  /// Whether the player has ever found [itemId] (Melvor's item log).
  bool hasFoundItem(MelvorId itemId) => inventory.hasEverAcquired(itemId);

  /// Whether the player has ever killed [monsterId] (Melvor's monster log).
  bool hasKilledMonster(MelvorId monsterId) =>
      statistics.monsterKillCount(monsterId) > 0;

  /// Bank tab layout and item locks.
  final BankTabs bankTabs;

  /// Golbin Raid: the raid in progress, its history and unlocks.
  final GolbinRaidState golbinRaid;

  /// Prayer points and the prayers that are on.
  final PrayerState prayer;

  /// The stored gear of the equipment sets not being worn, which set is
  /// selected, and the sets' names. The worn set is [equipment].
  final EquipmentSets equipmentSets;

  /// The mode this save plays, fixed when the save is created.
  final GameMode gameMode;

  /// Melvor's `numberMultiplier` for this save's mode: internal hit points
  /// per displayed one. Every hit point, damage, healing and regeneration
  /// amount is in these units, so Adventure's are ten times Standard's.
  int get numberMultiplier => gameMode.numberMultiplier;

  /// Set when the character died in a permadeath mode. The game is over.
  final Gravestone? gravestone;

  /// Whether the character died for good: nothing more can happen in this
  /// save.
  bool get isGameOver => gravestone != null;

  /// Skills bought with GP in a mode where skills start locked.
  final Set<Skill> purchasedSkills;

  /// How many abyssal level cap increases each skill has bought, in a mode
  /// that sells them (`GameMode.abyssalLevelCapCost`).
  final Map<Skill, int> abyssalLevelCapsBought;

  /// The corruptions (by effect) the player has unlocked by killing a
  /// monster that carried them, beyond those every player starts with.
  final Set<MelvorId> unlockedCorruptions;

  /// The combat event (Impending Darkness) in progress, or null.
  final CombatEventState? combatEvent;

  /// The last things the player chose to do and why actions stopped.
  final ActivityLog activityLog;

  /// This state with [message] added to [activityLog] at [at]. See
  /// [ActivityLogEntry] for the rest.
  GlobalState logActivity(
    String message, {
    required DateTime at,
    ActivityLogKind? kind,
    Skill? skill,
    String? media,
    List<ActivityLogAmount> amounts = const [],
    ActionStopReason? reason,
  }) => copyWith(
    activityLog: activityLog.adding(
      ActivityLogEntry(
        time: at,
        message: message,
        kind: kind,
        skill: skill,
        media: media,
        amounts: amounts,
        reason: reason,
      ),
    ),
  );

  /// What changed in the bank and the purse since [before], for an
  /// [ActivityLogEntry]: what was gained first, then what was spent.
  List<ActivityLogAmount> amountsSince(GlobalState before) {
    final items = {
      for (final stack in before.inventory.items) stack.item,
      for (final stack in inventory.items) stack.item,
    };
    return [
      for (final item in items)
        ActivityLogAmount(
          inventory.countOfItem(item) - before.inventory.countOfItem(item),
          media: item.media,
        ),
      for (final currency in Currency.values)
        ActivityLogAmount(
          this.currency(currency) - before.currency(currency),
          media: currency.assetPath,
        ),
    ].where((amount) => amount.count != 0).sortedBy<num>((a) => -a.count.sign);
  }

  /// The skill to show for the current activity: [Skill.combat] for any
  /// fight. Null when idle.
  Skill? get activityIconSkill => potionSkill();

  /// The image of what the current activity works on, such as the tree cut
  /// or the monster or dungeon fought, or null.
  String? get activityMedia {
    final activity = activeActivity;
    final combat = registries.combat;
    return switch (activity) {
      null || AgilityActivity() => null,
      SkillActivity() || CookingActivity() => switch (registries.actionById(
        currentActionId!,
      )) {
        final Masterable action => imageForAction(action, registries.items),
        _ => null,
      },
      CombatActivity(:final context) => switch (context) {
        MonsterCombatContext(:final monsterId) ||
        SlayerAreaCombatContext(
          :final monsterId,
        ) => combat.monsterById(monsterId).media,
        SequenceCombatContext(sequenceType: SequenceType.dungeon) =>
          combat.dungeons.byId(context.sequenceId).media,
        SequenceCombatContext(sequenceType: SequenceType.stronghold) =>
          combat.strongholds.byId(context.sequenceId).media,
        SequenceCombatContext(sequenceType: SequenceType.event) => null,
      },
    };
  }

  /// What the player is doing now, e.g. "Runecrafting – Air Rune" or
  /// "Dungeon – Chicken Coop", or null when idle.
  String? get activityLabel {
    final activity = activeActivity;
    if (activity == null) return null;
    final combat = registries.combat;
    return switch (activity) {
      SkillActivity(:final skill, :final secondaryActionId?) =>
        '${skill.name} – ${_actionName(currentActionId!)} + '
            '${_actionName(ActionId(skill.id, secondaryActionId))}',
      SkillActivity(:final skill) =>
        '${skill.name} – ${_actionName(currentActionId!)}',
      CookingActivity() => 'Cooking – ${_actionName(currentActionId!)}',
      AgilityActivity() => 'Agility course',
      CombatActivity(:final context) => switch (context) {
        MonsterCombatContext(:final monsterId) ||
        SlayerAreaCombatContext(
          :final monsterId,
        ) => 'Combat – ${combat.monsterById(monsterId).name}',
        SequenceCombatContext(sequenceType: SequenceType.dungeon) =>
          'Dungeon – ${combat.dungeons.byId(context.sequenceId).name}',
        SequenceCombatContext(sequenceType: SequenceType.stronghold) =>
          'Stronghold – ${_strongholdName(context)}',
        SequenceCombatContext(sequenceType: SequenceType.event) =>
          'Combat event – ${_slayerAreaName(context.sequenceId)}',
      },
    };
  }

  String _strongholdName(SequenceCombatContext context) => registries
      .combat
      .strongholds
      .byId(context.sequenceId)
      .nameAt(context.strongholdTier);

  String _actionName(ActionId id) => registries.actionById(id).name;

  String _slayerAreaName(MelvorId id) =>
      registries.slayer.areas.byId(id)?.name ?? id.name;

  /// This state with the player's change of activity since [before]
  /// logged at [at]: "Started X" for a new activity, "Stopped X" (or "Fled
  /// X" from a fight) when it now does nothing. A change within an activity
  /// (the next monster of a dungeon, another recipe) is not logged.
  GlobalState loggingActivityChange(
    GlobalState before, {
    required DateTime at,
  }) {
    if (identical(activeActivity, before.activeActivity)) return this;
    final was = before.activityLabel;
    final now = activityLabel;
    if (was == now) return this;
    if (now != null) {
      return logActivity(
        'Started $now',
        at: at,
        kind: ActivityLogKind.started,
        skill: activityIconSkill,
        media: activityMedia,
      );
    }
    final kind = before.activeActivity is CombatActivity
        ? ActivityLogKind.fled
        : ActivityLogKind.stopped;
    return logActivity(
      '${kind.prefix} $was',
      at: at,
      kind: kind,
      skill: before.activityIconSkill,
      media: before.activityMedia,
    );
  }

  /// Whether [skill] can be trained. In modes with skill locks only the
  /// mode's starting skills, the ones bought since, and those whose
  /// unlock requirements are met (`Skill.autoUnlock`) are; elsewhere every
  /// skill is. Alt. Magic follows Magic, and combat (fighting monsters) is
  /// never locked.
  bool isSkillUnlocked(Skill skill) {
    if (!registries.hasSkill(skill)) return false;
    if (skill == Skill.corruption) return isCorruptionUnlocked;
    final starting = gameMode.startingSkills;
    if (starting == null || skill == Skill.combat) return true;
    final leveled = skill.leveledSkill;
    if (starting.contains(leveled) || purchasedSkills.contains(leveled)) {
      return true;
    }
    final requirements = gameMode.skillUnlockRequirements[leveled];
    return requirements != null && requirements.every((r) => r.isMet(this));
  }

  /// Whether the player has unlocked the Corruption skill by completing
  /// Into the Abyss (its `unlockRequirements`).
  bool get isCorruptionUnlocked {
    final requirements = registries.corruption.unlockRequirements;
    return requirements.isNotEmpty && requirements.every((r) => r.isMet(this));
  }

  /// The player's Corruption applicators: the one that lets monsters
  /// corrupt themselves, and with Corruption unlocked the player's own
  /// (`Corruption.addProvidedStats`).
  List<EffectApplicator> get corruptionApplicators => isCorruptionUnlocked
      ? registries.corruption.unlockedSkillApplicators
      : registries.corruption.lockedSkillApplicators;

  /// The effects of [count] corruptions for [side] fighting [monster]
  /// (combatEffects.js `ApplyCorruption`): a monster may roll a locked one its
  /// combat level allows, the player only unlocked ones.
  List<MelvorId> drawCorruptions(
    CombatSide side,
    int count,
    Random random, {
    required CombatAction monster,
  }) => registries.corruption.draw(
    count,
    unlocked: unlockedCorruptions,
    random: random,
    monsterLevel: side == CombatSide.monster ? monster.combatLevel : null,
  );

  /// The GP cost to unlock one more skill, or null if this mode does not
  /// sell skill unlocks. Each unlock costs more than the last
  /// (`Game.getSkillUnlockCost` in game.js).
  int? get nextSkillUnlockCost {
    final costs = gameMode.skillUnlockCosts;
    if (costs.isEmpty) return null;
    return costs[min(purchasedSkills.length, costs.length - 1)];
  }

  /// Buys [skill] for [nextSkillUnlockCost] GP.
  GlobalState unlockSkill(Skill skill) {
    final cost = nextSkillUnlockCost;
    if (cost == null) {
      throw StateError('${gameMode.name} does not sell skill unlocks');
    }
    if (!skill.hasLevel || isSkillUnlocked(skill)) {
      throw StateError('${skill.name} is already unlocked');
    }
    if (currency(Currency.gp) < cost) {
      throw StateError('Need $cost GP to unlock ${skill.name}');
    }
    return addCurrency(
      Currency.gp,
      -cost,
    ).copyWith(purchasedSkills: {...purchasedSkills, skill});
  }

  /// [skill]'s abyssal level cap, which some modes start low and sell
  /// increases to.
  int abyssalLevelCapFor(Skill skill) => _abyssalLevelCap(
    registries,
    gameMode,
    abyssalLevelCapsBought,
    skill,
    raised: levelCaps.abyssal,
  );

  /// How many abyssal level cap increases [skill] can buy now: none if the
  /// mode sells none, for a gating skill, or at the cap's limit; otherwise
  /// up to the lowest gating skill's abyssal level plus the mode's margin
  /// (`LevelCapIncreaseCost.getMaxAbyssalLevelIncreases`).
  int abyssalLevelCapIncreasesAvailable(Skill skill) {
    final capCost = gameMode.abyssalLevelCapCost;
    if (capCost == null || capCost.skillLevelGates.contains(skill)) return 0;
    if (!registries.realms.hasAbyssalLevels(skill)) return 0;
    final lowestGate = capCost.skillLevelGates
        .map((gate) => skillState(gate).abyssalLevel)
        .fold(registries.abyssalLevelCap, min);
    return capCost.maxIncreases(
      lowestGateLevel: lowestGate,
      currentCap: abyssalLevelCapFor(skill),
      maxCap: registries.abyssalLevelCap,
    );
  }

  /// What buying [count] more abyssal level cap increases costs; the price
  /// rises with every increase bought for any skill (`getCosts`).
  ItemCurrencyCosts abyssalLevelCapIncreaseCost({int count = 1}) {
    final capCost = gameMode.abyssalLevelCapCost;
    if (capCost == null) return ItemCurrencyCosts.empty;
    final bought = abyssalLevelCapsBought.values.fold(0, (a, b) => a + b);
    return capCost.costOf(bought: bought, count: count);
  }

  /// Buys [count] abyssal level cap increases for [skill]
  /// (`Game.purchaseAbyssalSkillLevelCaps`).
  GlobalState purchaseAbyssalLevelCaps(Skill skill, {int count = 1}) {
    if (count < 1 || abyssalLevelCapIncreasesAvailable(skill) < count) {
      throw StateError("Can't raise ${skill.name}'s abyssal cap $count times");
    }
    final cost = abyssalLevelCapIncreaseCost(count: count);
    final reason = cannotAffordReason(cost);
    if (reason != null) throw StateError(reason);
    final bought = {
      ...abyssalLevelCapsBought,
      skill: (abyssalLevelCapsBought[skill] ?? 0) + count,
    };
    final raised = paying(cost).copyWith(abyssalLevelCapsBought: bought);
    final current = skillStates[skill];
    if (current == null) return raised;
    return raised.copyWith(
      skillStates: {
        ...skillStates,
        skill: current.withCaps(
          levelCap: current.levelCap,
          abyssalLevelCap: raised.abyssalLevelCapFor(skill),
        ),
      },
    );
  }

  /// Throws if [skill] is locked.
  void _requireSkillUnlocked(Skill skill) {
    if (!isSkillUnlocked(skill)) {
      throw StateError('${skill.name} is locked');
    }
  }

  /// The most XP [skill] may have (`Skill.capXPForGamemode`): non-combat
  /// skills stop at the player's combat level in modes that cap them,
  /// skills stop at their level cap in modes without XP over it, and are
  /// otherwise uncapped (null).
  int? xpCapFor(Skill skill) {
    if (gameMode.capNonCombatSkillLevels) {
      if (skill.isCombatSkill) return null;
      return startXpForLevel(combatLevel + 1) - 1;
    }
    return levelCapXpLimit(skill);
  }

  /// Whether hit points are regenerating right now.
  bool get isRegeneratingHp => gameMode.hasRegen && !health.isFullHealth;

  /// The player's health state.
  final HealthState health;

  /// This is the game data used to load the state.
  final Registries registries;

  /// The abyssal levels the player's combat skills add to their levels:
  /// null unless dealing Abyssal or Eternal damage
  /// (`Player.computeAbyssalLevels` and the formulas reading it). Hitpoints
  /// is 0 here; its abyssal level counts through [maxPlayerHp] instead.
  MonsterLevels? get playerAbyssalCombatLevels {
    if (!playerDamageType.usesAbyssalLevels) return null;
    int level(Skill skill) => skillState(skill).abyssalLevel;
    return MonsterLevels(
      hitpoints: 0,
      attack: level(Skill.attack),
      strength: level(Skill.strength),
      defense: level(Skill.defence),
      ranged: level(Skill.ranged),
      magic: level(Skill.magic),
    );
  }

  /// The player's maximum HP including equipment and modifier bonuses
  /// (`Player.computeMaxHP`).
  ///
  /// The base is [numberMultiplier] per Hitpoints level, hidden levels
  /// included. A player dealing Abyssal or Eternal damage has that per level
  /// up to 99 plus 20 times it per abyssal Hitpoints level, all times 10,
  /// then [applyMaxHpModifiers].
  ///
  /// Worked out once for each Hitpoints level, enemy damage type and set of
  /// live modifier inputs ([ModifierProvider.liveInputs]) per set of
  /// shared modifier values: every combat event reads it.
  int get maxPlayerHp {
    final mods = createCombatModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    final hitpoints = skillState(Skill.hitpoints);
    final inputs = _MaxHpInputs(
      mods.liveInputs,
      level: hitpoints.skillLevel,
      abyssalLevel: hitpoints.abyssalLevel,
      enemyDamageType: _fightingMonster?.damageType,
      numberMultiplier: numberMultiplier,
    );
    final cache = _maxHpCaches[mods.sharedValues] ??= RecentResults();
    final cached = cache.lookup(inputs);
    if (cached != null) {
      assert(
        cached == _computeMaxPlayerHp(mods),
        'Cached max HP differs from a fresh compute: '
        'maxPlayerHp misses an input.',
      );
      return cached;
    }
    return cache.store(inputs, _computeMaxPlayerHp(mods));
  }

  static final _maxHpCaches = Expando<RecentResults<_MaxHpInputs, int>>(
    'maxPlayerHp',
  );

  int _computeMaxPlayerHp(ModifierProvider mods) {
    final hitpoints = skillState(Skill.hitpoints);
    final level = withHiddenSkillLevels(
      mods,
      Skill.hitpoints,
      hitpoints.skillLevel,
    );
    final base = playerDamageType.usesAbyssalLevels
        ? numberMultiplier *
              (min<int>(99, level) + 20 * hitpoints.abyssalLevel) *
              10
        : numberMultiplier * level;
    // Character.modifyMaxHP: in a fight, maxHitpointsAgainstDamageType for
    // the monster's damage type (an Into the Abyss pet's +2% against Abyssal).
    final enemy = _fightingMonster;
    return applyMaxHpModifiers(
      base,
      mods,
      numberMultiplier: numberMultiplier,
      extraPercent: enemy == null
          ? 0
          : mods.damageTypeModifier(
              'maxHitpointsAgainstDamageType',
              enemy.damageType,
            ),
    );
  }

  /// The monster being fought, or null outside a fight or while the next
  /// one spawns (Melvor's `fightInProgress`).
  CombatAction? get _fightingMonster {
    final activity = activeActivity;
    if (activity is! CombatActivity || activity.progress.isSpawning) {
      return null;
    }
    return registries.combat.monsterById(activity.context.currentMonsterId);
  }

  /// The player's combat level using Melvor Idle formula.
  ///
  /// Formula:
  /// Base = 0.25 * (Defence + Hitpoints + floor(0.5 * Prayer))
  /// Melee = Attack + Strength
  /// Ranged = floor(1.5 * Ranged)
  /// Magic = floor(1.5 * Magic)
  /// Combat Level = floor(Base + 0.325 * max(Melee, Ranged, Magic))
  int get combatLevel {
    final defenceLevel = skillState(Skill.defence).skillLevel;
    final hitpointsLevel = skillState(Skill.hitpoints).skillLevel;
    final prayerLevel = skillState(Skill.prayer).skillLevel;
    final attackLevel = skillState(Skill.attack).skillLevel;
    final strengthLevel = skillState(Skill.strength).skillLevel;
    final rangedLevel = skillState(Skill.ranged).skillLevel;
    final magicLevel = skillState(Skill.magic).skillLevel;

    final baseCombatLevel =
        0.25 * (defenceLevel + hitpointsLevel + (0.5 * prayerLevel).floor());

    final meleeCombatLevel = attackLevel + strengthLevel;
    final rangedCombatLevel = (1.5 * rangedLevel).floor();
    final magicCombatLevel = (1.5 * magicLevel).floor();

    final highestOffensive = [
      meleeCombatLevel,
      rangedCombatLevel,
      magicCombatLevel,
    ].reduce((a, b) => a > b ? a : b);

    return (baseCombatLevel + 0.325 * highestOffensive).floor();
  }

  /// The current player HP (computed from maxPlayerHp - lostHp).
  int get playerHp => _playerHpGiven(maxPlayerHp);

  /// The player's current HP as a percent of [maxPlayerHp], 100 when max
  /// HP is 0.
  double get playerHpPercent => playerHpPercentGiven(maxPlayerHp);

  /// [playerHpPercent] when the player's max HP is [maxHp], for callers
  /// that already have it ([maxPlayerHp] builds a modifier provider).
  double playerHpPercentGiven(int maxHp) =>
      maxHp > 0 ? _playerHpGiven(maxHp) * 100 / maxHp : 100;

  /// The player's current HP when their max HP is [maxHp].
  int _playerHpGiven(int maxHp) => (maxHp - health.lostHp).clamp(0, maxHp);

  /// This state with the hit points the player had in [before], capped at
  /// the max now (Character.computeMaxHP). [health] stores the hit points
  /// lost, so whatever may change [maxPlayerHp] (gear, potions, prayers, a
  /// fight's enemy) goes through here; otherwise losing max hit points would
  /// take current ones too, down to 0, and gaining them would heal.
  GlobalState keepingHpOf(GlobalState before) {
    final maxHp = maxPlayerHp;
    final maxBefore = before.maxPlayerHp;
    if (maxHp == maxBefore) return this;
    final hp = min(before._playerHpGiven(maxBefore), maxHp);
    return copyWith(health: health.withLostHp(maxHp - hp));
  }

  /// [keepingHpOf] after changing activity, which changes [maxPlayerHp] only
  /// through the monster fought. The tick loop restarts skill actions on
  /// every completion, so they skip working it out.
  GlobalState _keepingHpAcrossActivity(GlobalState before) =>
      _fightingMonster?.damageType == before._fightingMonster?.damageType
      ? this
      : keepingHpOf(before);

  /// This state wearing [equipment], its own with charges spent. An item
  /// whose last charge went may have changed [maxPlayerHp]; otherwise this
  /// skips [keepingHpOf], as fights spend charges on every attack.
  GlobalState withChargesSpent(Equipment equipment) {
    final spent = copyWith(equipment: equipment);
    return identical(equipment.gearSlots, this.equipment.gearSlots)
        ? spent
        : spent.keepingHpOf(this);
  }

  /// The current prayer points.
  int get prayerPoints => prayer.points;

  /// The player's equipped items.
  final Equipment equipment;

  /// The player's stunned state.
  final StunnedState stunned;

  /// The attack style the player last picked for each combat type.
  final Map<CombatType, AttackStyle> selectedAttackStyles;

  /// The combat type of the equipped weapon; melee when unarmed.
  CombatType get combatType =>
      equipment.gearInSlot(EquipmentSlot.weapon)?.attackType?.combatType ??
      CombatType.melee;

  /// The style the player attacks with: the one picked for the equipped
  /// weapon's combat type, or that type's first style if none was picked.
  AttackStyle get attackStyle {
    final type = combatType;
    return selectedAttackStyles[type] ?? type.attackStyles.first;
  }

  /// The player's chosen attack spell, curse and aura.
  final SpellSelection spellSelection;

  /// Whether the player is currently stunned.
  bool get isStunned => stunned.isStunned;

  /// Whether the player can perform actions
  /// (true if not stunned and combat isn't paused).
  bool get isPlayerActive => !isStunned && !isCombatPaused;

  /// Whether the current monster can perform actions
  /// (true if combat isn't paused).
  bool get isMonsterActive => !isCombatPaused;

  /// Whether combat is currently paused (e.g., waiting for monster respawn).
  bool get isCombatPaused {
    final activity = activeActivity;
    if (activity is CombatActivity) {
      return activity.progress.isSpawning;
    }
    return false;
  }

  /// Bank slots: the base 20 plus every bankSpace modifier, which comes from
  /// bank slot purchases, claimed Bank Slot Tokens and pillars (Melvor:
  /// bank2.js `maximumSlots`). Every source of it is in [modifierTable].
  int get inventoryCapacity =>
      initialBankSlots +
      modifierTable.sum('bankSpace', const ModifierQuery()).toInt();

  bool get isActive => activeActivity != null;

  /// Returns true if there are any active background timers
  /// (mining respawn/regen, player HP regen, stunned countdown).
  bool get hasActiveBackgroundTimers {
    // Check stunned countdown
    if (isStunned) {
      return true;
    }

    // Check player HP regeneration
    if (isRegeneratingHp) {
      return true;
    }

    // Check mining node timers
    for (final mining in miningState.rockStates.values) {
      // Check for active respawn timer
      if (mining.respawnTicksRemaining != null &&
          mining.respawnTicksRemaining! > 0) {
        return true;
      }
      // Check for active HP regeneration
      if (mining.totalHpLost > 0) {
        return true;
      }
    }

    // Check farming plot timers
    for (final plotState in plotStates.values) {
      if (plotState.isGrowing) {
        return true;
      }
    }

    // Township timers are active once a deity is chosen
    if (township.worshipId != null) {
      return true;
    }

    // Check bonfire timer
    if (bonfire.isActive) {
      return true;
    }

    return false;
  }

  /// Returns true if the game loop should be running.
  bool get shouldTick => isActive || hasActiveBackgroundTimers;

  Skill? activeSkill() {
    final activity = activeActivity;
    return switch (activity) {
      null => null,
      SkillActivity(:final skill) => skill,
      CookingActivity() => Skill.cooking,
      CombatActivity() => attackStyle.primarySkill,
      AgilityActivity() => Skill.agility,
    };
  }

  /// The skill whose potion the current activity drinks: Combat for any
  /// fight, since Melvor keys combat potions to the Combat action rather
  /// than a combat skill, otherwise [activeSkill].
  Skill? potionSkill() =>
      activeActivity is CombatActivity ? Skill.combat : activeSkill();

  /// Returns the number of unique item types (slots) used in inventory.
  int get inventoryUsed => inventory.items.length;

  /// Returns the number of available inventory slots remaining.
  int get inventoryRemaining => inventoryCapacity - inventoryUsed;

  /// Returns true if the inventory is at capacity (no more slots available).
  bool get isInventoryFull => inventoryUsed >= inventoryCapacity;

  /// Returns true if there is loot waiting to be collected.
  bool get hasLoot => loot.isNotEmpty;

  /// The alternative recipe of [action] at [recipeIndex], or without one the
  /// recipe the player has selected.
  RecipeSelection _recipeSelection(SkillAction action, int? recipeIndex) =>
      recipeIndex != null
      ? SelectedRecipe(index: recipeIndex)
      : actionState(action.id).recipeSelection(action);

  /// Returns the effective inputs for a skill action, applying any cost
  /// reduction modifiers (e.g., runecraftingRuneCostReduction).
  ///
  /// [recipeIndex] asks about one of the action's alternative recipes rather
  /// than the selected one.
  Map<MelvorId, int> effectiveInputs(SkillAction action, {int? recipeIndex}) {
    final selection = _recipeSelection(action, recipeIndex);
    var inputs = action.recipe.inputsFor(selection);
    if (action is MapUpgradeAction) {
      final site = action.site;
      inputs = mapUpgradeInputs(
        site,
        archaeology.digSite(site.id.localId).upgradeMap,
      );
    }
    final modifiers = skillModifiers(action);
    final skillCostReduction = modifiers.actionModifier(
      'skillCostReduction',
      skillId: action.skill.id,
      actionId: action.id.localId,
      categoryId: action.categoryId,
    );
    if (action is SummoningAction) {
      inputs = action.costs(
        nonShardIndex: switch (selection) {
          SelectedRecipe(:final index) => index,
          NoSelectedRecipe() => 0,
        },
        costReduction: skillCostReduction,
        nonShardReduction: _summoningNonShardItemReduction(action, modifiers),
        flatShardCost: _summoningFlatShardCost(action, modifiers),
      );
    } else if (action is RunecraftingAction) {
      inputs = registries.runecrafting.applyCostReduction(
        inputs,
        skillCostReduction: skillCostReduction,
        runeCostReduction: modifiers.runecraftingRuneCostReduction(
          skillId: action.skill.id,
          actionId: action.id.localId,
          categoryId: action.categoryId,
        ),
        makesEquipment: registries.items.byId(action.productId).isEquippable,
      );
    } else {
      inputs = applySkillCostReduction(inputs, skillCostReduction);
    }
    if (action is AltMagicAction) {
      // Paid like a combat spell: staves, combination runes, flat costs.
      inputs = {...runeCost(action, modifiers)};
      for (final cost in altMagicItemCosts(action).entries) {
        inputs[cost.key] = (inputs[cost.key] ?? 0) + cost.value;
      }
    }
    if (action is SmithingAction) {
      inputs = applySmithingCoalCost(
        inputs,
        percentModifier: modifiers.smithingCoalCost,
        flatModifier: modifiers.flatSmithingCoalCost,
        removeCoalCost: modifiers.removeSmithingCoalCosts > 0,
      );
    }
    if (action is CraftingAction && action.categoryId == dragonhideCategory) {
      inputs = applyDragonhideCostModifier(
        inputs,
        modifiers.flatCraftingDragonhideCost,
      );
    }
    return inputs;
  }

  /// How much [action]'s shard costs move, flat: `flatSummoningShardCost`
  /// and its tier's (Melvor: `Summoning.getFlatCostReduction`).
  int _summoningFlatShardCost(
    SummoningAction action,
    ModifierProvider modifiers,
  ) =>
      modifiers.flatSummoningShardCost(actionId: action.id.localId) +
      switch (action.tier) {
        1 => modifiers.flatTier1SummoningShardCost,
        2 => modifiers.flatTier2SummoningShardCost,
        3 => modifiers.flatTier3SummoningShardCost,
        _ => 0,
      };

  /// The non-shard cost reduction for [action] in percent: the skill cost
  /// reduction plus `nonShardSummoningCostReduction`, capped at 80%
  /// (Melvor: `Summoning.getNonShardCostReduction`).
  num _summoningNonShardReduction(
    SummoningAction action,
    ModifierProvider modifiers,
  ) {
    final actionId = action.id.localId;
    return min(
      maxSkillCostReduction,
      modifiers.actionModifier(
            'skillCostReduction',
            skillId: action.skill.id,
            actionId: actionId,
            categoryId: action.categoryId,
          ) +
          modifiers.nonShardSummoningCostReduction(actionId: actionId),
    );
  }

  /// [_summoningNonShardReduction] for [action]'s non-shard items: the
  /// Salamander loses it under `disableSalamanderItemReduction`.
  num _summoningNonShardItemReduction(
    SummoningAction action,
    ModifierProvider modifiers,
  ) {
    if (action.id.localId == const MelvorId('melvorF:Salamander') &&
        modifiers.disableSalamanderItemReduction > 0) {
      return 0;
    }
    return _summoningNonShardReduction(action, modifiers);
  }

  /// The currency [action] costs per completion right now
  /// (Melvor: `ArtisanSkill.getRecipeCosts`). Summoning's non-shard cost
  /// reduction lowers it too (`Summoning.modifyCurrencyCost`).
  CurrencyCosts effectiveCurrencyCosts(SkillAction action) {
    final base = action.recipe.currencyCosts;
    if (action is! SummoningAction || base.isEmpty) return base;
    final reduction = _summoningNonShardReduction(
      action,
      skillModifiers(action),
    );
    if (reduction <= 0) return base;
    return CurrencyCosts([
      for (final cost in base.costs)
        CurrencyStack(
          cost.currency,
          reducedSummoningCost(cost.amount, reduction),
        ),
    ]);
  }

  /// How many of its product [action] can make with the items and currency the
  /// player has, or null when it consumes nothing. Counts no lucky extras:
  /// preservation and doubling can stretch the materials further.
  ///
  /// [recipeIndex] is as for [effectiveInputs].
  int? maxProducible(SkillAction action, {int? recipeIndex}) {
    final inputs = effectiveInputs(action, recipeIndex: recipeIndex);
    final timesCovered = [
      for (final MapEntry(key: id, value: count) in inputs.entries)
        if (count > 0) inventory.countById(id) ~/ count,
      for (final cost in effectiveCurrencyCosts(action).costs)
        if (cost.amount > 0) currency(cost.currency) ~/ cost.amount,
    ];
    final outputs = displayOutputs(action, recipeIndex: recipeIndex);
    if (timesCovered.isEmpty || outputs.isEmpty) return null;
    return timesCovered.reduce(min) * outputs.values.first;
  }

  /// The most HP the mining rock [action] can have right now.
  int miningRockMaxHp(MiningAction action) =>
      action.maxHp(skillModifiers(action));

  /// The HP the mining rock [action] has left right now.
  int miningRockCurrentHp(MiningAction action) => miningState
      .rockState(action.id.localId)
      .currentHp(action, skillModifiers(action));

  /// Returns true if all required inputs for the action are available.
  bool canStartAction(Action action) => cannotStartReason(action) == null;

  /// The item [spell] works on (see [ActionState.selectedItemId]), or null
  /// if the spell needs none or none is picked yet.
  MelvorId? altMagicSelection(AltMagicAction spell) =>
      spell.cost.needsSelection ? actionState(spell.id).selectedItemId : null;

  /// The items [spell] consumes per cast besides runes: the picked item or
  /// the picked bar's ingredients, and its fixed costs (Melvor:
  /// `AltMagic.getCurrentRecipeCosts`). Empty of the picked part until the
  /// player picks something.
  Map<MelvorId, int> altMagicItemCosts(AltMagicAction spell) {
    final costs = {...spell.fixedItemCosts};
    void add(MelvorId itemId, int count) =>
        costs[itemId] = (costs[itemId] ?? 0) + count;

    final selection = altMagicSelection(spell);
    if (selection != null) {
      if (spell.cost.picksItem) {
        add(selection, spell.costQuantity);
      } else if (registries.smithing.barRecipe(selection) case final recipe?) {
        // Melvor: AltMagic.getSuperheatBarCosts.
        final useCoal = spell.cost == AltMagicCost.barIngredientsWithCoal;
        for (final input in recipe.recipe.inputs.entries) {
          if (input.key == smithingCoalId && !useCoal) continue;
          add(input.key, input.value * spell.costQuantity);
        }
      }
    }
    return costs;
  }

  CookingAction? _cookingRecipeFor(MelvorId foodId) {
    for (final recipe in registries.cooking.actions) {
      if (recipe.productId == foodId) return recipe;
    }
    return null;
  }

  /// The perfect version of the cooked [foodId], which Embellish makes, or
  /// null if no recipe cooks it perfectly.
  MelvorId? perfectFoodFor(MelvorId foodId) =>
      _cookingRecipeFor(foodId)?.perfectCookId;

  /// The base XP one cast of [spell] grants: its own, plus 3% of the picked
  /// item's value for Transmutation (Melvor: `AltMagic.
  /// selectSpellTotalBaseXP`).
  int altMagicBaseXp(AltMagicAction spell) {
    final selection = altMagicSelection(spell);
    if (spell.productKind != AltMagicProductKind.magicXp || selection == null) {
      return spell.xp;
    }
    return (spell.xp + registries.items.byId(selection).sellsFor * 0.03)
        .round();
  }

  /// Why [spell] cannot be cast with what the player picked, or null.
  String? _cannotCastReason(AltMagicAction spell) {
    if (!spell.cost.needsSelection) return null;
    final selection = altMagicSelection(spell);
    if (selection == null) {
      return spell.cost.picksBar ? 'Select a bar' : 'Select an item';
    }
    return altMagicPickProblem(spell, selection);
  }

  /// Why the player cannot pick [selection] for [spell], or null if they
  /// can.
  String? altMagicPickProblem(AltMagicAction spell, MelvorId selection) {
    switch (spell.cost) {
      // Melvor offers only items of the spell's kind
      // (AltMagic.getSpellItemSelection).
      case AltMagicCost.junkItem:
        final junk = registries.drops.fishingJunk?.entries ?? const [];
        if (!junk.any((entry) => entry.itemID == selection)) {
          return '${registries.items.byId(selection).name} is not junk';
        }
      case AltMagicCost.anySuperiorGem:
        final item = registries.items.byId(selection);
        if (item.type != 'Superior Gem') {
          return '${item.name} is not a superior gem';
        }
      case AltMagicCost.anyNormalFood:
        if (_cookingRecipeFor(selection) == null) {
          return '${registries.items.byId(selection).name} is not cooked food';
        }
      case AltMagicCost.barIngredientsWithCoal ||
          AltMagicCost.barIngredientsWithoutCoal:
        // Melvor's bar menu offers only bars the player can smelt
        // (AltMagicItemMenuElement.setBarSelection).
        final recipe = registries.smithing.barRecipe(selection);
        if (recipe == null) {
          return '${registries.items.byId(selection).name} is not a bar';
        }
        final level = skillState(Skill.smithing).skillLevel;
        if (level < recipe.unlockLevel) {
          return 'Need Smithing level ${recipe.unlockLevel}';
        }
      case AltMagicCost.none || AltMagicCost.anyItem:
        break;
    }
    // AltMagic.getSpellItemSelection keeps only items that sell for the
    // spell's cost currency.
    final currency = spell.costCurrency;
    if (currency != null) {
      final item = registries.items.byId(selection);
      if (item.sellsForCurrency != currency) {
        return '${item.name} does not sell for ${currency.abbreviation}';
      }
    }
    return null;
  }

  /// Returns a human-readable reason why the action cannot be started,
  /// or null if the action can be started.
  String? cannotStartReason(Action action) {
    // Only SkillActions have inputs to check; CombatActions can always start.
    if (action is SkillAction) {
      final locked = unmetLevelRequirement(action);
      if (locked != null) return locked;
      if (unmetDamageType(action) case final reason?) return reason;

      final inputs = effectiveInputs(action);

      for (final requirement in inputs.entries) {
        final item = registries.items.byId(requirement.key);
        final itemCount = inventory.countOfItem(item);
        if (itemCount < requirement.value) {
          return 'Need ${requirement.value} ${item.name} (have $itemCount)';
        }
      }

      if (action is MiningAction &&
          action.isVein &&
          miningState.rockState(action.id.localId).veinHp <= 0) {
        return 'No ${action.name} vein found';
      }
      if (action is DigSite) {
        final reason = cannotExcavateReason(action);
        if (reason != null) return reason;
      }
      if (action is MapUpgradeAction) {
        final reason = cannotUpgradeMapReason(action);
        if (reason != null) return reason;
      }
      if (action is SurveyAction) {
        final reason = cannotStartSurveyReason();
        if (reason != null) return reason;
      }

      for (final cost in effectiveCurrencyCosts(action).costs) {
        if (currency(cost.currency) < cost.amount) {
          return 'Need ${cost.amount} ${cost.currency.name}';
        }
      }

      if (action is AltMagicAction) {
        final reason = _cannotCastReason(action);
        if (reason != null) return reason;
      }

      // Summoning requires a mark to craft tablets.
      if (action is SummoningAction &&
          !summoning.canCraftTablet(action.productId)) {
        return 'Need at least 1 mark to craft tablets';
      }
    }

    return null;
  }

  /// Returns the shop duration modifier for a skill as a decimal fraction.
  /// For example, -0.05 means 5% reduction.
  /// This is a convenience method that combines ShopState and ShopRegistry.
  double shopDurationModifierForSkill(Skill skill) {
    return shop.totalSkillIntervalModifier(skill, registries.shop) / 100.0;
  }

  // ---------------------------------------------------------------------------
  // Shop upgrade level convenience methods
  // ---------------------------------------------------------------------------

  /// Returns the number of axe upgrades owned (woodcutting).
  int get axeLevel => registries.shop.axeLevel(shop.purchaseCounts);

  /// Returns the number of fishing rod upgrades owned.
  int get fishingRodLevel =>
      registries.shop.fishingRodLevel(shop.purchaseCounts);

  /// Returns the number of pickaxe upgrades owned (mining).
  int get pickaxeLevel => registries.shop.pickaxeLevel(shop.purchaseCounts);

  /// Returns the ID of the highest owned cooking fire, or null if none owned.
  MelvorId? get highestCookingFireId =>
      registries.shop.highestCookingFireId(shop.purchaseCounts);

  /// Returns the ID of the highest owned cooking furnace, or null if none.
  MelvorId? get highestCookingFurnaceId =>
      registries.shop.highestCookingFurnaceId(shop.purchaseCounts);

  /// Returns the ID of the highest owned cooking pot, or null if none owned.
  MelvorId? get highestCookingPotId =>
      registries.shop.highestCookingPotId(shop.purchaseCounts);

  /// Returns true if the player has purchased Auto Eat from the shop.
  /// Tier II and III require Tier I, so checking Tier I is sufficient.
  bool get hasAutoEat => shop.owns(const MelvorId('melvorD:Auto_Eat_Tier_I'));

  /// Modifiers from shop purchases, pets, relics, astrology, gear, skill
  /// trees, the town's season and deity, Cartography's journeys and the
  /// global mastery bonuses reached, indexed by name; rebuilt only when one
  /// of those changes.
  ModifierTable get modifierTable {
    final deity = township.worshipId == null
        ? null
        : registries.township.deityById(township.worshipId!);
    return registries.modifierTables.tableFor(
      ModifierSources(
        // The town's season and deity apply once a deity is chosen.
        townshipSeason: deity == null ? null : township.season,
        townshipDeity: deity,
        // Worship sums every building, so it is only read for a deity whose
        // checkpoints grant global modifiers.
        townshipDeityCheckpoints: deity != null && deity.hasCheckpointOthers
            ? deity.checkpointsReachedAt(township.worshipPercent)
            : 0,
        townshipBiomes: township.biomes,
        agility: agility,
        claimedTokens: claimedTokens,
        shop: shop,
        unlockedPets: unlockedPets,
        astrology: astrology,
        gearSlots: equipment.gearSlots,
        museumDonations: archaeology.donatedArtefacts,
        cartographyBonuses: cartography.bonuses,
        standingOnPoi: standingOnPoi,
        skillTrees: skillTrees,
        masteryBonuses: registries.modifierTables.masteryBonusesFor(this),
        foundRelics: foundRelics,
        gameMode: gameMode,
      ),
    );
  }

  /// The modifiers that apply while doing skill [action]: its mastery
  /// bonuses, no combat conditions, and the active summoning synergy when
  /// it applies to [action]. What every skill caller wants; the one place
  /// to cache the provider for the tick loop later.
  ModifierProvider skillModifiers(SkillAction action) =>
      createActionModifierProvider(
        action,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      );

  /// Creates a ModifierProvider for a skill action. Skill callers want
  /// [skillModifiers]; this form lets a caller choose the condition context
  /// and the synergy trigger.
  ///
  /// [conditionContext] is required - pass [ConditionContext.empty] if no
  /// conditional modifiers need to be evaluated, or a populated context
  /// for combat/HP-based conditions.
  ///
  /// An active summoning synergy contributes its modifiers when it triggers
  /// on [consumesOnType]; with null it is judged against [action] itself
  /// (its skill, category and recipe), which is what skill callers want.
  ModifierProvider createActionModifierProvider(
    SkillAction action, {
    required ConditionContext conditionContext,
    required ConsumesOnType? consumesOnType,
  }) {
    final synergy = _getActiveSynergy();
    final applicableSynergy =
        synergy != null &&
            (consumesOnType == null
                ? synergy.appliesToAction(action)
                : synergy.appliesTo(consumesOnType))
        ? synergy
        : null;
    final provider = _masterableModifierProvider(
      action,
      conditionContext: conditionContext,
      synergy: applicableSynergy,
    );
    if (action is! AgilityObstacle) return provider;
    // Agility's bonuses for this obstacle depend on the player's other
    // modifiers, so they are read from a first provider.
    final extras = agilityObstacleModifiers(action, provider);
    if (extras.modifiers.isEmpty) return provider;
    return _masterableModifierProvider(
      action,
      conditionContext: conditionContext,
      synergy: applicableSynergy,
      actionModifiers: extras,
    );
  }

  /// A ModifierProvider for [action], which resolves its mastery and pool
  /// bonuses, for actions the player does not perform such as a farming
  /// crop.
  ModifierProvider createMasterableModifierProvider(Masterable action) =>
      _masterableModifierProvider(
        action,
        conditionContext: ConditionContext.empty,
        synergy: null,
      );

  ModifierProvider _masterableModifierProvider(
    Masterable action, {
    required ConditionContext conditionContext,
    required SummoningSynergy? synergy,
    ModifierDataSet? actionModifiers,
  }) {
    return ModifierProvider(
      registries: registries,
      table: modifierTable,
      equipment: equipment,
      selectedPotions: selectedPotions,
      actionStateGetter: actionState,
      agility: agility,
      activeSynergy: synergy,
      currentActionId: action.id,
      realm: action.placement.realm,
      conditionContext: _withStateContext(conditionContext),
      actionModifiers:
          actionModifiers ??
          switch (action) {
            DigSite() => digSiteMapModifiers(action),
            // Firemaking.addProvidedStats: the coating oil's modifiers,
            // which are all scoped to Firemaking.
            FiremakingAction() =>
              activeFiremakingOil?.modifiers ?? const ModifierDataSet([]),
            _ => const ModifierDataSet([]),
          },
    );
  }

  /// The player's stealth against [npc]: Thieving level plus the
  /// `thievingStealth` modifier, which carries the mastery bonus
  /// (Melvor: `Thieving.getStealthAgainstNPC`).
  int thievingStealth(ThievingAction npc, {ModifierAccessors? modifiers}) {
    final provider = modifiers ?? skillModifiers(npc);
    return calculateStealth(
      skillState(Skill.thieving).skillLevel,
      thievingStealthBonus: provider.thievingStealth(actionId: npc.id.localId),
    );
  }

  /// The damage the player deals: the equipped weapon's, Normal unarmed
  /// (`Player.getEquipmentDamageType`).
  DamageType get playerDamageType =>
      _damageTypeOf(equipment.gearInSlot(EquipmentSlot.weapon));

  static DamageType _damageTypeOf(Item? weapon) =>
      weapon?.damageType ?? DamageType.normal;

  /// The combat triangle between the player's [playerType] and a monster's
  /// [monsterAttack] in the current fight: the area's triangle set (Into
  /// the Abyss reverses it), read with the game mode's triangle type.
  CombatTriangleModifiers combatTriangle(
    CombatType playerType,
    AttackType monsterAttack,
  ) => CombatTriangle.getModifiers(
    playerType,
    monsterAttack,
    type: gameMode.combatTriangle,
    set: registries.combatTriangleSets[fightZone?.rules.combatTriangleSetId],
  );

  /// Why [zone] won't let the player fight there dealing [damageType]
  /// (default: the damage they deal now), or null if it will.
  ///
  /// Melvor: `CombatManager.isDamageTypeBlockedFromArea`.
  String? zoneDamageTypeError(CombatZone zone, [DamageType? damageType]) {
    final type = damageType ?? playerDamageType;
    final allowed = zone.rules.allowedDamageTypes;
    if (allowed == null || allowed.contains(type)) return null;
    final names = [for (final t in allowed) registries.damageTypes[t].name];
    return '${zone.name} only allows ${names.join(' or ')}';
  }

  /// Why [monster] can't be fought dealing [damageType] (default: the
  /// damage the player deals now), or null if it can.
  ///
  /// Melvor: `CombatManager.isDamageTypeBlockedFromMonster`.
  String? monsterDamageTypeError(
    CombatAction monster, [
    DamageType? damageType,
  ]) {
    final type = damageType ?? playerDamageType;
    final damageTypes = registries.damageTypes;
    if (!damageTypes.isImmune(defender: monster.damageType, attacker: type)) {
      return null;
    }
    return '${monster.name} is immune to ${damageTypes[type].name}';
  }

  /// Why the player can't switch to dealing [damageType] mid-fight, or null
  /// if they can: the fight's area must allow it and the monster must not
  /// be immune to it.
  ///
  /// Melvor: `Player.checkDamageTypeEquipRestrictions`.
  String? damageTypeChangeError(DamageType damageType) {
    final activity = activeActivity;
    if (activity is! CombatActivity) return null;
    final zone = fightZone;
    final monster = registries.combat.monsterById(
      activity.context.currentMonsterId,
    );
    return (zone == null ? null : zoneDamageTypeError(zone, damageType)) ??
        monsterDamageTypeError(monster, damageType);
  }

  /// Creates a ModifierProvider for combat.
  ///
  /// Builds a [ConditionContext] for combat using current game state.
  ///
  /// [enemyAction] is the monster being fought.
  /// [enemyCurrentHp] is the monster's current HP (for HP% conditions).
  /// [enemyRolledAttackType] is the attack type a `random` monster rolled
  /// at spawn, by default the one in the fight in progress.
  /// [enemyBarrier] is the monster's barrier left, by default the fight in
  /// progress's.
  ConditionContext buildCombatConditionContext({
    required CombatAction enemyAction,
    required int enemyCurrentHp,
    AttackType? enemyRolledAttackType,
    int? enemyBarrier,
    int? maxPlayerHp,
  }) {
    final maxHp = maxPlayerHp ?? this.maxPlayerHp;
    final playerHpPct = maxHp > 0
        ? (_playerHpGiven(maxHp) * 100 ~/ maxHp)
        : 100;
    final enemyMaxHp = enemyMaxHitpoints(enemyAction);
    final enemyHpPct = enemyMaxHp > 0
        ? (enemyCurrentHp * 100 ~/ enemyMaxHp)
        : 100;
    final activity = activeActivity;
    final enemyMaxBarrier = this.enemyMaxBarrier(enemyAction);
    final barrier =
        enemyBarrier ??
        (activity is CombatActivity ? activity.progress.monsterBarrier : 0);
    return ConditionContext(
      playerAttackType: attackStyle.combatType,
      enemyAttackType: enemyAction
          .attackTypeFor(
            enemyRolledAttackType ??
                (activity is CombatActivity
                    ? activity.progress.rolledAttackType
                    : null),
          )
          .combatType,
      playerDamageType: playerDamageType,
      enemyDamageType: enemyAction.damageType,
      playerHpPercent: playerHpPct,
      enemyHpPercent: enemyHpPct,
      enemyBarrierPercent: enemyMaxBarrier > 0
          ? 100 * barrier / enemyMaxBarrier
          : null,
      enemyMagicLevel: enemyAction.levels.magic,
      isFightingSlayerTask: isOnSlayerTask,
      isFightingBoss: enemyAction.isBoss,
      enemyEquipment: enemyAction.equipmentStats,
      activeEffectGroups: activity is CombatActivity
          ? activeEffectGroupKeys(activity.progress.effects)
          : const {},
      playerEquipment: playerEquipmentStats,
    );
  }

  /// The stats of the gear in slots that provide them
  /// (`Player.equipmentStats`), without modifiers. Summed once per set of
  /// gear: every combat condition context reads it.
  EquipmentStats get playerEquipmentStats {
    final gearSlots = equipment.gearSlots;
    final cached = _equipmentStats[gearSlots];
    if (cached != null && identical(cached.$1, registries)) return cached.$2;
    final stats = EquipmentStats.sum([
      for (final MapEntry(key: slot, value: item) in gearSlots.entries)
        if (registries.equipmentSlots[slot]?.providesEquipStats ?? true)
          item.equipmentStats,
    ]);
    _equipmentStats[gearSlots] = (registries, stats);
    return stats;
  }

  static final _equipmentStats = Expando<(Registries, EquipmentStats)>(
    'playerEquipmentStats',
  );

  /// [ConditionContext.activeEffectGroups] keys for [effects].
  Set<String> activeEffectGroupKeys(CombatEffectsState effects) {
    if (effects.isEmpty) return const {};
    final registry = registries.combatEffects;
    return {
      for (final group in EffectContributions.of(
        effects.player,
        registry,
      ).groups)
        'player:${group.toJson()}',
      for (final group in EffectContributions.of(
        effects.monster,
        registry,
      ).groups)
        'enemy:${group.toJson()}',
    };
  }

  /// Filters summoning familiar modifiers by combat type relevance
  /// (melee familiars only apply during melee combat, etc.).
  ///
  /// [conditionContext] is required - pass [ConditionContext.empty] if no
  /// conditional modifiers need to be evaluated, or a populated context
  /// for combat/HP-based conditions.
  ///
  /// The sources are gathered once per state: a combat event asks several
  /// times, in several contexts. Each context's provider shares the
  /// state's sources and what has been worked out from them.
  ModifierProvider createCombatModifierProvider({
    required ConditionContext conditionContext,
  }) {
    final outsideConditions = _combatModifiers[this] ??=
        _buildCombatModifierProvider();
    return identical(conditionContext, ConditionContext.empty)
        ? outsideConditions
        : outsideConditions.withConditionContext(
            _withStateContext(conditionContext),
          );
  }

  /// [createCombatModifierProvider]'s for each state, outside conditions.
  static final _combatModifiers = Expando<ModifierProvider>(
    'createCombatModifierProvider',
  );

  ModifierProvider _buildCombatModifierProvider() {
    final synergy = _getActiveSynergy();
    // Synergies with playerSummonAttack consumesOn apply during combat.
    final applicableSynergy =
        synergy != null && synergy.appliesTo(ConsumesOnType.playerSummonAttack)
        ? synergy
        : null;

    // Look up slayer area effect if fighting in a slayer area.
    final areaEffect = _getActiveSlayerAreaEffect();

    return ModifierProvider(
      registries: registries,
      table: modifierTable,
      equipment: equipment,
      selectedPotions: selectedPotions,
      actionStateGetter: actionState,
      agility: agility,
      activeSynergy: applicableSynergy,
      damageType: playerDamageType,
      conditionContext: _withStateContext(ConditionContext.empty),
      slayerAreaEffect: areaEffect,
      activePrayers: activePrayers,
      unholyPrayerMultiplier: unholyPrayerMultiplier,
      aura: activeAura,
      combatEffects: playerEffectContributions,
      attackStyleModifiers: registries.attackStyles.modifiersFor(attackStyle),
    );
  }

  /// Whether the player wears enough unholy gear to use unholy prayers:
  /// `allowUnholyPrayerUse` of at least 2 (`Player.canEnablePrayer`).
  bool get unholyPrayersAllowed =>
      createGlobalModifierProvider(
        conditionContext: ConditionContext.empty,
      ).allowUnholyPrayerUse >=
      2;

  /// How strongly the player's unholy prayers apply: the stacks of the
  /// Unholy Mark on the monster they fight (`Player.unholyPrayerMultiplier`),
  /// 0 out of a fight.
  num get unholyPrayerMultiplier {
    final activity = activeActivity;
    if (activity is! CombatActivity) return 0;
    return EffectContributions.of(
      activity.progress.effects.monster,
      registries.combatEffects,
    ).prayerMultiplier;
  }

  /// What the combat effects on the player add, while fighting.
  EffectContributions get playerEffectContributions {
    final activity = activeActivity;
    if (activity is! CombatActivity) return EffectContributions.none;
    return EffectContributions.of(
      activity.progress.effects.player,
      registries.combatEffects,
    );
  }

  /// Creates a ModifierProvider for global modifiers (auto-eat, etc.).
  ///
  /// Use this when querying modifiers that don't depend on a specific
  /// action or combat context.
  ///
  /// [conditionContext] is required - pass [ConditionContext.empty] if no
  /// conditional modifiers need to be evaluated, or a populated context
  /// for combat/HP-based conditions.
  ModifierProvider createGlobalModifierProvider({
    required ConditionContext conditionContext,
  }) {
    return ModifierProvider(
      registries: registries,
      table: modifierTable,
      equipment: equipment,
      selectedPotions: selectedPotions,
      actionStateGetter: actionState,
      agility: agility,
      activeSynergy: _getActiveSynergy(),
      damageType: playerDamageType,
      conditionContext: _withStateContext(conditionContext),
      activePrayers: activePrayers,
    );
  }

  /// The modifiers the player's side gives the monster they fight
  /// (Enemy.computeModifiers): worn gear, pets and item synergies, active
  /// prayers, the summoning synergy, and the conditional ones of gear,
  /// synergies and prayers whose condition holds in [conditionContext].
  ///
  /// Not yet included: food, auroras, attack styles and game modes (no
  /// base-game data gives them enemy modifiers, or the game mode is
  /// unsupported) and agility obstacles (expansion data only).
  ///
  /// Summed once per set of sources and conditions held: a fight asks on
  /// every event.
  EnemyModifiers enemyModifiers(ConditionContext conditionContext) {
    final table = modifierTable;
    final synergy = _getActiveSynergy();
    final prayers = activePrayers;
    final unholy = unholyPrayerMultiplier;
    final conditionals = [
      for (final conditional in [
        ...table.gearConditionalModifiers,
        ...?synergy?.conditionalModifiers,
        for (final prayer in prayers) ...prayer.conditionalModifiersFor(unholy),
      ])
        if (conditional.enemyModifiers != null) conditional,
    ];
    if (table.enemyModifiers.isEmpty &&
        synergy == null &&
        prayers.isEmpty &&
        conditionals.isEmpty) {
      return EnemyModifiers.none;
    }
    final context = _withStateContext(conditionContext);
    final inputs = _EnemyModifierInputs(
      synergy: synergy,
      prayers: prayers,
      unholyMultiplier: unholy,
      conditionsHeld: [
        for (final conditional in conditionals)
          context.evaluate(conditional.condition),
      ],
    );
    EnemyModifiers sum() => EnemyModifiers.sum([
      ...table.enemyModifiers,
      for (final prayer in prayers)
        ..._scaledPrayerModifiers(
          prayer.enemyModifiers,
          prayer.modifierMultiplier(unholy),
        ),
      ...?synergy?.enemyModifiers.modifiers,
      for (final (i, conditional) in conditionals.indexed)
        if (inputs.conditionsHeld[i]) ...conditional.enemyModifiers!.modifiers,
    ]);
    final cache = _enemyModifierCaches[table] ??= RecentResults();
    final cached = cache.lookup(inputs);
    if (cached != null) {
      assert(
        cached == sum(),
        'Cached enemy modifiers differ from a fresh sum: '
        'enemyModifiers misses an input.',
      );
      return cached;
    }
    return cache.store(inputs, sum());
  }

  /// [enemyModifiers] already summed, per modifier table.
  static final _enemyModifierCaches =
      Expando<RecentResults<_EnemyModifierInputs, EnemyModifiers>>(
        'enemyModifiers',
      );

  static List<ModifierData> _scaledPrayerModifiers(
    ModifierDataSet modifiers,
    num multiplier,
  ) => multiplier == 1
      ? modifiers.modifiers
      : modifiers.scaled(multiplier).modifiers;

  /// The prayers the player has on. Resolved once per set of active
  /// prayers: a fight asks for them on every attack.
  List<Prayer> get activePrayers {
    final active = prayer.active;
    if (active.isEmpty) return const [];
    final cached = _activePrayers[active];
    if (cached != null && identical(cached.$1, registries)) return cached.$2;
    final prayers = List<Prayer>.unmodifiable(
      active.map(registries.prayers.maybeById).nonNulls,
    );
    _activePrayers[active] = (registries, prayers);
    return prayers;
  }

  static final _activePrayers = Expando<(Registries, List<Prayer>)>(
    'activePrayers',
  );

  /// Fills in the parts of a condition context that come from the saved
  /// state: active potions and item charges.
  ConditionContext _withStateContext(ConditionContext context) =>
      context.copyWith(
        activePotionRecipes: registries.herblore.activeRecipeIds(
          selectedPotions,
        ),
        itemCharges: itemCharges,
      );

  /// Item synergies completed by the gear the player has equipped.
  List<ItemSynergy> get activeItemSynergies => modifierTable.itemSynergies;

  /// Whether every base-game familiar has reached [markPetMarkLevel], which
  /// unlocks the Mark pet (Melvor: `Summoning.checkForPetMark`).
  bool get qualifiesForMarkPet => registries.summoning.actions
      .where((familiar) => familiar.id.localId.namespace == 'melvorF')
      .every(
        (familiar) =>
            summoning.markLevel(familiar.productId) >= markPetMarkLevel,
      );

  /// Modifiers from equipment, shop, potions and the rest, without an active
  /// synergy or area effect. For rules those two depend on, so they don't
  /// recurse into themselves.
  ModifierProvider _baseModifierProvider() => ModifierProvider(
    registries: registries,
    table: modifierTable,
    equipment: equipment,
    selectedPotions: selectedPotions,
    actionStateGetter: actionState,
    agility: agility,
    activeSynergy: null,
  );

  /// Whether the synergy between familiars [a] and [b] is unlocked
  /// (Melvor: `Summoning.isSynergyUnlocked`): each familiar's mark level must
  /// exceed the other's tier, so a tier 1 pair unlocks at mark level 2 and a
  /// tier 3 partner needs level 4. `unlockAllSummoningSynergies` unlocks
  /// every pair.
  bool isSynergyUnlocked(SummoningAction a, SummoningAction b) {
    if (_baseModifierProvider().unlockAllSummoningSynergies > 0) return true;
    return a.tier < summoning.markLevel(b.productId) &&
        b.tier < summoning.markLevel(a.productId);
  }

  /// The marks [familiar] still needs for its side of the synergy with
  /// [partner]: its mark level must exceed [partner]'s tier
  /// ([isSynergyUnlocked]). 0 once it does.
  int synergyMarksNeeded(SummoningAction familiar, SummoningAction partner) {
    final level = min(partner.tier + 1, maxMarkLevel);
    final needed = markLevelThresholds[level - 1];
    return max(0, needed - summoning.marksFor(familiar.productId));
  }

  /// Returns the active synergy if both summon slots have tablets equipped,
  /// a synergy exists for the pair and it is unlocked ([isSynergyUnlocked]).
  SummoningSynergy? getActiveSynergy() => _getActiveSynergy();

  SummoningSynergy? _getActiveSynergy() {
    final tablet1 = equipment.gearInSlot(EquipmentSlot.summon1);
    final tablet2 = equipment.gearInSlot(EquipmentSlot.summon2);

    // Both slots must have tablets
    if (tablet1 == null || tablet2 == null) return null;
    if (!tablet1.isSummonTablet || !tablet2.isSummonTablet) return null;

    // Get the summoning actions for each tablet
    final action1 = registries.summoning.actionForTablet(tablet1.id);
    final action2 = registries.summoning.actionForTablet(tablet2.id);
    if (action1 == null || action2 == null) return null;

    if (!isSynergyUnlocked(action1, action2)) return null;
    return registries.summoningSynergies.findSynergy(
      action1.summonId,
      action2.summonId,
    );
  }

  /// The player-targeting slayer area effect of the current fight, at its
  /// magnitude after negation, or null.
  SlayerAreaEffect? _getActiveSlayerAreaEffect() {
    final active = _activeSlayerAreaEffect();
    if (active == null) return null;
    final (:effect, :magnitude, area: _) = active;
    if (effect.target != AreaEffectTarget.player) return null;
    return SlayerAreaEffect(
      target: effect.target,
      magnitude: magnitude,
      modifiers: effect.modifiers,
    );
  }

  /// [monster]'s max hitpoints in this fight, with its passives' and its
  /// area's `maxHitpoints` and `flatMaxHitpoints` (Enemy.computeMaxHP).
  int enemyMaxHitpoints(CombatAction monster) => MonsterCombatStats.fromAction(
    monster,
    numberMultiplier: numberMultiplier,
    areaPassives: enemyAreaPassives(monster),
  ).maxHitpoints;

  /// [monster]'s max barrier in this fight: its `barrierPercent` of its
  /// max hitpoints, floored (Character.computeMaxBarrier); 0 without one.
  int enemyMaxBarrier(CombatAction monster) => monster.hasBarrier
      ? (enemyMaxHitpoints(monster) * monster.barrierPercent / 100).floor()
      : 0;

  /// Combat passives the current fight's area gives [monster], on top of
  /// its own (`CombatManager.getPassivesForMonster` and
  /// `computeUnsavedPassives`, combatManager.js):
  /// - a dungeon's `bossOnlyPassives` for its bosses and `nonBossPassives`
  ///   for the rest;
  /// - a stronghold's tier passives for every monster, and its
  ///   `bossOnlyPassives` for its boss;
  /// - an enemy-targeting slayer area effect, as one passive at its
  ///   magnitude after the player's negation (`BaseManager.addAreaEffect`);
  /// - in a combat event area, the slayer area's effect plus the event's
  ///   passives (`CombatManager.computePassivesForEnemy`): every picked
  ///   passive, the event's enemy passives for all but its bosses, and its
  ///   boss passives for the monster just before the boss (or the last
  ///   monster, in an area the boss doesn't close).
  List<CombatPassive> enemyAreaPassives(CombatAction monster) {
    final activity = activeActivity;
    if (activity is! CombatActivity) return const [];
    List<CombatPassive> resolve(Iterable<MelvorId> ids) => [
      for (final id in ids) registries.combatEffects.passive(id),
    ];
    switch (activity.context) {
      case MonsterCombatContext():
        return const [];
      case SlayerAreaCombatContext():
        return _enemySlayerAreaEffectPassives();
      case SequenceCombatContext(
        sequenceType: SequenceType.event,
        :final currentMonsterIndex,
        :final monsterIds,
      ):
        final eventState = combatEvent;
        if (eventState == null) return _enemySlayerAreaEffectPassives();
        final event = registries.combat.eventById(eventState.eventId);
        final bossPassiveIndex =
            monsterIds.length - (eventState.atLastArea ? 2 : 1);
        return [
          ...resolve(eventState.passiveIds),
          if (!event.isBoss(monster.id.localId))
            for (final id in event.enemyPassiveIds)
              if (id == CombatEvent.controlledAfflictionId)
                CombatEvent.controlledAffliction(eventState.stage)
              else
                registries.combatEffects.passive(id),
          if (currentMonsterIndex == bossPassiveIndex)
            ...resolve(event.bossPassiveIds),
          ..._enemySlayerAreaEffectPassives(),
        ];
      case SequenceCombatContext(
        sequenceType: SequenceType.dungeon,
        :final sequenceId,
      ):
        final dungeon = registries.combat.dungeons.byId(sequenceId);
        return resolve(
          monster.isBoss
              ? dungeon.bossOnlyPassiveIds
              : dungeon.nonBossPassiveIds,
        );
      case SequenceCombatContext(
        sequenceType: SequenceType.stronghold,
        :final sequenceId,
        :final strongholdTier,
      ):
        final stronghold = registries.combat.strongholds.byId(sequenceId);
        return resolve([
          if (monster.isBoss) ...stronghold.bossOnlyPassiveIds,
          ...stronghold.tier(strongholdTier).passiveIds,
        ]);
    }
  }

  /// The current fight's enemy-targeting slayer area effect as a passive,
  /// or nothing.
  List<CombatPassive> _enemySlayerAreaEffectPassives() {
    final active = _activeSlayerAreaEffect();
    if (active == null) return const [];
    final (:area, :effect, :magnitude) = active;
    if (effect.target != AreaEffectTarget.enemy) return const [];
    return [effect.enemyPassive(area, magnitude)];
  }

  static const _runicRuinsId = MelvorId('melvorF:Runic_Ruins');

  /// The current fight's slayer area effect, if it does anything at the
  /// magnitude left after the player's flatSlayerAreaEffectNegation.
  ///
  /// During a combat event with its stronger-area-effects passive picked,
  /// the magnitude is raised first (`CombatManager.getAreaEffectMagnitude`).
  ({SlayerArea area, SlayerAreaEffect effect, int magnitude})?
  _activeSlayerAreaEffect() {
    final areaId = activeSlayerAreaId;
    if (areaId == null) return null;

    final area = registries.slayer.areas.byId(areaId);
    if (area == null) return null;
    // Runic Ruins' effect spares magic users (BaseManager.computeAreaEffects
    // checks the area by id).
    if (area.id == _runicRuinsId &&
        attackStyle.combatType == CombatType.magic) {
      return null;
    }

    final effect = area.areaEffect;
    if (effect == null || effect.isEmpty) return null;

    // Compute negation from equipment/shop/etc (without area effect itself).
    final strongerEffects =
        combatEvent?.hasPassive(CombatEvent.strongerAreaEffectsPassiveId) ??
        false;
    final magnitude = effect.magnitudeAfter(
      _baseModifierProvider().flatSlayerAreaEffectNegation,
      bonus: strongerEffects ? CombatEvent.strongerAreaEffectsBonus : 0,
    );
    if (magnitude == 0) return null;
    return (area: area, effect: effect, magnitude: magnitude);
  }

  /// Pets of [skill] the player has not found yet.
  List<Pet> lockedSkillPets(Skill skill) => [
    for (final pet in registries.pets.petsForSkill(skill.id))
      if (!unlockedPets.contains(pet.id)) pet,
  ];

  /// Rolls once for each undiscovered pet of [skill] after a completed action
  /// with the given [intervalSeconds], returning the ids of pets found.
  ///
  /// See `rollForPets` in Melvor's skill.js and `rollForSkillPet` in pets.js.
  List<MelvorId> rollSkillPets(
    Skill skill, {
    required double intervalSeconds,
    required Random random,
    Realm? realm,
  }) {
    return [
      for (final (petId, chance) in skillPetChances(
        skill,
        intervalSeconds: intervalSeconds,
        realm: realm,
      ))
        if (random.nextDouble() < chance) petId,
    ];
  }

  /// The undiscovered pets of [skill] one completed action with the given
  /// [intervalSeconds] can find, with each one's chance. An action in
  /// [realm] finds only the pets of that realm; a null [realm] (no action)
  /// finds any (Skill.rollForPets).
  List<(MelvorId petId, double chance)> skillPetChances(
    Skill skill, {
    required double intervalSeconds,
    Realm? realm,
  }) {
    final skillState = this.skillState(skill);
    final locationChance = _baseModifierProvider().skillPetLocationChance;
    // Harvesting's pet chance uses its abyssal level; its level stays 1
    // (PetManager.rollForSkillPet).
    final level = skill == Skill.harvesting
        ? skillState.abyssalLevel
        : skillState.skillLevel;
    return [
      for (final pet in lockedSkillPets(skill))
        if (realm == null || pet.dropsInRealm(realm))
          (
            pet.id,
            pet.skillChance(
              intervalSeconds: pet.scaleChanceWithMasteryPool
                  ? intervalSeconds *
                        (1 +
                            skillState.masteryPoolPercent(registries, skill) /
                                100)
                  : intervalSeconds,
              level: level,
              locationChancePercent: locationChance.toDouble(),
            ),
          ),
    ];
  }

  /// Township pets are found by the town itself rather than by completing
  /// actions: each hourly update gives every undiscovered one a 1 in 120
  /// chance (`rollForPets` and `chanceForPet` in Melvor's township.js).
  List<MelvorId> rollTownshipPets(Random random) => [
    for (final pet in lockedSkillPets(Skill.town))
      if (random.nextDouble() < 1 / (24 * 5)) pet.id,
  ];

  /// Rolls duration for a skill action and applies all relevant modifiers.
  /// Percentage modifiers are applied first, then flat modifiers.
  int rollDurationWithModifiers(
    SkillAction action,
    Random random,
    ShopRegistry shopRegistry,
  ) {
    final ticks = action.rollDuration(random);
    return _modifiedTicks(action, ticks);
  }

  /// Cleans up state when leaving the current activity.
  ///
  /// This is the single point of control for all activity transition cleanup.
  /// Called before starting any new activity to ensure proper state cleanup.
  ///
  /// With [CookingActivity], cooking progress is stored in the activity itself,
  /// so it's automatically cleared when the activity is replaced.
  /// Recipe assignments remain in [CookingState] and are preserved.
  ///
  /// Leaving a fight while the monster is alive counts as running away from
  /// it unless [fled] is false (CombatManager.stop: the player died).
  ///
  /// The activity being left is remembered as [lastActivity], unless
  /// [restarting] says the same action is starting again (the tick loop
  /// restarts a fight that way after each kill).
  GlobalState _prepareForActivitySwitch({
    required bool stayingInCooking,
    bool fled = true,
    bool restarting = false,
  }) {
    final activity = activeActivity;
    if (activity == null) return this;
    final ranAway =
        fled &&
        activity is CombatActivity &&
        !activity.progress.isSpawning &&
        activity.progress.monsterHp > 0;
    if (restarting && !ranAway) return this;
    // Leaving a fight banks its loot (CombatManager.stop), unless the player
    // died.
    final looted = fled && !restarting && activity is CombatActivity
        ? _collectingLoot()
        : this;
    return looted.copyWith(
      lastActivity: restarting ? null : activity,
      statistics: ranAway
          ? statistics.adding(
              StatisticsTally()..addMonster(
                activity.context.currentMonsterId,
                MonsterStat.ranAway,
              ),
            )
          : null,
    );
  }

  /// This state with the loot container moved into the bank. Stacks that
  /// don't fit stay in the container.
  GlobalState _collectingLoot() {
    if (loot.isEmpty) return this;
    var bank = inventory;
    final remaining = <ItemStack>[];
    for (final stack in loot.stacks) {
      if (bank.canAdd(stack.item, capacity: inventoryCapacity)) {
        bank = bank.adding(stack);
      } else {
        remaining.add(stack);
      }
    }
    return copyWith(
      inventory: bank,
      loot: LootState(stacks: remaining),
    );
  }

  GlobalState startAction(Action action, {required Random random}) {
    return _startActionImpl(
      action,
      skillDuration: (a) =>
          rollDurationWithModifiers(a, random, registries.shop),
    )._keepingHpAcrossActivity(this);
  }

  /// Starts multi-tree woodcutting, cutting two trees simultaneously.
  ///
  /// The slower tree becomes the primary (sets the timer), the faster tree
  /// becomes the secondary (its output is scaled by M_Action multiplier).
  /// Both trees must be in the same realm (Woodcutting.selectTree).
  GlobalState startMultiTreeWoodcutting(
    WoodcuttingTree tree1,
    WoodcuttingTree tree2, {
    required Random random,
  }) {
    if (tree1.placement.realm != tree2.placement.realm) {
      throw StateError(
        'Cannot cut ${tree1.name} and ${tree2.name} together: '
        'they are in different realms',
      );
    }
    _checkCanStartAction(Skill.woodcutting);
    _requireLevelRequirements(tree1);
    _requireLevelRequirements(tree2);

    final prepared = _prepareForActivitySwitch(stayingInCooking: false);

    final ticks1 = prepared.rollDurationWithModifiers(
      tree1,
      random,
      registries.shop,
    );
    final ticks2 = prepared.rollDurationWithModifiers(
      tree2,
      random,
      registries.shop,
    );

    // Primary tree is the slower one (sets the timer)
    final WoodcuttingTree primary;
    final WoodcuttingTree secondary;
    final int totalTicks;
    if (ticks1 >= ticks2) {
      primary = tree1;
      secondary = tree2;
      totalTicks = ticks1;
    } else {
      primary = tree2;
      secondary = tree1;
      totalTicks = ticks2;
    }

    return prepared.copyWith(
      activeActivity: SkillActivity(
        skill: Skill.woodcutting,
        actionId: primary.id.localId,
        progressTicks: 0,
        totalTicks: totalTicks,
        secondaryActionId: secondary.id.localId,
      ),
    );
  }

  /// Starts an action using deterministic mean duration (no randomness).
  ///
  /// Used during planning/solver to get consistent state projections.
  /// For actual gameplay execution, use [startAction] instead.
  GlobalState startActionDeterministic(Action action) {
    return _startActionImpl(
      action,
      skillDuration: meanDurationWithModifiers,
    )._keepingHpAcrossActivity(this);
  }

  /// Throws if the player cannot start an action in [skill] right now.
  void _checkCanStartAction([Skill? skill]) {
    if (skill != null) _requireSkillUnlocked(skill);
    if (isGameOver) {
      throw StateError('Cannot start an action: the character has died');
    }
    if (isStunned) {
      throw const StunnedException('Cannot start action while stunned');
    }
  }

  /// Throws [ActionLockedException] if [action]'s levels or realm lock it.
  void _requireLevelRequirements(Masterable action) {
    final reason = unmetLevelRequirement(action);
    if (reason != null) {
      throw ActionLockedException('Cannot start ${action.name}: $reason');
    }
  }

  GlobalState _startActionImpl(
    Action action, {
    required int Function(SkillAction) skillDuration,
  }) {
    // Agility trains by running the built course; an obstacle is not an
    // action of its own (Melvor: `Agility.startAgilityCourse`).
    if (action is AgilityObstacle) {
      throw ArgumentError.value(
        action.name,
        'action',
        'Agility obstacles run as part of the course: use startAgilityCourse',
      );
    }
    _checkCanStartAction(action.skill);
    if (action is SkillAction) {
      _requireLevelRequirements(action);
      if (unmetDamageType(action) case final reason?) {
        throw ActionLockedException('Cannot start ${action.name}: $reason');
      }
    }
    if (action is CombatAction) {
      _requireCombatUnlocked();
      // A monster is fought in its area (Melvor: `CombatManager.selectMonster`
      // with `Game.getMonsterArea`), so that area's requirements apply.
      final area = registries.monsterArea(action.id.localId);
      if (area is SlayerArea) _requireSkillUnlocked(Skill.slayer);
      if (area != null) _requireCanEnter(area);
      _throwIfError(monsterDamageTypeError(action));
    }

    // Prepare state for activity switch (handles cooking cleanup, etc.)
    final stayingInCooking = action is CookingAction;
    var prepared = _prepareForActivitySwitch(
      stayingInCooking: stayingInCooking,
      restarting: currentActionId == action.id,
    );

    final actionId = action.id;
    int totalTicks;

    if (action is CookingAction) {
      // Cooking uses CookingActivity for multi-area progress tracking
      final inputs = prepared.effectiveInputs(action);

      // Validate that all required items are available
      for (final requirement in inputs.entries) {
        final item = registries.items.byId(requirement.key);
        final itemCount = prepared.inventory.countOfItem(item);
        if (itemCount < requirement.value) {
          throw Exception(
            'Cannot start ${action.name}: Need ${requirement.value} '
            '${requirement.key.name}, but only have $itemCount',
          );
        }
      }

      totalTicks = skillDuration(action);
      final activeArea = CookingArea.fromCategoryId(action.categoryId)!;

      // The area shows what it cooks, however the cook was started (the
      // resume button starts a recipe the area may no longer have selected).
      if (prepared.cooking.areaState(activeArea).recipeId != actionId) {
        prepared = prepared.copyWith(
          cooking: prepared.cooking.withAreaState(
            activeArea,
            CookingAreaState(recipeId: actionId),
          ),
        );
      }

      // Build area progress from CookingState recipe assignments.
      // Each area with a recipe gets initialized with full countdown.
      final areaProgress = <CookingArea, CookingAreaProgress>{};
      for (final (area, areaState) in prepared.cooking.allAreas) {
        final recipeId = areaState.recipeId;
        if (recipeId == null) continue;

        // The active area cooks at the recipe's interval; the others cook
        // passively.
        final recipe = registries.cooking.byId(recipeId.localId);
        if (recipe == null) continue;
        final areaTicks = area == activeArea
            ? skillDuration(recipe)
            : prepared.passiveCookingTicks(recipe);

        areaProgress[area] = CookingAreaProgress(
          recipeId: recipeId,
          ticksRemaining: areaTicks,
          totalTicks: areaTicks,
        );
      }

      return prepared.copyWith(
        activeActivity: CookingActivity(
          activeArea: activeArea,
          activeRecipeId: actionId,
          areaProgress: areaProgress,
          progressTicks: 0,
          totalTicks: totalTicks,
        ),
      );
    } else if (action is SkillAction) {
      final inputs = prepared.effectiveInputs(action);

      // Validate that all required items are available for skill actions
      for (final requirement in inputs.entries) {
        final item = registries.items.byId(requirement.key);
        final itemCount = prepared.inventory.countOfItem(item);
        if (itemCount < requirement.value) {
          throw Exception(
            'Cannot start ${action.name}: Need ${requirement.value} '
            '${requirement.key.name}, but only have $itemCount',
          );
        }
      }
      totalTicks = skillDuration(action);
      return prepared.copyWith(
        activeActivity: SkillActivity(
          skill: action.skill,
          actionId: actionId.localId,
          progressTicks: 0,
          totalTicks: totalTicks,
        ),
      );
    } else if (action is CombatAction) {
      return prepared._withCombatStarted(
        action,
        area: registries.monsterArea(action.id.localId),
      );
    } else {
      throw Exception('Unknown action type: ${action.runtimeType}');
    }
  }

  /// Starts a dungeon run, fighting monsters in order.
  ///
  /// [random] fills any random monster slots (e.g. Into the Mist). A
  /// dungeon with an event (Impending Darkness) starts that event instead
  /// ([startCombatEvent]), as `CombatManager.selectDungeon` does.
  ///
  /// Throws [StateError] if [dungeon]'s entry requirements aren't met.
  GlobalState startDungeon(Dungeon dungeon, {required Random random}) {
    _requireCombatUnlocked();
    _requireCanEnter(dungeon);
    if (dungeon.eventId case final eventId?) {
      return startCombatEvent(
        registries.combat.eventById(eventId),
        random: random,
      );
    }
    return _startSequence(
      type: SequenceType.dungeon,
      id: dungeon.id,
      monsterIds: registries.combat.rollMonsterIds(dungeon.monsterIds, random),
    );
  }

  /// The items [stronghold] needs worn at [tier] that the player isn't
  /// wearing. Empty when the player can fight that tier.
  ///
  /// Melvor: `CombatManager.canFightInStrongholdTier`.
  List<Item> missingStrongholdTierItems(
    Stronghold stronghold,
    StrongholdTier tier,
  ) => [
    for (final id in stronghold.tier(tier).requiredItemIds)
      if (!equipment.hasItemEquipped(id)) registries.items.byId(id),
  ];

  /// Starts a stronghold run at [tier], fighting monsters in order.
  ///
  /// Throws [StateError] if the stronghold's entry requirements aren't met
  /// or the tier's required items aren't worn.
  GlobalState startStronghold(
    Stronghold stronghold, {
    required Random random,
    StrongholdTier tier = StrongholdTier.standard,
  }) {
    _requireCombatUnlocked();
    _requireCanEnter(stronghold);
    final missing = missingStrongholdTierItems(stronghold, tier);
    if (missing.isNotEmpty) {
      throw StateError(
        '${stronghold.nameAt(tier)} needs ${missing.first.name} equipped',
      );
    }
    return _startSequence(
      type: SequenceType.stronghold,
      id: stronghold.id,
      monsterIds: registries.combat.rollMonsterIds(
        stronghold.monsterIds,
        random,
      ),
      strongholdTier: tier,
    );
  }

  GlobalState _startSequence({
    required SequenceType type,
    required MelvorId id,
    required List<MelvorId> monsterIds,
    StrongholdTier strongholdTier = StrongholdTier.standard,
  }) {
    if (isStunned) {
      throw StunnedException('Cannot start ${type.name} while stunned');
    }
    if (monsterIds.isEmpty) {
      throw ArgumentError('${type.name} has no monsters: $id');
    }

    final prepared = _prepareForActivitySwitch(stayingInCooking: false);

    final firstMonster = registries.combat.monsterById(monsterIds.first);

    final pStats = computePlayerStats(
      prepared,
      conditionContext: ConditionContext.empty, // Combat not yet started.
    );
    final totalTicks = attackIntervalTicks(pStats.attackSpeed);

    final modifiers = prepared.createCombatModifierProvider(
      conditionContext: ConditionContext.empty, // Combat not yet started.
    );
    final spawnTicks = calculateMonsterSpawnTicks(
      modifiers.flatMonsterRespawnInterval,
    );

    return prepared.copyWith(
      activeActivity: CombatActivity(
        context: SequenceCombatContext(
          sequenceType: type,
          sequenceId: id,
          currentMonsterIndex: 0,
          monsterIds: monsterIds,
          strongholdTier: strongholdTier,
        ),
        progress: CombatProgressState.start(
          firstMonster,
          pStats,
          spawnTicks: spawnTicks,
        ),
        progressTicks: 0,
        totalTicks: totalTicks,
      ),
    );
  }

  /// Rolls a new [SlayerTask] for the given [category] without modifying
  /// state. Returns `null` if no eligible monsters exist.
  SlayerTask? rollSlayerTask({
    required SlayerTaskCategory category,
    required Random random,
  }) {
    final eligibleMonsters = slayerTaskMonsters(category);
    if (eligibleMonsters.isEmpty) return null;

    // A new task never repeats the monster of the one it replaces, unless it
    // is the only choice (slayer.js `getMonsterSelection`).
    final current = slayerTask?.monsterId;
    if (current != null && eligibleMonsters.length > 1) {
      eligibleMonsters.removeWhere((m) => m.id.localId == current);
    }

    final monster = eligibleMonsters[random.nextInt(eligibleMonsters.length)];

    return SlayerTask(
      categoryId: category.id,
      monsterId: monster.id.localId,
      killsRequired: slayerTaskLength(category, random),
      killsCompleted: 0,
    );
  }

  /// The monsters a task in [category] may ask for (slayer.js
  /// `getMonsterSelection`): `canSlayer` ones the category's selection picks,
  /// found in an area of the category's realm that lets the player in
  /// ([_slayerTaskCanTarget]).
  List<CombatAction> slayerTaskMonsters(SlayerTaskCategory category) {
    final selection = category.monsterSelection;
    final candidates = switch (selection) {
      CombatLevelSelection() => registries.combat.monsters.where(
        (monster) => selection.contains(monster.combatLevel),
      ),
      AbyssSelection(:final areaId) => {
        for (final id in registries.combat.dungeons.byId(areaId).monsterIds)
          registries.combat.monsterById(id),
      },
    };
    final softItems = !autoSlayerEnabled;
    return [
      for (final monster in candidates)
        if (monster.canSlayer &&
            _slayerTaskCanTarget(monster, category.realm, softItems: softItems))
          monster,
    ];
  }

  /// How many kills a new task of [category] asks for
  /// (`SlayerTask.getTaskLength`), at the category's Slayer level and with
  /// the `slayerTaskLength` modifier ([rollSlayerTaskLength]).
  int slayerTaskLength(SlayerTaskCategory category, Random random) =>
      rollSlayerTaskLength(
        category,
        level: slayerLevelFor(category),
        lengthModifier: createGlobalModifierProvider(
          conditionContext: ConditionContext.empty,
        ).slayerTaskLength,
        random: random,
      );

  /// Whether Auto Slayer is unlocked and switched on, so a finished task
  /// rolls the next one and sends the player to it.
  bool get autoSlayerEnabled =>
      settings[GameplaySetting.autoSlayer] &&
      createGlobalModifierProvider(
            conditionContext: ConditionContext.empty,
          ).autoSlayerUnlocked >
          0;

  /// The Slayer level that gates and scales [category]'s tasks: abyssal
  /// Slayer for an abyssal category (slayer.js `extendTask`,
  /// `getTaskLength`).
  int slayerLevelFor(SlayerTaskCategory category) {
    final slayer = skillState(Skill.slayer);
    return category.isAbyssal ? slayer.abyssalLevel : slayer.skillLevel;
  }

  /// Whether the player may roll tasks in [category]: its realm is open and
  /// they have its Slayer level and, for an abyssal one, its abyssal Slayer
  /// level (slayer.js `SlayerTaskMenuElement`).
  bool canRollSlayerCategory(SlayerTaskCategory category) {
    final slayer = skillState(Skill.slayer);
    return isRealmUnlocked(category.realm) &&
        slayer.skillLevel >= category.level &&
        slayer.abyssalLevel >= category.abyssalLevel;
  }

  /// Whether a slayer task in [realm] can ask for [monster]: it is found in
  /// [realm] in an area that lets the player in, so a task never asks for a
  /// monster behind a locked area or in another realm (slayer.js
  /// `getMonsterSelection`). With [softItems] (Auto Slayer off), an area's
  /// slayer item only needs to have been found, not worn
  /// (`Slayer.checkRequirements`).
  bool _slayerTaskCanTarget(
    CombatAction monster,
    Realm realm, {
    required bool softItems,
  }) {
    final area = registries.monsterArea(monster.id.localId);
    if (area == null) return realm == Realm.melvor;
    if (area.rules.realm != realm) return false;
    return entryRequirementsOf(area).every(
      (requirement) => switch (requirement) {
        SlayerItemRequirement() when softItems => requirement.isFound(this),
        _ => requirement.isMet(this),
      },
    );
  }

  /// Starts a slayer task for the given category.
  ///
  /// This rolls a random monster based on the category's selection criteria
  /// and a random number of kills required. Deducts the roll cost.
  GlobalState startSlayerTask({
    required SlayerTaskCategory category,
    required Random random,
  }) {
    _requireSkillUnlocked(Skill.slayer);
    if (isStunned) {
      throw const StunnedException('Cannot start slayer task while stunned');
    }

    if (!canRollSlayerCategory(category)) {
      throw ArgumentError('${category.name} tasks are locked');
    }

    final cost = slayerRollCost(category);
    if (!canAffordCosts(cost)) {
      throw ArgumentError('Not enough currency to roll slayer task');
    }

    final task = rollSlayerTask(category: category, random: random);
    if (task == null) {
      throw StateError('No eligible monsters for ${category.name} slayer task');
    }

    return _payCosts(cost).copyWith(slayerTask: task);
  }

  /// The currency cost of rolling a task in [category], after the
  /// `slayerTaskCost` modifier (slayer.js `getRollCosts`).
  CurrencyCosts slayerRollCost(SlayerTaskCategory category) =>
      _modifiedCosts(category.rollCost, 'slayerTaskCost');

  /// The currency cost of extending the active task, after the
  /// `slayerTaskExtensionCost` modifier (slayer.js `getExtensionCosts`).
  CurrencyCosts slayerExtensionCost(SlayerTaskCategory category) =>
      _modifiedCosts(category.extensionCost, 'slayerTaskExtensionCost');

  /// Scales [base] by a percentage cost modifier. Each amount is floored and
  /// the multiplier never goes below zero.
  CurrencyCosts _modifiedCosts(CurrencyCosts base, String modifier) {
    if (base.isEmpty) return base;
    final percent = createGlobalModifierProvider(
      conditionContext: ConditionContext.empty,
    ).getModifier(modifier).toInt();
    final multiplier = max(1 + percent / 100, 0);
    return CurrencyCosts([
      for (final cost in base.costs)
        CurrencyStack(cost.currency, (cost.amount * multiplier).floor()),
    ]);
  }

  /// Whether the player holds every currency in [costs].
  bool canAffordCosts(CurrencyCosts costs) =>
      costs.costs.every((c) => currency(c.currency) >= c.amount);

  /// A copy with [costs] paid.
  GlobalState _payCosts(CurrencyCosts costs) {
    var paid = this;
    for (final cost in costs.costs) {
      paid = paid.addCurrency(cost.currency, -cost.amount);
    }
    return paid;
  }

  /// Whether the active slayer task can be extended: it exists, has not been
  /// extended before and the extension is affordable.
  bool get canExtendSlayerTask {
    final task = slayerTask;
    if (task == null || task.extended) return false;
    final category = registries.slayer.taskCategories.byId(task.categoryId);
    return canAffordCosts(slayerExtensionCost(category));
  }

  /// Extends the active slayer task once for a fee, adding
  /// `extensionMultiplier * (10 + slayerLevel / 5)` kills
  /// (slayer.js `extendTask`).
  GlobalState extendSlayerTask() {
    final task = slayerTask;
    if (task == null) throw StateError('No slayer task to extend');
    if (task.extended) throw StateError('Slayer task is already extended');
    final category = registries.slayer.taskCategories.byId(task.categoryId);
    final cost = slayerExtensionCost(category);
    if (!canAffordCosts(cost)) {
      throw ArgumentError('Not enough currency to extend slayer task');
    }
    final level = slayerLevelFor(category);
    final extraKills = category.extensionMultiplier * (10 + level ~/ 5);
    return _payCosts(cost).copyWith(
      slayerTask: task.copyWith(
        killsRequired: task.killsRequired + extraKills,
        extended: true,
      ),
    );
  }

  /// [zones] in realms the player has opened, the ones Melvor lists.
  List<T> zonesInOpenRealms<T extends CombatZone>(Iterable<T> zones) => [
    for (final zone in zones)
      if (isRealmUnlocked(zone.rules.realm)) zone,
  ];

  /// What must be met before a fight in [zone] starts, in this save's game
  /// mode (`CombatArea.entryRequirements`).
  List<ShopRequirement> entryRequirementsOf(CombatZone zone) =>
      zone.entryRequirementsIn(gameMode.id);

  /// Whether the player meets every entry requirement of [zone], in a realm
  /// they have opened (Melvor shows only the selected realm's areas).
  bool meetsEntryRequirements(CombatZone zone) =>
      isRealmUnlocked(zone.rules.realm) &&
      entryRequirementsOf(zone).every((req) => req.isMet(this));

  /// The entry requirements of [zone] the player hasn't met. Empty when a
  /// fight there can start. Melvor: `CombatManager.checkAreaEntryRequirements`.
  List<ShopRequirement> unmetEntryRequirements(CombatZone zone) =>
      entryRequirementsOf(zone).where((req) => !req.isMet(this)).toList();

  /// Whether the player still meets the entry requirements of the area the
  /// current fight is in, and for a stronghold still wears its tier's items.
  /// True when not fighting.
  ///
  /// Requirements can stop being met mid-fight (a bypass modifier from a
  /// potion or Astrology goes away); while they are, every player and
  /// familiar attack misses (Melvor: `CombatManager.areaRequirementsMet`,
  /// checked in `Player.rollToHit` and `Player.summonAttack`).
  bool get fightAreaRequirementsMet {
    final activity = activeActivity;
    if (activity is! CombatActivity) return true;
    final zone = fightZone;
    if (activity.context case SequenceCombatContext(:final strongholdTier)
        when zone is Stronghold &&
            missingStrongholdTierItems(zone, strongholdTier).isNotEmpty) {
      return false;
    }
    return zone == null || meetsEntryRequirements(zone);
  }

  /// Where the current fight is: its slayer area, dungeon or stronghold,
  /// or for a lone monster the area it is fought in
  /// ([Registries.monsterArea]). Null when not fighting, or for a monster
  /// fought outside any area.
  CombatZone? get fightZone {
    final activity = activeActivity;
    if (activity is! CombatActivity) return null;
    return switch (activity.context) {
      MonsterCombatContext(:final monsterId) => registries.monsterArea(
        monsterId,
      ),
      SlayerAreaCombatContext(:final slayerAreaId) =>
        registries.slayer.areas.byId(slayerAreaId),
      SequenceCombatContext(
        sequenceType: SequenceType.dungeon,
        :final sequenceId,
      ) =>
        registries.combat.dungeons.byId(sequenceId),
      SequenceCombatContext(
        sequenceType: SequenceType.stronghold,
        :final sequenceId,
      ) =>
        registries.combat.strongholds.byId(sequenceId),
      // An event area is a slayer area (startCombatEventArea).
      SequenceCombatContext(
        sequenceType: SequenceType.event,
        :final sequenceId,
      ) =>
        registries.slayer.areas.byId(sequenceId),
    };
  }

  /// The realm of the current fight's area ([fightZone]), or Melvor's realm
  /// outside one (`CombatManager.areaRealm`). Combat rolls summoning marks
  /// and Ancient Relics in this realm.
  Realm get fightRealm => fightZone?.rules.realm ?? Realm.melvor;

  /// The category of the current fight's area ([fightZone]), which scopes
  /// `damageDealtToMonstersInArea`. Null outside an area, as in Melvor,
  /// whose `BaseManager.areaModQuery` is empty with no selected area.
  MelvorId? get fightAreaCategoryId => switch (fightZone) {
    final zone? => registries.combat.areaCategories.categoryFor(zone.id),
    null => null,
  };

  /// Whether [zone] lets the player fight with the damage their weapon
  /// deals ([playerDamageType]). Melvor:
  /// `CombatManager.isCurrentDamageTypeDisallowed`, which every area
  /// selection checks. An area's `overrideDamageType` (Pure, on
  /// strongholds) is immune to no damage type, so it never blocks entry.
  bool allowsPlayerDamageType(CombatZone zone) =>
      zone.rules.allows(playerDamageType);

  /// Throws [StateError] unless the player meets [zone]'s entry
  /// requirements and may fight there with the damage they deal.
  void _requireCanEnter(CombatZone zone) {
    if (!meetsEntryRequirements(zone)) {
      throw StateError('Cannot enter ${zone.name}: requirements not met');
    }
    _throwIfError(zoneDamageTypeError(zone));
  }

  static void _throwIfError(String? error) {
    if (error != null) throw StateError(error);
  }

  /// Whether a running combat event locks every fight outside its own
  /// areas, until it is finished, the player dies or it is stopped (Melvor:
  /// `BANE_EVENT_START_TEXT`, "This event will lock all Combat content").
  bool get isCombatLockedByEvent => combatEvent != null;

  /// Throws [StateError] while a combat event locks other fights
  /// ([isCombatLockedByEvent]).
  void _requireCombatUnlocked() {
    if (isCombatLockedByEvent) {
      throw StateError('Only the running combat event can be fought');
    }
  }

  /// Returns the active slayer area ID if the player is in one, or null.
  /// A combat event area is a slayer area.
  MelvorId? get activeSlayerAreaId => switch (activeActivity) {
    CombatActivity(context: SlayerAreaCombatContext(:final slayerAreaId)) =>
      slayerAreaId,
    CombatActivity(
      context: SequenceCombatContext(
        sequenceType: SequenceType.event,
        :final sequenceId,
      ),
    ) =>
      sequenceId,
    _ => null,
  };

  /// Starts [event] at its first stage: every event area opens and the
  /// player is offered passives to pick from. Restarts it if it is already
  /// running. Starts no fight (`CombatManager.startEvent`).
  GlobalState startCombatEvent(CombatEvent event, {required Random random}) =>
      copyWith(combatEvent: CombatEventState.start(event, random));

  /// Picks [passiveId], one of the passives the running combat event
  /// offers (`CombatManager.onPassiveSelection`).
  ///
  /// Throws [StateError] if no event is running and [ArgumentError] if
  /// [passiveId] isn't on offer.
  GlobalState chooseCombatEventPassive(MelvorId passiveId) {
    final eventState = combatEvent;
    if (eventState == null) throw StateError('No combat event is running');
    return copyWith(combatEvent: eventState.choosePassive(passiveId));
  }

  /// Gives up the running combat event, with no further rewards, and
  /// leaves any event fight (`CombatManager.showStopEventModal`).
  GlobalState stopCombatEvent() {
    final inEventFight = switch (activeActivity) {
      CombatActivity(
        context: SequenceCombatContext(sequenceType: SequenceType.event),
      ) =>
        true,
      _ => false,
    };
    final stopped = inEventFight ? clearAction() : this;
    return stopped.copyWith(clearCombatEvent: true);
  }

  /// Starts fighting through [area], an active area of the running combat
  /// event: its rolled number of monsters drawn from the area, then the
  /// stage's boss if it is the last area left
  /// (`CombatManager.selectEventArea`).
  ///
  /// Throws [StateError] if no event is running, a passive is still to be
  /// picked, [area] isn't active this stage, or its entry requirements
  /// aren't met.
  GlobalState startCombatEventArea(SlayerArea area, {required Random random}) {
    final eventState = combatEvent;
    if (eventState == null) throw StateError('No combat event is running');
    if (eventState.isChoosingPassive) {
      throw StateError('Pick an event passive before fighting');
    }
    if (!eventState.isAreaActive(area.id)) {
      throw StateError('${area.name} is not active in this event stage');
    }
    _requireSkillUnlocked(Skill.slayer);
    _requireCanEnter(area);
    final event = registries.combat.eventById(eventState.eventId);
    return _startSequence(
      type: SequenceType.event,
      id: area.id,
      monsterIds: eventState.rollAreaMonsters(
        event,
        area.id,
        area.monsterIds,
        random,
      ),
    );
  }

  /// Starts combat with a monster in a slayer area.
  GlobalState startSlayerAreaCombat({
    required SlayerArea area,
    required CombatAction monster,
    required Random random,
  }) {
    _requireSkillUnlocked(Skill.slayer);
    if (isStunned) {
      throw const StunnedException(
        'Cannot start slayer area combat while stunned',
      );
    }
    _requireCombatUnlocked();
    _requireCanEnter(area);
    if (!area.monsterIds.contains(monster.id.localId)) {
      throw ArgumentError('${monster.name} is not in slayer area ${area.name}');
    }
    _throwIfError(monsterDamageTypeError(monster));

    return _prepareForActivitySwitch(
      stayingInCooking: false,
    )._withCombatStarted(monster, area: area)._keepingHpAcrossActivity(this);
  }

  /// This state with a fight against [monster] begun in [area], waiting for
  /// the monster to spawn.
  ///
  /// A fight in a [SlayerArea] runs in a [SlayerAreaCombatContext], so the
  /// area's effect, gear lock and slayer XP apply; anywhere else it is a
  /// plain [MonsterCombatContext].
  GlobalState _withCombatStarted(CombatAction monster, {CombatZone? area}) {
    // The tick represents the time until the first player attack.
    final pStats = computePlayerStats(
      this,
      conditionContext: ConditionContext.empty, // Combat not yet started.
    );
    final totalTicks = attackIntervalTicks(pStats.attackSpeed);
    // Spawn time with modifiers (e.g., Monster Hunter Scroll).
    final modifiers = createCombatModifierProvider(
      conditionContext: ConditionContext.empty, // Combat not yet started.
    );
    final monsterId = monster.id.localId;
    return copyWith(
      activeActivity: CombatActivity(
        context: area is SlayerArea
            ? SlayerAreaCombatContext(
                slayerAreaId: area.id,
                monsterId: monsterId,
              )
            : MonsterCombatContext(monsterId: monsterId),
        progress: CombatProgressState.start(
          monster,
          pStats,
          spawnTicks: calculateMonsterSpawnTicks(
            modifiers.flatMonsterRespawnInterval,
          ),
        ),
        progressTicks: 0,
        totalTicks: totalTicks,
      ),
    );
  }

  /// Starts running an agility course, completing obstacles in sequence.
  ///
  /// The first built obstacle starts immediately. After each obstacle
  /// completes, the next one starts automatically. When the last obstacle
  /// completes, the course restarts from the first obstacle.
  ///
  /// Returns null if no obstacles are built in [realm]'s course.
  GlobalState? startAgilityCourse({
    required Random random,
    required Realm realm,
  }) {
    if (isStunned) {
      throw const StunnedException('Cannot start course while stunned');
    }

    // Get the list of built obstacles in slot order
    final obstacleIds = agility.course(realm).builtObstacles;
    if (obstacleIds.isEmpty) {
      return null;
    }

    // Prepare state for activity switch (handles cooking cleanup, etc.)
    final prepared = _prepareForActivitySwitch(stayingInCooking: false);

    // Get the first obstacle
    final firstObstacleId = obstacleIds.first;
    final firstObstacle = registries.agility.byId(firstObstacleId.localId)!;
    final totalTicks = rollDurationWithModifiers(
      firstObstacle,
      random,
      registries.shop,
    );

    return prepared.copyWith(
      activeActivity: AgilityActivity(
        obstacleIds: obstacleIds,
        currentObstacleIndex: 0,
        progressTicks: 0,
        totalTicks: totalTicks,
      ),
    );
  }

  /// Returns the doubling chance percentage (0-100) for the given action.
  double displayDoublingChance(SkillAction action) {
    final modifiers = skillModifiers(action);
    return (action.doublingChance(modifiers) * 100).clamp(0, 100);
  }

  /// The percent chance that cooking [recipe] succeeds rather than burns
  /// (Melvor: `Cooking.getRecipeSuccessChance`): 70% plus
  /// `successfulCookChance`, capped at 100% plus `cookingSuccessCap`.
  /// The recipe's mastery adds its 0.6% per level through
  /// `successfulCookChance` (a mastery level bonus in the data).
  double cookingSuccessChance(CookingAction recipe) {
    final modifiers = skillModifiers(recipe);
    final chance =
        70.0 + modifiers.successfulCookChance(actionId: recipe.id.localId);
    return chance.clamp(0.0, 100.0 + modifiers.cookingSuccessCap);
  }

  /// The percent chance (0–100) that a successful cook of [recipe] makes
  /// the perfect item (Melvor: `Cooking.getRecipePerfectChance`). Zero for
  /// a recipe without one.
  double cookingPerfectChance(CookingAction recipe) {
    if (recipe.perfectCookId == null) return 0;
    final modifiers = skillModifiers(recipe);
    return modifiers
        .perfectCookChance(
          actionId: recipe.id.localId,
          categoryId: recipe.categoryId,
        )
        .toDouble()
        .clamp(0.0, 100.0);
  }

  /// Ticks a passive cook of [recipe] takes (Melvor:
  /// `Cooking.getRecipePassiveCookingInterval`): five times the modified
  /// interval, scaled by `passiveCookingInterval`, at least 250ms.
  Tick passiveCookingTicks(CookingAction recipe) {
    final modifiers = skillModifiers(recipe);
    final ticks =
        meanDurationWithModifiers(recipe) *
        5 *
        (1 + modifiers.passiveCookingInterval / 100);
    return max(minPassiveCookingTicks, ticks.round());
  }

  /// Returns the preservation chance percentage (0–100) for the given action,
  /// already capped by the skill preservation cap modifier.
  double displayPreservationChance(SkillAction action) {
    final modifiers = skillModifiers(action);
    final chance = modifiers.skillPreservationChance(
      skillId: action.skill.id,
      actionId: action.id.localId,
      categoryId: action.categoryId,
    );
    if (chance <= 0) return 0;
    final cap = 80 + modifiers.skillPreservationCap(skillId: action.skill.id);
    return chance.clamp(0, cap.toDouble());
  }

  /// Returns the outputs for display, including mastery flat product bonuses.
  ///
  /// [recipeIndex] is as for [effectiveInputs].
  Map<MelvorId, int> displayOutputs(SkillAction action, {int? recipeIndex}) {
    final baseOutputs = action.recipe.outputsFor(
      _recipeSelection(action, recipeIndex),
      masteryLevel: actionState(action.id).masteryLevel,
    );
    final modifiers = skillModifiers(action);
    final flatProductBonus = modifiers
        .flatBasePrimaryProductQuantity(
          skillId: action.skill.id,
          actionId: action.id.localId,
          categoryId: action.categoryId,
        )
        .floor();
    if (flatProductBonus <= 0) return baseOutputs;
    return baseOutputs.map(
      (key, value) => MapEntry(key, value + flatProductBonus),
    );
  }

  /// Returns the mean duration in seconds with modifiers applied.
  double displayDurationSeconds(SkillAction action) {
    return meanDurationWithModifiers(action) * 0.1;
  }

  /// Calculates mean duration with modifiers applied (deterministic).
  int meanDurationWithModifiers(SkillAction action) {
    final ticks = ticksFromDuration(action.meanDuration);
    return _modifiedTicks(action, ticks);
  }

  /// [ticks] of [action] after interval modifiers: percentages first, then
  /// flat ones, at least 1 tick.
  int _modifiedTicks(SkillAction action, int ticks) =>
      intervalWithModifiers(action, ticks, skillModifiers(action));

  /// [baseTicks], one roll of [action]'s duration, with skillInterval (and
  /// Cartography's intervals) and flatSkillInterval applied: at least 250ms
  /// (`Skill.modifyInterval`), which our 100ms ticks round up to 300ms.
  int intervalWithModifiers(
    SkillAction action,
    Tick baseTicks,
    ModifierAccessors modifiers,
  ) {
    // skillInterval is percentage points (e.g., -5 = 5% reduction), plus
    // Cartography's interval for each kind of action
    // (`Cartography.getPercentageIntervalModifier`) and the Fisherman's.
    final percentPoints =
        modifiers.skillInterval(
          skillId: action.skill.id,
          actionId: action.id.localId,
        ) +
        switch (action) {
          PaperRecipe() => modifiers.cartographyPaperMakingInterval,
          MapUpgradeAction() => modifiers.cartographyMapUpgradeInterval,
          SurveyAction() => modifiers.cartographySurveyInterval,
          // Octopus + Leprechaun slows the Fisherman
          // (Thieving.getPercentageIntervalModifier).
          ThievingAction(:final id) when id.localId == fishermanNpcId =>
            modifiers.summoningSynergyOctopusLeprechaun,
          _ => 0,
        };

    // flatSkillInterval is milliseconds, convert to ticks (100ms = 1 tick)
    final flatTicks =
        modifiers.flatSkillInterval(
          skillId: action.skill.id,
          actionId: action.id.localId,
        ) /
        100.0;

    final result = baseTicks * (1.0 + percentPoints / 100.0) + flatTicks;
    return max(msToTicks(_minimumIntervalMs), result.round());
  }

  /// Stops the active action. Leaving a live fight counts as running away
  /// unless [fled] is false.
  GlobalState clearAction({bool fled = true}) {
    if (isStunned) {
      throw const StunnedException('Cannot stop action while stunned');
    }

    final prepared = _prepareForActivitySwitch(
      stayingInCooking: false,
      fled: fled,
    );

    return prepared
        .copyWith(clearActiveActivity: true)
        ._keepingHpAcrossActivity(this);
  }

  GlobalState clearTimeAway() {
    return copyWith(clearTimeAway: true);
  }

  /// Clears the active slayer task.
  GlobalState clearSlayerTask() {
    return copyWith(clearSlayerTask: true);
  }

  /// [skill]'s XP, levels and mastery pool. Alt. Magic reads Magic's
  /// ([Skill.leveledSkill]).
  SkillState skillState(Skill skill) {
    final leveled = skill.leveledSkill;
    return skillStates[leveled] ??
        _emptySkillState(levelCapFor(leveled), abyssalLevelCapFor(leveled));
  }

  /// Whether the player can enter [realm]: it is loaded and its unlock
  /// requirements are met (`Realm.isUnlocked` in realms.js). The Melvor
  /// realm always is.
  bool isRealmUnlocked(Realm realm) {
    final definition = registries.realms[realm];
    if (definition == null) return false;
    return definition.unlockRequirements.every((req) => req.isMet(this));
  }

  /// The realms the player can train [skill] in: those that are open and in
  /// which the skill has actions, in [Realm] order. Just Melvor for a base
  /// game save.
  List<Realm> realmsForSkill(Skill skill) => [
    for (final realm in registries.masteryRealmsForSkill(skill))
      if (isRealmUnlocked(realm)) realm,
  ];

  /// Whether [skill]'s abyssal level is shown and can be earned: the skill
  /// has abyssal levels and the Abyssal realm is open.
  @visibleForTesting
  bool hasAbyssalProgress(Skill skill) =>
      registries.realms.hasAbyssalLevels(skill) &&
      isRealmUnlocked(Realm.abyssal);

  /// Whether [action]'s skill levels allow it: its level, for an abyssal
  /// action its abyssal level (`Skill.isBasicSkillRecipeUnlocked`), and for
  /// a rock like Dragonite its total Mining mastery
  /// (`Mining.isMasteryActionUnlocked`). Whether its realm is open is
  /// [isRealmUnlocked]'s question.
  bool meetsLevelRequirements(Masterable action) =>
      unmetLevelRequirement(action) == null;

  /// Why the player's damage type keeps them from [action], or null when
  /// it doesn't: Into the Abyss's NPCs can only be robbed with the
  /// damage types they allow (Melvor: `Thieving.startThieving`).
  String? unmetDamageType(SkillAction action) {
    if (action is! ThievingAction) return null;
    if (action.allowsDamageType(playerDamageType)) return null;
    final names = [
      for (final type in action.allowedDamageTypes)
        registries.damageTypes[type].name,
    ];
    return 'Needs ${names.join(' or ')}';
  }

  /// What locks [action], or null if nothing does: its skill level, abyssal
  /// level or (for Dragonite) total Mining mastery is too low, or its realm
  /// is closed. Every way of starting an action checks this
  /// ([cannotStartReason], [startAction]), so a caller that skips the
  /// screens cannot start a locked action.
  ActionLock? actionLock(Masterable action) {
    final skill = action.skill.leveledSkill;
    final state = skillState(skill);
    if (state.skillLevel < action.unlockLevel) {
      return SkillLevelLock(skill, action.unlockLevel);
    }
    final placement = action.placement;
    if (state.abyssalLevel < placement.abyssalLevel) {
      return AbyssalLevelLock(skill, placement.abyssalLevel);
    }
    if (action is MiningAction && action.totalMasteryRequired > 0) {
      final required = action.totalMasteryRequired;
      if (totalMasteryLevelForSkill(Skill.mining) < required) {
        return TotalMasteryLock(Skill.mining, required);
      }
    }
    if (placement.realm != Realm.melvor && !isRealmUnlocked(placement.realm)) {
      return RealmLock(placement.realm);
    }
    return null;
  }

  /// Why [action] is locked ([actionLock]), or null if it isn't.
  String? unmetLevelRequirement(Masterable action) =>
      actionLock(action)?.reason;

  /// Returns the number of [realm]'s mastery actions in [skill] the
  /// player's levels unlock.
  int unlockedActionsCount(Skill skill, {Realm realm = Realm.melvor}) {
    return registries
        .masteryActionsForSkill(skill, realm: realm)
        .where(meetsLevelRequirements)
        .length;
  }

  /// Returns the mastery XP earned for one completed [action].
  ///
  /// With [modifiers] (the action's own) the mastery XP bonuses apply
  /// ([masteryXpBonusPercent]); without, this is the base amount, which is
  /// all the solver's rate estimates need. [actionTime] (seconds) replaces
  /// the action's own mastery time, for a harvest whose mastery scales with
  /// growth time and quantity.
  double masteryXpPerAction(
    Masterable action, {
    ModifierAccessors? modifiers,
    double? actionTime,
  }) {
    final realm = action.placement.realm;
    return calculateMasteryXpPerAction(
      registries: registries,
      action: action,
      unlockedActions: unlockedActionsCount(action.skill, realm: realm),
      playerTotalMasteryLevel: totalMasteryLevelForSkill(
        action.skill,
        realm: realm,
      ),
      itemMasteryLevel: actionState(action.id).masteryLevel,
      multiplier: modifiers == null
          ? 1
          : masteryXpMultiplier(action, modifiers),
      actionTime: actionTime ?? masteryIntervalSeconds(action, modifiers),
    );
  }

  /// The seconds one completion of [action] charges for mastery XP and
  /// mark chances (Melvor: `masteryModifiedInterval`): a gathering action's
  /// mean interval after interval modifiers, else its fixed
  /// [Masterable.masteryActionTime]. [modifiers] defaults to the action's
  /// own.
  ///
  /// Fishing charges the interval it rolled (`currentActionInterval`); the
  /// formula is linear in the interval, so the mean gives the same mastery
  /// on average.
  double masteryIntervalSeconds(
    Masterable action, [
    ModifierAccessors? modifiers,
  ]) {
    if (action is! SkillAction || !action.masteryChargesModifiedInterval) {
      return action.masteryActionTime;
    }
    final ticks = intervalWithModifiers(
      action,
      ticksFromDuration(action.meanDuration),
      modifiers ?? skillModifiers(action),
    );
    return ticks * msPerTick / 1000;
  }

  /// What [modifiers] multiply the mastery XP of [action] by: the
  /// [masteryXpBonusPercent], then halved under `halveMasteryXP`
  /// (`Skill.getMasteryXPToAddForAction`).
  double masteryXpMultiplier(Masterable action, ModifierAccessors modifiers) {
    final multiplier = 1 + masteryXpBonusPercent(action, modifiers) / 100;
    return modifiers.halveMasteryXP > 0 ? multiplier / 2 : multiplier;
  }

  /// The percentage [modifiers] add to the mastery XP of [action]: the
  /// `masteryXP` modifier, plus each constellation's mastery modifier for the
  /// skill, once per fully upgraded modifier of that constellation
  /// (`Skill.getMasteryXPModifier`).
  double masteryXpBonusPercent(Masterable action, ModifierAccessors modifiers) {
    final skillId = action.skill.id;
    var percent = modifiers
        .actionModifier(
          'masteryXP',
          skillId: skillId,
          actionId: action.id.localId,
          categoryId: action.categoryId,
        )
        .toDouble();
    for (final constellation in registries.astrology.actions) {
      final modifier = constellation.masteryXpModifier;
      if (modifier == null) continue;
      final maxed = astrology
          .stateFor(constellation.id.localId)
          .maxedCount(constellation);
      if (maxed == 0) continue;
      final value = modifiers.actionModifier(
        modifier,
        skillId: skillId,
        actionId: null,
        categoryId: null,
      );
      if (value > 0) percent += value * maxed;
    }
    return percent;
  }

  /// Returns the sum of mastery levels over [realm]'s actions in a skill.
  /// Used in the mastery XP formula which operates on levels (1-99), not XP.
  /// All actions default to level 1 even if untrained.
  int totalMasteryLevelForSkill(Skill skill, {Realm realm = Realm.melvor}) {
    var total = 0;
    for (final action in registries.masteryActionsForSkill(
      skill,
      realm: realm,
    )) {
      total += actionState(action.id).masteryLevel;
    }
    return total;
  }

  ActionState actionState(ActionId action) =>
      actionStates[action] ?? ActionState.empty;

  int activeProgress(Action action) {
    final activity = activeActivity;
    if (activity == null) return 0;
    // Primary action match
    if (currentActionId == action.id) return activity.progressTicks;
    // Secondary action in multi-tree shares the same progress bar
    if (secondaryWoodcuttingActionId == action.id) {
      return activity.progressTicks;
    }
    return 0;
  }

  GlobalState updateActiveActivity(
    ActionId actionId, {
    required int remainingTicks,
  }) {
    final activity = activeActivity;
    if (activity == null || currentActionId != actionId) {
      throw Exception('Active action is not $actionId');
    }
    // Calculate new progress ticks from remaining ticks
    final newProgressTicks = activity.totalTicks - remainingTicks;
    final newActivity = activity.withProgress(progressTicks: newProgressTicks);
    return copyWith(activeActivity: newActivity);
  }

  /// Adds [amount] XP to [skill]. Locked skills earn nothing
  /// (`Skill.addXP`), and the mode's level cap holds the total at its
  /// [xpCapFor] without ever taking XP away.
  GlobalState addSkillXp(Skill skill, num amount) {
    final updated = skillStateAddingXp(skill, amount);
    if (updated == null) return this;
    return _updateSkillState(skill, updated)._findingRelics(
      relicsUnlockedByLevelUp(
        skill,
        oldLevel: skillState(skill).skillLevel,
        newLevel: updated.skillLevel,
      ),
    );
  }

  GlobalState _findingRelics(List<MelvorId> relics) => relics.isEmpty
      ? this
      : copyWith(foundRelics: {...foundRelics, ...relics});

  /// The state of [skill] after [addSkillXp], or null when it earns nothing.
  SkillState? skillStateAddingXp(Skill skill, num amount) {
    final leveled = skill.leveledSkill;
    if (!isSkillUnlocked(leveled)) return null;
    final oldState = skillState(leveled);
    var newXp = oldState.xp + amount;
    final cap = xpCapFor(leveled);
    if (cap != null) newXp = max(oldState.xp, min(newXp, cap.toDouble()));
    if (newXp == oldState.xp) return null;
    return oldState.copyWith(xp: newXp);
  }

  /// Adds [amount] abyssal XP to [skill]. A skill without abyssal levels,
  /// or a locked one, earns nothing (`Skill.addAbyssalXP`).
  GlobalState addSkillAbyssalXp(Skill skill, num amount) {
    final updated = skillStateAddingAbyssalXp(skill, amount);
    if (updated == null) return this;
    return _updateSkillState(skill, updated)._findingRelics(
      relicsUnlockedByLevelUp(
        skill,
        oldLevel: skillState(skill).abyssalLevel,
        newLevel: updated.abyssalLevel,
        abyssal: true,
      ),
    );
  }

  /// The state of [skill] after [addSkillAbyssalXp], or null when it earns
  /// nothing.
  SkillState? skillStateAddingAbyssalXp(Skill skill, num amount) {
    final leveled = skill.leveledSkill;
    if (amount == 0 || !registries.realms.hasAbyssalLevels(leveled)) {
      return null;
    }
    if (!isSkillUnlocked(leveled)) return null;
    final oldState = skillState(leveled);
    var newXp = oldState.abyssalXp + amount;
    final cap = abyssalLevelCapXpLimit(leveled);
    if (cap != null) {
      newXp = max(oldState.abyssalXp, min(newXp, cap.toDouble()));
    }
    if (newXp == oldState.abyssalXp) return null;
    return oldState.copyWith(abyssalXp: newXp);
  }

  /// Returns the most mastery pool XP [skill]'s [realm] pool can hold: the
  /// base cap (500,000 per action in the realm) raised by the masteryPoolCap
  /// modifier (Melvor: `Skill.getMasteryPoolCap`).
  int masteryPoolCap(Skill skill, {Realm realm = Realm.melvor}) {
    final baseCap = maxMasteryPoolXpForSkill(registries, skill, realm: realm);
    final capModifier = createGlobalModifierProvider(
      conditionContext: ConditionContext.empty,
    ).masteryPoolCap;
    return (baseCap * (100 + capModifier) / 100).floor();
  }

  /// Adds [amount] to [skill]'s [realm] mastery pool, never past
  /// [masteryPoolCap]. A negative [amount] spends from the pool.
  GlobalState addSkillMasteryXp(
    Skill skill,
    num amount, {
    Realm realm = Realm.melvor,
  }) => _updateSkillState(
    skill,
    skillStateAddingMasteryPoolXp(skill, amount, realm: realm),
  );

  /// The state of [skill] after [addSkillMasteryXp].
  SkillState skillStateAddingMasteryPoolXp(
    Skill skill,
    num amount, {
    Realm realm = Realm.melvor,
  }) {
    final oldState = skillState(skill);
    final oldXp = oldState.masteryPoolXpIn(realm);
    var newXp = oldXp + amount.toDouble();
    // The cap is only looked up when the base cap is exceeded, which keeps
    // the modifier lookup off the per-action hot path.
    if (amount > 0 &&
        newXp > maxMasteryPoolXpForSkill(registries, skill, realm: realm)) {
      newXp = min(
        newXp,
        max(masteryPoolCap(skill, realm: realm), oldXp),
      ).toDouble();
    }
    return oldState.withMasteryPoolXpIn(realm, newXp);
  }

  GlobalState _updateSkillState(Skill skill, SkillState state) {
    final newSkillStates = Map<Skill, SkillState>.from(skillStates);
    newSkillStates[skill.leveledSkill] = state;
    return copyWith(skillStates: newSkillStates);
  }

  /// Spends mastery pool XP to raise an action's mastery to the next level.
  ///
  /// Returns the new state, or null if insufficient pool XP or already at max.
  GlobalState? spendMasteryPoolXp(Skill skill, ActionId actionId) {
    final action = actionState(actionId);
    final currentLevel = action.masteryLevel;
    if (currentLevel >= 99) return null;

    final currentXp = action.masteryXp;
    final nextLevelXp = startXpForLevel(currentLevel + 1);
    final xpNeeded = nextLevelXp - currentXp;
    if (xpNeeded <= 0) return null;

    // Each action draws on its own realm's pool.
    final realm = _realmOfAction(actionId);
    final pool = skillState(skill).masteryPoolXpIn(realm);
    if (pool < xpNeeded) return null;

    // Deduct from pool and add to action mastery.
    return addSkillMasteryXp(
      skill,
      -xpNeeded,
      realm: realm,
    ).addActionMasteryXp(actionId, xpNeeded);
  }

  /// How many of the next [levels] mastery levels of [actionId] (never past
  /// 99) its realm's mastery pool can pay for. Melvor's level-up buttons
  /// spend all of an increment or nothing (`levelUpMasteryWithPoolXP`); this
  /// lets a +5 button that the pool can't cover still buy what it can.
  int affordableMasteryLevels(Skill skill, ActionId actionId, int levels) {
    final pool = skillState(skill).masteryPoolXpIn(_realmOfAction(actionId));
    final maxLevels = min(levels, 99 - actionState(actionId).masteryLevel);
    var affordable = 0;
    while (affordable < maxLevels &&
        masteryLevelUpCostForLevels(actionId, affordable + 1)! <= pool) {
      affordable++;
    }
    return affordable;
  }

  /// Spends mastery pool XP on as many of the next [levels] mastery levels
  /// of [actionId] as the pool can pay for ([affordableMasteryLevels]).
  ///
  /// Returns the new state, or null if not even one level is affordable.
  GlobalState? spendMasteryPoolXpOnLevels(
    Skill skill,
    ActionId actionId,
    int levels,
  ) {
    final affordable = affordableMasteryLevels(skill, actionId, levels);
    if (affordable == 0) return null;
    final cost = masteryLevelUpCostForLevels(actionId, affordable)!;
    return addSkillMasteryXp(
      skill,
      -cost,
      realm: _realmOfAction(actionId),
    ).addActionMasteryXp(actionId, cost);
  }

  Realm _realmOfAction(ActionId actionId) {
    final action = registries.actionById(actionId);
    return action is Masterable ? action.placement.realm : Realm.melvor;
  }

  /// Returns the XP cost to raise an action's mastery to the next level,
  /// or null if already at max mastery (99).
  double? masteryLevelUpCost(ActionId actionId) {
    final action = actionState(actionId);
    final currentLevel = action.masteryLevel;
    if (currentLevel >= 99) return null;
    return startXpForLevel(currentLevel + 1) - action.masteryXp;
  }

  /// Returns the total XP cost to raise an action's mastery by [levels] levels,
  /// or null if already at max mastery (99).
  double? masteryLevelUpCostForLevels(ActionId actionId, int levels) {
    if (levels <= 0) return null;
    final action = actionState(actionId);
    final currentLevel = action.masteryLevel;
    if (currentLevel >= 99) return null;
    final targetLevel = (currentLevel + levels).clamp(1, 99);
    return startXpForLevel(targetLevel) - action.masteryXp;
  }

  /// Spreads mastery pool XP greedily across actions in [skill], leveling up
  /// the cheapest action first (lowest mastery level).
  ///
  /// [floorPercent] is the minimum pool percentage to maintain (e.g. 95, 50,
  /// 25, 10). Use 0 to spend all available pool XP.
  ///
  /// Returns null if no levels can be added.
  SpreadMasteryResult? spreadMasteryPoolXp(
    Skill skill, {
    int floorPercent = 0,
    Realm realm = Realm.melvor,
  }) {
    final actions = registries.masteryActionsForSkill(skill, realm: realm);
    if (actions.isEmpty) return null;

    final maxPoolXp = maxMasteryPoolXpForSkill(registries, skill, realm: realm);
    final poolFloor = maxPoolXp > 0 && floorPercent > 0
        ? (maxPoolXp * floorPercent / 100).ceil()
        : 0;

    final levels = [for (final a in actions) actionState(a.id).masteryLevel];
    final xps = [for (final a in actions) actionState(a.id).masteryXp];

    // The whole spread is worked out on plain numbers and applied once: a
    // full pool buys thousands of levels, and a state copy for each would
    // take seconds. Equal costs go to the action listed first.
    double costOf(int index) => startXpForLevel(levels[index] + 1) - xps[index];
    final byCost = PriorityQueue<int>((a, b) {
      final order = costOf(a).compareTo(costOf(b));
      return order != 0 ? order : a.compareTo(b);
    });
    for (var i = 0; i < actions.length; i++) {
      if (levels[i] < masteryLevelCap) byCost.add(i);
    }

    final startPool = skillState(skill).masteryPoolXpIn(realm);
    var pool = startPool;
    var levelsAdded = 0;
    final raised = <int>{};
    while (byCost.isNotEmpty) {
      final cost = costOf(byCost.first);
      if (pool - cost < poolFloor) break; // Would cross checkpoint
      final index = byCost.removeFirst();
      pool -= cost;
      levels[index]++;
      xps[index] = startXpForLevel(levels[index]).toDouble();
      levelsAdded++;
      raised.add(index);
      if (levels[index] < masteryLevelCap) byCost.add(index);
    }
    if (levelsAdded == 0) return null;

    final newActionStates = Map<ActionId, ActionState>.from(actionStates);
    for (final index in raised) {
      final id = actions[index].id;
      newActionStates[id] = actionState(id).copyWith(masteryXp: xps[index]);
    }
    return SpreadMasteryResult(
      state: _updateSkillState(
        skill,
        skillState(skill).withMasteryPoolXpIn(realm, pool),
      ).copyWith(actionStates: newActionStates),
      levelsAdded: levelsAdded,
      xpSpent: startPool - pool,
    );
  }

  /// Whether [spreadMasteryPoolXp] with no floor would add any levels.
  bool canSpreadMasteryPoolXp(Skill skill, {Realm realm = Realm.melvor}) {
    final pool = skillState(skill).masteryPoolXpIn(realm);
    return registries.masteryActionsForSkill(skill, realm: realm).any((action) {
      final cost = masteryLevelUpCost(action.id);
      return cost != null && cost <= pool;
    });
  }

  /// [spreadMasteryPoolXp], also spending the [skill]'s held mastery tokens:
  /// claims them into the pool first, then again whenever spreading makes
  /// room for more, until the tokens or the levels to buy run out. Tokens
  /// fill the Melvor pool only, so other realms spread as usual.
  SpreadMasteryResult? spreadMasteryPoolXpClaimingTokens(
    Skill skill, {
    int floorPercent = 0,
    Realm realm = Realm.melvor,
  }) {
    if (realm != Realm.melvor) {
      return spreadMasteryPoolXp(
        skill,
        floorPercent: floorPercent,
        realm: realm,
      );
    }
    var state = claimAllMasteryTokens(skill);
    var levelsAdded = 0;
    var xpSpent = 0.0;
    while (true) {
      final spread = state.spreadMasteryPoolXp(
        skill,
        floorPercent: floorPercent,
      );
      if (spread == null) break;
      levelsAdded += spread.levelsAdded;
      xpSpent += spread.xpSpent;
      final refilled = spread.state.claimAllMasteryTokens(skill);
      state = refilled;
      if (identical(refilled, spread.state)) break;
    }
    if (levelsAdded == 0) return null;
    return SpreadMasteryResult(
      state: state,
      levelsAdded: levelsAdded,
      xpSpent: xpSpent,
    );
  }

  /// Returns which mastery pool checkpoint would be crossed if [xpCost] were
  /// spent from the pool for [skill]. Returns null if no checkpoint is crossed.
  int? masteryPoolCheckpointCrossed(
    Skill skill,
    num xpCost, {
    Realm realm = Realm.melvor,
  }) {
    final pool = skillState(skill).masteryPoolXpIn(realm);
    final maxPoolXp = maxMasteryPoolXpForSkill(registries, skill, realm: realm);
    if (maxPoolXp <= 0) return null;

    final currentPercent = (pool / maxPoolXp) * 100;
    final afterPercent = ((pool - xpCost) / maxPoolXp) * 100;

    final bonuses = registries.masteryPoolBonuses.forSkill(skill.id);
    if (bonuses == null) return null;

    // Check from highest to lowest checkpoint.
    for (final bonus in bonuses.bonuses.reversed) {
      if (bonus.realm != realm) continue;
      if (currentPercent >= bonus.percent && afterPercent < bonus.percent) {
        return bonus.percent;
      }
    }
    return null;
  }

  GlobalState addActionMasteryXp(ActionId actionId, num amount) {
    final oldState = actionState(actionId);
    final newState = oldState.copyWith(masteryXp: oldState.masteryXp + amount);
    final newActionStates = Map<ActionId, ActionState>.from(actionStates);
    newActionStates[actionId] = newState;
    return copyWith(actionStates: newActionStates);
  }

  /// Picks [itemId] for [spell] to work on: the item it consumes, or the bar
  /// it superheats (Melvor: `AltMagic.selectItemOnClick` and
  /// `selectBarOnClick`).
  GlobalState selectAltMagicItem(AltMagicAction spell, MelvorId itemId) {
    final newActionStates = Map<ActionId, ActionState>.from(actionStates);
    newActionStates[spell.id] = actionState(
      spell.id,
    ).copyWith(selectedItemId: itemId);
    return copyWith(actionStates: newActionStates);
  }

  /// Sets the selected recipe index for an action with alternative costs.
  GlobalState setRecipeIndex(ActionId actionId, int recipeIndex) {
    final oldState = actionState(actionId);
    final newState = oldState.copyWith(selectedRecipeIndex: recipeIndex);
    final newActionStates = Map<ActionId, ActionState>.from(actionStates);
    newActionStates[actionId] = newState;
    return copyWith(actionStates: newActionStates);
  }

  /// What [stack] sells for, in its item's sale currency, after the sale
  /// modifiers of that currency (Melvor: `Bank.getItemSalePrice`):
  /// `itemSaleCurrencyGain` for every item, `currencyGainFromLogSales` for
  /// logs and `currencyGainFromRawFishSales` for raw fish and Raw Magic
  /// Fish, rounded down and never below 0.
  int salePrice(ItemStack stack) => _salePrice(stack, _baseModifierProvider());

  /// What [stacks] sell for at [salePrice], one total per sale currency
  /// (Melvor: `Bank.getBankValue`).
  List<CurrencyStack> saleValueOf(Iterable<ItemStack> stacks) {
    final modifiers = _baseModifierProvider();
    return saleValue(stacks, price: (stack) => _salePrice(stack, modifiers));
  }

  static int _salePrice(ItemStack stack, ModifierProvider modifiers) {
    final item = stack.item;
    final currency = item.sellsForCurrency;
    var percent = modifiers.getModifier(
      'itemSaleCurrencyGain',
      currencyId: currency.id,
    );
    if (item.type == 'Logs') {
      percent += modifiers.currencyGainFromLogSales(currency: currency);
    }
    if (item.type == 'Raw Fish' || item.id == rawMagicFishId) {
      percent += modifiers.currencyGainFromRawFishSales(currency: currency);
    }
    if (percent == 0) return stack.sellsFor;
    return max(0, (stack.sellsFor * (1 + percent / 100)).floor());
  }

  /// Sells [stack] for its item's sale currency (GP, or Abyssal Pieces for
  /// most Into the Abyss items). Locked items are never sold (Melvor hides
  /// the sell controls for locked items and skips them in bulk sales).
  GlobalState sellItem(ItemStack stack) => sellItemWithReceipt(stack).$1;

  /// Sells [stack] like [sellItem], also returning the [ItemSale] that
  /// [undoSale] needs to reverse it, or null if nothing was sold.
  (GlobalState, ItemSale?) sellItemWithReceipt(ItemStack stack) {
    if (bankTabs.isLocked(stack.item.id)) return (this, null);
    final position = inventory.positionOf(stack.item);
    if (position == null) return (this, null);
    final newInventory = inventory.removing(stack);
    final currency = stack.item.sellsForCurrency;
    final amount = salePrice(stack);

    // Selling the last copy of a charged item scraps its charges
    // (bank2.js removeItemQuantity with removeItemCharges).
    final scrapsCharges =
        itemCharges.containsKey(stack.item.id) &&
        newInventory.countOfItem(stack.item) == 0 &&
        !equipment.gearSlots.values.contains(stack.item);
    final sale = ItemSale(
      stack: stack,
      currency: currency,
      amount: amount,
      position: position,
      scrappedCharges: scrapsCharges ? itemCharges[stack.item.id] : null,
    );
    final newState = addCurrency(currency, amount).copyWith(
      inventory: newInventory,
      statistics: statistics.adding(sale._tally(1)),
      itemCharges: scrapsCharges
          ? (Map.of(itemCharges)..remove(stack.item.id))
          : null,
    );
    return (newState, sale);
  }

  /// Why [sale] can no longer be undone, or null if [undoSale] would work.
  String? undoSaleBlockedReason(ItemSale sale) {
    if (currency(sale.currency) < sale.amount) {
      return 'The ${sale.currency.abbreviation} from the sale has been spent';
    }
    if (!inventory.canAdd(sale.stack.item, capacity: inventoryCapacity)) {
      return 'The bank is full';
    }
    return null;
  }

  /// Reverses [sale]: the items return to their old place in the bank, the
  /// currency and the sale statistics are taken back, and scrapped charges are
  /// restored. Returns this state unchanged if [undoSaleBlockedReason] says
  /// it cannot be undone.
  GlobalState undoSale(ItemSale sale) {
    if (undoSaleBlockedReason(sale) != null) return this;
    final charges = sale.scrappedCharges;
    return addCurrency(sale.currency, -sale.amount).copyWith(
      inventory: inventory.restoring(sale.stack, position: sale.position),
      statistics: statistics.adding(sale._tally(-1)),
      itemCharges: charges == null
          ? null
          : (Map.of(itemCharges)..[sale.stack.item.id] = charges),
    );
  }

  /// Returns the XP added per mastery token claim for [skill]: 0.1% of the
  /// pool's max, plus `xpFromMasteryTokens` percentage points, rounded down
  /// (Melvor: `Bank.claimMasteryTokenOnClick`).
  int masteryTokenXpPerClaim(Skill skill) {
    final maxPoolXp = maxMasteryPoolXpForSkill(registries, skill);
    final percent =
        masteryTokenPoolPercent + _baseModifierProvider().xpFromMasteryTokens;
    return (maxPoolXp * percent / 100).floor().clamp(1, maxPoolXp);
  }

  /// Returns how many mastery tokens are held in inventory for [skill].
  int heldMasteryTokenCount(Skill skill) {
    if (!MasteryTokenDrop.skillHasMasteryToken(skill)) return 0;
    final tokenId = MasteryTokenDrop(skill: skill).itemId;
    final token = registries.items.byId(tokenId);
    return inventory.countOfItem(token);
  }

  /// Returns how many mastery tokens can be claimed without exceeding the pool
  /// cap, or 0 if the pool is already full or no tokens are held.
  int claimableMasteryTokenCount(Skill skill) {
    if (!MasteryTokenDrop.skillHasMasteryToken(skill)) return 0;

    final tokenId = MasteryTokenDrop(skill: skill).itemId;
    final token = registries.items.byId(tokenId);
    final held = inventory.countOfItem(token);
    if (held < 1) return 0;

    final remaining = masteryPoolCap(skill) - skillState(skill).masteryPoolXp;
    if (remaining <= 0) return 0;

    final xpPerToken = masteryTokenXpPerClaim(skill);
    final maxClaimable = remaining ~/ xpPerToken;
    return maxClaimable.clamp(0, held);
  }

  /// Claims a mastery token for a skill, adding 0.1% of max mastery pool XP.
  ///
  /// Removes one mastery token from inventory and adds 0.1% of the skill's
  /// max mastery pool XP to the mastery pool. The XP added is capped so the
  /// pool does not exceed its maximum.
  ///
  /// Throws StateError if:
  /// - The skill doesn't have mastery tokens (combat skills, Township, etc.)
  /// - Player doesn't have the mastery token in inventory
  /// - Claiming would waste XP (pool full or not enough room for full token)
  GlobalState claimMasteryToken(Skill skill) {
    if (!MasteryTokenDrop.skillHasMasteryToken(skill)) {
      throw StateError('Skill $skill does not have mastery tokens');
    }

    final tokenId = MasteryTokenDrop(skill: skill).itemId;
    final token = registries.items.byId(tokenId);
    final tokenCount = inventory.countOfItem(token);

    if (tokenCount < 1) {
      throw StateError('No mastery tokens for ${skill.name} in inventory');
    }

    final remaining = masteryPoolCap(skill) - skillState(skill).masteryPoolXp;
    final xpPerToken = masteryTokenXpPerClaim(skill);

    if (remaining < xpPerToken) {
      throw StateError(
        'Not enough pool space to absorb full token for ${skill.name}',
      );
    }

    // Remove token from inventory
    final newInventory = inventory.removing(ItemStack(token, count: 1));

    // Add mastery pool XP
    return copyWith(
      inventory: newInventory,
    ).addSkillMasteryXp(skill, xpPerToken);
  }

  /// Claims mastery tokens for a skill, only as many as fit without exceeding
  /// the pool cap.
  ///
  /// Returns the new state after claiming tokens, or this state if
  /// there are no tokens to claim or the pool is full.
  /// Claims [count] mastery tokens for a skill.
  GlobalState claimMasteryTokens(Skill skill, int count) {
    if (!MasteryTokenDrop.skillHasMasteryToken(skill)) {
      return this;
    }

    final claimable = claimableMasteryTokenCount(skill);
    final toClaim = count.clamp(0, claimable);
    if (toClaim < 1) return this;

    final tokenId = MasteryTokenDrop(skill: skill).itemId;
    final token = registries.items.byId(tokenId);

    final remaining = masteryPoolCap(skill) - skillState(skill).masteryPoolXp;
    final xpPerToken = masteryTokenXpPerClaim(skill);
    final totalXp = min((xpPerToken * toClaim).toDouble(), remaining);

    final tokenStack = ItemStack(token, count: toClaim);
    final newInventory = inventory.removing(tokenStack);

    return copyWith(inventory: newInventory).addSkillMasteryXp(skill, totalXp);
  }

  GlobalState claimAllMasteryTokens(Skill skill) {
    final claimable = claimableMasteryTokenCount(skill);
    return claimMasteryTokens(skill, claimable);
  }

  /// Adds an amount of a specific currency. A negative amount of GP
  /// counts as GP spent ([GeneralStat.gpSpent]).
  GlobalState addCurrency(Currency type, int amount) {
    final newCurrencies = Map<Currency, int>.from(currencies);
    newCurrencies[type] = (newCurrencies[type] ?? 0) + amount;
    return copyWith(
      currencies: newCurrencies,
      statistics: _recordingGpSpent(type, -amount),
    );
  }

  /// [statistics] with [spent] of [type] recorded, if it is GP spent.
  Statistics? _recordingGpSpent(Currency type, int spent) =>
      type == Currency.gp && spent > 0
      ? statistics.addingGeneral(GeneralStat.gpSpent, spent)
      : null;

  // ---------------------------------------------------------------------------
  // Township Methods
  // ---------------------------------------------------------------------------

  /// Why [count] copies of a Township building can't be built in a biome,
  /// or null if they can.
  String? cannotBuildTownshipBuildingReason(
    MelvorId biomeId,
    MelvorId buildingId, {
    int count = 1,
  }) {
    if (!isSkillUnlocked(Skill.town)) return 'Township is locked';
    final building = registries.township.buildingById(buildingId);
    if (building == null) return 'Unknown building: $buildingId';

    final biome = registries.township.biomeById(biomeId);
    if (biome == null) return 'Unknown biome: $biomeId';

    // Check if building is valid for this biome
    if (!building.canBuildInBiome(biomeId)) {
      return '${building.name} cannot be built in ${biome.name}';
    }

    // Get biome-specific data
    final biomeData = building.dataForBiome(biomeId);
    if (biomeData == null) {
      return '${building.name} has no data for ${biome.name}';
    }

    // Melvor: isBiomeUnlocked and canBuildTierOfBuilding.
    final biomeLocked = townshipBiomeLockReason(biome);
    if (biomeLocked != null) return '${biome.name}: $biomeLocked';
    final buildingLocked = townshipBuildingLockReason(building);
    if (buildingLocked != null) return buildingLocked;

    // Check maxUpgrades limit (per-biome cap)
    if (township.isBuildingMaxed(biomeId, buildingId)) {
      return '${building.name} at max (${building.maxUpgrades})';
    }
    if (count < 1) return 'Nothing to build';
    final remaining = township.buildingsRemaining(biomeId, buildingId);
    if (count > remaining) {
      return 'Only $remaining more ${building.name} can be built';
    }

    // Check resource costs (including GP) with deity modifier applied
    final costs = townshipBuildingCosts(biomeData);
    for (final MapEntry(key: resourceId, value: cost) in costs.entries) {
      final required = cost * count;
      final available = _townshipCostAvailable(resourceId);
      if (available >= required) continue;
      // Currencies come from the player's purse, the rest from the town.
      if (Currency.forTownshipResource(resourceId) case final currency?) {
        return 'Not enough ${currency.abbreviation} (need $required)';
      }
      final resource = registries.township.resourceById(resourceId);
      return 'Not enough ${resource.name} (need $required, have $available)';
    }

    return null; // All checks passed
  }

  /// The most copies of [buildingId] that could be built in [biomeId] at
  /// once: the copies the biome has room for, limited by what the player can
  /// pay for (Melvor: `getMaxAffordableBuildingQty`).
  int maxTownshipBuildQuantity(MelvorId biomeId, MelvorId buildingId) {
    final biomeData = registries.township
        .buildingById(buildingId)
        ?.dataForBiome(biomeId);
    if (biomeData == null) return 0;
    var quantity = township.buildingsRemaining(biomeId, buildingId);
    for (final MapEntry(key: resourceId, value: cost) in townshipBuildingCosts(
      biomeData,
    ).entries) {
      if (cost <= 0) continue;
      quantity = min(quantity, _townshipCostAvailable(resourceId) ~/ cost);
    }
    return quantity;
  }

  /// Builds [count] copies of a Township building in a biome, paying for
  /// each, and rolls once for Township's relics per copy (Melvor:
  /// `buildBuilding` with `buildQty`).
  /// Throws StateError if validation fails.
  GlobalState buildTownshipBuilding(
    MelvorId biomeId,
    MelvorId buildingId, {
    required Random random,
    int count = 1,
  }) {
    final error = cannotBuildTownshipBuildingReason(
      biomeId,
      buildingId,
      count: count,
    );
    if (error != null) throw StateError(error);

    final biomeData = registries.township
        .buildingById(buildingId)!
        .dataForBiome(biomeId)!;
    final costs = {
      for (final MapEntry(:key, :value) in townshipBuildingCosts(
        biomeData,
      ).entries)
        key: value * count,
    };
    final paid = _payTownshipCosts(costs);
    return paid
        .copyWith(
          township: paid.township.withBuildingsAdded(
            biomeId,
            buildingId,
            count,
          ),
        )
        .rollTownshipRelics(count, random: random);
  }

  /// Takes [costs] from the player's GP and the town's resources.
  /// Throws StateError if any can't be paid.
  GlobalState _payTownshipCosts(Map<MelvorId, int> costs) {
    if (!canAffordTownshipCosts(costs)) {
      throw StateError('Cannot afford Township costs');
    }
    var state = this;
    var newTownship = township;
    for (final MapEntry(key: resourceId, value: cost) in costs.entries) {
      if (Currency.forTownshipResource(resourceId) case final currency?) {
        state = state.addCurrency(currency, -cost);
      } else {
        newTownship = newTownship.removeResource(resourceId, cost);
      }
    }
    return state.copyWith(township: newTownship);
  }

  /// How much of a Township cost in [resourceId] the player has: their GP
  /// or Abyssal Pieces for a currency, else the town's stock.
  int _townshipCostAvailable(MelvorId resourceId) =>
      switch (Currency.forTownshipResource(resourceId)) {
        final currency? => this.currency(currency),
        null => township.resourceAmount(resourceId),
      };

  // ---------------------------------------------------------------------------
  // Township Stats
  // ---------------------------------------------------------------------------

  /// Township modifiers from equipment, potions, pets and the shop.
  TownshipModifiers get townshipModifiers {
    final modifiers = createGlobalModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    return TownshipModifiers(
      flatHappiness: modifiers.flatTownshipHappiness,
      flatEducation: modifiers.flatTownshipEducation,
      maxStoragePercent: modifiers.townshipMaxStorage,
      maxSoulStoragePercent: modifiers.townshipMaxSoulStorage,
      gpProductionPercent: modifiers.townshipGPProduction,
      taxPerCitizen: modifiers.townshipTaxPerCitizen,
      minimumEfficiency: modifiers.minimumTownshipBuildingEfficiency,
      healthBonus: modifiers.townshipHealth,
      disableHealthDegradation: modifiers.disableTownshipHealthDegradation > 0,
      rareSeasonOrders: [
        if (modifiers.enableNightfallSeason > 0) 4,
        if (modifiers.enableSolarEclipseSeason > 0) 5,
        if (modifiers.enableLemonSeason > 0) 6,
        if (modifiers.enableEternalDarknessSeason > 0) 7,
      ],
      repairCostPercent:
          modifiers.townshipRepairCost +
          township.buildingModifier('townshipRepairCost'),
      buildingCostPercent: modifiers.townshipBuildingCost,
      xpPercent: skillXpModifierPercent(modifiers, Skill.town),
      resourceProductionPercent: {
        for (final resource in registries.township.resources)
          if (_townshipResourceProduction(modifiers, resource.id)
              case final percent when percent != 0)
            resource.id: percent,
      },
    );
  }

  /// `townshipResourceProduction` for [resourceId]: the player's plus the
  /// town's buildings' (the Cemetery's for Potions).
  double _townshipResourceProduction(
    ModifierProvider modifiers,
    MelvorId resourceId,
  ) =>
      modifiers.townshipResourceProduction(actionId: resourceId) +
      township.buildingModifier(
        'townshipResourceProduction',
        actionId: resourceId,
      );

  /// What building with [biomeData] costs: its costs with the deity's and
  /// the player's `townshipBuildingCost`.
  Map<MelvorId, int> townshipBuildingCosts(BuildingBiomeData biomeData) =>
      township.buildingCostsWithModifier(
        biomeData.costs,
        modifiers: townshipModifiers,
      );

  /// What repairing [buildingId] in [biomeId] costs, with the player's
  /// `townshipRepairCost`.
  Map<MelvorId, int> townshipRepairCosts(
    MelvorId biomeId,
    MelvorId buildingId,
  ) => township.repairCosts(biomeId, buildingId, modifiers: townshipModifiers);

  /// What repairing every building in [biomeId] costs, with
  /// `townshipRepairCost`.
  Map<MelvorId, int> townshipBiomeRepairCosts(MelvorId biomeId) =>
      township.biomeRepairCosts(biomeId, modifiers: townshipModifiers);

  /// What repairing every building costs, with `townshipRepairCost`.
  Map<MelvorId, int> get totalTownshipRepairCosts =>
      township.totalRepairCosts(modifiers: townshipModifiers);

  /// What repairing every building whose costs are all in [storage] (or
  /// currencies) costs, with `townshipRepairCost`.
  Map<MelvorId, int> townshipStorageRepairCosts(TownshipStorage storage) =>
      township.storageRepairCosts(storage, modifiers: townshipModifiers);

  /// Township stats with player modifiers applied.
  TownshipStats get townshipStats =>
      TownshipStats.calculate(township, modifiers: townshipModifiers);

  /// What the town still lacks for building or biome [tier]: its Township
  /// level and current population (population scaled by health) must both
  /// meet the tier's [TownshipTierRequirement] (Melvor:
  /// `Township.checkTierReqs`).
  Iterable<TownshipUnmetRequirement> _unmetTownshipTier(
    int tier,
    TownshipStats stats,
  ) sync* {
    final requirement = TownshipTierRequirement.of(tier);
    final level = skillState(Skill.town).skillLevel;
    if (level < requirement.level) {
      yield TownshipUnmetRequirement(
        'Township level ${requirement.level}',
        have: '$level',
      );
    }
    final population = stats.effectivePopulation;
    if (population < requirement.population) {
      // Healing alone would do, so say that health is what holds it back.
      final needsHealing = stats.population >= requirement.population;
      yield TownshipUnmetRequirement(
        '${preciseNumberString(requirement.population)} population',
        have:
            preciseNumberString(population) +
            (needsHealing
                ? ' at ${compactPercentString(stats.health)} health'
                : ''),
      );
    }
  }

  /// What the town still lacks for abyssal [tier] (nothing for tier 0): its
  /// abyssal Township level and current fortification must meet the
  /// [TownshipAbyssalTierRequirement] (Melvor:
  /// `Township.checkAbyssalTierReqs`).
  Iterable<TownshipUnmetRequirement> _unmetTownshipAbyssalTier(
    int tier,
    TownshipStats stats,
  ) sync* {
    final requirement = TownshipAbyssalTierRequirement.of(tier);
    if (requirement == null) return;
    final level = skillState(Skill.town).abyssalLevel;
    if (level < requirement.abyssalLevel) {
      yield TownshipUnmetRequirement(
        'abyssal Township level ${requirement.abyssalLevel}',
        have: '$level',
      );
    }
    if (stats.currentFortification < requirement.fortification) {
      yield TownshipUnmetRequirement(
        '${compactPercentString(requirement.fortification)} fortification',
        have: compactPercentString(stats.currentFortification),
      );
    }
  }

  /// Everything the town still lacks to build in [biome], empty once it can
  /// (Melvor: `Township.isBiomeUnlocked`). Requirements from the game data
  /// are named by [describe]. Pass [stats] when checking many at once.
  List<TownshipUnmetRequirement> unmetTownshipBiomeRequirements(
    TownshipBiome biome, {
    String Function(ShopRequirement)? describe,
    TownshipStats? stats,
  }) => _unmetTownshipRequirements(
    biome.tier,
    biome.abyssalTier,
    biome.requirements,
    describe,
    stats,
  );

  /// Everything the town still lacks to build [building] in any biome,
  /// empty once it can (Melvor: `canBuildTierOfBuilding`). Requirements from
  /// the game data are named by [describe]. Pass [stats] when checking many
  /// at once.
  List<TownshipUnmetRequirement> unmetTownshipBuildingRequirements(
    TownshipBuilding building, {
    String Function(ShopRequirement)? describe,
    TownshipStats? stats,
  }) => _unmetTownshipRequirements(
    building.tier,
    building.abyssalTier,
    building.requirements,
    describe,
    stats,
  );

  List<TownshipUnmetRequirement> _unmetTownshipRequirements(
    int tier,
    int abyssalTier,
    List<ShopRequirement> requirements,
    String Function(ShopRequirement)? describe,
    TownshipStats? stats,
  ) {
    final current = stats ?? townshipStats;
    return [
      ..._unmetTownshipTier(tier, current),
      ..._unmetTownshipAbyssalTier(abyssalTier, current),
      for (final requirement in requirements)
        if (!requirement.isMet(this))
          TownshipUnmetRequirement.described(
            describe?.call(requirement) ?? 'Requirements not met',
          ),
    ];
  }

  /// Why the town can't build in [biome] yet, or null if it can.
  String? townshipBiomeLockReason(TownshipBiome biome) =>
      unmetTownshipBiomeRequirements(biome).firstOrNull?.message;

  /// Why [building] can't be built yet wherever it goes, or null if it can.
  String? townshipBuildingLockReason(TownshipBuilding building) =>
      unmetTownshipBuildingRequirements(building).firstOrNull?.message;

  /// Whether the town can build in [biome] (Melvor:
  /// `Township.isBiomeUnlocked`).
  bool isTownshipBiomeUnlocked(TownshipBiome biome) =>
      townshipBiomeLockReason(biome) == null;

  // ---------------------------------------------------------------------------
  // Township Trading Methods
  // ---------------------------------------------------------------------------

  /// Whether the player has a Trading Post, which every trade requires.
  bool get hasTownshipTradingPost =>
      township.totalBuildingCount(_tradingPostId) > 0;

  static const _tradingPostId = MelvorId('melvorF:Trading_Post');

  /// Whether [trade] is offered to the player yet.
  bool isTownshipTradeUnlocked(TownshipTrade trade) =>
      trade.requirements.every((req) => req.isMet(this));

  /// The township resource cost of one item from [trade].
  int townshipTradeCost(TownshipTrade trade) => trade.costPerItem(
    itemValue: registries.items.byId(trade.itemId).sellsFor,
    traderCostPercent: _townshipTraderCost,
  );

  /// `townshipTraderCost`: the player's plus the Trading Post's.
  double get _townshipTraderCost =>
      createGlobalModifierProvider(
        conditionContext: ConditionContext.empty,
      ).townshipTraderCost +
      township.buildingModifier('townshipTraderCost');

  /// Whether [conversion] is offered: it needs a Trading Post, like every
  /// trade, and its own requirements.
  bool isTownshipConversionUnlocked(TownshipConversion conversion) =>
      hasTownshipTradingPost &&
      conversion.requirements.every((req) => req.isMet(this));

  /// Resources one item of [conversion] gives (Melvor:
  /// `getBaseConvertToTownshipRatio`).
  int townshipConversionRate(TownshipConversion conversion) =>
      conversion.resourcesPerItem(
        itemValue: registries.items.byId(conversion.itemId).sellsFor,
        traderCostPercent: _townshipTraderCost,
      );

  /// The most items of [conversion] that can be converted now: those in the
  /// bank, as far as the resources they give fit in free storage (Melvor:
  /// `getMaxPossibleConvertToTownshipValue`).
  int maxTownshipConversionQuantity(TownshipConversion conversion) {
    final item = registries.items.byId(conversion.itemId);
    final storage = registries.township
        .resourceById(conversion.resourceId)
        .storage;
    final free = max(
      0,
      townshipStats.capacity(storage) - township.resourcesStoredIn(storage),
    );
    return min(
      inventory.countOfItem(item),
      free ~/ townshipConversionRate(conversion),
    );
  }

  /// Why [quantity] items of [conversion] can't be converted, or null.
  String? cannotConvertToTownshipReason(
    TownshipConversion conversion, {
    required int quantity,
  }) {
    if (!isTownshipConversionUnlocked(conversion)) {
      return 'Conversion is locked';
    }
    if (quantity < 1) return 'Nothing to convert';
    final item = registries.items.byId(conversion.itemId);
    if (inventory.countOfItem(item) < quantity) {
      return 'Not enough ${item.name}';
    }
    if (quantity > maxTownshipConversionQuantity(conversion)) {
      return 'Not enough Township storage';
    }
    return null;
  }

  /// Converts [quantity] items of [conversion] from the bank into Township
  /// resources (Melvor: `processConversionToTownship`).
  GlobalState convertToTownship(
    TownshipConversion conversion, {
    required int quantity,
  }) {
    final error = cannotConvertToTownshipReason(conversion, quantity: quantity);
    if (error != null) throw StateError(error);
    final item = registries.items.byId(conversion.itemId);
    return copyWith(
      inventory: inventory.removing(ItemStack(item, count: quantity)),
      township: township.addResource(
        conversion.resourceId,
        townshipConversionRate(conversion) * quantity,
      ),
    );
  }

  /// The most items of [trade] the player can buy right now, limited by the
  /// resource on hand. Inventory space is checked when buying.
  int maxTownshipTradeQuantity(TownshipTrade trade) {
    final cost = townshipTradeCost(trade);
    return township.resourceAmount(trade.resourceId) ~/ cost;
  }

  /// Why [quantity] of a Township trade can't be bought, or null if it
  /// can.
  String? cannotExecuteTownshipTradeReason(
    MelvorId tradeId, {
    int quantity = 1,
  }) {
    final trade = registries.township.tradeById(tradeId);
    if (trade == null) return 'Unknown trade: $tradeId';
    if (quantity < 1) return 'Quantity must be at least 1';
    if (!hasTownshipTradingPost) return 'Requires a Trading Post';
    if (!isTownshipTradeUnlocked(trade)) return 'Trade is locked';

    final required = townshipTradeCost(trade) * quantity;
    final available = township.resourceAmount(trade.resourceId);
    if (available < required) {
      final resource = registries.township.resourceById(trade.resourceId);
      return 'Not enough ${resource.name} (need $required, have $available)';
    }

    final item = registries.items.byId(trade.itemId);
    if (!inventory.canAdd(item, capacity: inventoryCapacity)) {
      return 'Inventory is full';
    }
    return null;
  }

  /// Buys [quantity] of a Township trade, spending township resources.
  /// Throws StateError if validation fails.
  GlobalState executeTownshipTrade(MelvorId tradeId, {int quantity = 1}) {
    final error = cannotExecuteTownshipTradeReason(tradeId, quantity: quantity);
    if (error != null) throw StateError(error);

    final trade = registries.township.tradeById(tradeId)!;
    final item = registries.items.byId(trade.itemId);
    return copyWith(
      township: township.removeResource(
        trade.resourceId,
        townshipTradeCost(trade) * quantity,
      ),
      inventory: inventory.adding(ItemStack(item, count: quantity)),
    );
  }

  // ---------------------------------------------------------------------------
  // Township Task Methods
  // ---------------------------------------------------------------------------

  /// Checks if a task goal is satisfied.
  bool isTaskGoalMet(MelvorId taskId, TaskGoal goal) =>
      taskGoalProgress(taskId, goal) >= goal.quantity;

  /// How far the player is toward [goal] of [taskId]: items held, points
  /// of interest found and refinements bought are read from the game;
  /// XP and kills are tracked by the task.
  int taskGoalProgress(MelvorId taskId, TaskGoal goal) => switch (goal.type) {
    TaskGoalType.items => inventory.countOfItem(registries.items.byId(goal.id)),
    TaskGoalType.pointsDiscovered =>
      cartography.map(goal.id).discoveredPoints.length,
    TaskGoalType.mapRefinements => statistics.generalStat(
      GeneralStat.mapRefinementsPurchased,
    ),
    TaskGoalType.skillXP ||
    TaskGoalType.monsters ||
    TaskGoalType.monsterWithItems => township.getGoalProgress(taskId, goal),
  };

  /// Checks if all goals for a task are met and it can be claimed: a main
  /// task must not already be claimed, a casual task must be assigned.
  bool isTaskComplete(MelvorId taskId) {
    final task = registries.township.taskById(taskId);

    final isClaimable = task.isCasual
        ? township.activeCasualTasks.contains(taskId)
        : !township.completedMainTasks.contains(taskId);
    if (!isClaimable) return false;

    // Check all goals are met
    return task.goals.every((goal) => isTaskGoalMet(taskId, goal));
  }

  /// Casual tasks whose requirements the player meets, i.e. the pool new
  /// casual tasks are drawn from.
  Iterable<TownshipTask> get eligibleCasualTasks => registries
      .township
      .casualTasks
      .where((task) => task.requirements.every((req) => req.isMet(this)));

  /// XP needed to go from the start of the current Township level to the
  /// next one (or the span of the final level, once maxed).
  int get _townshipLevelSpan {
    final level = min(skillState(Skill.town).skillLevel, maxLevel - 1);
    return startXpForLevel(level + 1) - startXpForLevel(level);
  }

  /// The rewards claiming [task] would grant right now.
  ///
  /// Main task rewards are fixed. Casual task GP, Slayer Coin and Township
  /// XP rewards scale with the player: XP is 9% of the current Township
  /// level's span, GP is 5x that, and Slayer Coins are 1000x Slayer level.
  /// Township resource rewards are fixed.
  List<TaskReward> taskRewards(TownshipTask task) {
    if (!task.isCasual) return task.rewards;
    final townshipXp = (_townshipLevelSpan * 0.09).floor();
    return [
      for (final reward in task.rewards)
        switch (reward) {
          TaskReward(type: TaskRewardType.skillXP) => TaskReward(
            type: TaskRewardType.skillXP,
            id: Skill.town.id,
            quantity: townshipXp,
          ),
          TaskReward(type: TaskRewardType.currency)
              when reward.id == Currency.gp.id =>
            TaskReward(
              type: TaskRewardType.currency,
              id: reward.id,
              quantity: townshipXp * 5,
            ),
          TaskReward(type: TaskRewardType.currency)
              when reward.id == Currency.slayerCoins.id =>
            TaskReward(
              type: TaskRewardType.currency,
              id: reward.id,
              quantity: skillState(Skill.slayer).skillLevel * 1000,
            ),
          _ => reward,
        },
    ];
  }

  /// Claims rewards for a completed task, returning new state and changes.
  /// The changes can be used by the UI to display a toast.
  /// Throws StateError if task is not complete or already claimed.
  (GlobalState, Changes) claimTaskRewardWithChanges(MelvorId taskId) {
    final task = registries.township.taskById(taskId);

    if (!isTaskComplete(taskId)) {
      throw StateError('Task requirements not met');
    }

    var state = this;

    // Consume required items for item goals
    for (final goal in task.goals) {
      if (goal.type == TaskGoalType.items) {
        final item = registries.items.byId(goal.id);
        state = state.copyWith(
          inventory: state.inventory.removing(
            ItemStack(item, count: goal.quantity),
          ),
        );
      }
    }

    // Grant rewards. Skill XP goes through Rewards.addXP, so the skill's
    // XP modifiers apply (Skill.modifyXP); the toast shows the whole XP
    // given.
    final modifiers = createGlobalModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    double xpFor(TaskReward reward) => modifiedSkillXp(
      Skill.fromId(reward.id),
      reward.quantity.toDouble(),
      modifiers,
    );
    final granted = taskRewards(task);
    final shown = [
      for (final reward in granted)
        if (reward.type == TaskRewardType.skillXP)
          TaskReward(
            type: reward.type,
            id: reward.id,
            quantity: xpFor(reward).floor(),
          )
        else
          reward,
    ];
    for (final reward in granted) {
      switch (reward.type) {
        case TaskRewardType.skillXP:
          state = state.addSkillXp(Skill.fromId(reward.id), xpFor(reward));
        case TaskRewardType.currency:
          final currency = Currency.fromIdString(reward.id.fullId);
          state = state.addCurrency(currency, reward.quantity);
        case TaskRewardType.item:
          final item = registries.items.byId(reward.id);
          state = state.copyWith(
            inventory: state.inventory.adding(
              ItemStack(item, count: reward.quantity),
            ),
          );
        case TaskRewardType.townshipResource:
          state = state.copyWith(
            township: state.township.addResource(reward.id, reward.quantity),
          );
      }
    }

    // Casual tasks go back into the pool; main tasks are done for good.
    final TownshipState newTownship;
    if (task.isCasual) {
      newTownship = state.township.removeCasualTask(taskId);
    } else {
      newTownship = state.township.copyWith(
        completedMainTasks: {...township.completedMainTasks, taskId},
      );
    }
    final newState = state.copyWith(township: newTownship);

    // Get changes for the UI to display
    final changes = TaskReward.toChanges(shown, registries.items);

    return (newState, changes);
  }

  /// The most GP skipping a casual task can cost.
  static const int maxCasualTaskSkipCost = 10000000;

  /// GP cost to skip a casual task: the total XP of the next Township
  /// level (not the XP still needed), capped at [maxCasualTaskSkipCost],
  /// which is also the cost once there is no next level (Melvor:
  /// `TownshipTasks.gpCostToSkip`).
  int get casualTaskSkipCost {
    final town = skillState(Skill.town);
    final level = town.skillLevel;
    if (level >= town.levelCap) return maxCasualTaskSkipCost;
    return min(startXpForLevel(level + 1), maxCasualTaskSkipCost);
  }

  /// Discards an assigned casual task for [casualTaskSkipCost] GP.
  /// Throws StateError if the task isn't assigned or GP is short.
  GlobalState skipCasualTask(MelvorId taskId) {
    if (!township.activeCasualTasks.contains(taskId)) {
      throw StateError('Casual task $taskId is not assigned');
    }
    final cost = casualTaskSkipCost;
    if (currency(Currency.gp) < cost) {
      throw StateError('Not enough GP to skip task: need $cost');
    }
    return addCurrency(
      Currency.gp,
      -cost,
    ).copyWith(township: township.removeCasualTask(taskId));
  }

  // ---------------------------------------------------------------------------
  // Township Worship Methods
  // ---------------------------------------------------------------------------

  /// GP it costs to change from one deity to another; the first choice is
  /// free (Melvor: `Township.WORSHIP_CHANGE_COST`).
  static const int worshipChangeCost = 50000000;

  /// Whether worshipping [deityId] would change from another deity.
  bool isWorshipChange(MelvorId deityId) {
    final current = township.worshipId;
    return current != null && current != deityId;
  }

  /// Why the town can't worship [deityId] now, or null if it can: a locked
  /// deity is refused (see [unmetDeityRequirements]), a change of deity is
  /// refused during a season that disables it (Nightfall, Solar Eclipse)
  /// and costs [worshipChangeCost] GP (Melvor: `confirmChangeOfWorship`,
  /// `canAffordWorshipChange`).
  String? cannotSelectWorshipReason(MelvorId deityId) {
    if (unmetDeityRequirements(deityId).isNotEmpty) {
      return '${registries.township.deityById(deityId)?.name} is locked';
    }
    if (!isWorshipChange(deityId)) return null;
    final season = township.season;
    if (season != null && season.disableWorshipChange) {
      return 'The deity cannot change during ${season.name}';
    }
    if (gp < worshipChangeCost) {
      return 'Need ${approximateCreditString(worshipChangeCost)} GP to '
          'change deity';
    }
    return null;
  }

  /// The unlock requirements of [deityId] the player hasn't met (Melvor:
  /// `TownshipWorship.unlockRequirements`).
  List<ShopRequirement> unmetDeityRequirements(MelvorId deityId) => [
    for (final req
        in registries.township.deityById(deityId)?.unlockRequirements ??
            const <ShopRequirement>[])
      if (!req.isMet(this)) req,
  ];

  /// Selects a deity for worship, charging [worshipChangeCost] GP when it
  /// replaces another. Throws [StateError] with
  /// [cannotSelectWorshipReason] if the town can't.
  GlobalState selectWorship(MelvorId deityId) {
    final reason = cannotSelectWorshipReason(deityId);
    if (reason != null) throw StateError(reason);
    final paid = isWorshipChange(deityId)
        ? addCurrency(Currency.gp, -worshipChangeCost)
        : this;
    return paid.copyWith(township: township.selectWorship(deityId));
  }

  /// Clears worship selection.
  GlobalState clearWorship() => copyWith(township: township.clearWorship());

  /// Repairs a Township building in a biome, restoring efficiency to 100%,
  /// for its [townshipRepairCosts], and rolls once for Township's relics
  /// (Melvor: `repairBuilding`). An upgrade not yet built can be repaired:
  /// its efficiency is that of the buildings under it.
  /// Throws StateError if the building doesn't need repair or the player
  /// can't afford it.
  GlobalState repairTownshipBuilding(
    MelvorId biomeId,
    MelvorId buildingId, {
    required Random random,
  }) {
    final building = registries.township.buildingById(buildingId);
    if (building == null) throw StateError('Unknown building: $buildingId');
    if (!township.buildingNeedsRepair(biomeId, buildingId)) {
      throw StateError('${building.name} is already at full efficiency');
    }
    final costs = townshipRepairCosts(biomeId, buildingId);
    if (costs.isEmpty) throw StateError('No ${building.name} to repair');
    final paid = _payTownshipCosts(costs);
    return paid
        .copyWith(
          township: paid.township.withRepairs(
            biomeId,
            (id) => id == buildingId,
          ),
        )
        .rollTownshipRelics(1, random: random);
  }

  /// Returns true if the player can afford the given costs
  /// (GP + township resources).
  bool canAffordTownshipCosts(Map<MelvorId, int> costs) {
    return costs.entries.every(
      (cost) => _townshipCostAvailable(cost.key) >= cost.value,
    );
  }

  /// Returns true if the player can afford all repair costs for a building.
  bool canAffordTownshipRepair(MelvorId biomeId, MelvorId buildingId) =>
      canAffordTownshipCosts(townshipRepairCosts(biomeId, buildingId));

  /// Returns true if the player can afford the building costs (ignoring level
  /// requirements). Returns false if building/biome data is invalid.
  bool canAffordTownshipBuildingCosts(MelvorId biomeId, MelvorId buildingId) {
    final building = registries.township.buildingById(buildingId);
    if (building == null) return false;

    final biomeData = building.dataForBiome(biomeId);
    if (biomeData == null) return false;

    final costs = townshipBuildingCosts(biomeData);
    return canAffordTownshipCosts(costs);
  }

  /// Returns true if the player can afford all repair costs for all buildings.
  bool canAffordAllTownshipRepairs() =>
      canAffordTownshipCosts(totalTownshipRepairCosts);

  /// Repairs every building in [biomeId] for its
  /// [townshipBiomeRepairCosts], rolling once for Township's relics per
  /// building repaired (Melvor: `repairAllBuildingsInCurrentBiome`).
  /// Throws if none need repair or the player can't afford it.
  GlobalState repairTownshipBiome(MelvorId biomeId, {required Random random}) {
    if (!township.biomeNeedsRepair(biomeId)) {
      throw StateError('No buildings need repair');
    }
    return _repairTownshipBuildings(
      townshipBiomeRepairCosts(biomeId),
      (biome, _) => biome == biomeId,
      random,
    );
  }

  /// Repairs all Township buildings across all biomes, restoring efficiency
  /// to 100% and rolling once for Township's relics per building repaired
  /// (Melvor: `repairAllBuildings`). Throws if no buildings need repair or
  /// player can't afford costs.
  GlobalState repairAllTownshipBuildings({required Random random}) {
    if (!township.hasAnyBuildingNeedingRepair) {
      throw StateError('No buildings need repair');
    }
    return _repairTownshipBuildings(
      totalTownshipRepairCosts,
      (biomeId, buildingId) => true,
      random,
    );
  }

  /// Repairs every building whose costs are all in [storage] (or
  /// currencies) for its [townshipStorageRepairCosts], so the town can mend
  /// its abyssal buildings from soul storage without the base ones' costs
  /// (Melvor: `repairAllBuildingsFromStorageType`), rolling once for
  /// Township's relics per building repaired. Throws if none need repair or
  /// the player can't afford it.
  GlobalState repairTownshipStorage(
    TownshipStorage storage, {
    required Random random,
  }) {
    final costs = townshipStorageRepairCosts(storage);
    if (costs.isEmpty) throw StateError('No buildings need repair');
    return _repairTownshipBuildings(
      costs,
      (biomeId, buildingId) =>
          township.repairsFromStorage(biomeId, buildingId, storage),
      random,
    );
  }

  /// Pays [costs], restores the buildings [repair] picks to full efficiency
  /// in every biome, and rolls once for Township's relics per building that
  /// was below it (Melvor: `setBuildingEfficiency` returning `wasRepaired`).
  GlobalState _repairTownshipBuildings(
    Map<MelvorId, int> costs,
    bool Function(MelvorId biomeId, MelvorId buildingId) repair,
    Random random,
  ) {
    final paid = _payTownshipCosts(costs);
    var repaired = paid.township;
    var count = 0;
    for (final MapEntry(key: biomeId, value: biome)
        in paid.township.biomes.entries) {
      for (final MapEntry(key: id, value: building)
          in biome.buildings.entries) {
        if (building.efficiency < 100 && repair(biomeId, id)) count++;
      }
      repaired = repaired.withRepairs(biomeId, (id) => repair(biomeId, id));
    }
    return paid
        .copyWith(township: repaired)
        .rollTownshipRelics(count, random: random);
  }

  /// Equips food from the inventory to an equipment slot.
  /// Removes the item from inventory and adds it to equipment.
  GlobalState equipFood(ItemStack stack) {
    _checkEquipmentUnlocked();
    if (!equipment.canEquipFood(stack.item)) {
      throw StateError('Cannot equip food: ${stack.item.name}');
    }
    final newInventory = inventory.removing(stack);
    final newEquipment = equipment.equipFood(stack);
    return copyWith(inventory: newInventory, equipment: newEquipment);
  }

  /// Unequips food from an equipment slot and moves it to inventory.
  /// Throws StateError if inventory is full and can't accept the item.
  /// Throws ArgumentError if the slot is empty or index is invalid.
  GlobalState unequipFood(int slotIndex) {
    _checkEquipmentUnlocked();
    final result = equipment.unequipFood(slotIndex);
    if (result == null) {
      throw ArgumentError('No food in slot $slotIndex to unequip');
    }
    final (food, newEquipment) = result;
    if (!inventory.canAdd(food.item, capacity: inventoryCapacity)) {
      throw StateError('Inventory is full, cannot unequip ${food.item.name}');
    }
    final newInventory = inventory.adding(food, found: false);
    return copyWith(inventory: newInventory, equipment: newEquipment);
  }

  /// Whether eating may switch from an empty selected food slot to the
  /// next one with food: the Auto Swap Food upgrade
  /// (`autoSwapFoodUnlocked`) with its setting on (Melvor
  /// `enableAutoSwapFood`).
  bool canAutoSwapFood(ModifierAccessors modifiers) =>
      modifiers.autoSwapFoodUnlocked > 0 &&
      settings[GameplaySetting.autoSwapFood];

  /// Whether the eat button would eat: the player is hurt and has food
  /// selected or, with [canAutoSwapFood], food in another slot.
  bool get canEatFood {
    if (health.isFullHealth) return false;
    if (equipment.selectedFood != null) return true;
    if (equipment.nextNonEmptyFoodSlot == null) return false;
    return canAutoSwapFood(
      createGlobalModifierProvider(conditionContext: ConditionContext.empty),
    );
  }

  /// Eats the currently selected food, healing the player (the eat
  /// button). When the selected slot is empty and [canAutoSwapFood],
  /// first selects the next slot with food, as Melvor's `Player.eatFood`
  /// does. [random] rolls food preservation and the Combat potion's
  /// FoodEaten charge, as auto-eat does.
  /// Returns null if there is no food to eat or player is at full health.
  GlobalState? eatSelectedFood(Random random) {
    // Melvor's Player.eatFood does nothing at full health.
    if (health.isFullHealth) return null;
    final builder = StateUpdateBuilder(this);
    final modifiers = createGlobalModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    if (!builder.selectFoodToEat(modifiers)) return null;
    if (!builder.eatSelectedFood(modifiers, random: random)) return null;
    return builder.build();
  }

  /// Selects a food equipment slot.
  GlobalState selectFoodSlot(int slotIndex) {
    _checkEquipmentUnlocked();
    if (slotIndex < 0 || slotIndex >= foodSlotCount) {
      throw ArgumentError('Invalid food slot index: $slotIndex');
    }
    return copyWith(equipment: equipment.copyWith(selectedFoodSlot: slotIndex));
  }

  /// Returns true if the player meets all requirements to equip the item.
  bool canEquipGear(Item item) {
    return item.equipRequirements.every((req) => req.isMet(this));
  }

  /// Returns the list of equipment requirements not met by the player.
  /// Returns an empty list if all requirements are met.
  List<ShopRequirement> unmetEquipRequirements(Item item) {
    return item.equipRequirements.where((req) => !req.isMet(this)).toList();
  }

  /// Why [item] can't go in [slot] beside the gear already worn, or null
  /// if it can (Player.equipItem, player.js): no worn item may conflict
  /// with it ([Item.cantBeWornWith]), except one the equip takes off
  /// (the item in [slot] or in the slots [item] also occupies).
  String? equipConflictError(Item item, EquipmentSlot slot) {
    final replaced = {slot, ...item.occupiesSlots};
    for (final MapEntry(key: wornSlot, value: worn)
        in equipment.gearSlots.entries) {
      if (replaced.contains(wornSlot) || !item.cantBeWornWith(worn)) continue;
      return 'Cannot equip ${item.name} with ${worn.name}';
    }
    return null;
  }

  /// The dungeon or stronghold run in progress, or null.
  SequenceCombatContext? get _activeSequence => switch (activeActivity) {
    CombatActivity(:final context) when context is SequenceCombatContext =>
      context,
    _ => null,
  };

  /// Why the player can't change their equipment right now, or null if they
  /// can.
  ///
  /// During a dungeon or stronghold run gear, food (equipping, removing
  /// and selecting a slot) and the equipment set are locked, unless the
  /// `dungeonEquipmentSwapping` or `strongholdEquipmentSwapping` modifier
  /// allows swapping. Eating stays allowed. Melvor: `Player.checkIfCantEquip`.
  String? get equipmentLockReason {
    final sequence = _activeSequence;
    if (sequence == null) return null;
    final modifiers = createGlobalModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    return switch (sequence.sequenceType) {
      SequenceType.dungeon when modifiers.dungeonEquipmentSwapping <= 0 =>
        'Cannot change equipment during a dungeon',
      SequenceType.stronghold when modifiers.strongholdEquipmentSwapping <= 0 =>
        'Cannot change equipment during a stronghold',
      _ => null,
    };
  }

  void _checkEquipmentUnlocked() {
    final reason = equipmentLockReason;
    if (reason != null) throw StateError(reason);
  }

  /// Items the running stronghold tier needs kept on, or empty.
  List<MelvorId> get _strongholdTierItemIds {
    final sequence = _activeSequence;
    if (sequence == null || sequence.sequenceType != SequenceType.stronghold) {
      return const [];
    }
    return registries.combat.strongholds
        .byId(sequence.sequenceId)
        .tier(sequence.strongholdTier)
        .requiredItemIds;
  }

  /// Why the gear in [slot] can't be swapped for [replacement], or removed
  /// when [replacement] is null. Returns null if the change is allowed.
  ///
  /// Beyond [equipmentLockReason], a slayer area's required items and the
  /// running stronghold tier's items must stay worn (Melvor:
  /// `Player.checkItemEquipRestrictions`).
  String? gearSlotChangeError(EquipmentSlot slot, {Item? replacement}) {
    final lock = equipmentLockReason;
    if (lock != null) return lock;
    final current = equipment.gearInSlot(slot);
    if (current == null || current == replacement) return null;
    if (_strongholdTierItemIds.contains(current.id)) {
      return '${current.name} must remain equipped in this Stronghold Tier';
    }
    if (slot == EquipmentSlot.weapon) {
      final error = damageTypeChangeError(_damageTypeOf(replacement));
      if (error != null) return error;
    }
    return slayerAreaGearChangeError(current);
  }

  /// Returns an error message if removing [item] from equipment would violate
  /// the current slayer area's item requirements, or null if the change is OK.
  String? slayerAreaGearChangeError(Item item) {
    final areaId = activeSlayerAreaId;
    if (areaId == null) return null;
    final area = registries.slayer.areas.byId(areaId);
    if (area == null) return null;
    for (final req in entryRequirementsOf(area)) {
      if (req is SlayerItemRequirement && req.itemId == item.id) {
        return 'Cannot remove ${item.name}: required by ${area.name}';
      }
    }
    return null;
  }

  /// Equips a gear item from inventory to a specific equipment slot.
  /// For summoning tablets, equips the entire stack from inventory.
  /// For other items, removes one item from inventory and equips it.
  /// If there was an item in that slot, it's returned to inventory.
  /// Throws StateError if player doesn't have the item, doesn't meet
  /// requirements, it can't be worn with other gear ([equipConflictError]),
  /// inventory is full when swapping, or equipment is locked
  /// ([equipmentLockReason]).
  ///
  /// Mid-fight, the fight responds to the change
  /// ([CombatRound.afterGearChange]), with [random] rolling any chances.
  GlobalState equipGear(Item item, EquipmentSlot slot, {Random? random}) =>
      _equipGear(item, slot).keepingHpOf(this)._afterGearChange(random);

  GlobalState _equipGear(Item item, EquipmentSlot slot) {
    _checkEquipmentUnlocked();
    if (!item.isEquippable) {
      throw StateError('Cannot equip ${item.name}: not equippable');
    }
    if (!item.canEquipInSlot(slot)) {
      throw StateError(
        'Cannot equip ${item.name} in $slot slot. '
        'Valid slots: ${item.validSlots.map((s) => s.jsonName).join(', ')}',
      );
    }
    if (!isSlotUnlocked(slot)) {
      throw StateError('Cannot equip in $slot: slot is locked');
    }
    if (!canEquipGear(item)) {
      throw StateError('Cannot equip ${item.name}: requirements not met');
    }
    final conflict = equipConflictError(item, slot);
    if (conflict != null) throw StateError(conflict);
    final itemCount = inventory.countOfItem(item);
    if (itemCount < 1) {
      throw StateError('Cannot equip ${item.name}: not in inventory');
    }

    // For stack slots (summon tablets, ammo), equip the entire stack
    if (slot.isStackSlot) {
      final previousItem = equipment.gearInSlot(slot);

      // If same item is already equipped, add to the existing stack
      if (previousItem == item) {
        final newInventory = inventory.removing(
          ItemStack(item, count: itemCount),
        );
        final newEquipment = equipment.addToStackedItem(item, slot, itemCount);
        return copyWith(inventory: newInventory, equipment: newEquipment);
      }

      // Different item - check if we have room for a swap
      if (previousItem != null) {
        if (!inventory.canAdd(previousItem, capacity: inventoryCapacity)) {
          throw StateError(
            'Inventory is full, cannot swap ${previousItem.name} for '
            '${item.name}',
          );
        }
      }

      // Remove the entire stack from inventory
      var newInventory = inventory.removing(ItemStack(item, count: itemCount));

      // Equip the item with its full count
      final (newEquipment, previousStack) = equipment.equipStackedItem(
        item,
        slot,
        itemCount,
      );

      // Add previous item stack back to inventory if there was one
      if (previousStack != null) {
        newInventory = newInventory.adding(previousStack, found: false);
      }

      return copyWith(inventory: newInventory, equipment: newEquipment);
    }

    // Regular equipment: remove one item, and return whatever it displaces
    // (the item in its slot, or a two-handed weapon and a shield) to the
    // inventory, which must have room for all of them.
    final (newEquipment, displaced) = equipment.equipGear(item, slot);
    var newInventory = inventory;
    for (final previous in displaced) {
      if (!newInventory.canAdd(previous, capacity: inventoryCapacity)) {
        throw StateError(
          'Inventory is full, cannot swap ${previous.name} for ${item.name}',
        );
      }
      newInventory = newInventory.adding(
        ItemStack(previous, count: 1),
        found: false,
      );
    }
    newInventory = newInventory.removing(ItemStack(item, count: 1));

    return copyWith(inventory: newInventory, equipment: newEquipment);
  }

  /// Unequips gear from a specific slot and moves it to inventory.
  /// For stack slots (summon tablets, ammo), returns the full stack.
  /// Throws StateError if inventory is full.
  /// Returns null if the slot is empty.
  /// Mid-fight, the fight responds as to [equipGear].
  GlobalState? unequipGear(EquipmentSlot slot, {Random? random}) =>
      _unequipGear(slot)?.keepingHpOf(this)._afterGearChange(random);

  GlobalState? _unequipGear(EquipmentSlot slot) {
    _checkEquipmentUnlocked();
    // For stack slots, use unequipStackedItem to get the full stack
    if (slot.isStackSlot) {
      final result = equipment.unequipStackedItem(slot);
      if (result == null) return null;

      final (stack, newEquipment) = result;
      if (!inventory.canAdd(stack.item, capacity: inventoryCapacity)) {
        throw StateError(
          'Inventory is full, cannot unequip ${stack.item.name}',
        );
      }
      final newInventory = inventory.adding(stack, found: false);
      return copyWith(inventory: newInventory, equipment: newEquipment);
    }

    // Regular equipment: unequip single item
    final result = equipment.unequipGear(slot);
    if (result == null) return null;

    final (item, newEquipment) = result;
    if (!inventory.canAdd(item, capacity: inventoryCapacity)) {
      throw StateError('Inventory is full, cannot unequip ${item.name}');
    }
    final newInventory = inventory.adding(
      ItemStack(item, count: 1),
      found: false,
    );
    return copyWith(inventory: newInventory, equipment: newEquipment);
  }

  /// How many equipment sets the player has: one, plus one per
  /// `equipmentSets` modifier point (Extra Equipment Set purchases).
  ///
  /// Melvor: `Player.numEquipSets`.
  int get equipmentSetCount {
    final modifiers = createGlobalModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    return max(modifiers.equipmentSets + 1, 1);
  }

  /// Returns why the player can't switch to equipment set [index], or null
  /// if they can.
  ///
  /// Switching is locked like any equipment change ([equipmentLockReason]),
  /// and a slayer area's required items must be worn in the set being
  /// switched to (Melvor: `Player.checkEquipRestrictionsOnEquipSetChange`).
  String? equipmentSetSwitchError(int index) {
    if (index < 0 || index >= equipmentSetCount) {
      return 'No equipment set ${index + 1}';
    }
    if (index == equipmentSets.selected) return null;
    final lock = equipmentLockReason;
    if (lock != null) return lock;
    final target = equipmentSets.loadoutOf(index).gear;
    final damageTypeError = damageTypeChangeError(
      _damageTypeOf(target.gearSlots[EquipmentSlot.weapon]),
    );
    if (damageTypeError != null) return damageTypeError;
    for (final itemId in _strongholdTierItemIds) {
      if (!target.contains(itemId)) {
        final item = registries.items.byId(itemId);
        return '${item.name} must remain equipped in this Stronghold Tier';
      }
    }
    final areaId = activeSlayerAreaId;
    final area = areaId == null ? null : registries.slayer.areas.byId(areaId);
    if (area == null) return null;
    for (final req in entryRequirementsOf(area)) {
      if (req is SlayerItemRequirement &&
          !req.isBypassed(this) &&
          !target.contains(req.itemId)) {
        final item = registries.items.byId(req.itemId);
        return '${equipmentSets.nameOf(index)} is missing ${item.name}, '
            'required by ${area.name}';
      }
    }
    return null;
  }

  /// Wears equipment set [index], storing the gear, prayers and spells in
  /// use now in the set being left (Player.changeEquipmentSet). Food is
  /// shared by every set and stays put.
  ///
  /// The new set's prayers come on as far as the rules allow, as when
  /// restoring prayers; its spells are judged when read, like any choice.
  ///
  /// Throws [StateError] if [equipmentSetSwitchError] reports a problem.
  /// Mid-fight, the fight responds to the new gear as to [equipGear].
  GlobalState switchEquipmentSet(int index, {Random? random}) {
    final switched = _switchEquipmentSet(index);
    return identical(switched, this)
        ? this
        : switched.keepingHpOf(this)._afterGearChange(random);
  }

  /// This state, whose gear has just changed, with any fight in progress
  /// responding to it.
  GlobalState _afterGearChange(Random? random) =>
      CombatRound.afterGearChange(this, random ?? Random());

  GlobalState _switchEquipmentSet(int index) {
    final error = equipmentSetSwitchError(index);
    if (error != null) throw StateError(error);
    if (index == equipmentSets.selected) return this;
    final (sets, next) = equipmentSets.switchTo(
      index,
      SetLoadout(
        gear: equipment.gear,
        prayers: prayer.active,
        spells: spellSelection,
      ),
    );
    final switched = copyWith(
      equipment: equipment.withGear(next.gear),
      equipmentSets: sets,
      spellSelection: next.spells,
    );
    return switched.copyWith(
      prayer: prayer.activateOnly(
        next.prayers,
        level: skillState(Skill.prayer).skillLevel,
        abyssalLevel: skillState(Skill.prayer).abyssalLevel,
        costs: switched.prayerCosts,
        prayers: registries.prayers,
        damageType: switched.playerDamageType,
        unholyAllowed: switched.unholyPrayersAllowed,
      ),
    );
  }

  /// Names equipment set [index]; a blank name restores the default.
  GlobalState renameEquipmentSet(int index, String name) =>
      copyWith(equipmentSets: equipmentSets.rename(index, name));

  /// How many of [item] the player can open now: as many as are in the bank,
  /// and no more than its keys allow (Melvor: `Bank.processItemOpen`).
  int openableCount(Item item) {
    final count = inventory.countOfItem(item);
    final key = item.keyItem;
    if (key == null || key.quantity <= 0) return count;
    return min(count, inventory.countById(key.id) ~/ key.quantity);
  }

  /// Opens openable items and adds the resulting drops to inventory.
  /// Opens items one by one until inventory is full or count is reached;
  /// each opening uses up the item's key, if it has one.
  /// Returns (newState, OpenResult) with combined drops and any error.
  /// Throws StateError if player doesn't have the item or item is not openable.
  (GlobalState, OpenResult) openItems(
    Item item, {
    required int count,
    required Random random,
  }) {
    if (!item.isOpenable) {
      throw StateError('Cannot open ${item.name}: not an openable item');
    }

    final availableCount = inventory.countOfItem(item);
    if (availableCount < 1) {
      throw StateError('Cannot open ${item.name}: not in inventory');
    }

    final key = item.keyItem;
    final keyStack = key == null || key.quantity <= 0
        ? null
        : ItemStack(registries.items.byId(key.id), count: key.quantity);
    final openable = openableCount(item);
    if (openable < 1) {
      return (
        this,
        OpenResult(
          openedCount: 0,
          drops: const {},
          error: 'Needs ${keyStack!.count} ${keyStack.item.name}',
        ),
      );
    }

    // Clamp count to what can be opened.
    final toOpen = count.clamp(1, openable);

    var currentInventory = inventory;
    var result = const OpenResult(openedCount: 0, drops: {});

    for (var i = 0; i < toOpen; i++) {
      // Roll the drop for this item
      final drop = item.open(registries.items, random);

      // Check if we can add the drop
      if (!currentInventory.canAdd(drop.item, capacity: inventoryCapacity)) {
        result = result.withError('Inventory full');
        break;
      }

      // Remove one openable and its key, and add the drop
      currentInventory = currentInventory.removing(ItemStack(item, count: 1));
      if (keyStack != null) {
        currentInventory = currentInventory.removing(keyStack);
      }
      currentInventory = currentInventory.adding(drop);
      result = result.addDrop(drop);
    }

    return (
      copyWith(
        inventory: currentInventory,
        statistics: result.openedCount > 0
            ? statistics.adding(
                StatisticsTally()
                  ..addItem(item.id, ItemStat.timesOpened, result.openedCount),
              )
            : null,
      ),
      result,
    );
  }

  /// How long [crop] takes to grow with the player's interval modifiers, in
  /// ticks: mastery 99 and the 95% pool bonus each take 10% off (Melvor:
  /// `Farming.getRecipeInterval`, `Skill.modifyInterval`).
  Tick cropGrowthTicks(FarmingCrop crop) {
    final modifiers = createMasterableModifierProvider(crop);
    final skillId = Skill.farming.id;
    final actionId = crop.id.localId;
    final percent = modifiers.skillInterval(
      skillId: skillId,
      actionId: actionId,
    );
    final flatMs = modifiers.flatSkillInterval(
      skillId: skillId,
      actionId: actionId,
    );
    final ms =
        crop.growthDuration.inMilliseconds * (1 + percent / 100) + flatMs;
    return max(msToTicks(_minimumIntervalMs), msToTicks(ms));
  }

  /// Shortest interval any skill action can have (Skill.modifyInterval).
  static const int _minimumIntervalMs = 250;

  /// Rolls how many of [crop]'s product a harvest gives, with compost
  /// adding [compostBonusPercent] to the base quantity (Melvor:
  /// `Skill.modifyPrimaryProductQuantity`, with Farming's harvest
  /// multiplier applied after doubling).
  int rollHarvestQuantity(
    FarmingCrop crop,
    FarmingCategory category,
    Random random, {
    int compostBonusPercent = 0,
  }) {
    final modifiers = createMasterableModifierProvider(crop);
    final skillId = Skill.farming.id;
    final actionId = crop.id.localId;
    final categoryId = crop.categoryId;
    bool roll(num percent) =>
        percent > 0 && random.nextDouble() * 100 < percent;

    var quantity =
        crop.baseQuantity +
        modifiers.flatBasePrimaryProductQuantity(
          skillId: skillId,
          actionId: actionId,
          categoryId: categoryId,
        );
    if (roll(
      modifiers.flatBasePrimaryProductQuantityChance(skillId: skillId),
    )) {
      quantity += 1;
    }
    final percent =
        modifiers.basePrimaryProductQuantity(
          skillId: skillId,
          actionId: actionId,
        ) +
        compostBonusPercent;
    var count = (quantity * (1 + percent / 100)).floor();

    final doubling =
        modifiers.globalItemDoublingChance +
        modifiers.skillItemDoublingChance(
          skillId: skillId,
          actionId: actionId,
          categoryId: categoryId,
        );
    if (roll(min(doubling, 100))) count *= 2;
    final doublings =
        modifiers.doubleItemsSkill(
          skillId: skillId,
          actionId: actionId,
          categoryId: categoryId,
        ) +
        modifiers.bypassDoubleItemsSkill(skillId: skillId);
    if (doublings > 0) count *= 1 << doublings;
    count *= category.harvestMultiplier;

    count += max(
      0,
      modifiers.flatAdditionalPrimaryProductQuantity(skillId: skillId),
    );
    if (roll(modifiers.additionalPrimaryProductChance(skillId: skillId))) {
      count += 1;
    }
    if (roll(modifiers.additional2PrimaryProductChance(skillId: skillId))) {
      count += 2;
    }
    for (final (extra, chance) in [
      (
        3,
        modifiers.additional3PrimaryProductChance(
          skillId: skillId,
          categoryId: categoryId,
        ),
      ),
      (
        5,
        modifiers.additional5PrimaryProductChance(
          skillId: skillId,
          categoryId: categoryId,
        ),
      ),
      (
        8,
        modifiers.additional8PrimaryProductChance(
          skillId: skillId,
          categoryId: categoryId,
        ),
      ),
    ]) {
      if (roll(chance)) count += extra;
    }
    return max(1, count);
  }

  /// Plants a crop in a plot.
  /// Uses countdown pattern - no currentTick parameter needed.
  ///
  /// Planting raises Farming's plant event, which can spend the equipped
  /// consumable and a Farming potion charge, each with a preservation roll
  /// drawn from [random] (see [StateUpdateBuilder.raiseFarmingPlantEvent]).
  GlobalState plantCrop(MelvorId plotId, FarmingCrop crop, Random random) {
    _requireSkillUnlocked(Skill.farming);
    // Validate plot is unlocked
    if (!unlockedPlots.contains(plotId)) {
      throw StateError('Plot $plotId is not unlocked');
    }

    // Validate plot is empty
    final currentPlotState = plotStates[plotId] ?? const PlotState.empty();
    if (!currentPlotState.isEmpty) {
      throw StateError('Plot $plotId is not empty');
    }

    // Validate the player's level, abyssal level and realm.
    if (unmetLevelRequirement(crop) case final reason?) {
      throw StateError('Cannot plant ${crop.name}: $reason');
    }

    // Get seed item (throws if not found)
    final seed = registries.items.byId(crop.seedId);

    final effectiveSeedCost = cropSeedCost(crop);

    // Validate player has seeds
    if (inventory.countOfItem(seed) < effectiveSeedCost) {
      throw StateError(
        'Not enough ${seed.name}: need $effectiveSeedCost, '
        'have ${inventory.countOfItem(seed)}',
      );
    }

    // Consume seeds from inventory
    final newInventory = inventory.removing(
      ItemStack(seed, count: effectiveSeedCost),
    );

    // Create new plot state with countdown timer
    // Preserve any compost that was applied before planting
    final newPlotState = PlotState(
      cropId: crop.id,
      growthTicksRemaining: cropGrowthTicks(crop),
      compostItems: currentPlotState.compostItems,
    );

    // Update plot states
    final newPlotStates = Map<MelvorId, PlotState>.from(plotStates);
    newPlotStates[plotId] = newPlotState;

    // Award XP if category says to give XP on plant
    final category = registries.farming.categoryById(crop.categoryId);
    var newState = copyWith(
      inventory: newInventory,
      plotStates: newPlotStates,
      statistics: statistics.addingGeneral(
        GeneralStat.seedsPlanted,
        effectiveSeedCost,
      ),
    );

    // Farming.plant: `this.addXP(recipe.baseExperience, recipe)`, so
    // Farming's XP modifiers apply (Skill.modifyXP).
    if (category?.giveXPOnPlant ?? false) {
      newState = newState.addSkillXp(
        Skill.farming,
        modifiedSkillXp(
          Skill.farming,
          crop.xp.toDouble(),
          createMasterableModifierProvider(crop),
        ),
      );
    }

    return (StateUpdateBuilder(
      newState,
    )..raiseFarmingPlantEvent(crop, random)).build();
  }

  /// Applies compost to an empty plot before planting.
  /// Compost can only be applied to empty plots, not to growing crops.
  /// The item is spent now; the plot may keep it for the next crop when the
  /// crop is harvested (see [_plotAfterHarvest]).
  GlobalState applyCompost(MelvorId plotId, Item compost) {
    // Validate compost item has compost value
    final compostValue = compost.compostValue;
    if (compostValue == null || compostValue == 0) {
      throw StateError('${compost.name} is not compost');
    }

    // Get or create empty plot state
    final plotState = plotStates[plotId] ?? const PlotState.empty();

    // Validate plot is empty (compost must be applied before planting)
    if (!plotState.isEmpty) {
      throw StateError('Compost can only be applied to empty plots');
    }

    // Validate player has compost
    if (inventory.countOfItem(compost) < 1) {
      throw StateError('Not enough ${compost.name}');
    }

    // Validate compost limit (max 50, which gives 100% success chance)
    final newCompostValue = plotState.compostApplied + compostValue;
    if (newCompostValue > PlotState.maxCompost) {
      throw StateError(
        'Cannot apply more compost: already at ${plotState.compostApplied}, '
        'max is ${PlotState.maxCompost}',
      );
    }

    // The compost item is always spent here. Preservation rolls at harvest.
    final newInventory = inventory.removing(ItemStack(compost, count: 1));

    // Add compost item to the plot's compost list
    final newPlotState = plotState.copyWith(
      compostItems: [...plotState.compostItems, compost],
    );

    final newPlotStates = Map<MelvorId, PlotState>.from(plotStates);
    newPlotStates[plotId] = newPlotState;

    // Farming.recordCompostStat: only Compost and Weird Gloop count.
    final stat = switch (compost.id) {
      _compostId => GeneralStat.compostUsed,
      _weirdGloopId => GeneralStat.gloopUsed,
      _ => null,
    };
    return copyWith(
      inventory: newInventory,
      plotStates: newPlotStates,
      statistics: stat == null ? statistics : statistics.addingGeneral(stat, 1),
    );
  }

  /// Whether composting the empty plot [plotId] with [compost] throws away
  /// what a harvest left in it, because [compost] has a better harvest bonus
  /// (Melvor `Farming.compostPlot`).
  bool _replacesCompost(MelvorId plotId, Item compost) {
    final plot = plotStates[plotId] ?? const PlotState.empty();
    return plot.harvestBonusApplied < (compost.harvestBonus ?? 0);
  }

  /// How many [compost] the empty plot [plotId] still takes, given what a
  /// harvest left in it: none when that is full or has a better harvest
  /// bonus (Melvor `Farming.compostPlot`).
  int compostNeeded(MelvorId plotId, Item compost) {
    final value = compost.compostValue;
    if (value == null || value == 0) return 0;
    if (_replacesCompost(plotId, compost)) return PlotState.maxCompost ~/ value;
    final plot = plotStates[plotId] ?? const PlotState.empty();
    if (plot.harvestBonusApplied > (compost.harvestBonus ?? 0)) return 0;
    return max(0, PlotState.maxCompost - plot.compostApplied) ~/ value;
  }

  /// The empty plot [plotId] once filled with [compost], or as it is now
  /// when that is null: what planting in it gets.
  PlotState plotWithCompost(MelvorId plotId, Item? compost) {
    final plot = plotStates[plotId] ?? const PlotState.empty();
    if (compost == null) return plot;
    return PlotState(
      compostItems: [
        if (!_replacesCompost(plotId, compost)) ...plot.compostItems,
        for (var i = 0; i < compostNeeded(plotId, compost); i++) compost,
      ],
    );
  }

  /// Fills the empty plot [plotId] with as much [compost] as it needs
  /// ([compostNeeded]) and the bank holds.
  GlobalState compostPlot(MelvorId plotId, Item compost) {
    final count = min(
      compostNeeded(plotId, compost),
      inventory.countOfItem(compost),
    );
    if (count == 0) return this;
    var state = _replacesCompost(plotId, compost) ? clearPlot(plotId) : this;
    for (var i = 0; i < count; i++) {
      state = state.applyCompost(plotId, compost);
    }
    return state;
  }

  /// The seeds planting [crop] costs: its seed cost scaled by
  /// `farmingSeedCost` and rounded down, then `flatFarmingSeedCost` added,
  /// never below 1 (Melvor: `Farming.getRecipeSeedCost`).
  int cropSeedCost(FarmingCrop crop) {
    final modifiers = createMasterableModifierProvider(crop);
    final scaled = (crop.seedCost * (1 + modifiers.farmingSeedCost / 100))
        .floor();
    return max(
      1,
      scaled + modifiers.flatFarmingSeedCost(categoryId: crop.categoryId),
    );
  }

  /// The statistics a harvest of [quantity] [product] from a [categoryId]
  /// plot records (Farming.harvestPlot).
  static StatisticsTally _harvestTally(
    MelvorId categoryId,
    Item product,
    int quantity,
  ) {
    final tally = StatisticsTally();
    switch (categoryId) {
      case _allotmentCategoryId:
        tally
          ..addGeneral(GeneralStat.allotmentsHarvested, 1)
          ..addGeneral(GeneralStat.farmingFoodGained, quantity);
      case _treeCategoryId:
        tally
          ..addGeneral(GeneralStat.treesHarvested, 1)
          ..addGeneral(
            product.itemType == 'Food'
                ? GeneralStat.farmingFoodGained
                : GeneralStat.logsGained,
            quantity,
          );
      case _herbCategoryId:
        tally
          ..addGeneral(GeneralStat.herbsHarvested, 1)
          ..addGeneral(GeneralStat.herbsGained, quantity);
    }
    return tally;
  }

  static const _allotmentCategoryId = MelvorId('melvorD:Allotment');
  static const _treeCategoryId = MelvorId('melvorD:Tree');
  static const _herbCategoryId = MelvorId('melvorD:Herb');
  static const _compostId = MelvorId('melvorD:Compost');
  static const _weirdGloopId = MelvorId('melvorD:Weird_Gloop');

  /// The percent chance [plot]'s [crop] grows rather than dies when it
  /// finishes: 50% plus the compost, 100% under farmingCropsCannotDie
  /// (Melvor: `Farming.getPlotGrowthChance`).
  num plotGrowthChance(PlotState plot, FarmingCrop crop) {
    final modifiers = createMasterableModifierProvider(crop);
    if (modifiers.farmingCropsCannotDie(actionId: crop.id.localId) > 0) {
      return 100;
    }
    return 50 + plot.compostApplied;
  }

  /// Harvests a ready crop from a plot, returning both new state and changes.
  (GlobalState, Changes) harvestCrop(MelvorId plotId, Random random) {
    // Validate plot has a ready crop
    final plotState = plotStates[plotId];
    if (plotState == null || !plotState.isReadyToHarvest) {
      throw StateError('Plot $plotId does not have a crop ready to harvest');
    }

    final cropId = plotState.cropId;
    if (cropId == null) {
      throw StateError('Plot $plotId has no crop planted');
    }

    // Get crop and category
    final crop = registries.farming.cropById(cropId);
    if (crop == null) {
      throw StateError('Crop $cropId not found');
    }

    final category = registries.farming.categoryById(crop.categoryId);
    if (category == null) {
      throw StateError('Category ${crop.categoryId} not found');
    }

    // Modifiers for this crop, including its mastery and pool bonuses.
    final modifiers = createMasterableModifierProvider(crop);

    // Get product item (throws if not found)
    final product = registries.items.byId(crop.productId);

    // A harvest spends a Farming potion charge whatever its outcome, after
    // the potion has applied to it (farming2.js FarmingHarvestActionEvent).
    (GlobalState, Changes) spendingPotionCharge(
      GlobalState state,
      Changes changes, {
      required bool successful,
    }) {
      final (spent, usedUp) = state.spendPotionCharge(
        ConsumesOnType.farmingHarvestAction,
        crop,
        random,
        successful: successful,
      );
      return (
        spent,
        usedUp == null ? changes : changes.recordingPotionUsed(usedUp),
      );
    }

    // A crop that died as it finished growing is cleared for nothing
    // (Farming.clearDeadPlot).
    if (plotState.isDead) {
      return spendingPotionCharge(
        _plotAfterHarvest(plotId, plotState, modifiers, random),
        const Changes.empty(),
        successful: false,
      );
    }

    final quantity = rollHarvestQuantity(
      crop,
      category,
      random,
      compostBonusPercent: plotState.harvestBonusApplied,
    );

    // Add harvested items to inventory
    var newInventory = inventory.adding(ItemStack(product, count: quantity));

    // Track changes for toast
    var changes = const Changes.empty().adding(
      ItemStack(product, count: quantity),
    );

    // Seeds come back as a round(random * farmingSeedReturn) count, which
    // mastery raises to about 8 at level 99, unless the compost disables
    // seed refunds (Farming.harvestPlot).
    final maxSeeds = modifiers.farmingSeedReturn(actionId: crop.id.localId);
    if (category.returnSeeds && maxSeeds > 1 && !plotState.disablesSeedRefund) {
      final seed = registries.items.byId(crop.seedId);
      final seedsReturned = (random.nextDouble() * maxSeeds).round();
      if (seedsReturned > 0) {
        newInventory = newInventory.adding(
          ItemStack(seed, count: seedsReturned),
        );
        changes = changes.adding(ItemStack(seed, count: seedsReturned));
      }
    }

    // Into the Abyss's trees can give their seed back, unless the compost
    // disables seed refunds (regainAbyssalTreeSeedChance, Farming.harvestPlot).
    if (!plotState.disablesSeedRefund &&
        crop.id.localId.namespace == 'melvorItA' &&
        crop.categoryId == FarmingRegistry.treeCategory &&
        random.nextDouble() * 100 < modifiers.regainAbyssalTreeSeedChance) {
      final seed = ItemStack(registries.items.byId(crop.seedId), count: 1);
      newInventory = newInventory.adding(seed);
      changes = changes.adding(seed);
    }

    // Award XP on harvest
    // - Allotments/Herbs: XP = baseXP * quantity (scaleXPWithQuantity=true)
    // - Trees: XP = baseXP (scaleXPWithQuantity=false)
    // giveXPOnPlant grants the same XP again at plant time. Melvor's
    // harvestPlot awards baseExperience unconditionally, so this is correct.
    var newState = copyWith(
      inventory: newInventory,
      statistics: statistics.adding(
        _harvestTally(category.id, product, quantity),
      ),
    );

    // Farming.harvestPlot grants both through Rewards.addXP and
    // Rewards.addAbyssalXP, so Farming's XP and abyssal XP modifiers apply
    // (Skill.modifyXP, Skill.modifyAbyssalXP).
    final xpAmount = modifiedSkillXp(
      Skill.farming,
      (category.scaleXPWithQuantity ? crop.xp * quantity : crop.xp).toDouble(),
      modifiers,
    );
    final old = skillState(Skill.farming);
    final oldLevel = old.skillLevel;
    newState = newState.addSkillXp(Skill.farming, xpAmount);
    final updated = newState.skillState(Skill.farming);
    final newLevel = updated.skillLevel;

    // The change log counts whole XP, so fractions carry to the next grant.
    final earned = updated.xp.floor() - old.xp.floor();
    if (earned != 0) changes = changes.addingSkillXp(Skill.farming, earned);
    if (newLevel > oldLevel) {
      changes = changes.addingSkillLevel(Skill.farming, oldLevel, newLevel);
    }

    // An abyssal crop's abyssal XP scales with the harvest the same way.
    final abyssalXp = crop.placement.abyssalXp;
    newState = newState.addSkillAbyssalXp(
      Skill.farming,
      modifiedAbyssalXp(
        Skill.farming,
        (category.scaleXPWithQuantity ? abyssalXp * quantity : abyssalXp)
            .toDouble(),
        modifiers,
      ),
    );

    // Melvor keeps a plot's growth time in seconds (Farming.plantPlot:
    // `growthTime = interval / 1000`) but hands it to the mastery XP and pet
    // formulas, which take milliseconds (Farming.harvestPlot). So a harvest
    // counts as an action of a thousandth of its (modified) growth time,
    // once per harvested item over the category's divider for mastery XP
    // (see FarmingCrop.masteryActionTime).
    final harvestActionSeconds = cropGrowthTicks(crop) * msPerTick / 1e6;
    final masteryXpAmount = newState.masteryXpPerAction(
      crop,
      modifiers: modifiers,
      actionTime:
          harvestActionSeconds * quantity / max(1, crop.masteryXPDivider),
    );
    newState = newState
        .addActionMasteryXp(cropId, masteryXpAmount)
        .addSkillMasteryXp(
          Skill.farming,
          masteryPoolXpForMasteryXp(
            masteryXpAmount,
            skillLevel: newState.skillState(Skill.farming).skillLevel,
          ),
        );

    // A harvest rolls for Farming's relics at the crop's level, in its realm
    // (Farming.harvestPlot calls rollForAncientRelics(recipe.level,
    // recipe.realm)).
    final relic = newState.rollAncientRelic(
      Skill.farming,
      crop.placement.realm,
      level: crop.unlockLevel,
      modifiers: modifiers,
      random: random,
    );
    if (relic != null) {
      newState = newState.copyWith(
        foundRelics: {...newState.foundRelics, relic},
      );
      changes = changes.recordingRelicsFound([relic]);
    }

    // A harvest can find a mastery token, like any other skill action.
    final token = rollMasteryToken(
      registries,
      Skill.farming,
      realm: crop.placement.realm,
      unlockedActions: newState.unlockedActionsCount(Skill.farming),
      modifiers: modifiers,
      random: random,
    );
    if (token != null) {
      newState = newState.copyWith(inventory: newState.inventory.adding(token));
      changes = changes.adding(token);
    }

    // Farming rolls pets once per harvest, with the same thousandth of the
    // growth time.
    final pets = newState.rollSkillPets(
      Skill.farming,
      intervalSeconds: harvestActionSeconds,
      random: random,
      realm: crop.placement.realm,
    );
    if (pets.isNotEmpty) {
      newState = newState.copyWith(
        unlockedPets: {...newState.unlockedPets, ...pets},
      );
      for (final petId in pets) {
        changes = changes.recordingPetUnlocked(petId);
      }
    }

    return spendingPotionCharge(
      newState._plotAfterHarvest(plotId, plotState, modifiers, random),
      changes,
      successful: true,
    );
  }

  /// The percent chance a harvest leaves its compost in the plot
  /// (Farming.resetPlot). The preservation chance is capped at 80%; the
  /// bypass chance is not.
  static num _compostPreservationChance(ModifierAccessors modifiers) =>
      modifiers.compostPreservationChance.clamp(0, 80) +
      modifiers.bypassCompostPreservationChance;

  /// The state once the crop in [plotId] is harvested or has died: the plot is
  /// empty again, and may keep its compost ([_compostPreservationChance]).
  GlobalState _plotAfterHarvest(
    MelvorId plotId,
    PlotState plotState,
    ModifierAccessors modifiers,
    Random random,
  ) {
    final chance = _compostPreservationChance(modifiers);
    final keepsCompost =
        plotState.compostItems.isNotEmpty &&
        chance > 0 &&
        random.nextDouble() * 100 < chance;
    if (!keepsCompost) return clearPlot(plotId);
    return copyWith(
      plotStates: {
        ...plotStates,
        plotId: PlotState(compostItems: plotState.compostItems),
      },
    );
  }

  /// Harvest All's fee (Melvor `Farming.getHarvestAllCost`).
  static const harvestAllGpCost = 2000;

  /// Plant All's fee before compost (Melvor `Farming.getPlantAllCost`).
  static const plantAllGpCost = 5000;

  /// Harvests all ready crops in a category.
  /// Returns null if can't afford 2,000 GP or no plots are ready.
  (GlobalState, Changes)? harvestAllCrops(MelvorId categoryId, Random random) {
    if (gp < harvestAllGpCost) return null;

    final readyPlotIds = _readyPlotIds(categoryId);
    if (readyPlotIds.isEmpty) return null;

    var state = addCurrency(Currency.gp, -harvestAllGpCost);
    var changes = const Changes.empty();

    for (final plotId in readyPlotIds) {
      final (newState, plotChanges) = state.harvestCrop(plotId, random);
      state = newState;
      changes = changes.merge(plotChanges);
    }

    return (state, changes);
  }

  /// What Plant All costs: 5,000 GP (Farming.getPlantAllCost), plus
  /// [compost]'s Compost All cost when it composts the plots too
  /// (Farming.compostAllOnClick). Abyssal Compost's is in Abyssal Pieces.
  CurrencyCosts plantAllCost(Item? compost) {
    const base = CurrencyCosts([CurrencyStack(Currency.gp, plantAllGpCost)]);
    final compostCost = compost?.compostAllCost;
    return compostCost == null ? base : base.plus(CurrencyCosts([compostCost]));
  }

  /// Plants a crop in all empty plots of a category.
  /// Returns null if [plantAllCost] is unaffordable or no empty plots exist.
  /// Stops planting if seeds or compost run out.
  GlobalState? plantAllCrops(
    MelvorId categoryId,
    FarmingCrop crop,
    Item? compost,
    Random random,
  ) {
    final cost = plantAllCost(compost);
    if (!canAffordCosts(cost)) return null;

    final plots = registries.farming.plotsForCategory(categoryId);
    final emptyPlotIds = plots
        .where(
          (plot) =>
              unlockedPlots.contains(plot.id) &&
              (plotStates[plot.id]?.isEmpty ?? true),
        )
        .map((plot) => plot.id)
        .toList();

    if (emptyPlotIds.isEmpty) return null;

    var state = _payCosts(cost);

    for (final plotId in emptyPlotIds) {
      // Checked before composting, so no compost goes on a plot left empty.
      if (!state.hasSeedsFor(crop)) break;
      if (compost != null) state = state.compostPlot(plotId, compost);
      state = state.plantCrop(plotId, crop, random);
    }

    return state;
  }

  /// Whether the bank holds enough seeds to plant [crop] once
  /// ([cropSeedCost], after modifiers).
  bool hasSeedsFor(FarmingCrop crop) =>
      inventory.countOfItem(registries.items.byId(crop.seedId)) >=
      cropSeedCost(crop);

  /// The ready plots of a category, which Harvest All harvests.
  List<MelvorId> _readyPlotIds(MelvorId categoryId) => [
    for (final plot in registries.farming.plotsForCategory(categoryId))
      if (unlockedPlots.contains(plot.id) &&
          (plotStates[plot.id]?.isReadyToHarvest ?? false))
        plot.id,
  ];

  /// The compost Harvest & Replant Same puts back: what each ready plot of
  /// the category holds now. A harvest may leave some of it in the plots, but
  /// that is luck, so only a certainty isn't counted.
  Map<Item, int> replantCompost(MelvorId categoryId) {
    final needed = <Item, int>{};
    for (final plotId in _readyPlotIds(categoryId)) {
      final plot = plotStates[plotId]!;
      if (plot.compostItems.isEmpty) continue;
      final crop = registries.farming.cropById(plot.cropId!)!;
      final modifiers = createMasterableModifierProvider(crop);
      if (_compostPreservationChance(modifiers) >= 100) continue;
      for (final item in plot.compostItems) {
        needed[item] = (needed[item] ?? 0) + 1;
      }
    }
    return needed;
  }

  /// What Harvest & Replant Same costs at most: Harvest All's fee, plus
  /// Plant All's with each kind of compost it puts back, so it costs what the
  /// two buttons do.
  CurrencyCosts harvestAndReplantCost(MelvorId categoryId) => _replantCost(
    replantCompost(categoryId).keys,
  ).plus(const CurrencyCosts([CurrencyStack(Currency.gp, harvestAllGpCost)]));

  /// Plant All's fee, plus the Compost All cost of each of [composts].
  CurrencyCosts _replantCost(Iterable<Item> composts) => composts
      .map((compost) => compost.compostAllCost)
      .nonNulls
      .fold(plantAllCost(null), (sum, cost) => sum.plus(CurrencyCosts([cost])));

  /// Harvest All, then plants each harvested plot again with the crop and
  /// compost it held. Compost the harvest preserved isn't spent again. Not in
  /// Melvor: a farming run there is Harvest All, then Plant All per crop.
  ///
  /// Plots whose seeds have run out stay empty, and the planting fees are
  /// charged only for what was done. Returns null when [harvestAllCrops]
  /// would, or when short of [harvestAndReplantCost] or [replantCompost].
  (GlobalState, Changes)? harvestAndReplantCrops(
    MelvorId categoryId,
    Random random,
  ) {
    if (!canAffordCosts(harvestAndReplantCost(categoryId))) return null;
    for (final MapEntry(key: item, value: count) in replantCompost(
      categoryId,
    ).entries) {
      if (inventory.countOfItem(item) < count) return null;
    }
    final before = {
      for (final plotId in _readyPlotIds(categoryId))
        plotId: plotStates[plotId]!,
    };
    final harvested = harvestAllCrops(categoryId, random);
    if (harvested == null) return null;
    var (state, changes) = harvested;
    var planted = false;
    final composts = <Item>{};
    for (final MapEntry(key: plotId, value: plot) in before.entries) {
      final crop = registries.farming.cropById(plot.cropId!)!;
      final now = state.plotStates[plotId] ?? const PlotState.empty();
      if (!now.isEmpty ||
          state.unmetLevelRequirement(crop) != null ||
          !state.hasSeedsFor(crop)) {
        continue;
      }
      if (now.compostItems.isEmpty) {
        for (final item in plot.compostItems) {
          state = state.applyCompost(plotId, item);
          composts.add(item);
        }
      }
      state = state.plantCrop(plotId, crop, random);
      planted = true;
    }
    if (planted) state = state._payCosts(state._replantCost(composts));
    return (state, changes);
  }

  /// Clears a farming plot, destroying any growing crop and compost.
  GlobalState clearPlot(MelvorId plotId) {
    final newPlotStates = Map<MelvorId, PlotState>.from(plotStates)
      ..remove(plotId);
    return copyWith(plotStates: newPlotStates);
  }

  // =========================================================================
  // Shop Purchases
  // =========================================================================

  /// Resolves a [ShopPurchase] cost into per-part affordability data for
  /// display. Also provides an overall [ResolvedShopCost.canAfford] check.
  ResolvedShopCost resolveShopCost(ShopPurchase purchase) {
    final currencyCosts = purchase
        .costIn(gameMode)
        .currencyCosts(
          bankSlotsPurchased: shop.bankSlotsPurchased,
          hasMerchantsPermit: hasMerchantsPermit,
          purchased: shop.purchaseCount(purchase.id),
        );
    final canAffordCurrencyMap = <Currency, bool>{
      for (final (curr, amount) in currencyCosts)
        curr: currency(curr) >= amount,
    };
    final itemCosts = purchase.costIn(gameMode).items.map((cost) {
      final item = registries.items.byId(cost.itemId);
      final canAfford = inventory.countOfItem(item) >= cost.quantity;
      return (item, cost.quantity, canAfford);
    }).toList();
    final unmetRequirements = [
      ...purchase.unlockRequirements,
      ...purchase.purchaseRequirementsIn(gameMode),
    ].where((req) => !req.isMet(this)).toList();
    return ResolvedShopCost(
      canAfford:
          canAffordCurrencyMap.values.every((v) => v) &&
          itemCosts.every((c) => c.$3),
      currencyCosts: currencyCosts,
      canAffordCurrencyMap: canAffordCurrencyMap,
      itemCosts: itemCosts,
      unmetRequirements: unmetRequirements,
    );
  }

  /// The shop purchases that grant [itemId] and show in the shop now
  /// (not sold out, prerequisites owned). Ones still locked behind a skill
  /// level are included; buying them is refused until it is met.
  List<ShopPurchase> shopPurchasesGranting(MelvorId itemId) => [
    for (final purchase in registries.shop.purchasesContainingItem(itemId))
      if (registries.shop.isVisible(
        purchase,
        shop.purchaseCounts,
        gameMode: gameMode,
      ))
        purchase,
  ];

  /// Whether the shop sells [itemId] right now, so a screen showing the item
  /// can offer to buy it.
  bool canBuyInShop(MelvorId itemId) => registries.shop
      .purchasesContainingItem(itemId)
      .any(
        (purchase) => registries.shop.isVisible(
          purchase,
          shop.purchaseCounts,
          gameMode: gameMode,
        ),
      );

  /// How many more times [purchase] can be bought in this save's game mode,
  /// or null if there is no limit.
  int? shopPurchasesRemaining(ShopPurchase purchase) =>
      purchase.remainingIn(gameMode, owned: shop.purchaseCount(purchase.id));

  /// Purchases a shop item, validating all requirements and costs.
  /// Throws [StateError] if:
  /// - The purchase ID is unknown
  /// - The buy limit has been reached
  /// - Unlock requirements are not met
  /// - Purchase requirements are not met
  /// - Not enough inventory space for granted items
  /// - Not enough currency or items to pay the cost
  GlobalState purchaseShopItem(MelvorId purchaseId) {
    final shopRegistry = registries.shop;
    final purchase = shopRegistry.byId(purchaseId);

    if (purchase == null) {
      throw StateError('Unknown shop purchase: $purchaseId');
    }

    if (shopPurchasesRemaining(purchase) == 0) {
      throw StateError('Already purchased maximum of ${purchase.name}');
    }

    // Check unlock requirements
    for (final req in purchase.unlockRequirements) {
      if (!req.isMet(this)) {
        throw StateError('Unlock requirement not met for ${purchase.name}');
      }
    }

    // Check purchase requirements
    for (final req in purchase.purchaseRequirementsIn(gameMode)) {
      if (!req.isMet(this)) {
        throw StateError('Purchase requirement not met for ${purchase.name}');
      }
    }

    // Check inventory space for granted items before processing
    final grantedItems = purchase.contains.items;
    if (grantedItems.isNotEmpty) {
      final capacity = inventoryCapacity;
      for (final grantedItem in grantedItems) {
        final item = registries.items.byId(grantedItem.itemId);
        if (!inventory.canAdd(item, capacity: capacity)) {
          throw StateError('Not enough bank space for ${item.name}');
        }
      }
    }

    // Calculate and apply currency costs
    var newState = this;
    final tally = StatisticsTally()..addGeneral(GeneralStat.shopPurchases, 1);
    final currencyCosts = purchase
        .costIn(gameMode)
        .currencyCosts(
          bankSlotsPurchased: shop.bankSlotsPurchased,
          hasMerchantsPermit: hasMerchantsPermit,
          purchased: shop.purchaseCount(purchase.id),
        );
    for (final (currency, amount) in currencyCosts) {
      final balance = newState.currency(currency);
      if (balance < amount) {
        throw StateError(
          'Not enough ${currency.abbreviation}. '
          'Need $amount, have $balance',
        );
      }
      newState = newState.addCurrency(currency, -amount);
      if (currency == Currency.gp) {
        tally.addGeneral(GeneralStat.gpSpentInShop, amount);
      }
    }

    // Check and apply item costs
    final itemCosts = purchase.costIn(gameMode).items;
    var newInventory = newState.inventory;
    for (final itemCost in itemCosts) {
      final item = registries.items.byId(itemCost.itemId);
      final count = newInventory.countOfItem(item);
      if (count < itemCost.quantity) {
        throw StateError(
          'Not enough ${item.name}. Need ${itemCost.quantity}, have $count',
        );
      }
      newInventory = newInventory.removing(
        ItemStack(item, count: itemCost.quantity),
      );
    }

    // Add items granted by the purchase
    for (final grantedItem in purchase.contains.items) {
      final item = registries.items.byId(grantedItem.itemId);
      newInventory = newInventory.adding(
        ItemStack(item, count: grantedItem.quantity),
      );
    }

    // Handle itemCharges purchases
    var newItemCharges = newState.itemCharges;
    final itemCharges = purchase.contains.itemCharges;
    if (itemCharges != null) {
      // Get the item to receive charges
      final chargeItem = registries.items.byId(itemCharges.itemId);

      // If player doesn't have the item, add it to inventory first
      if (newInventory.countOfItem(chargeItem) == 0) {
        newInventory = newInventory.adding(ItemStack(chargeItem, count: 1));
      }

      // Add charges to the item
      newItemCharges = Map<MelvorId, int>.from(newItemCharges);
      newItemCharges[itemCharges.itemId] =
          (newItemCharges[itemCharges.itemId] ?? 0) + itemCharges.quantity;
    }

    // Apply purchase
    final petId = purchase.contains.petId;
    return newState.copyWith(
      inventory: newInventory,
      itemCharges: newItemCharges,
      unlockedPets: petId == null ? null : {...newState.unlockedPets, petId},
      shop: newState.shop.withPurchase(purchaseId),
      statistics: newState.statistics.adding(tally),
    );
  }

  // =========================================================================
  // Farming Plot Unlocking
  // =========================================================================

  /// Why [plot] can't be unlocked yet for want of a level, or null when the
  /// player's Farming level and abyssal level are enough
  /// (Farming.canUnlockPlot).
  String? unmetPlotRequirement(FarmingPlot plot) {
    final farming = skillState(Skill.farming);
    if (farming.skillLevel < plot.level) {
      return 'Need Farming level ${plot.level}';
    }
    if (farming.abyssalLevel < plot.abyssalLevel) {
      return 'Need Farming abyssal level ${plot.abyssalLevel}';
    }
    return null;
  }

  /// The crops of [categoryId] in [realm] the player could plant now: their
  /// levels are met and the seeds are in the bank, lowest requirement first
  /// (farmingMenus.js seed selection).
  List<FarmingCrop> plantableCrops(
    MelvorId categoryId, {
    Realm realm = Realm.melvor,
  }) => [
    for (final crop in registries.farming.cropsForCategory(categoryId))
      if (crop.placement.realm == realm &&
          unmetLevelRequirement(crop) == null &&
          inventory.countOfItem(registries.items.byId(crop.seedId)) >=
              cropSeedCost(crop))
        crop,
  ].inUnlockOrder();

  /// Why [plot] can't be unlocked now, or null if it can: its levels
  /// ([unmetPlotRequirement]), then its currency costs.
  String? cannotUnlockPlotReason(FarmingPlot plot) {
    if (unmetPlotRequirement(plot) case final reason?) return reason;
    for (final cost in plot.currencyCosts.costs) {
      if (currency(cost.currency) < cost.amount) {
        return 'Need ${cost.amount} ${cost.currency.name}';
      }
    }
    return null;
  }

  /// Unlocks the plot [plotId], paying its costs. Null when the id is
  /// unknown or [cannotUnlockPlotReason] says it can't be unlocked.
  GlobalState? unlockPlot(MelvorId plotId) {
    final plot = registries.farming.plotById(plotId);
    if (plot == null || cannotUnlockPlotReason(plot) != null) return null;
    return _payCosts(
      plot.currencyCosts,
    ).copyWith(unlockedPlots: {...unlockedPlots, plotId});
  }

  // =========================================================================
  // Batch Operations
  // =========================================================================

  /// The stacks in bank tab [tab], in inventory order (so the default bank sort
  /// order applies within a tab).
  List<ItemStack> stacksInTab(int tab) => inventory.items
      .where((stack) => bankTabs.tabOf(stack.item.id) == tab)
      .toList();

  /// The unlocked stacks in [tab]; what "sell all unlocked" would sell.
  /// Melvor `sellUnlockedItemsOnClick`.
  /// Only those of [type] (Item.type, e.g. "Logs") when given.
  List<ItemStack> unlockedStacksInTab(int tab, {String? type}) => [
    for (final stack in stacksInTab(tab))
      if (!bankTabs.isLocked(stack.item.id) &&
          (type == null || stack.item.type == type))
        stack,
  ];

  /// Sells every unlocked item in bank tab [tab], or only those of [type].
  GlobalState sellUnlockedInTab(int tab, {String? type}) =>
      sellItems(unlockedStacksInTab(tab, type: type));

  /// Remembers which bank tab is being viewed.
  GlobalState selectBankTab(int tab) =>
      copyWith(bankTabs: bankTabs.select(tab));

  /// Adds a bank tab.
  GlobalState addBankTab() =>
      canAddBankTab ? copyWith(bankTabs: bankTabs.addTab()) : this;

  /// The bank tabs every player has (`new Bank(game, 12, 20)`).
  static const int baseBankTabs = 12;

  /// How many bank tabs the player may have: [baseBankTabs] plus one per
  /// Extra Bank Tab bought (`Bank.addTabs`), at most [BankTabs.maxTabs].
  int get maxBankTabs {
    var count = baseBankTabs;
    for (final purchase in registries.shop.all) {
      if (purchase.contains.bankTab) {
        count += shop.purchaseCount(purchase.id);
      }
    }
    return min(count, BankTabs.maxTabs);
  }

  /// Whether another bank tab can be added ([maxBankTabs]).
  bool get canAddBankTab => bankTabs.tabCount < maxBankTabs;

  /// Removes bank tab [index], moving its items to the first tab.
  GlobalState removeBankTab(int index) =>
      copyWith(bankTabs: bankTabs.removeTab(index));

  /// Reorders bank tabs.
  GlobalState moveBankTab(int from, int to) =>
      copyWith(bankTabs: bankTabs.moveTab(from, to));

  /// Names bank tab [tab]; a blank [name] clears it.
  GlobalState renameBankTab(int tab, String name) =>
      copyWith(bankTabs: bankTabs.rename(tab, name));

  /// Shows [item] as bank tab [tab]'s icon, or its first item again when
  /// [item] is null.
  GlobalState setBankTabIcon(int tab, Item? item) =>
      copyWith(bankTabs: bankTabs.setIcon(tab, item?.id));

  /// The item bank tab [tab] shows as its icon: the one the player picked,
  /// else the tab's first item, else none (Melvor `Bank.getTabMedia`).
  Item? bankTabIcon(int tab) {
    final picked = bankTabs.iconOf(tab);
    if (picked != null) return registries.items.byId(picked);
    for (final stack in inventory.items) {
      if (bankTabs.tabOf(stack.item.id) == tab) return stack.item;
    }
    return null;
  }

  /// Moves the banked [items] to bank tab [tab]. The tab is remembered, so
  /// restocked items land back there (Melvor `defaultItemTabs`).
  GlobalState moveItemsToBankTab(Iterable<Item> items, int tab) {
    final banked = items.where((i) => inventory.countOfItem(i) > 0);
    return copyWith(bankTabs: bankTabs.moveItems(banked.map((i) => i.id), tab));
  }

  /// Locks or unlocks [items] (Melvor `toggleItemLock`).
  GlobalState setItemsLocked(Iterable<Item> items, {required bool locked}) =>
      copyWith(
        bankTabs: bankTabs.setLocked(items.map((i) => i.id), locked: locked),
      );

  /// Locks or unlocks every item in [tab] (Melvor `setLockOfSelectedTab`).
  GlobalState setTabLocked(int tab, {required bool locked}) =>
      setItemsLocked(stacksInTab(tab).map((s) => s.item), locked: locked);

  /// Locks or unlocks everything in the bank (Melvor `setLockOfAllItems`).
  /// No screen offers it yet.
  @visibleForTesting
  GlobalState setAllItemsLocked({required bool locked}) =>
      setItemsLocked(inventory.items.map((s) => s.item), locked: locked);

  /// Sells multiple item stacks at once.
  GlobalState sellItems(List<ItemStack> stacks) {
    var newState = this;
    for (final stack in stacks) {
      newState = newState.sellItem(stack);
    }
    return newState;
  }

  /// The Herblore mastery level [upgrade] needs and the player lacks, or
  /// null when nothing blocks it: an upgrade to a potion needs its recipe's
  /// mastery at the potion tier's level
  /// (`Bank.checkUpgradePotionRequirement`).
  int? unmetUpgradeMasteryLevel(ItemUpgrade upgrade) {
    final outputItem = registries.items.byId(upgrade.upgradedItemId);
    final tier = outputItem.potionTier;
    if (tier == null) return null;
    final recipeId = registries.herblore.recipeIdForPotionItem(outputItem.id);
    if (recipeId == null) return null; // Not a herblore potion, allow.
    final action = registries.herblore.byId(recipeId);
    if (action == null) return null;
    final needed = HerbloreAction.masteryLevelForTier(tier);
    return actionState(action.id).masteryLevel >= needed ? null : needed;
  }

  /// Upgrades items using an upgrade recipe.
  /// Returns null if requirements not met (insufficient items/currency, or
  /// the potion tier's mastery level, [unmetUpgradeMasteryLevel]).
  GlobalState? upgradeItem(ItemUpgrade upgrade, int count) {
    if (unmetUpgradeMasteryLevel(upgrade) != null) return null;
    // Check we have all required items
    for (final cost in upgrade.itemCosts) {
      final required = cost.quantity * count;
      if (inventory.countById(cost.itemId) < required) return null;
    }

    // Check we have currency
    final gpCost = upgrade.currencyCosts.gpCost * count;
    if (gp < gpCost) return null;
    if (!upgradeFitsInBank(upgrade, count)) return null;

    // Remove input items
    var newInventory = inventory;
    for (final cost in upgrade.itemCosts) {
      final item = registries.items.byId(cost.itemId);
      newInventory = newInventory.removing(
        ItemStack(item, count: cost.quantity * count),
      );
    }

    // Remove currency
    var newState = copyWith(inventory: newInventory);
    if (gpCost > 0) {
      newState = newState.addCurrency(Currency.gp, -gpCost);
    }

    // Add output item
    final outputItem = registries.items.byId(upgrade.upgradedItemId);
    return newState.copyWith(
      inventory: newState.inventory.adding(ItemStack(outputItem, count: count)),
    );
  }

  /// Whether the bank has room for the item [count] of [upgrade] give,
  /// counting any slot their costs empty. (Melvor adds the item first, so a
  /// full bank always blocks it.)
  bool upgradeFitsInBank(ItemUpgrade upgrade, int count) {
    final output = registries.items.byId(upgrade.upgradedItemId);
    return inventory.canAdd(output, capacity: inventoryCapacity) ||
        upgrade.itemCosts.any(
          (cost) => inventory.countById(cost.itemId) == cost.quantity * count,
        );
  }

  /// Calculates max upgrades affordable for a given upgrade: none while
  /// [unmetUpgradeMasteryLevel] blocks it.
  int maxAffordableUpgrades(ItemUpgrade upgrade) {
    if (unmetUpgradeMasteryLevel(upgrade) != null) return 0;
    var maxCount = 999999;

    // Check item costs
    for (final cost in upgrade.itemCosts) {
      final available = inventory.countById(cost.itemId);
      maxCount = min(maxCount, available ~/ cost.quantity);
    }

    // Check currency costs
    final gpCost = upgrade.currencyCosts.gpCost;
    if (gpCost > 0) {
      maxCount = min(maxCount, gp ~/ gpCost);
    }

    return maxCount;
  }

  /// Returns potion upgrades sorted by input tier ascending (bottom-up),
  /// filtered to only include upgrades the player's mastery level allows.
  List<ItemUpgrade> get _potionUpgrades {
    return registries.itemUpgrades.all.where((upgrade) {
      if (upgrade.itemCosts.isEmpty) return false;
      final inputItem = registries.items.byId(upgrade.itemCosts.first.itemId);
      return inputItem.isPotion && unmetUpgradeMasteryLevel(upgrade) == null;
    }).toList()..sort((a, b) {
      final tierA =
          registries.items.byId(a.itemCosts.first.itemId).potionTier ?? 0;
      final tierB =
          registries.items.byId(b.itemCosts.first.itemId).potionTier ?? 0;
      return tierA.compareTo(tierB);
    });
  }

  /// Whether the output item can be added when inventory is full.
  ///
  /// Returns true if:
  /// - Output item already exists in inventory (stacks), or
  /// - Input is fully consumed at [count], freeing its slot.
  bool _canPlaceUpgradeOutput(ItemUpgrade upgrade, int count) {
    final outputItem = registries.items.byId(upgrade.upgradedItemId);
    if (inventory.canAdd(outputItem, capacity: inventoryCapacity)) {
      return true;
    }
    // Inventory is full and output is a new item.
    // Only allow if input is fully consumed (frees its slot).
    final inputCost = upgrade.itemCosts.first;
    final available = inventory.countById(inputCost.itemId);
    return inputCost.quantity * count >= available;
  }

  /// Whether any potion upgrade can be performed.
  bool get canUpgradeAllPotions {
    for (final upgrade in _potionUpgrades) {
      final count = maxAffordableUpgrades(upgrade);
      if (count <= 0) continue;
      if (!_canPlaceUpgradeOutput(upgrade, count)) {
        // Check if fully consuming input would work.
        final inputCost = upgrade.itemCosts.first;
        final available = inventory.countById(inputCost.itemId);
        final fullConsumeCount = available ~/ inputCost.quantity;
        if (fullConsumeCount <= 0) continue;
        if (!_canPlaceUpgradeOutput(upgrade, fullConsumeCount)) continue;
      }
      return true;
    }
    return false;
  }

  /// Upgrades all potions maximally, cascading from lowest to highest tier.
  (GlobalState, PotionUpgradeResult) upgradeAllPotions() {
    var state = this;
    var totalUpgrades = 0;
    var madeProgress = true;

    while (madeProgress) {
      madeProgress = false;
      for (final upgrade in state._potionUpgrades) {
        var count = state.maxAffordableUpgrades(upgrade);
        if (count <= 0) continue;

        // Slot constraint: if output is new and inventory is full,
        // only allow if input is fully consumed (frees its slot).
        if (!state._canPlaceUpgradeOutput(upgrade, count)) {
          final inputCost = upgrade.itemCosts.first;
          final available = state.inventory.countById(inputCost.itemId);
          final fullConsumeCount = available ~/ inputCost.quantity;
          if (fullConsumeCount <= 0) continue;
          if (!state._canPlaceUpgradeOutput(upgrade, fullConsumeCount)) {
            continue;
          }
          count = fullConsumeCount;
        }

        final newState = state.upgradeItem(upgrade, count);
        if (newState != null) {
          state = newState;
          totalUpgrades += count;
          madeProgress = true;
        }
      }
    }

    return (state, PotionUpgradeResult(totalUpgradesMade: totalUpgrades));
  }

  /// Sorts the bank in [order] (Melvor: `Bank.sortButtonOnClick`). Each tab
  /// shows its items in inventory order, so every tab ends up sorted.
  GlobalState sortInventory([BankSortOrder order = BankSortOrder.standard]) {
    if (order == BankSortOrder.standard) {
      return copyWith(inventory: inventory.sorted(registries.compareBankItems));
    }
    if (order == BankSortOrder.custom) return _sortInventoryCustom();
    // One sale price per item, worked out before sorting rather than once
    // per comparison.
    final values = <Item, int>{
      for (final stack in inventory.items)
        stack.item: salePrice(
          order.byStack ? stack : ItemStack(stack.item, count: 1),
        ),
    };
    int compare(Item a, Item b) {
      // GP first, then the other currencies in a fixed order.
      final byCurrency = a.sellsForCurrency.index.compareTo(
        b.sellsForCurrency.index,
      );
      if (byCurrency != 0) return byCurrency;
      final byValue = order.ascending
          ? values[a]!.compareTo(values[b]!)
          : values[b]!.compareTo(values[a]!);
      return byValue != 0 ? byValue : registries.compareBankItems(a, b);
    }

    return copyWith(inventory: inventory.sorted(compare));
  }

  /// Puts the bank back in [BankTabs.customOrder]; items never arranged go
  /// after, in the default order. With no custom order yet, the current
  /// order becomes it (Melvor `changeDefaultSort`).
  GlobalState _sortInventoryCustom() {
    final custom = bankTabs.customOrder;
    if (custom.isEmpty) return _storeCustomBankOrder(inventory);
    final position = {for (final (i, id) in custom.indexed) id: i};
    int compare(Item a, Item b) {
      final pa = position[a.id];
      final pb = position[b.id];
      if (pa != null && pb != null) return pa.compareTo(pb);
      if (pa != null) return -1;
      if (pb != null) return 1;
      return registries.compareBankItems(a, b);
    }

    return copyWith(inventory: inventory.sorted(compare));
  }

  /// [next] as the bank, with its order remembered as the custom order.
  GlobalState _storeCustomBankOrder(Inventory next) => copyWith(
    inventory: next,
    bankTabs: bankTabs.storeCustomOrder([
      for (final stack in next.items) stack.item.id,
    ]),
  );

  /// Moves [item] into [onto]'s place in the bank, as dragging one onto the
  /// other does (Melvor `Bank.moveItemInTab`), and remembers the result as
  /// the custom order. Unchanged unless both are held.
  GlobalState moveBankItem(Item item, {required Item onto}) {
    final target = inventory.positionOf(onto);
    if (target == null || inventory.positionOf(item) == null) return this;
    if (item == onto) return this;
    return _storeCustomBankOrder(
      inventory.moving(item, target),
    )._checkForClueChasers();
  }

  /// The items that, first in the first bank tab in this order, reveal the
  /// Clue Chasers Insignia (Melvor `Bank.checkForClueChasers`).
  static const _clueChasersClue = [
    MelvorId('melvorD:Maple_Logs'),
    MelvorId('melvorD:Redwood_Logs'),
    MelvorId('melvorD:Raw_Swordfish'),
    MelvorId('melvorD:Raw_Crab'),
    MelvorId('melvorD:Herring'),
    MelvorId('melvorD:Burnt_Cave_Fish'),
  ];
  static const _clueChasersInsigniaId = MelvorId(
    'melvorD:Clue_Chasers_Insignia',
  );

  /// Gives the Clue Chasers Insignia when the first bank tab starts with
  /// [_clueChasersClue] in order and the bank holds no insignia (Melvor
  /// `Bank.checkForClueChasers`, run after each move within the first tab).
  /// A full bank gives nothing, as Melvor's `addItem` does.
  GlobalState _checkForClueChasers() {
    final insignia = registries.items.byId(_clueChasersInsigniaId);
    if (inventory.countOfItem(insignia) > 0) return this;
    final firstTab = stacksInTab(0);
    if (firstTab.length < _clueChasersClue.length) return this;
    for (final (i, id) in _clueChasersClue.indexed) {
      if (firstTab[i].item.id != id) return this;
    }
    if (!inventory.canAdd(insignia, capacity: inventoryCapacity)) return this;
    return copyWith(inventory: inventory.adding(ItemStack(insignia, count: 1)));
  }

  // =========================================================================
  // Cooking
  // =========================================================================

  /// Selects [recipe] for [area].
  ///
  /// As in Melvor (`Cooking.onRecipeSelectionClick`), a new recipe in the area
  /// being cooked actively stops cooking. An area cooking passively starts
  /// over with the new recipe.
  GlobalState assignCookingRecipe(CookingArea area, CookingAction recipe) {
    final activity = activeActivity;
    var next = this;
    if (activity is CookingActivity) {
      if (area == activity.activeArea) {
        if (activity.activeRecipeId != recipe.id) {
          if (isStunned) return this;
          next = clearAction();
        }
      } else if (activity.progressForArea(area) case final progress?
          when progress.recipeId != recipe.id) {
        final ticks = passiveCookingTicks(recipe);
        next = copyWith(
          activeActivity: activity.withAreaProgress(
            area,
            CookingAreaProgress(
              recipeId: recipe.id,
              ticksRemaining: ticks,
              totalTicks: ticks,
            ),
          ),
        );
      }
    }
    return next.copyWith(
      cooking: next.cooking.withAreaState(
        area,
        CookingAreaState(recipeId: recipe.id),
      ),
    );
  }

  /// Starts cooking in a specific area.
  /// Returns null if:
  /// - The player is stunned
  /// - No recipe is assigned to the area
  GlobalState? startCookingInArea(CookingArea area, {required Random random}) {
    // If stunned, do nothing
    if (isStunned) {
      return null;
    }

    // Get the recipe assigned to this area
    final areaState = cooking.areaState(area);
    if (areaState.recipeId == null) {
      return null; // No recipe assigned
    }

    // Find the cooking action
    final recipe = registries
        .actionsForSkill(Skill.cooking)
        .whereType<CookingAction>()
        .firstWhere(
          (a) => a.id == areaState.recipeId,
          orElse: () => throw StateError('Recipe not found'),
        );

    // Start the cooking action
    return startAction(recipe, random: random);
  }

  /// Stops the agility course if it is currently running.
  /// Returns this state unchanged if the course is not running.
  GlobalState _stopAgilityIfActive() {
    if (activeActivity is! AgilityActivity) {
      return this;
    }
    // Progress is tracked in AgilityActivity, which is cleared here.
    // No need to update AgilityState.
    return copyWith(clearActiveActivity: true);
  }

  /// What building [obstacle] costs now.
  ///
  /// Every currency is scaled by agilityObstacleCost and
  /// agilityObstacleCurrencyCost. Items are scaled by agilityObstacleCost
  /// and agilityObstacleItemCost and get 4% off for each earlier build of
  /// this obstacle, up to 10. Each reduction stops at 95%, or 100% with
  /// agilityItemCostReductionCanReach100 (Melvor: agility.js
  /// `addSingleObstacleBuildCost`, `getObstacleItemCostModifier`).
  ItemCurrencyCosts agilityObstacleBuildCosts(AgilityObstacle obstacle) {
    final modifiers = createGlobalModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    final cap = modifiers.agilityItemCostReductionCanReach100 > 0 ? 100 : 95;
    final costModifier = modifiers.agilityObstacleCost(
      actionId: obstacle.id.localId,
    );
    // agilityObstacleCurrencyCost is per currency (Abyssal Pieces only, in
    // the data).
    int currencyModifier(Currency currency) => max(
      costModifier + modifiers.agilityObstacleCurrencyCost(currency: currency),
      -cap,
    );
    final builds = min(agility.buildCount(obstacle.id), 10);
    final itemModifier = max(
      costModifier + modifiers.agilityObstacleItemCost - 4 * builds,
      -cap,
    );
    int scaled(int quantity, int modifier) =>
        (quantity * (1 + modifier / 100)).floor();
    return ItemCurrencyCosts(
      currencies: CurrencyCosts([
        for (final cost in obstacle.currencyCosts.costs)
          CurrencyStack(
            cost.currency,
            scaled(cost.amount, currencyModifier(cost.currency)),
          ),
      ]),
      items: {
        for (final MapEntry(key: itemId, value: quantity)
            in obstacle.itemCosts.entries)
          if (scaled(quantity, itemModifier) > 0)
            itemId: scaled(quantity, itemModifier),
      },
    );
  }

  /// What [obstacle] needs that the player doesn't have yet: its slot's
  /// Agility level and abyssal level, then its own skill requirements
  /// (Melvor: `buildObstacleOnClick` checks `isSlotUnlocked` and
  /// `skillRequirements`).
  List<ShopRequirement> unmetAgilityRequirements(AgilityObstacle obstacle) => [
    for (final requirement in [
      ..._agilitySlotRequirements(
        obstacle.unlockLevel,
        obstacle.placement.abyssalLevel,
      ),
      ...obstacle.requirements,
    ])
      if (!requirement.isMet(this)) requirement,
  ];

  /// The levels a course slot needs (Melvor: `Agility.isSlotUnlocked`).
  List<ShopRequirement> _agilitySlotRequirements(int level, int abyssalLevel) =>
      [
        SkillLevelRequirement(skill: Skill.agility, level: level),
        if (abyssalLevel > 0)
          AbyssalLevelRequirement(skill: Skill.agility, level: abyssalLevel),
      ];

  /// Whether the player may build in pillar slot [slot] of [realm]'s
  /// course: it exists and its levels are met.
  bool isAgilityPillarSlotUnlocked(int slot, Realm realm) {
    final pillarSlot = registries.agility.pillarSlot(slot, realm);
    return pillarSlot != null &&
        _agilitySlotRequirements(
          pillarSlot.level,
          pillarSlot.abyssalLevel,
        ).every((requirement) => requirement.isMet(this));
  }

  /// What building [pillar] costs now: every cost scaled by
  /// agilityPillarCost and floored (Melvor: agility.js
  /// `addSinglePillarBuildCost`).
  ItemCurrencyCosts agilityPillarBuildCosts(AgilityPillar pillar) {
    final modifier = createGlobalModifierProvider(
      conditionContext: ConditionContext.empty,
    ).agilityPillarCost;
    int scaled(int quantity) => (quantity * (1 + modifier / 100)).floor();
    return ItemCurrencyCosts(
      currencies: CurrencyCosts([
        for (final cost in pillar.currencyCosts.costs)
          CurrencyStack(cost.currency, scaled(cost.amount)),
      ]),
      items: {
        for (final MapEntry(key: itemId, value: quantity)
            in pillar.itemCosts.entries)
          if (scaled(quantity) > 0) itemId: scaled(quantity),
      },
    );
  }

  /// Whether the pillar in [slot] of [realm]'s course gives its modifiers.
  bool isAgilityPillarActive(int slot, Realm realm) => agility
      .course(realm)
      .isPillarActive(slot, registries.agility.courseForRealm(realm));

  /// Builds [pillar] in its slot, replacing any pillar there. It needs the
  /// slot's Agility level, not the obstacles; those only make it active
  /// (Melvor: `buildPillarOnClick`).
  GlobalState buildAgilityPillar(AgilityPillar pillar) {
    _requireSkillUnlocked(Skill.agility);
    if (!isRealmUnlocked(pillar.realm) ||
        !isAgilityPillarSlotUnlocked(pillar.slot, pillar.realm)) {
      throw StateError('${pillar.name} needs a pillar slot');
    }
    final costs = agilityPillarBuildCosts(pillar);
    if (!canAfford(costs)) {
      throw StateError('Cannot afford ${pillar.name}');
    }
    final paid = paying(costs);
    return paid.copyWith(
      agility: paid.agility.withPillar(pillar.realm, pillar.slot, pillar.id),
    );
  }

  /// Empties pillar slot [slot] of [realm]'s course without a refund.
  GlobalState destroyAgilityPillar(int slot, {required Realm realm}) =>
      copyWith(agility: agility.withPillarDestroyed(realm, slot));

  /// Uses one "8" from the bank: it is used up, and a roll of 8 on a
  /// [random] d8 gives eight more (Melvor: bank2.js `useEightOnClick`).
  /// Returns the new state and whether the roll won.
  (GlobalState, bool) useEight(Random random) {
    final eight = registries.items.byId(eightItemId);
    if (inventory.countOfItem(eight) < 1) {
      throw StateError('No ${eight.name} to use');
    }
    // Melvor rolls rollInteger(1, 8) and wins on 8.
    final won = random.nextInt(8) == 7;
    var newInventory = inventory;
    if (won) newInventory = newInventory.adding(ItemStack(eight, count: 8));
    newInventory = newInventory.removing(ItemStack(eight, count: 1));
    return (copyWith(inventory: newInventory), won);
  }

  /// Claims [count] of the token item [token] from the bank, adding its
  /// modifiers once per token (Melvor: bank2.js `claimItemOnClick`).
  GlobalState claimTokens(Item token, int count) {
    if (!token.isToken) throw StateError('${token.name} is not a token');
    final held = inventory.countById(token.id);
    if (count <= 0 || count > held) {
      throw StateError('Cannot claim $count ${token.name}; have $held');
    }
    return copyWith(
      inventory: inventory.removing(ItemStack(token, count: count)),
      claimedTokens: {
        ...claimedTokens,
        token.id: (claimedTokens[token.id] ?? 0) + count,
      },
    );
  }

  /// Builds an obstacle in the specified agility course slot.
  ///
  /// Charges [agilityObstacleBuildCosts], counts the build towards the
  /// obstacle's discount, and stops the course if it is running.
  GlobalState buildAgilityObstacle(int slot, ActionId obstacleId) {
    _requireSkillUnlocked(Skill.agility);
    final obstacle = registries.agility.byId(obstacleId.localId);
    if (obstacle == null) {
      throw StateError('Unknown agility obstacle: $obstacleId');
    }
    if (!isRealmUnlocked(obstacle.placement.realm) ||
        unmetAgilityRequirements(obstacle).isNotEmpty) {
      throw StateError('Requirements not met for ${obstacle.name}');
    }
    final costs = agilityObstacleBuildCosts(obstacle);
    if (!canAfford(costs)) {
      throw StateError('Cannot afford ${obstacle.name}');
    }

    final newState = _stopAgilityIfActive().paying(costs);
    return newState.copyWith(
      agility: newState.agility.withObstacle(
        obstacle.placement.realm,
        slot,
        obstacleId,
      ),
    );
  }

  /// Saves [realm]'s course as blueprint [index], named [name], replacing
  /// what was saved there (Melvor: `Agility.saveBlueprint`).
  GlobalState saveAgilityBlueprint(
    Realm realm,
    int index, {
    required String name,
  }) {
    if (index < 0 || index >= maxAgilityBlueprints) {
      throw RangeError.range(index, 0, maxAgilityBlueprints - 1, 'index');
    }
    return copyWith(
      agility: agility.withBlueprint(
        realm,
        index,
        AgilityBlueprint.of(agility.course(realm), name: name),
      ),
    );
  }

  /// The obstacles and pillars of [blueprint] that [realm]'s course does
  /// not have built.
  ({List<(int, AgilityObstacle)> obstacles, List<AgilityPillar> pillars})
  _agilityBlueprintBuilds(Realm realm, AgilityBlueprint blueprint) {
    final built = agility.course(realm);
    return (
      obstacles: [
        for (final MapEntry(key: slot, value: id)
            in blueprint.obstacles.entries)
          if (built.obstacleInSlot(slot) != id)
            if (registries.agility.byId(id.localId) case final obstacle?)
              (slot, obstacle),
      ],
      pillars: [
        for (final MapEntry(key: slot, value: id) in blueprint.pillars.entries)
          if (built.pillars[slot] != id) ?registries.agility.pillarById(id),
      ],
    );
  }

  /// What building [realm]'s blueprint [blueprint] costs: every obstacle
  /// and pillar in it that is not built yet (Melvor:
  /// `Agility.getBlueprintCostToBuild`).
  ItemCurrencyCosts agilityBlueprintBuildCosts(
    Realm realm,
    AgilityBlueprint blueprint,
  ) {
    final (:obstacles, :pillars) = _agilityBlueprintBuilds(realm, blueprint);
    return [
      for (final (_, obstacle) in obstacles)
        agilityObstacleBuildCosts(obstacle),
      for (final pillar in pillars) agilityPillarBuildCosts(pillar),
    ].fold(ItemCurrencyCosts.empty, (sum, costs) => sum + costs);
  }

  /// Rebuilds [realm]'s course as blueprint [index]: builds its obstacles
  /// and pillars that are not built and destroys obstacles in slots it
  /// leaves empty (Melvor: `Agility.replaceCourseWithBlueprint`). Pillars
  /// it leaves empty stay, as in Melvor. Every build must be affordable and
  /// unlocked, so the course is never left half rebuilt.
  GlobalState loadAgilityBlueprint(Realm realm, int index) {
    final blueprint = agility.blueprint(realm, index);
    if (blueprint == null) throw StateError('No blueprint $index to load');
    if (!canAfford(agilityBlueprintBuildCosts(realm, blueprint))) {
      throw StateError('Cannot afford ${blueprint.name}');
    }
    var state = this;
    for (final slot in agility.course(realm).obstacles.keys) {
      if (!blueprint.obstacles.containsKey(slot)) {
        state = state.destroyAgilityObstacle(slot, realm: realm);
      }
    }
    final (:obstacles, :pillars) = _agilityBlueprintBuilds(realm, blueprint);
    for (final (slot, obstacle) in obstacles) {
      state = state.buildAgilityObstacle(slot, obstacle.id);
    }
    for (final pillar in pillars) {
      state = state.buildAgilityPillar(pillar);
    }
    return state;
  }

  /// Destroys the obstacle in [slot] of [realm]'s course.
  ///
  /// Does not refund any resources. Keeps purchase count for discount tracking.
  /// Stops the agility course if it is currently running.
  GlobalState destroyAgilityObstacle(int slot, {required Realm realm}) {
    final newState = _stopAgilityIfActive();
    final newAgility = newState.agility.withObstacleDestroyed(realm, slot);
    return newState.copyWith(agility: newAgility);
  }

  /// Creates a copy of this state with the given fields replaced.
  ///
  /// The `clearX` flags explicitly set nullable fields to null (which
  /// normal optional parameters can't express). Passing both a value and
  /// its corresponding clear flag is a programming error.
  GlobalState copyWith({
    Inventory? inventory,
    ActiveActivity? activeActivity,
    bool clearActiveActivity = false,
    Map<Skill, SkillState>? skillStates,
    Map<ActionId, ActionState>? actionStates,
    MiningPersistentState? miningState,
    Map<MelvorId, PlotState>? plotStates,
    Set<MelvorId>? unlockedPlots,
    Set<MelvorId>? unlockedPets,
    Set<MelvorId>? foundRelics,
    LevelCapState? levelCaps,
    Set<MelvorId>? earnedAchievements,
    Map<MelvorId, int>? dungeonCompletions,
    Map<MelvorId, int>? strongholdCompletions,
    Map<MelvorId, int>? claimedTokens,
    Map<MelvorId, int>? slayerTaskCompletions,
    SlayerTask? slayerTask,
    bool clearSlayerTask = false,
    Map<MelvorId, int>? itemCharges,
    Map<MelvorId, MelvorId>? selectedPotions,
    Map<MelvorId, int>? potionChargesLeft,
    Set<MelvorId>? potionAutoReuseOff,
    Map<Currency, int>? currencies,
    TimeAway? timeAway,
    bool clearTimeAway = false,
    ShopState? shop,
    HealthState? health,
    Equipment? equipment,
    StunnedState? stunned,
    Map<CombatType, AttackStyle>? selectedAttackStyles,
    SpellSelection? spellSelection,
    AgilityState? agility,
    CookingState? cooking,
    SummoningState? summoning,
    TownshipState? township,
    BonfireState? bonfire,
    FiremakingOilState? firemakingOil,
    HarvestingState? harvesting,
    LootState? loot,
    AstrologyState? astrology,
    ArchaeologyState? archaeology,
    CartographyState? cartography,
    SkillTreeState? skillTrees,
    Map<Skill, MelvorId>? selectedSkillActions,
    ActiveActivity? lastActivity,
    Set<MelvorId>? readItems,
    Set<MelvorId>? readLoreBooks,
    Statistics? statistics,
    GameplaySettings? settings,
    BankTabs? bankTabs,
    GolbinRaidState? golbinRaid,
    PrayerState? prayer,
    EquipmentSets? equipmentSets,
    Gravestone? gravestone,
    Set<Skill>? purchasedSkills,
    Map<Skill, int>? abyssalLevelCapsBought,
    Set<MelvorId>? unlockedCorruptions,
    DateTime? updatedAt,
    CombatEventState? combatEvent,
    bool clearCombatEvent = false,
    ActivityLog? activityLog,
  }) {
    if (clearActiveActivity && activeActivity != null) {
      throw StateError('Cannot both set and clear activeActivity');
    }
    if (clearSlayerTask && slayerTask != null) {
      throw StateError('Cannot both set and clear slayerTask');
    }
    if (clearTimeAway && timeAway != null) {
      throw StateError('Cannot both set and clear timeAway');
    }
    if (clearCombatEvent && combatEvent != null) {
      throw StateError('Cannot both set and clear combatEvent');
    }
    return GlobalState(
      registries: registries,
      inventory: inventory ?? this.inventory,
      activeActivity: clearActiveActivity
          ? null
          : (activeActivity ?? this.activeActivity),
      skillStates: skillStates ?? this.skillStates,
      actionStates: actionStates ?? this.actionStates,
      miningState: miningState ?? this.miningState,
      plotStates: plotStates ?? this.plotStates,
      unlockedPlots: unlockedPlots ?? this.unlockedPlots,
      unlockedPets: unlockedPets ?? this.unlockedPets,
      foundRelics: foundRelics ?? this.foundRelics,
      levelCaps: levelCaps ?? this.levelCaps,
      earnedAchievements: earnedAchievements ?? this.earnedAchievements,
      dungeonCompletions: dungeonCompletions ?? this.dungeonCompletions,
      strongholdCompletions:
          strongholdCompletions ?? this.strongholdCompletions,
      claimedTokens: claimedTokens ?? this.claimedTokens,
      slayerTaskCompletions:
          slayerTaskCompletions ?? this.slayerTaskCompletions,
      slayerTask: clearSlayerTask ? null : (slayerTask ?? this.slayerTask),
      itemCharges: itemCharges ?? this.itemCharges,
      selectedPotions: selectedPotions ?? this.selectedPotions,
      potionChargesLeft: potionChargesLeft ?? this.potionChargesLeft,
      potionAutoReuseOff: potionAutoReuseOff ?? this.potionAutoReuseOff,
      updatedAt: updatedAt ?? this.updatedAt,
      currencies: currencies ?? this.currencies,
      timeAway: clearTimeAway ? null : (timeAway ?? this.timeAway),
      shop: shop ?? this.shop,
      health: health ?? this.health,
      equipment: equipment ?? this.equipment,
      stunned: stunned ?? this.stunned,
      selectedAttackStyles: selectedAttackStyles ?? this.selectedAttackStyles,
      spellSelection: spellSelection ?? this.spellSelection,
      agility: agility ?? this.agility,
      cooking: cooking ?? this.cooking,
      summoning: summoning ?? this.summoning,
      township: township ?? this.township,
      bonfire: bonfire ?? this.bonfire,
      firemakingOil: firemakingOil ?? this.firemakingOil,
      harvesting: harvesting ?? this.harvesting,
      loot: loot ?? this.loot,
      astrology: astrology ?? this.astrology,
      archaeology: archaeology ?? this.archaeology,
      cartography: cartography ?? this.cartography,
      skillTrees: skillTrees ?? this.skillTrees,
      selectedSkillActions: selectedSkillActions ?? this.selectedSkillActions,
      lastActivity: lastActivity ?? this.lastActivity,
      readItems: readItems ?? this.readItems,
      readLoreBooks: readLoreBooks ?? this.readLoreBooks,
      statistics: statistics ?? this.statistics,
      settings: settings ?? this.settings,
      bankTabs: bankTabs ?? this.bankTabs,
      golbinRaid: golbinRaid ?? this.golbinRaid,
      prayer: prayer ?? this.prayer,
      equipmentSets: equipmentSets ?? this.equipmentSets,
      gameMode: gameMode,
      gravestone: gravestone ?? this.gravestone,
      purchasedSkills: purchasedSkills ?? this.purchasedSkills,
      abyssalLevelCapsBought:
          abyssalLevelCapsBought ?? this.abyssalLevelCapsBought,
      unlockedCorruptions: unlockedCorruptions ?? this.unlockedCorruptions,
      combatEvent: clearCombatEvent ? null : (combatEvent ?? this.combatEvent),
      activityLog: activityLog ?? this.activityLog,
    );
  }

  /// Sets the player's attack style for combat XP distribution.
  GlobalState setAttackStyle(AttackStyle style) {
    return copyWith(
      selectedAttackStyles: {...selectedAttackStyles, style.combatType: style},
    );
  }

  /// Sets the last selected action for a skill.
  ///
  /// Used to remember which action the player was viewing in a skill screen.
  GlobalState setSelectedSkillAction(Skill skill, MelvorId actionId) {
    final newSelectedActions = Map<Skill, MelvorId>.from(selectedSkillActions);
    newSelectedActions[skill] = actionId;
    return copyWith(selectedSkillActions: newSelectedActions);
  }

  /// Gets the last selected action ID for a skill, or null if none.
  MelvorId? selectedSkillAction(Skill skill) => selectedSkillActions[skill];

  // =========================================================================
  // Readable Items
  // =========================================================================

  /// Returns true if the given item has been read.
  bool hasReadItem(MelvorId itemId) => readItems.contains(itemId);

  /// Returns true if the Merchant's Permit has been read, granting a 10%
  /// discount on Glove-type shop purchases.
  bool get hasMerchantsPermit =>
      hasReadItem(const MelvorId('melvorF:Merchants_Permit'));

  /// Reads an item, adding it to the set of read items.
  /// Returns the new state with the item marked as read.
  /// Throws if the item is not readable.
  GlobalState readItem(MelvorId itemId) {
    final item = registries.items.byId(itemId);
    if (!item.isReadable) {
      throw StateError('Item $itemId is not readable');
    }
    if (readItems.contains(itemId)) {
      return this; // Already read
    }
    final newReadItems = Set<MelvorId>.from(readItems)..add(itemId);
    return copyWith(readItems: newReadItems);
  }

  /// The lore books unlocked but not yet opened.
  Iterable<LoreBook> get unreadLoreBooks =>
      registries.readables.loreBooks.where(
        (book) => !readLoreBooks.contains(book.id) && book.isUnlockedIn(this),
      );

  /// Opens lore book [id], marking it read. Throws if it is locked.
  GlobalState readLoreBook(MelvorId id) {
    final book = registries.readables.loreBook(id);
    if (book == null) throw StateError('No lore book $id');
    if (!book.isUnlockedIn(this)) {
      throw StateError('Lore book $id is locked');
    }
    if (readLoreBooks.contains(id)) return this;
    return copyWith(readLoreBooks: {...readLoreBooks, id});
  }

  // =========================================================================
  // Prayer
  // =========================================================================

  /// The prayer cost modifiers in effect now.
  PrayerCosts get prayerCosts => PrayerCosts.fromModifiers(
    createCombatModifierProvider(conditionContext: ConditionContext.empty),
  );

  /// Why [prayer] can't be turned on, or null if it can (or is already on,
  /// in which case it can always be turned off). See
  /// [PrayerState.blockerFor].
  PrayerBlocker? prayerBlocker(Prayer prayer) => this.prayer.blockerFor(
    prayer,
    level: skillState(Skill.prayer).skillLevel,
    abyssalLevel: skillState(Skill.prayer).abyssalLevel,
    costs: prayerCosts,
    prayers: registries.prayers,
    damageType: playerDamageType,
    unholyAllowed: unholyPrayersAllowed,
  );

  /// Turns [prayer] off if it's on, otherwise on. Throws if it can't be
  /// turned on; check [prayerBlocker] first.
  GlobalState togglePrayer(Prayer prayer) {
    if (this.prayer.isActive(prayer.id)) {
      return copyWith(
        prayer: this.prayer.deactivate(prayer.id),
      ).keepingHpOf(this);
    }
    final blocker = prayerBlocker(prayer);
    if (blocker != null) {
      throw StateError("Can't activate ${prayer.name}: ${blocker.message}");
    }
    return copyWith(prayer: this.prayer.activate(prayer.id)).keepingHpOf(this);
  }

  /// Turns every prayer off.
  GlobalState deactivatePrayers() =>
      copyWith(prayer: prayer.deactivateAll()).keepingHpOf(this);

  /// Turns back on the prayers that were last on, as far as the rules
  /// allow, replacing any that are on now.
  GlobalState restorePrayers() => copyWith(
    prayer: prayer.restoreLast(
      level: skillState(Skill.prayer).skillLevel,
      abyssalLevel: skillState(Skill.prayer).abyssalLevel,
      costs: prayerCosts,
      prayers: registries.prayers,
      damageType: playerDamageType,
      unholyAllowed: unholyPrayersAllowed,
    ),
  ).keepingHpOf(this);

  /// Prayer points from burying one [bone] (`Bank.getPrayerPointsPerBone`):
  /// its points plus `flatPrayerPointsFromBurying`, raised by
  /// `prayerPointsFromBurying` percent, at least 1.
  int prayerPointsPerBone(Item bone) {
    final points = bone.prayerPoints;
    if (points == null) throw ArgumentError('${bone.name} is not a bone');
    final modifiers = createGlobalModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    final flat = modifiers.flatPrayerPointsFromBurying;
    final percent = modifiers.prayerPointsFromBurying;
    return max(((points + flat) * (1 + percent / 100)).floor(), 1);
  }

  /// Prayer points from auto-burying a dropped [bones] stack with an
  /// `autoBurying` modifier of [autoBurying] percent
  /// (`CombatManager.dropEnemyBones`).
  int autoBuryPoints(ItemStack bones, {required int autoBurying}) =>
      (bones.count * prayerPointsPerBone(bones.item) * (1 + autoBurying / 100))
          .floor();

  /// Buries [count] of [bone] from the bank for prayer points
  /// (`Bank.buryItemOnClick`). Buries as many as are banked if fewer.
  /// Prayer must be unlocked (`Bank.buryItemOnClick` stops at
  /// `lockedSkillAlert`).
  GlobalState buryBones(Item bone, int count) {
    _requireSkillUnlocked(Skill.prayer);
    final perBone = prayerPointsPerBone(bone);
    final buried = min(count, inventory.countOfItem(bone));
    if (buried <= 0) return this;
    return copyWith(
      inventory: inventory.removing(ItemStack(bone, count: buried)),
      prayer: prayer.addPoints(perBone * buried),
      statistics: statistics.adding(
        StatisticsTally()
          ..addGeneral(GeneralStat.prayerPointsEarned, perBone * buried)
          ..addItem(bone.id, ItemStat.timesBuried, buried),
      ),
    );
  }

  /// Soul points from releasing one [soul] (`Bank.getSoulPointsPerSoul`):
  /// its points plus `flatSoulPointsFromReleasing`, at least 1.
  int soulPointsPerSoul(Item soul) {
    final points = soul.soulPoints;
    if (points == null) throw ArgumentError('${soul.name} is not a soul');
    final modifiers = createGlobalModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    return max(points + modifiers.flatSoulPointsFromReleasing, 1);
  }

  /// Releases [count] of [soul] from the bank for soul points
  /// (`Bank.releaseSoulItemOnClick`). Releases as many as are banked if
  /// fewer. Prayer must be unlocked.
  GlobalState releaseSouls(Item soul, int count) {
    _requireSkillUnlocked(Skill.prayer);
    final perSoul = soulPointsPerSoul(soul);
    final released = min(count, inventory.countOfItem(soul));
    if (released <= 0) return this;
    return copyWith(
      inventory: inventory.removing(ItemStack(soul, count: released)),
      prayer: prayer.addSoulPoints(perSoul * released),
    );
  }

  // =========================================================================
  // Fishing Area Visibility
  // =========================================================================

  /// Returns true if a fishing area is visible to the player.
  ///
  /// Areas with [FishingArea.unlockedByItemID] require that item to be read.
  /// Areas with [FishingArea.requiredItemID] require that item equipped.
  bool isFishingAreaVisible(FishingArea area) {
    if (area.unlockedByItemID != null) {
      if (!hasReadItem(area.unlockedByItemID!)) return false;
    }

    if (area.requiredItemID != null) {
      if (!equipment.hasItemEquipped(area.requiredItemID!)) return false;
    }

    return true;
  }

  // =========================================================================
  // Astrology
  // =========================================================================

  /// What upgrading [modifier] of [constellation] from [currentLevel] costs, or
  /// null when it is maxed. `astrologyModifierCost` scales the cost by a
  /// percentage, rounded down to at least 1
  /// (`Astrology.getAstroModUpgradeCost`).
  int? astrologyUpgradeCost(
    AstrologyAction constellation,
    AstrologyModifier modifier,
    int currentLevel,
  ) {
    final base = modifier.costForLevel(currentLevel);
    if (base == null) return null;
    final percent = skillModifiers(constellation).astrologyModifierCost;
    return max(1, (base * (1 + percent / 100)).floor());
  }

  /// Purchases one level of an astrology modifier for a constellation.
  ///
  /// Consumes stardust (for standard) or golden stardust (for unique) from
  /// inventory and increments the modifier level.
  ///
  /// Returns the new state, or throws if insufficient currency.
  GlobalState purchaseAstrologyModifier({
    required MelvorId constellationId,
    required AstrologyModifierType modifierType,
    required int modifierIndex,
  }) {
    _requireSkillUnlocked(Skill.astrology);
    // Get the constellation and modifier
    final constellation = registries.astrology.byId(constellationId);
    if (constellation == null) {
      throw StateError('Constellation not found: $constellationId');
    }

    final modifiers = constellation.modifiersOf(modifierType);

    if (modifierIndex >= modifiers.length) {
      throw StateError('Invalid modifier index: $modifierIndex');
    }

    final modifier = modifiers[modifierIndex];
    if (!isAstrologyModifierUnlocked(constellation, modifier)) {
      throw StateError('Modifier is locked');
    }

    // Get current level and check if maxed
    final currentState = astrology.stateFor(constellationId);
    final currentLevel = currentState.levelFor(modifierType, modifierIndex);

    if (currentLevel >= modifier.maxCount) {
      throw StateError('Modifier already at max level');
    }

    // Get the cost and check inventory
    final cost = astrologyUpgradeCost(constellation, modifier, currentLevel)!;
    final currencyItem = registries.items.byId(modifierType.currencyItemId);
    final currencyCount = inventory.countOfItem(currencyItem);

    if (currencyCount < cost) {
      throw StateError(
        'Insufficient ${currencyItem.name}: have $currencyCount, need $cost',
      );
    }

    // Deduct the currency
    final newInventory = inventory.removing(
      ItemStack(currencyItem, count: cost),
    );

    // Increment the modifier level
    final newConstellationState = currentState.withIncrementedLevel(
      modifierType,
      modifierIndex,
    );
    final newAstrology = astrology.withConstellationState(
      constellationId,
      newConstellationState,
    );

    return copyWith(inventory: newInventory, astrology: newAstrology);
  }

  /// Whether [modifier] of [constellation] can be bought: the
  /// constellation's mastery level and its other requirements, such as
  /// another skill's abyssal level, are met
  /// (`Astrology.isModifierUnlocked`).
  bool isAstrologyModifierUnlocked(
    AstrologyAction constellation,
    AstrologyModifier modifier,
  ) =>
      actionState(constellation.id).masteryLevel >=
          modifier.unlockMasteryLevel &&
      modifier.otherRequirements.every((req) => req.isMet(this));

  /// Returns true if the player can purchase the specified modifier.
  bool canPurchaseAstrologyModifier({
    required MelvorId constellationId,
    required AstrologyModifierType modifierType,
    required int modifierIndex,
  }) {
    final constellation = registries.astrology.byId(constellationId);
    if (constellation == null) return false;

    final modifiers = constellation.modifiersOf(modifierType);

    if (modifierIndex >= modifiers.length) return false;

    final modifier = modifiers[modifierIndex];
    final currentState = astrology.stateFor(constellationId);
    final currentLevel = currentState.levelFor(modifierType, modifierIndex);

    // Check if maxed
    if (currentLevel >= modifier.maxCount) return false;

    if (!isAstrologyModifierUnlocked(constellation, modifier)) return false;

    // Check currency
    final cost = astrologyUpgradeCost(constellation, modifier, currentLevel)!;
    final currencyItem = registries.items.byId(modifierType.currencyItemId);
    final currencyCount = inventory.countOfItem(currencyItem);

    return currencyCount >= cost;
  }

  // =========================================================================
  // Bonfire
  // =========================================================================

  /// Logs a bonfire burns when lit.
  static const int bonfireLogCost = 10;

  /// Whether lighting [action]'s bonfire costs no logs: `freeBonfires` is
  /// set and it is not an abyssal bonfire (Firemaking.lightBonfire).
  bool _bonfireIsFree(FiremakingAction action, ModifierProvider modifiers) =>
      !action.hasAbyssalBonfire &&
      // freeBonfires comes from potions, so pass skillId explicitly.
      modifiers.getModifier('freeBonfires', skillId: Skill.firemaking.id) > 0;

  /// Whether a bonfire of [action]'s logs can be lit: it is free
  /// (`freeBonfires`, not for abyssal logs) or [bonfireLogCost] logs are in
  /// the bank.
  bool canLightBonfire(FiremakingAction action) {
    final modifiers = skillModifiers(action);
    if (_bonfireIsFree(action, modifiers)) return true;
    final logItem = registries.items.byId(action.logId);
    return inventory.countOfItem(logItem) >= bonfireLogCost;
  }

  /// Starts a bonfire from a firemaking action.
  ///
  /// Consumes 10 logs from inventory and starts the bonfire timer.
  /// The bonfire provides an XP bonus to firemaking while active.
  GlobalState startBonfire(FiremakingAction action, Random random) =>
      lightBonfire(action, random).$1;

  /// Lights a bonfire of [action]'s logs, as [startBonfire] does, and also
  /// returns the id of a potion drunk again, if any: lighting it spends
  /// a charge of a `BonfireLit` potion (firemakingTicks.js BonfireLitEvent).
  (GlobalState, MelvorId?) lightBonfire(
    FiremakingAction action,
    Random random,
  ) {
    _requireSkillUnlocked(Skill.firemaking);
    final modifiers = skillModifiers(action);
    final isFree = _bonfireIsFree(action, modifiers);
    final logItem = registries.items.byId(action.logId);

    if (!isFree) {
      final logCount = inventory.countOfItem(logItem);
      if (logCount < bonfireLogCost) {
        throw Exception(
          'Cannot start bonfire: need $bonfireLogCost '
          '${action.logId.name}, have $logCount',
        );
      }
    }

    final newInventory = isFree
        ? inventory
        : inventory.removing(ItemStack(logItem, count: bonfireLogCost));

    // firemakingBonfireInterval: percentage modifier on bonfire duration.
    final intervalMod = modifiers
        .getModifier('firemakingBonfireInterval', skillId: Skill.firemaking.id)
        .toInt();
    final baseTicks = ticksFromDuration(action.bonfireInterval);
    final bonfireTicks = (baseTicks * (1.0 + intervalMod / 100.0))
        .round()
        .clamp(1, baseTicks * 10);
    final newBonfire = BonfireState(
      actionId: action.id,
      ticksRemaining: bonfireTicks,
      totalTicks: bonfireTicks,
      xpBonus: action.bonfireXPBonus,
      abyssalXpBonus: action.bonfireAbyssalXPBonus,
    );

    final lit = StatisticsTally()
      ..addSkill(Skill.firemaking, SkillStat.passiveActions, 1);
    return copyWith(
      inventory: newInventory,
      bonfire: newBonfire,
      statistics: statistics.adding(lit),
    ).spendPotionCharge(ConsumesOnType.bonfireLit, action, random);
  }

  /// Stops the current bonfire, clearing the timer.
  GlobalState stopBonfire() {
    return copyWith(bonfire: const BonfireState.empty());
  }

  // ---------------------------------------------------------------------------
  // Firemaking oil
  // ---------------------------------------------------------------------------

  /// The oil the player chose for their logs, or null.
  Item? get selectedFiremakingOil => switch (firemakingOil.selectedOilId) {
    final id? => registries.items.byId(id),
    null => null,
  };

  /// The oil coating the logs, whose modifiers apply to Firemaking, or null.
  Item? get activeFiremakingOil =>
      firemakingOil.isOiling ? selectedFiremakingOil : null;

  /// Chooses [oil] for the logs, or none; choosing another oil stops the
  /// coating (Firemaking.selectOil).
  GlobalState selectFiremakingOil(Item? oil) {
    assert(oil == null || oil.isFiremakingOil, 'not an oil: $oil');
    return copyWith(firemakingOil: firemakingOil.selecting(oil?.id));
  }

  /// Whether the logs can be oiled: an oil is chosen and the bank holds
  /// [FiremakingOilState.oilCost] of it.
  bool get canOilLogs {
    final oil = selectedFiremakingOil;
    return oil != null &&
        inventory.countOfItem(oil) >= FiremakingOilState.oilCost;
  }

  /// Coats the logs in the chosen oil, spending [FiremakingOilState.oilCost]
  /// of it, for the oil's interval of burning (Firemaking.oilMyLog and
  /// getOilingOfMyLogInterval, which keeps it at least 250ms). Oiling again
  /// while coated restarts the timer, as Melvor's does.
  GlobalState oilLogs() {
    _requireSkillUnlocked(Skill.firemaking);
    final oil = selectedFiremakingOil;
    if (oil == null || !canOilLogs) {
      throw StateError(
        'Cannot oil logs: need ${FiremakingOilState.oilCost} of '
        '${oil?.name ?? 'a chosen oil'}',
      );
    }
    final ticks = max(ticksFromDuration(oil.oilInterval!), _minOilTicks);
    return copyWith(
      inventory: inventory.removing(
        ItemStack(oil, count: FiremakingOilState.oilCost),
      ),
      firemakingOil: firemakingOil.started(ticks),
    );
  }

  static final Tick _minOilTicks = msToTicks(250);

  /// Stops the coating, keeping the chosen oil (Firemaking.stopOilingMyLog).
  /// The oil spent on it is lost.
  GlobalState stopOilingLogs() =>
      copyWith(firemakingOil: firemakingOil.stopped());

  // =========================================================================
  // Potion Selection
  // =========================================================================

  /// Returns the selected potion for a skill, or null if none selected.
  Item? selectedPotionForSkill(MelvorId skillId) {
    final potionId = selectedPotions[skillId];
    if (potionId == null) return null;
    return registries.items.byId(potionId);
  }

  /// How many charges one [potion] lasts given [modifiers]: its base charges
  /// changed by `flatPotionCharges` and `potionCharges`, the latter scoped to
  /// the potion's own Herblore recipe.
  int potionMaxCharges(Item potion, ModifierAccessors modifiers) =>
      modifiedPotionCharges(
        potion.potionCharges ?? 1,
        flat: modifiers.flatPotionCharges,
        percent: modifiers.potionCharges(
          actionId: registries.herblore.recipeIdForPotionItem(potion.id),
        ),
      );

  /// [potionMaxCharges] for display, where no skill action is being
  /// performed: the modifiers are those of the potion's own Herblore recipe.
  int potionDisplayCharges(Item potion) {
    final recipeId = registries.herblore.recipeIdForPotionItem(potion.id);
    final recipe = recipeId == null ? null : registries.herblore.byId(recipeId);
    if (recipe == null) return potion.potionCharges ?? 1;
    return potionMaxCharges(potion, skillModifiers(recipe));
  }

  /// The potion in use for [skillId], or null (Melvor:
  /// `PotionManager.getActivePotionForAction`).
  Item? activePotionForSkill(MelvorId skillId) =>
      selectedPotionForSkill(skillId);

  /// Charges left on the potion in use for [skillId].
  int potionChargesLeftForSkill(MelvorId skillId) =>
      potionChargesLeft[skillId] ?? 0;

  /// Whether [skillId]'s potion is drunk again from the bank when it runs
  /// out (Melvor: `PotionManager.autoReusePotionsForAction`).
  bool potionAutoReuses(MelvorId skillId) =>
      !potionAutoReuseOff.contains(skillId);

  /// Turns [skillId]'s potion auto-reuse on or off (Melvor:
  /// `PotionManager.toggleAutoReusePotion`).
  GlobalState setPotionAutoReuse(MelvorId skillId, {required bool reuse}) =>
      copyWith(
        potionAutoReuseOff: reuse
            ? ({...potionAutoReuseOff}..remove(skillId))
            : {...potionAutoReuseOff, skillId},
      );

  /// Drinks a [potionId] from the bank for [skillId]: one bottle leaves the
  /// bank and the potion starts with all its charges, replacing any potion
  /// in use, whose charges are lost (Melvor: `PotionManager.usePotion`).
  /// Spends an equipped Alchemist's Bag that counts bottles; [random] rolls
  /// whether that is preserved.
  GlobalState selectPotion(
    MelvorId skillId,
    MelvorId potionId, {
    Random? random,
  }) {
    final potion = registries.items.byId(potionId);
    if (inventory.countOfItem(potion) == 0) {
      throw StateError('No ${potion.name} in the bank to drink');
    }
    return copyWith(
          inventory: inventory.removing(ItemStack(potion, count: 1)),
          selectedPotions: {...selectedPotions, skillId: potionId},
          potionChargesLeft: {
            ...potionChargesLeft,
            skillId: potionDisplayCharges(potion),
          },
        )
        .keepingHpOf(this)
        .spendingConsumable(
          ConsumesOnType.potionUsed,
          createGlobalModifierProvider(
            conditionContext: ConditionContext.empty,
          ),
          random ?? Random(),
        );
  }

  /// Stops using [skillId]'s potion; its charges are lost (Melvor:
  /// `PotionManager.removePotion`).
  GlobalState clearSelectedPotion(MelvorId skillId) => copyWith(
    selectedPotions: {...selectedPotions}..remove(skillId),
    potionChargesLeft: {...potionChargesLeft}..remove(skillId),
  ).keepingHpOf(this);

  /// Spends one charge of the potion selected for [action]'s skill when the
  /// potion's `consumesOn` matches [event] for [action] (Melvor:
  /// `PotionManager.consumeChargeForAction`, run by the potion's event
  /// matchers). `potionChargePreservationChance`, capped at 80%, keeps the
  /// charge.
  ///
  /// When the potion's last charge goes, another bottle is drunk from the
  /// bank if auto-reuse is on and one is left; otherwise the potion stops.
  /// Returns the new state and the id of the potion drunk again, if any.
  ///
  /// [modifiers], a provider the caller already has, saves building one.
  (GlobalState, MelvorId?) spendPotionCharge(
    ConsumesOnType event,
    Masterable action,
    Random random, {
    bool successful = true,
    ModifierProvider? modifiers,
  }) {
    final potionId = selectedPotions[action.skill.id];
    final (state, bottles) = spendPotionCharges(
      event,
      action,
      random,
      successful: successful,
      modifiers: modifiers,
    );
    return (state, bottles > 0 ? potionId : null);
  }

  /// [spendPotionCharge] for [completions] matching events at once: the
  /// charges preservation keeps are one binomial draw rather than a roll
  /// each (batched completions, logic/doc/batching.md). One completion rolls
  /// exactly as [spendPotionCharge] does. Returns the new state and how many
  /// bottles were drunk.
  (GlobalState, int) spendPotionCharges(
    ConsumesOnType event,
    Masterable action,
    Random random, {
    bool successful = true,
    ModifierProvider? modifiers,
    int completions = 1,
  }) {
    final skillId = action.skill.id;
    final potionId = selectedPotions[skillId];
    if (potionId == null) return (this, 0);
    final potion = registries.items.byId(potionId);
    final triggered = potion.consumesOn.any(
      (entry) => entry.firesForAction(event, action, wasSuccessful: successful),
    );
    if (!triggered) return (this, 0);
    return _spendPotionCharges(skillId, potion, random, modifiers, completions);
  }

  /// Spends a charge of the Combat potion if its `consumesOn` matches
  /// [event], a combat event such as PlayerAttack or FoodEaten
  /// (Melvor: `PotionManager.consumeChargeForAction`); see
  /// [spendPotionCharge]. [herbSeedDrop] says whether a MonsterDrop event
  /// dropped a herb seed.
  (GlobalState, MelvorId?) spendCombatPotionCharge(
    ConsumesOnType event,
    Random random, {
    bool herbSeedDrop = false,
    ModifierProvider? modifiers,
  }) {
    final skillId = Skill.combat.id;
    final potionId = selectedPotions[skillId];
    if (potionId == null) return (this, null);
    final potion = registries.items.byId(potionId);
    final triggered = potion.consumesOn.any(
      (entry) => entry.matches(event, herbSeedDrop: herbSeedDrop),
    );
    if (!triggered) return (this, null);
    final (state, bottles) = _spendPotionCharges(
      skillId,
      potion,
      random,
      modifiers,
      1,
    );
    return (state, bottles > 0 ? potionId : null);
  }

  /// Spends a charge of [potion], selected for [skillId], for each of
  /// [completions] events that fired: `potionChargePreservationChance`,
  /// capped at 80%, keeps a charge, and the last charge drinks another
  /// bottle as [spendPotionCharge] says. One event rolls once; many draw a
  /// binomial. Returns the new state and how many bottles were drunk.
  (GlobalState, int) _spendPotionCharges(
    MelvorId skillId,
    Item potion,
    Random random,
    ModifierProvider? provider,
    int completions,
  ) {
    final modifiers =
        provider ??
        createGlobalModifierProvider(conditionContext: ConditionContext.empty);
    // Each use of a charge, preserved or not, spends an equipped Alchemist's
    // Bag (PotionManager.consumeChargeForAction raises chargeUsed), and so
    // does each bottle drunk, for the bags that count those
    // (PotionManager.usePotion raises potionUsed).
    (GlobalState, int) spendingBag((GlobalState, int) spent) => (
      spent.$1
          .spendingConsumable(
            ConsumesOnType.potionChargeUsed,
            modifiers,
            random,
            events: completions,
          )
          .spendingConsumable(
            ConsumesOnType.potionUsed,
            modifiers,
            random,
            events: spent.$2,
          ),
      spent.$2,
    );
    final preserveChance = min(80, modifiers.potionChargePreservationChance);
    final int spent;
    if (completions == 1) {
      final preserved =
          preserveChance > 0 && random.nextDouble() * 100 < preserveChance;
      spent = preserved ? 0 : 1;
    } else {
      spent = Sampler(random).binomial(completions, 1 - preserveChance / 100);
    }
    if (spent == 0) return spendingBag((this, 0));

    // A potion that runs out is drunk again from the bank if auto-reuse is
    // on and a bottle is left, else it stops (consumeChargeForAction).
    var left = potionChargesLeftForSkill(skillId) - spent;
    if (left > 0) {
      return spendingBag((
        copyWith(potionChargesLeft: {...potionChargesLeft, skillId: left}),
        0,
      ));
    }
    final inBank = inventory.countOfItem(potion);
    final maxCharges = potionMaxCharges(potion, modifiers);
    final wanted = potionAutoReuses(skillId) ? 1 + -left ~/ maxCharges : 0;
    final bottles = min(wanted, inBank);
    left += bottles * maxCharges;
    if (left <= 0) {
      return spendingBag((
        copyWith(
          inventory: inventory.removing(ItemStack(potion, count: bottles)),
          selectedPotions: {...selectedPotions}..remove(skillId),
          potionChargesLeft: {...potionChargesLeft}..remove(skillId),
        ).keepingHpOf(this),
        bottles,
      ));
    }
    return spendingBag((
      copyWith(
        inventory: inventory.removing(ItemStack(potion, count: bottles)),
        potionChargesLeft: {...potionChargesLeft, skillId: left},
      ),
      bottles,
    ));
  }

  /// Whether the equipped consumable is spent by [trigger].
  bool consumableFires(ConsumesOnType trigger, {CombatType? attackType}) {
    final consumable = equipment.gearInSlot(EquipmentSlot.consumable);
    return consumable != null &&
        consumable.consumesOn.any(
          (c) => c.matches(trigger, attackType: attackType),
        );
  }

  /// This state after [events] of [trigger], each of which spends one of the
  /// equipped consumable if it fires on them (see [spendConsumable]).
  GlobalState spendingConsumable(
    ConsumesOnType trigger,
    ModifierAccessors modifiers,
    Random random, {
    int events = 1,
  }) => events > 0 && consumableFires(trigger)
      ? spendConsumable(modifiers, random, events: events)
      : this;

  /// Spends one of the equipped consumable for each of [events] that is not
  /// saved by `consumablePreservationChance`, capped at 80%
  /// (Player.consumeItemQuantities, getConsumablePreservationChance). Many
  /// events at once draw the uses saved as a binomial.
  GlobalState spendConsumable(
    ModifierAccessors modifiers,
    Random random, {
    int events = 1,
  }) {
    final keep = modifiers.consumablePreservationChance.clamp(0, 80) / 100;
    final int spent;
    if (events == 1) {
      spent = keep > 0 && random.nextDouble() < keep ? 0 : 1;
    } else {
      spent = Sampler(random).binomial(events, 1 - keep);
    }
    if (spent == 0) return this;
    return withChargesSpent(
      equipment.consumeStackSlotCharges(EquipmentSlot.consumable, spent),
    );
  }

  /// Charges left on [skillId]'s potion in use.
  int currentPotionChargesRemaining(MelvorId skillId) =>
      potionChargesLeftForSkill(skillId);

  /// The charges [skillId]'s potion has left in all: those of the potion in
  /// use, plus every bottle in the bank when auto-reuse is on.
  int potionUsesRemaining(MelvorId skillId) {
    final potion = selectedPotionForSkill(skillId);
    if (potion == null) return 0;
    final bottles = potionAutoReuses(skillId)
        ? inventory.countOfItem(potion)
        : 0;
    return potionChargesLeftForSkill(skillId) +
        bottles * potionDisplayCharges(potion);
  }
}

/// What [GlobalState.enemyModifiers] reads besides the modifier table.
@immutable
class _EnemyModifierInputs {
  const _EnemyModifierInputs({
    required this.synergy,
    required this.prayers,
    required this.unholyMultiplier,
    required this.conditionsHeld,
  });

  final SummoningSynergy? synergy;
  final List<Prayer> prayers;
  final num unholyMultiplier;

  /// Whether each conditional modifier with enemy modifiers holds.
  final List<bool> conditionsHeld;

  @override
  bool operator ==(Object other) =>
      other is _EnemyModifierInputs &&
      identical(other.synergy, synergy) &&
      _sameElements(other.prayers, prayers) &&
      other.unholyMultiplier == unholyMultiplier &&
      _sameElements(other.conditionsHeld, conditionsHeld);

  @override
  int get hashCode => Object.hash(
    identityHashCode(synergy),
    prayers.length,
    unholyMultiplier,
    Object.hashAll(conditionsHeld),
  );

  static bool _sameElements<T>(List<T> a, List<T> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// What [GlobalState.maxPlayerHp] reads besides the modifier values.
@immutable
class _MaxHpInputs {
  const _MaxHpInputs(
    this.live, {
    required this.level,
    required this.abyssalLevel,
    required this.enemyDamageType,
    required this.numberMultiplier,
  });

  final LiveModifierInputs live;
  final int numberMultiplier;
  final int level;
  final int abyssalLevel;
  final DamageType? enemyDamageType;

  @override
  bool operator ==(Object other) =>
      other is _MaxHpInputs &&
      other.numberMultiplier == numberMultiplier &&
      other.level == level &&
      other.abyssalLevel == abyssalLevel &&
      other.enemyDamageType == enemyDamageType &&
      other.live == live;

  @override
  int get hashCode =>
      Object.hash(live, numberMultiplier, level, abyssalLevel, enemyDamageType);
}

/// Applies max-HP modifiers to a base value (Character.modifyMaxHP):
/// `flatMaxHitpoints` first, in displayed HP so times [numberMultiplier],
/// then the `maxHitpoints` percentage plus [extraPercent], floored; never
/// below [numberMultiplier] (one displayed HP).
int applyMaxHpModifiers(
  int baseHp,
  ModifierAccessors modifiers, {
  required int numberMultiplier,
  num extraPercent = 0,
}) {
  var hp = baseHp + numberMultiplier * modifiers.flatMaxHitpoints;
  final pct = modifiers.maxHitpoints + extraPercent;
  if (pct != 0) {
    hp = (hp * (1 + pct / 100)).floor();
  }
  return max(hp, numberMultiplier);
}

/// An untrained skill's state for each pair of level caps, shared so looking
/// up an untrained skill doesn't allocate.
/// The empty skill state for each level cap, then abyssal level cap. Keyed
/// by int rather than by a record: every untrained skill read in a fight
/// lands here, and a record is slow to hash on the web.
final Map<int, Map<int, SkillState>> _emptySkillStates = {};

SkillState _emptySkillState(int levelCap, int abyssalLevelCap) =>
    (_emptySkillStates[levelCap] ??= {})[abyssalLevelCap] ??= SkillState.empty(
      levelCap: levelCap,
      abyssalLevelCap: abyssalLevelCap,
    );

/// The mastery token one completed [skill] action in [realm] can drop: the
/// token's item id, the chance (0 to 1) a completion drops it, and how many
/// drop (Melvor: `rollForMasteryTokens`). Null when the action rolls none.
///
/// The chance grows with [unlockedActions] and offItemChance;
/// flatMasteryTokens adds tokens to a drop. Melvor rolls the tokens of the
/// action's realm (`masteryTokens.get(action.realm)`). Every token item in
/// the data belongs to the Melvor realm, so abyssal and eternal actions roll
/// none.
///
/// The tick path ([rollMasteryToken]) and the batch both use this, so they
/// can't drift.
({MelvorId itemId, double chance, int count})? masteryTokenOdds(
  Registries registries,
  Skill skill, {
  required Realm realm,
  required int unlockedActions,
  required ModifierAccessors modifiers,
}) {
  if (realm != Realm.melvor) return null;
  final drop = registries.drops.masteryTokenForSkill(skill);
  if (drop == null) return null;
  return (
    itemId: drop.itemId,
    chance: (drop.dropChance(unlockedActions) * offItemMultiplier(modifiers))
        .clamp(0.0, 1.0),
    count: 1 + max(0, modifiers.flatMasteryTokens),
  );
}

/// Rolls [skill]'s mastery token for one completed action in [realm], or
/// null when none drops (see [masteryTokenOdds]).
ItemStack? rollMasteryToken(
  Registries registries,
  Skill skill, {
  required Realm realm,
  required int unlockedActions,
  required ModifierAccessors modifiers,
  required Random random,
}) {
  final odds = masteryTokenOdds(
    registries,
    skill,
    realm: realm,
    unlockedActions: unlockedActions,
    modifiers: modifiers,
  );
  if (odds == null || odds.chance <= 0) return null;
  if (random.nextDouble() >= odds.chance) return null;
  return ItemStack(registries.items.byId(odds.itemId), count: odds.count);
}

/// Thrown when starting an action its levels or realm lock (see
/// [GlobalState.unmetLevelRequirement]). An [Exception], like running out
/// of inputs, so callers that plan ahead (the solver) can replan from it.
class ActionLockedException implements Exception {
  const ActionLockedException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One completed sale from the bank, kept so the player can undo it.
@immutable
class ItemSale {
  const ItemSale({
    required this.stack,
    required this.currency,
    required this.amount,
    required this.position,
    this.scrappedCharges,
  });

  /// What was sold.
  final ItemStack stack;

  /// The currency it sold for.
  final Currency currency;

  /// How much of [currency] it paid, after modifiers.
  final int amount;

  /// Where the item sat in the bank before the sale.
  final int position;

  /// The charges scrapped by selling the last copy, if any.
  final int? scrappedCharges;

  /// The sale's statistics, times [sign] (-1 to take them back). Only GP
  /// sales count toward the GP statistics.
  StatisticsTally _tally(int sign) {
    final tally = StatisticsTally()
      ..addGeneral(GeneralStat.itemsSold, sign * stack.count)
      ..addItem(stack.item.id, ItemStat.timesSold, sign * stack.count);
    if (currency == Currency.gp) {
      tally
        ..addGeneral(GeneralStat.gpFromSales, sign * amount)
        ..addGeneral(GeneralStat.gpEarned, sign * amount)
        ..addItem(stack.item.id, ItemStat.gpFromSale, sign * amount);
    }
    return tally;
  }
}
