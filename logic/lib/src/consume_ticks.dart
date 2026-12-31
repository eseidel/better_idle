import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/src/alt_magic_cast.dart';
import 'package:logic/src/batching/skill_batch.dart';
import 'package:logic/src/combat_effects/combat_round.dart';
import 'package:logic/src/combat_effects/combatants.dart';
import 'package:logic/src/combat_effects/special_attacks.dart';
import 'package:logic/src/data/combat_effects/combat_effect.dart'
    show ApplicatorTrigger, EffectGroupIds;
import 'package:logic/src/farming_background.dart';
import 'package:logic/src/modifier_rewards.dart';
import 'package:logic/src/thieving_modifiers.dart';
import 'package:meta/meta.dart';

/// What `convertBoneDropsIntoCake` turns every bone drop into.
const _birthdayCakeSliceId = MelvorId('melvorF:Birthday_Cake_Slice');

/// The ring a kill drops in place of the signet half without
/// `allowSignetDrops` (Melvor: `CombatManager.dropSignetHalfB`).
const goldTopazRingId = MelvorId('melvorD:Gold_Topaz_Ring');

/// The Barrier Dust a monster with a barrier drops.
const barrierDustId = MelvorId('melvorAoD:Barrier_Dust');

/// How much Barrier Dust killing [monster] drops before loot doubling
/// (CombatManager.dropBarrierDust): its Hitpoints level times its barrier
/// percent, over 2000, at least 1; none without a barrier.
int barrierDustDrop(CombatAction monster) {
  if (!monster.hasBarrier) return 0;
  return max(
    (monster.levels.hitpoints * monster.barrierPercent / 100 / 20).floor(),
    1,
  );
}

/// The signet ring half a kill can drop with `allowSignetDrops`.
const signetRingHalfBId = MelvorId('melvorD:Signet_Ring_Half_B');

/// Rolls the signet drop of a kill: a combatLevel/5000 percent chance of
/// a Gold Topaz Ring, or Signet Ring (b) with `allowSignetDrops`; null when
/// nothing drops (Melvor: `CombatManager.dropSignetHalfB`).
///
/// Melvor only drops it while the player deals Normal damage.
MelvorId? rollSignetDrop(
  CombatAction monster,
  ModifierAccessors modifiers,
  Random random, {
  required DamageType playerDamageType,
}) {
  if (playerDamageType != DamageType.normal) return null;
  if (random.nextDouble() * 100 >= monster.combatLevel / 5000) return null;
  return modifiers.allowSignetDrops > 0 ? signetRingHalfBId : goldTopazRingId;
}

/// Returns the percentage increase in the global mastery XP multiplier
/// from adding [levelsAdded] total mastery levels to a skill.
double masteryXpGlobalPercentIncrease(
  GlobalState state,
  Skill skill,
  int levelsAdded, {
  Realm realm = Realm.melvor,
}) {
  final currentTotal = state.totalMasteryLevelForSkill(skill, realm: realm);
  if (currentTotal == 0) return 0;
  return levelsAdded / currentTotal * 100;
}

/// Returns the base amount of mastery XP gained per action, before modifiers.
/// For hot-path usage during tick processing, use the builder overload
/// which caches totalMasteryLevel and unlockedActionsCount.
double masteryXpPerAction(GlobalState state, SkillAction action) =>
    state.masteryXpPerAction(action);

/// Cached version of [masteryXpPerAction] using the builder's caches.
double _masteryXpPerActionCached(
  StateUpdateBuilder builder,
  SkillAction action,
  ModifierAccessors modifiers,
) {
  final realm = action.placement.realm;
  return calculateMasteryXpPerAction(
    registries: builder.registries,
    action: action,
    unlockedActions: builder.unlockedActionsCount(action.skill, realm: realm),
    playerTotalMasteryLevel: builder.totalMasteryLevelForSkill(
      action.skill,
      realm: realm,
    ),
    itemMasteryLevel: builder.state.actionState(action.id).masteryLevel,
    multiplier: builder.state.masteryXpMultiplier(action, modifiers),
    actionTime: builder.state.masteryIntervalSeconds(action, modifiers),
  );
}

/// Why [consumeTicksUntil] stopped processing.
enum ConsumeTicksStopReason {
  /// The stop condition was satisfied.
  conditionSatisfied,

  /// The maximum tick limit was reached before the condition was satisfied.
  maxTicksReached,

  /// The foreground action stopped (death, inventory full, inputs depleted).
  actionStopped,

  /// No progress could be made (no action, no background tasks, full health).
  noProgressPossible,

  /// The character died in a permadeath mode; the save will never advance.
  gameOver,
}

/// Result of applying ticks to mining state.
typedef MiningTickResult = ({MiningState state, Tick ticksConsumed});

/// Applies respawn countdown to a depleted mining node.
/// Returns the updated state and how many ticks were consumed by respawning.
/// If the node is not depleted, returns 0 ticks consumed.
MiningTickResult _applyRespawnTicks(
  MiningState miningState,
  Tick ticksAvailable,
) {
  final respawnTicks = miningState.respawnTicksRemaining;
  if (respawnTicks == null || respawnTicks <= 0) {
    // Not depleted, no ticks consumed
    return (state: miningState, ticksConsumed: 0);
  }

  if (ticksAvailable >= respawnTicks) {
    // Node fully respawns - return to full health
    return (state: const MiningState.empty(), ticksConsumed: respawnTicks);
  } else {
    // Partial respawn progress
    final newState = miningState.copyWith(
      respawnTicksRemaining: respawnTicks - ticksAvailable,
    );
    return (state: newState, ticksConsumed: ticksAvailable);
  }
}

/// Applies HP regeneration to a mining node.
/// Returns the updated state and how many ticks were consumed by regeneration.
MiningTickResult _applyRegenTicks(
  MiningState miningState,
  Tick ticksAvailable,
) {
  var hpLost = miningState.totalHpLost;
  if (hpLost == 0) {
    return (state: miningState, ticksConsumed: 0);
  }

  var ticksUntilNextHeal = miningState.hpRegenTicksRemaining;
  var ticksRemaining = ticksAvailable;

  // Apply heals while we have HP to regen and enough ticks
  while (hpLost > 0 && ticksRemaining >= ticksUntilNextHeal) {
    ticksRemaining -= ticksUntilNextHeal;
    hpLost -= 1;
    ticksUntilNextHeal = ticksPer1Hp;
  }

  // Apply partial progress toward next heal if we still have HP to regen
  if (hpLost > 0) {
    ticksUntilNextHeal -= ticksRemaining;
    ticksRemaining = 0;
  } else {
    ticksUntilNextHeal = 0;
  }

  return (
    state: miningState.copyWith(
      totalHpLost: hpLost,
      hpRegenTicksRemaining: ticksUntilNextHeal,
    ),
    ticksConsumed: ticksAvailable - ticksRemaining,
  );
}

// ============================================================================
// Player HP Regeneration
// ============================================================================

/// Result of applying HP regen ticks to player health.
typedef PlayerHpRegenResult = ({
  HealthState state,
  Tick ticksConsumed,

  /// How many times HP was regenerated.
  int heals,
});

/// How much and how often the player regenerates hit points
/// (Player.regen and Character.hpRegenInterval in Melvor).
///
/// Computed once per background tick batch to avoid repeated modifier lookups.
@immutable
class HpRegenParams {
  const HpRegenParams({
    this.flatHeal = 0,
    this.maxHpPercent = 1,
    this.healPercent = 0,
    this.flatRegenerationInterval = 0,
  });

  /// Builds regen parameters from modifiers and the fight in progress.
  ///
  /// [attackType] and [maxHit] are the player's; Melvor applies only the
  /// `flatHPRegenBasedOn*MaxHit` modifier for the attack type in use.
  /// [enemyHasMoreEvasion] compares average evasions (Player.regen).
  factory HpRegenParams.fromModifiers(
    ModifierAccessors modifiers, {
    required CombatType attackType,
    required int maxHit,
    required int numberMultiplier,
    bool enemyHasMoreEvasion = false,
    bool isFightingSlayerTask = false,
  }) {
    final maxHitPercent = switch (attackType) {
      CombatType.melee => modifiers.flatHPRegenBasedOnMeleeMaxHit,
      CombatType.ranged => modifiers.flatHPRegenBasedOnRangedMaxHit,
      CombatType.magic => modifiers.flatHPRegenBasedOnMagicMaxHit,
    };
    return HpRegenParams(
      flatHeal:
          numberMultiplier * modifiers.flatHPRegen +
          maxHitPercent * maxHit / 100,
      maxHpPercent: 1 + max(0, modifiers.hPRegenBasedOnMaxHP),
      healPercent:
          modifiers.hitpointRegeneration +
          (enemyHasMoreEvasion ? modifiers.hpRegenWhenEnemyHasMoreEvasion : 0) +
          (isFightingSlayerTask
              ? modifiers.hitpointRegenerationAgainstSlayerTasks
              : 0),
      flatRegenerationInterval: modifiers.flatRegenerationInterval,
    );
  }

  /// No modifiers applied (default regen behavior).
  static const none = HpRegenParams();

  /// Time between regenerations without modifiers, in milliseconds.
  static const baseIntervalMs = 10000;

  /// The shortest time between regenerations, in milliseconds.
  static const minIntervalMs = 2500;

  /// Hit points added to each regeneration before [healPercent] applies:
  /// `flatHPRegen` (in displayed HP, so times the number multiplier) plus the
  /// `flatHPRegenBasedOn*MaxHit` share of max hit.
  final double flatHeal;

  /// Percent of max HP each regeneration heals before [healPercent]: 1, plus
  /// `hPRegenBasedOnMaxHP` when positive.
  final double maxHpPercent;

  /// Percentage change to each regeneration: `hitpointRegeneration`, plus
  /// `hpRegenWhenEnemyHasMoreEvasion` and
  /// `hitpointRegenerationAgainstSlayerTasks` when they apply.
  final num healPercent;

  /// `flatRegenerationInterval`, in milliseconds.
  final int flatRegenerationInterval;

  /// Hit points one regeneration heals for a player with [maxHp] and
  /// [buffered] regen from damage taken (Player.regen):
  /// floor((maxHp * [maxHpPercent] / 100 + [flatHeal] + buffered) *
  /// (1 + [healPercent] / 100)).
  int healAmount(int maxHp, {int buffered = 0}) => max(
    0,
    ((maxHp * maxHpPercent / 100 + flatHeal + buffered) *
            (1 + healPercent / 100))
        .floor(),
  );

  /// Ticks between regenerations.
  Tick get interval => intervalTicks(flatRegenerationInterval);

  /// Ticks between regenerations for a character with
  /// `flatRegenerationInterval` [flatInterval] (Character.hpRegenInterval):
  /// [baseIntervalMs] plus it, at least [minIntervalMs].
  static Tick intervalTicks(num flatInterval) => max(
    1,
    ticksFromDuration(
      Duration(
        milliseconds: max(baseIntervalMs + flatInterval, minIntervalMs).round(),
      ),
    ),
  );

  /// Hit points a monster at [hp] of [maxHp] regenerates, read through
  /// [modifier] (Enemy.regen, enemy.js): [numberMultiplier] x `flatHPRegen`,
  /// plus
  /// [buffered], plus `hitpointRegeneration` percent of [maxHp], floored
  /// and never past [maxHp]. Null under `disableHPRegeneration`, which
  /// also keeps [buffered] for later.
  static int? monsterHeal(
    num Function(String name) modifier, {
    required int hp,
    required int maxHp,
    required int buffered,
    required int numberMultiplier,
  }) {
    if (modifier('disableHPRegeneration') >= 1) return null;
    final regen =
        numberMultiplier * modifier('flatHPRegen') +
        buffered +
        modifier('hitpointRegeneration') * maxHp / 100;
    return regen.floor().clamp(0, max(0, maxHp - hp));
  }
}

/// Applies HP regeneration ticks to player health.
///
/// Heals [HpRegenParams.healAmount] every [HpRegenParams.interval] ticks.
PlayerHpRegenResult applyHpRegenTicks(
  HealthState health,
  int maxPlayerHp,
  Tick ticksAvailable, {
  HpRegenParams params = HpRegenParams.none,
}) {
  if (health.isFullHealth) {
    return (state: health, ticksConsumed: 0, heals: 0);
  }

  var lostHp = health.lostHp;
  final effectiveInterval = params.interval;
  var ticksUntilNextHeal = health.hpRegenTicksRemaining;

  // If regen timer not started, start it.
  if (ticksUntilNextHeal == 0 && lostHp > 0) {
    ticksUntilNextHeal = effectiveInterval;
  }

  var ticksRemaining = ticksAvailable;
  final healPerTick = params.healAmount(maxPlayerHp);
  var buffered = health.bufferedRegen;

  // Apply heals while we have HP to regen and enough ticks. The first heal
  // spends the regen buffered from damage taken.
  var heals = 0;
  while (lostHp > 0 && ticksRemaining >= ticksUntilNextHeal) {
    ticksRemaining -= ticksUntilNextHeal;
    final heal = buffered == 0
        ? healPerTick
        : params.healAmount(maxPlayerHp, buffered: buffered);
    buffered = 0;
    lostHp = max(0, lostHp - heal);
    ticksUntilNextHeal = effectiveInterval;
    heals++;
  }

  // Apply partial progress toward next heal if we still have HP to regen.
  if (lostHp > 0) {
    ticksUntilNextHeal -= ticksRemaining;
    ticksRemaining = 0;
  } else {
    ticksUntilNextHeal = 0;
  }

  return (
    state: HealthState(
      lostHp: lostHp,
      hpRegenTicksRemaining: ticksUntilNextHeal,
      bufferedRegen: lostHp > 0 ? buffered : 0,
    ),
    ticksConsumed: ticksAvailable - ticksRemaining,
    heals: heals,
  );
}

// ============================================================================
// Background Action System
// ============================================================================

/// Result of applying ticks to a background action.
typedef BackgroundTickResult = ({
  MiningState newState,
  Tick ticksConsumed,
  bool completed,
});

/// Represents a background process that consumes ticks independently.
/// Background actions run in parallel with the foreground action.
abstract class BackgroundTickConsumer {
  /// The action ID this background consumer is associated with.
  ActionId get actionId;

  /// Whether this background action has work to do.
  bool get isActive;

  /// Apply ticks and return the result.
  BackgroundTickResult applyTicks(Tick ticks);
}

/// Background action for mining node HP regeneration and respawn.
@immutable
class MiningBackgroundAction implements BackgroundTickConsumer {
  const MiningBackgroundAction(this.actionId, this.miningState);

  @override
  final ActionId actionId;

  final MiningState miningState;

  @override
  bool get isActive => miningState.isDepleted || miningState.totalHpLost > 0;

  @override
  BackgroundTickResult applyTicks(Tick ticks) {
    if (miningState.isDepleted) {
      final result = _applyRespawnTicks(miningState, ticks);
      return (
        newState: result.state,
        ticksConsumed: result.ticksConsumed,
        completed: !result.state.isDepleted,
      );
    } else if (miningState.totalHpLost > 0) {
      final result = _applyRegenTicks(miningState, ticks);
      return (
        newState: result.state,
        ticksConsumed: result.ticksConsumed,
        completed: result.state.totalHpLost == 0,
      );
    }
    return (newState: miningState, ticksConsumed: 0, completed: false);
  }
}

/// Collects all active background actions from the current state.
/// For the active mining action, only includes healing (not respawn, since
/// foreground handles respawn synchronously).
List<BackgroundTickConsumer> _getBackgroundActions(
  GlobalState state, {
  ActionId? activeActionId,
}) {
  final backgrounds = <BackgroundTickConsumer>[];

  for (final entry in state.miningState.rockStates.entries) {
    final localId = entry.key;
    final mining = entry.value;
    final actionId = ActionId(Skill.mining.id, localId);

    // For the active action, only include if it needs healing (not respawn)
    // because foreground handles respawn synchronously
    if (actionId == activeActionId) {
      if (!mining.isDepleted && mining.totalHpLost > 0) {
        backgrounds.add(MiningBackgroundAction(actionId, mining));
      }
    } else {
      // Non-active actions: include all background work (healing + respawn)
      final bgAction = MiningBackgroundAction(actionId, mining);
      if (bgAction.isActive) {
        backgrounds.add(bgAction);
      }
    }
  }

  return backgrounds;
}

/// Builds [HpRegenParams] from the current game state and active combat.
///
/// In a fight, the regen bonuses that depend on the enemy (more evasion,
/// slayer task) apply too.
HpRegenParams _buildHpRegenParams(GlobalState state, ActionId? activeActionId) {
  final attackType = state.attackStyle.combatType;
  final activity = state.activeActivity;
  if (activity is! CombatActivity || activeActionId == null) {
    final modifiers = state.createGlobalModifierProvider(
      conditionContext: ConditionContext.empty,
    );
    final usesMaxHit =
        switch (attackType) {
          CombatType.melee => modifiers.flatHPRegenBasedOnMeleeMaxHit,
          CombatType.ranged => modifiers.flatHPRegenBasedOnRangedMaxHit,
          CombatType.magic => modifiers.flatHPRegenBasedOnMagicMaxHit,
        } !=
        0;
    return HpRegenParams.fromModifiers(
      modifiers,
      attackType: attackType,
      numberMultiplier: state.numberMultiplier,
      maxHit: usesMaxHit
          ? computePlayerStats(
              state,
              conditionContext: ConditionContext.empty,
            ).maxHit
          : 0,
    );
  }

  final combat = activity.progress;
  final action = state.registries.combat.monsterById(
    activity.context.currentMonsterId,
  );
  final player = PlayerCombatant.facing(
    state,
    action,
    enemyHp: combat.monsterHp,
  );
  final conditionContext = player.conditionContext;
  final modifiers = player.modifiers;
  final pStats = player.stats;
  final mStats = MonsterCombatStats.withEffects(
    action,
    EffectContributions.none,
    numberMultiplier: state.numberMultiplier,
    areaPassives: state.enemyAreaPassives(action),
    fromPlayer: state.enemyModifiers(conditionContext),
    rolled: combat.rolledAttackType,
    opponent: state.attackStyle.combatType,
  );

  return HpRegenParams.fromModifiers(
    modifiers,
    attackType: attackType,
    numberMultiplier: state.numberMultiplier,
    maxHit: pStats.maxHit,
    // Only while the monster is up (Melvor's fightInProgress).
    enemyHasMoreEvasion:
        combat.spawnTicksRemaining == null &&
        pStats.averageEvasion < mStats.averageEvasion,
    isFightingSlayerTask: conditionContext.isFightingSlayerTask,
  );
}

/// A crop that has just finished growing either grows or dies, on the
/// plot's growth chance, and the time it waited is counted (Melvor:
/// `Farming.growPlots`).
PlotState _finishGrowing(
  StateUpdateBuilder builder,
  PlotState plot,
  Random random,
) {
  final state = builder.state;
  final crop = state.registries.farming.cropById(plot.cropId!);
  if (crop == null) return plot;
  final grows = random.nextDouble() * 100 < state.plotGrowthChance(plot, crop);
  final waited = state.cropGrowthTicks(crop);
  if (grows) {
    builder.stats.addGeneral(GeneralStat.ticksWaitingForCrops, waited);
    return plot;
  }
  builder.stats
    ..addGeneral(GeneralStat.cropsDied, 1)
    ..addGeneral(GeneralStat.ticksWaitingForDeadCrops, waited);
  return plot.copyWith(isDead: true);
}

/// Applies ticks to all background actions and updates the builder.
/// Re-reads the current state from the builder to avoid stale data issues
/// when foreground and background both modify the same action's state.
void _applyBackgroundTicks(
  StateUpdateBuilder builder,
  List<BackgroundTickConsumer> backgrounds,
  Tick ticks,
  Random random, {
  ActionId? activeActionId,
}) {
  // Note: stun countdown is handled by the foreground (it blocks the
  // foreground action, so the foreground owns the lifecycle).

  // Apply player HP regeneration with modifier support.
  final health = builder.state.health;
  final regenTicks = health.hpRegenTicksRemaining;
  if (builder.state.isRegeneratingHp && regenTicks > ticks) {
    // No heal is due in this slice, so the heal amount and interval don't
    // matter: count the timer down without building them (in a fight that
    // is a full player and monster stats rebuild per attack).
    builder.setHealth(health.withRegenTicksRemaining(regenTicks - ticks));
  } else if (builder.state.isRegeneratingHp) {
    final regenParams = _buildHpRegenParams(builder.state, activeActionId);
    final result = applyHpRegenTicks(
      health,
      builder.state.maxPlayerHp,
      ticks,
      params: regenParams,
    );
    builder.setHealth(result.state);
    _rewardCurrencyForRegen(builder, health.lostHp - result.state.lostHp);
    // Prayers like Rapid Heal are paid for on every regeneration
    // (Player.regen). Their regen bonus applies to the whole batch even if
    // the points run out partway through it.
    for (var i = 0; i < result.heals; i++) {
      if (builder.state.prayer.hasActive) {
        builder.drainPrayer(PrayerTrigger.regen, random);
      }
      // Player.regen fires PlayerHitpointRegeneration on each heal.
      builder.consumeCombatPotionCharge(
        ConsumesOnType.playerHitpointRegeneration,
        random,
      );
    }
  }

  // Apply mining node background actions
  final batchHealedActiveRock =
      activeActionId != null && builder.takeRockRegenApplied(activeActionId);
  for (final bg in backgrounds) {
    // Re-read the current mining state from builder to get any updates
    // that the foreground action may have made
    final currentMining = builder.state.miningState.rockState(
      bg.actionId.localId,
    );

    // For the active action, only apply healing (not respawn)
    // because foreground handles respawn synchronously. A batch of
    // completions may have healed it already.
    if (bg.actionId == activeActionId) {
      if (currentMining.isDepleted ||
          currentMining.totalHpLost == 0 ||
          batchHealedActiveRock) {
        continue;
      }
    }

    // Only apply if the action still needs background processing
    final updatedBg = MiningBackgroundAction(bg.actionId, currentMining);
    if (!updatedBg.isActive) {
      continue;
    }

    final result = updatedBg.applyTicks(ticks);
    builder.updateMiningState(bg.actionId, result.newState);
  }

  // Apply farming plot background actions
  for (final entry in builder.state.plotStates.entries) {
    final plotId = entry.key;
    final plotState = entry.value;

    // An empty plot is still listed when it holds compost, which a harvest
    // can leave behind.
    final cropId = plotState.cropId;
    if (cropId == null) continue;

    final farmingBg = FarmingPlotGrowth(plotId, cropId, plotState);
    if (!farmingBg.isActive) {
      continue;
    }

    final result = farmingBg.applyTicks(ticks);
    builder.updatePlotState(
      plotId,
      result.completed
          ? _finishGrowing(builder, result.newState, random)
          : result.newState,
    );
  }

  // Idle Harvesting veins lose intensity over time.
  if (!builder.state.harvesting.isEmpty) {
    builder.setHarvesting(
      decayHarvesting(builder.state, ticks, activeVein: activeActionId),
    );
  }

  // Apply township background processing (seasons and town updates)
  _applyTownshipTicks(builder, ticks, random);

  // A bonfire and an oil coating burn down only while logs burn (they pause
  // when firemaking stops and resume when it starts again).
  if (activeActionId?.skillId != Skill.firemaking.id) return;
  if (builder.state.firemakingOil.isOiling) builder.burnFiremakingOil(ticks);
  final bonfire = builder.state.bonfire;
  if (bonfire.isActive) {
    builder.stats.addSkill(
      Skill.firemaking,
      SkillStat.passiveTicks,
      min(ticks, bonfire.ticksRemaining),
    );
    final newBonfire = bonfire.consumeTicks(ticks);
    builder.setBonfire(newBonfire);

    // Auto-restart bonfire if it burned out and we have logs
    if (newBonfire.isEmpty) {
      final bonfireAction = builder.registries.firemaking.byId(
        bonfire.actionId!.localId,
      )!;
      builder.restartBonfire(bonfireAction, random);
    }
  }
}

/// Relic rolls in each town update (Melvor: `Township.tick`).
const _relicRollsPerTownUpdate = 10;

/// Applies ticks to Township: season countdown and hourly town updates.
void _applyTownshipTicks(
  StateUpdateBuilder builder,
  Tick ticks,
  Random random,
) {
  var township = builder.state.township;
  final registry = builder.registries.township;

  // Process town update timer; each update also ticks the season.
  var remainingTicks = ticks;
  final townshipLevel = builder.state.skillState(Skill.town).skillLevel;
  // Built only when an update is due: most calls are a slice of a fight
  // that just counts the timer down, and building them is costly.
  TownshipModifiers? townshipModifiers;
  while (remainingTicks > 0 && township.ticksUntilUpdate <= remainingTicks) {
    remainingTicks -= township.ticksUntilUpdate;
    final seasonBefore = township.season;

    // Process the town update
    final result = processTownUpdate(
      township,
      registry,
      random,
      townshipLevel: townshipLevel,
      modifiers: townshipModifiers ??= builder.state.townshipModifiers,
    );
    township = result.state.copyWith(ticksUntilUpdate: ticksPerHour);
    // A new season brings new modifiers for the next update.
    if (!identical(township.season, seasonBefore)) {
      townshipModifiers = builder.state
          .copyWith(township: township)
          .townshipModifiers;
    }

    // Add GP and XP from the update
    if (result.gpProduced > 0) {
      builder.addCurrency(Currency.gp, result.gpProduced);
    }
    if (result.xpGained > 0) {
      builder.addSkillXp(Skill.town, result.xpGained);
    }
    // Only a founded town (one with a chosen deity) finds pets, and each
    // update rolls ten times for its relics (Township.tick).
    if (township.worshipId != null) {
      builder.rollTownshipPets(random);
      if (builder.state.findsAncientRelics) {
        final modifiers = builder.state.createGlobalModifierProvider(
          conditionContext: ConditionContext.empty,
        );
        for (var i = 0; i < _relicRollsPerTownUpdate; i++) {
          builder.rollAncientRelic(
            Skill.town,
            Realm.melvor,
            level: townshipLevel,
            modifiers: modifiers,
            random: random,
          );
        }
      }
    }
  }
  if (remainingTicks > 0) {
    township = township.copyWith(
      ticksUntilUpdate: township.ticksUntilUpdate - remainingTicks,
    );
  }

  // Assign casual tasks once the town is founded (a deity is chosen).
  if (township.worshipId != null) {
    remainingTicks = ticks;
    List<TownshipTask>? candidates;
    while (remainingTicks > 0 &&
        township.casualTaskTicksRemaining <= remainingTicks) {
      remainingTicks -= township.casualTaskTicksRemaining;
      candidates ??= builder.state.eligibleCasualTasks.toList();
      township = township
          .assignCasualTask(candidates, random)
          .copyWith(casualTaskTicksRemaining: ticksPerCasualTask);
    }
    if (remainingTicks > 0) {
      township = township.copyWith(
        casualTaskTicksRemaining:
            township.casualTaskTicksRemaining - remainingTicks,
      );
    }
  }

  builder.setTownship(township);
}

/// Applies ticks to passive cooking areas (non-active cooking areas with
/// recipes assigned). Passive cooking runs at 5x the normal rate and does
/// not grant XP, mastery, or bonuses.
///
/// IMPORTANT: Passive cooking ONLY runs when the player is actively cooking
/// in one of the three cooking areas. If the player switches to any other
/// skill, passive cooking stops completely.
///
/// Melvor (`Cooking.passiveCookingAction`) puts passive food in a per-area
/// stockpile the player collects with a tap (`onCollectStockpileClick`).
/// Here it goes straight to the bank, saving that tap. The stockpile also
/// held food when the bank was full; instead, an area whose food the bank
/// has no room for waits, keeping its ingredients, rather than cooking food
/// that would be dropped.
void _applyPassiveCookingTicks(
  StateUpdateBuilder builder,
  Tick ticks,
  ActionId? activeActionId,
  Random random,
) {
  // Passive cooking only runs when active activity is CookingActivity
  final activity = builder.state.activeActivity;
  if (activity is! CookingActivity) return;

  final registries = builder.state.registries;

  // Process each non-active cooking area from CookingActivity.areaProgress
  for (final entry in activity.areaProgress.entries) {
    final area = entry.key;
    final progress = entry.value;

    // Skip the active cooking area (handled by foreground)
    if (area == activity.activeArea) continue;

    final action = registries.actionById(progress.recipeId);
    if (action is! CookingAction) continue;

    // The area cooks while it has the inputs and the bank has room for the
    // food.
    final product = registries.items.byId(action.productId);
    bool canCook() {
      final state = builder.state;
      return state.canStartAction(action) &&
          state.inventory.canAdd(product, capacity: state.inventoryCapacity);
    }

    if (!canCook()) continue;

    final recipeDuration = builder.state.passiveCookingTicks(action);
    builder.stats.addSkill(Skill.cooking, SkillStat.passiveTicks, ticks);

    // Loop to handle multiple completions, carrying excess ticks over.
    var ticksLeft = ticks;
    var currentRemaining = progress.ticksRemaining;

    while (ticksLeft >= currentRemaining) {
      ticksLeft -= currentRemaining;
      // Cook completed - produce output (no XP/mastery/bonuses)
      completeCookingAction(builder, action, random, isPassive: true);
      currentRemaining = recipeDuration;

      // Re-check inputs for the next cook
      if (!builder.state.canStartAction(action)) break;
    }

    // Apply any leftover ticks to the current cook
    final newProgress = CookingAreaProgress(
      recipeId: progress.recipeId,
      ticksRemaining: currentRemaining - ticksLeft,
      totalTicks: recipeDuration,
    );
    builder.updateCookingActivityProgress(area, newProgress);
  }
}

class XpPerAction {
  const XpPerAction({
    required this.xp,
    required this.masteryXp,
    required this.masteryPoolXp,
    this.abyssalXp = 0.0,
  });

  /// Skill XP, fractional like Melvor's (`Skill.addXP` after
  /// `Skill.modifyXP`, no rounding).
  final double xp;

  /// Fractional, like Melvor's (`Skill.getMasteryXPToAddForAction`).
  final double masteryXp;

  /// The mastery pool's share of [masteryXp] (see
  /// [masteryPoolXpForMasteryXp]).
  final double masteryPoolXp;

  /// Abyssal XP, granted by abyssal and eternal actions. Fractional, like
  /// Melvor's (`Skill.addAbyssalXP` after `Skill.modifyAbyssalXP`).
  final double abyssalXp;
}

/// The XP of a junk catch: 1 skill XP before the XP modifiers and no
/// abyssal XP, with the catch's full mastery XP (Fishing.actionRewards,
/// `rewards.addXP(this, 1, fish)`; mastery XP is given per action).
XpPerAction junkCatchXp(XpPerAction catchXp, ModifierAccessors modifiers) =>
    XpPerAction(
      xp: _modifiedXp(1, skillXpModifierPercent(modifiers, Skill.fishing)),
      masteryXp: catchXp.masteryXp,
      masteryPoolXp: catchXp.masteryPoolXp,
    );

/// [base] XP after [percent] of XP modifiers, kept fractional, neither
/// rounded nor floored (Skill.modifyXP).
double _modifiedXp(double base, num percent) => base * (1.0 + percent / 100.0);

/// The Firemaking XP one cut of [tree] grants through
/// woodcuttingXPAddedAsFiremakingXP: that percent of the tree's base XP,
/// then Firemaking's own XP modifiers (Woodcutting.actionRewards adds
/// `baseExperience` times the percent to Firemaking through
/// `rewards.addXP`, so Firemaking's Skill.modifyXP applies). Zero without
/// the modifier.
double firemakingXpPerCut(SkillAction tree, ModifierAccessors modifiers) {
  final percent = modifiers.woodcuttingXPAddedAsFiremakingXP;
  if (percent <= 0 || tree.xp <= 0) return 0;
  return _modifiedXp(
    tree.xp * percent / 100.0,
    skillXpModifierPercent(modifiers, Skill.firemaking),
  );
}

/// Computes XP and mastery XP for a skill action.
/// Used by tests and the solver where no [StateUpdateBuilder] is available.
XpPerAction xpPerAction(
  GlobalState state,
  SkillAction action,
  ModifierAccessors modifiers,
) {
  return _xpPerAction(
    state,
    action,
    modifiers,
    masteryXp: state.masteryXpPerAction(action, modifiers: modifiers),
  );
}

/// Hot-path version using the builder's caches for mastery XP.
XpPerAction _xpPerActionCached(
  StateUpdateBuilder builder,
  SkillAction action,
  ModifierAccessors modifiers, {
  num? baseXp,
}) {
  return _xpPerAction(
    builder.state,
    action,
    modifiers,
    masteryXp: _masteryXpPerActionCached(builder, action, modifiers),
    baseXp: baseXp,
  );
}

XpPerAction _xpPerAction(
  GlobalState state,
  SkillAction action,
  ModifierAccessors modifiers, {
  required double masteryXp,
  num? baseXp,
}) {
  // An agility obstacle's provider already holds Agility.getXPModifier's
  // bonuses (agilityObstacleModifiers).
  final xpModifier = skillXpModifierPercent(modifiers, action.skill);

  var base = (baseXp ?? action.xp).toDouble();
  // A lit bonfire raises a log's base XP, which the XP modifiers then
  // multiply (Firemaking.actionRewards, then Skill.modifyXP).
  if (action.skill == Skill.firemaking && state.bonfire.isActive) {
    base *= 1.0 + state.bonfire.xpBonus / 100.0;
  }
  // runecraftingBaseXPForRunes scales the recipe's base XP, before the other
  // XP modifiers, for runes only (Runecrafting.actionXP).
  if (action is RunecraftingAction && action.makesRunes) {
    base *= 1.0 + modifiers.runecraftingBaseXPForRunes / 100.0;
  }
  // Abyssal actions have a base of 0, so they grant no normal XP.
  final adjustedXp = _modifiedXp(base, xpModifier);

  return XpPerAction(
    xp: adjustedXp,
    masteryXp: masteryXp,
    masteryPoolXp: masteryPoolXpForMasteryXp(
      masteryXp,
      skillLevel: state.skillState(action.skill).skillLevel,
    ),
    abyssalXp: _abyssalXpPerAction(state, action, modifiers),
  );
}

/// Corruption abyssal XP for killing [monster] while it was corrupted,
/// unless the player deals Eternal damage
/// (`CombatManager.rewardForEnemyDeath`): 400 plus its Hitpoints level
/// times its Corruption level over 25.
void _grantCorruptionXp(
  StateUpdateBuilder builder,
  CombatAction monster,
  ModifierAccessors modifiers,
) {
  final state = builder.state;
  // Skill.addAbyssalXP gives nothing while the skill is locked.
  if (!state.isCorruptionUnlocked) return;
  if (state.playerDamageType == DamageType.eternal) return;
  final levels = monster.levels;
  builder.addModifiedSkillAbyssalXp(
    Skill.corruption,
    (400 + levels.hitpoints * levels.corruption / 25).floorToDouble(),
    modifiers,
  );
}

/// The abyssal XP one completion of [action] grants: its base abyssal XP,
/// raised by a burning bonfire's abyssal XP bonus for Firemaking
/// (`Firemaking.actionRewards`: `baseAbyssalExperience * (1 +
/// bonfireBonusAXP / 100)`) and for a rune by runecraftingBaseAXPForRunes
/// (`Runecrafting.actionAbyssalXP`), then by its abyssal XP modifiers
/// (`Skill.modifyAbyssalXP`).
double _abyssalXpPerAction(
  GlobalState state,
  SkillAction action,
  ModifierAccessors modifiers,
) {
  var base = action.placement.abyssalXp.toDouble();
  if (base == 0) return 0;
  if (action.skill == Skill.firemaking && state.bonfire.isActive) {
    base *= 1 + state.bonfire.abyssalXpBonus / 100;
  }
  if (action is RunecraftingAction && action.makesRunes) {
    base *= 1 + modifiers.runecraftingBaseAXPForRunes / 100;
  }
  final modifier = abyssalXpModifierPercent(modifiers, action.skill);
  return max(0, base * (1 + modifier / 100));
}

/// Fishing mastery's percent chance to double the fish again
/// (Fishing.applyPrimaryProductMultipliers): 0.4% per mastery level, 100% at
/// 99.
num fishingMasteryDoublingChance(
  FishingAction action,
  ModifierAccessors modifiers,
) => modifiers.actionModifier(
  'fishingMasteryDoublingChance',
  skillId: action.skill.id,
  actionId: action.id.localId,
  categoryId: null,
);

/// The chance (0 to 1) each stack a completion of [action] drops is doubled:
/// the action's doubling chance plus [bonusDoublingPercent], halved for
/// Woodcutting by halveWoodcuttingDoubleChance.
double itemDoublingChance(
  SkillAction action,
  ModifierAccessors modifiers, {
  double bonusDoublingPercent = 0,
}) {
  var chance = action.doublingChance(modifiers) + bonusDoublingPercent / 100;
  if (action.skill == Skill.woodcutting &&
      modifiers.halveWoodcuttingDoubleChance > 0) {
    chance /= 2.0;
  }
  return chance.clamp(0.0, 1.0);
}

/// offItemChance scales the chance of rare items, mastery tokens, mining
/// gems, bird nests and firemaking products (Melvor: `rollForOffItem`).
double offItemMultiplier(ModifierAccessors modifiers) =>
    1.0 + modifiers.offItemChance / 100.0;

/// The chance (0 to 1) a completion of [action] gives [drop], a plain drop
/// that is not the action's primary product: its rate raised by
/// randomProductChance, and by offItemChance for Woodcutting and Firemaking.
double randomProductRate(
  Drop drop,
  SkillAction action,
  ModifierAccessors modifiers,
) {
  final bonus = modifiers.randomProductChance(
    itemId: drop.itemId,
    skillId: action.skill.id,
  );
  var rate = drop.rate + bonus / 100.0;
  if (action.skill == Skill.woodcutting || action.skill == Skill.firemaking) {
    rate *= offItemMultiplier(modifiers);
  }
  return rate.clamp(0.0, 1.0);
}

/// What a catch in [action]'s area can be, with the fishing modifiers
/// applied (Melvor: `Fishing.getAreaChances`).
FishingCatchChances fishingCatchChances(
  FishingAction action,
  ModifierAccessors modifiers,
) => FishingCatchChances.ofArea(action.area).withModifiers(
  bonusSpecial: modifiers.bonusFishingSpecialChance(
    actionId: action.id.localId,
  ),
  fishToSpecial: modifiers.fishingSpecialChance,
  noJunk: modifiers.cannotFishJunk(actionId: action.id.localId) > 0,
);

/// fishingAdditionalSpecialItemChance: the chance (0 to 1) a special catch
/// brings one more special item (Fishing.actionRewards).
double fishingAdditionalSpecialChance(ModifierAccessors modifiers) =>
    (modifiers.fishingAdditionalSpecialItemChance / 100).clamp(0.0, 1.0);

/// What a special catch of [caught] brings on top, each one item and never
/// doubled (Fishing.actionRewards): another special item on
/// fishingAdditionalSpecialItemChance, and for a gem, Mole + Octopus's
/// (summoningSynergy_4_5) chance at a random gem. Each rolls only while its
/// chance is positive. Returns false if an item was lost to a full bank.
bool _rollFishingSpecialExtras(
  StateUpdateBuilder builder,
  SkillAction action,
  DropTable specials,
  Item caught,
  ModifierAccessors modifiers,
  Random random,
) {
  final items = builder.registries.items;
  var allAdded = true;
  void give(Item item) {
    if (!builder.addSkillProduct(action.skill, ItemStack(item, count: 1))) {
      allAdded = false;
    }
  }

  final additional = fishingAdditionalSpecialChance(modifiers);
  if (additional > 0 && random.nextDouble() < additional) {
    give(specials.roll(items, random).item);
  }
  final anotherGem = modifiers.summoningSynergy45;
  if (caught.type == 'Gem' &&
      anotherGem > 0 &&
      random.nextDouble() * 100 < anotherGem) {
    final gem = builder.registries.drops.randomGems.roll(items, random);
    if (gem != null) give(gem.item);
  }
  return allAdded;
}

/// fishingCookedChance: a catch that has a cooked version also yields one
/// cooked fish on top of the raw catch (Fishing.actionRewards).
///
/// Only consumes randomness when the chance is positive. Returns false if the
/// cooked fish was lost to a full inventory.
@visibleForTesting
bool rollFishingCookedExtra(
  StateUpdateBuilder builder,
  Item caught,
  ModifierAccessors modifiers,
  Random random,
) {
  final cookedId = builder.registries.cooking.cookedForRaw(caught.id);
  final chance = modifiers.fishingCookedChance;
  if (cookedId == null || chance <= 0 || random.nextDouble() * 100 >= chance) {
    return true;
  }
  return builder.addInventory(
    ItemStack(builder.registries.items.byId(cookedId), count: 1),
  );
}

/// The chance a mining swing gives a random gem: 1% plus miningGemChance
/// (for rocks it raises), times offItemChance (Melvor:
/// `Mining.getRockGemChance`).
double miningGemRate(MiningGemDrop drop, ModifierAccessors modifiers) {
  final bonus = drop.usesGemChanceModifier
      ? modifiers.miningGemChance / 100.0
      : 0;
  return (drop.rate + bonus) * offItemMultiplier(modifiers);
}

/// The chance a Throne of the Herald gem rock gives a superior gem, raised
/// by qualitySuperiorGemChance (`Mining.getRockSuperiorGemChance`).
double miningSuperiorGemRate(
  MiningSuperiorGemDrop drop,
  ModifierAccessors modifiers,
) => drop.rate + modifiers.qualitySuperiorGemChance / 100;

/// Rolls all drops for an action and adds them to inventory.
/// Doubles the items Melvor doubles (see [SkillAction.doublingOf]): the
/// primary product on the doubling chance and then the item multiplier,
/// a few skills' own items on the chance alone.
/// For Drop items, applies randomProductChance modifier bonus based on
/// the item's ID and skill (e.g., bird nest potion boosts bird nest drops).
/// [bonusDoublingPercent] adds a skill-specific doubling chance, in percent,
/// such as Thieving's sleight of hand.
/// [fishingCatch] is what a fishing completion caught; rolled here when
/// null.
/// [primaryGiven] is how many of its product the action has already given
/// (a cook, which may burn or come out perfect): only what comes on top is
/// rolled (Skill.addCommonRewards).
/// Returns false if any item was dropped due to full inventory.
bool rollAndCollectDrops(
  StateUpdateBuilder builder,
  SkillAction action,
  ModifierAccessors modifiers,
  Random random,
  RecipeSelection selection, {
  double bonusDoublingPercent = 0,
  PickpocketRewards pickpocket = PickpocketRewards.plain,
  FishingCatch? fishingCatch,
  int? primaryGiven,
}) {
  final registries = builder.registries;
  var allItemsAdded = true;
  // A pickpocket's own drops, which the Leprechaun synergies scale.
  final pickpocketDrops = Set<Droppable>.identity();
  if (action is ThievingAction && !pickpocket.leavesItems) {
    pickpocketDrops.addAll(action.rewardsForSelection(selection));
  }

  final doublingChance = itemDoublingChance(
    action,
    modifiers,
    bonusDoublingPercent: bonusDoublingPercent,
  );
  final itemMultiplier = action.itemMultiplier(modifiers);

  // Compute flat bonus to primary product quantity from mastery/modifiers.
  final flatProductBonus = modifiers
      .flatBasePrimaryProductQuantity(
        skillId: action.skill.id,
        actionId: action.id.localId,
        categoryId: action.categoryId,
      )
      .floor();

  // The primary product IDs are the keys in the action's output map.
  final primaryProductIds = action.recipe.outputs.keys.toSet();
  final primaryQuantity = PrimaryQuantityModifiers(modifiers, action);
  var totalPrimary = primaryGiven ?? 0;

  final offItem = offItemMultiplier(modifiers);

  final gameModeId = builder.state.gameMode.id;
  final drops = primaryGiven != null
      ? registries.drops.forSkill(
          action.skill,
          realm: action.placement.realm,
          gameModeId: gameModeId,
        )
      : registries.drops.allDropsForAction(
          action,
          selection,
          gameModeId: gameModeId,
        );
  for (final drop in drops) {
    final isPickpocketDrop = pickpocketDrops.contains(drop);
    if (isPickpocketDrop && !pickpocket.givesItems) continue;
    ItemStack? itemStack;
    var isPrimary = false;

    if (drop is TieredDrop) {
      // Mastery-tiered drops (herblore potions): select item by mastery level.
      // The potion is the primary product, so the primary quantity
      // modifiers apply (Herblore.actionRewards, modifyPrimaryProductQuantity).
      final potion = drop.rollWithContext(
        registries.items,
        masteryLevel: builder.currentMasteryLevel(action),
      );
      isPrimary = true;
      itemStack = ItemStack(
        potion.item,
        count: primaryQuantity.beforeDoubling(
          potion.count + flatProductBonus,
          random,
        ),
      );
    } else if (drop is ThievingAreaDrop) {
      final percent = thievingAreaDropPercent(drop, modifiers);
      if (percent > 0 && random.nextDouble() * 100 < percent) {
        itemStack = drop.toItemStack(registries.items);
      }
    } else if (drop is ThievingLootDrop) {
      final loot = drop.roll(registries.items, random);
      if (loot != null) {
        final result = applyThievingLoot(
          builder,
          action as ThievingAction,
          loot,
          modifiers,
          random,
        );
        itemStack = result.item;
        if (!result.allAdded) allItemsAdded = false;
      }
    } else if (drop is Drop) {
      final effectiveRate = randomProductRate(drop, action, modifiers);

      // Only roll if rate < 1.0 to preserve random sequence for other drops
      if (effectiveRate >= 1.0 || random.nextDouble() < effectiveRate) {
        itemStack = drop.toItemStack(registries.items);
        if (primaryProductIds.contains(drop.itemId)) {
          isPrimary = true;
          itemStack = ItemStack(
            itemStack.item,
            count: primaryQuantity.beforeDoubling(
              itemStack.count + flatProductBonus,
              random,
            ),
          );
        } else {
          itemStack = ItemStack(
            itemStack.item,
            count: randomProductQuantity(modifiers, action, itemStack),
          );
        }
      }
    } else if (drop is ThievingUniqueDrop) {
      // The NPC unique drop's rate depends on the player's stealth.
      itemStack = drop.rollWithContext(
        registries.items,
        random,
        stealth: builder.state.thievingStealth(
          action as ThievingAction,
          modifiers: modifiers,
        ),
      );
    } else if (drop is RareDrop) {
      // Use rollWithContext for RareDrops to check requiredItemId
      final hasRequiredItem =
          drop.requiredItemId == null ||
          builder.state.inventory.hasEverAcquired(drop.requiredItemId!);

      itemStack = drop.rollWithContext(
        registries.items,
        random,
        actionLevel: action.unlockLevel,
        totalMastery: builder.totalMasteryFor(drop),
        hasRequiredItem: hasRequiredItem,
        chanceMultiplier: offItem,
        useAltItem: modifiers.allowSignetDrops > 0,
      );
    } else if (drop is FishingCatchDrop) {
      // One roll decides fish, junk or special (Fishing.actionRewards).
      final kind =
          fishingCatch ??
          fishingCatchChances(action as FishingAction, modifiers).roll(random);
      itemStack = drop.catchOf(kind, registries.items, random);
      if (kind == FishingCatch.fish) {
        // Only the fish gets the primary quantity modifiers; junk and
        // special items are only doubled.
        isPrimary = true;
        itemStack = ItemStack(
          itemStack.item,
          count: primaryQuantity.beforeDoubling(
            itemStack.count + flatProductBonus,
            random,
          ),
        );
      }
      if (kind == FishingCatch.special && drop.special != null) {
        if (!_rollFishingSpecialExtras(
          builder,
          action,
          drop.special!,
          itemStack.item,
          modifiers,
          random,
        )) {
          allItemsAdded = false;
        }
      }
    } else if (drop is MiningGemDrop) {
      if (random.nextDouble() < miningGemRate(drop, modifiers)) {
        itemStack = drop.child.roll(registries.items, random);
        // Mole + Octopus: a chance at another gem with each gem, doubled on
        // its own roll (Mining.actionRewards).
        final anotherGem = modifiers.summoningSynergy45;
        if (anotherGem > 0 && random.nextDouble() * 100 < anotherGem) {
          final extra = drop.child.roll(registries.items, random);
          if (extra != null) {
            final doubled =
                doublingChance > 0 && random.nextDouble() < doublingChance;
            final stack = doubled
                ? ItemStack(extra.item, count: extra.count * 2)
                : extra;
            if (!builder.addSkillProduct(action.skill, stack)) {
              allItemsAdded = false;
            }
          }
        }
      }
    } else if (drop is MiningSuperiorGemDrop) {
      if (random.nextDouble() < miningSuperiorGemRate(drop, modifiers)) {
        itemStack = drop.child.roll(registries.items, random);
      }
    } else {
      // For other Droppable types (DropTable, DropChance), use base roll
      itemStack = drop.roll(registries.items, random);
    }

    if (itemStack != null && isPickpocketDrop) {
      itemStack = pickpocket.apply(itemStack);
    }

    if (itemStack != null &&
        action is ThievingAction &&
        (drop is ThievingAreaDrop || drop is ThievingUniqueDrop)) {
      final gp = jesterHatGp(
        builder,
        action,
        itemStack.item,
        modifiers,
        random,
      );
      if (gp > 0) builder.addCurrency(Currency.gp, gp);
    }

    if (itemStack != null && action.skill == Skill.woodcutting) {
      itemStack = applyNestJewelry(builder, itemStack, modifiers, random);
    }

    if (itemStack != null && drop is FishingCatchDrop) {
      itemStack = _rollFishingEasterEgg(
        builder,
        action as FishingAction,
        itemStack,
        random,
      );
    }

    if (itemStack != null && isPrimary && action is CraftingAction) {
      itemStack = _rollEnchantedUrn(builder, itemStack, modifiers, random);
    }

    // The product may also pay part of its sale price: any skill's under
    // currencyGainBasedOnProduct, Crafting's and Fishing's on a chance.
    if (itemStack != null && isPrimary) {
      for (final paid in [
        productBasedCurrency(modifiers, action, itemStack.item),
        rollProductCurrency(modifiers, action, itemStack.item, random),
      ]) {
        if (paid != null) builder.addCurrency(paid.currency, paid.amount);
      }
    }

    if (itemStack != null) {
      final doubling = action.doublingOf(drop);
      if (doubling != ItemDoubling.none) {
        var count = itemStack.count;
        if (doublingChance > 0 && random.nextDouble() < doublingChance) {
          count *= 2;
        }
        if (doubling == ItemDoubling.primary) count *= itemMultiplier;
        itemStack = ItemStack(itemStack.item, count: count);
      }
      // Fishing mastery doubles the catch, fish, junk or special, again on
      // its own roll (Fishing.applyPrimaryProductMultipliers): 0.4% per
      // mastery level, 100% at 99. Rolled only when positive, so other
      // skills keep their random sequence.
      if (drop is FishingCatchDrop) {
        final masteryDoubling = fishingMasteryDoublingChance(
          action as FishingAction,
          modifiers,
        );
        if (masteryDoubling > 0 &&
            random.nextDouble() * 100 < masteryDoubling) {
          itemStack = ItemStack(itemStack.item, count: itemStack.count * 2);
        }
      }
      if (isPrimary) {
        itemStack = ItemStack(
          itemStack.item,
          count: primaryQuantity.afterDoubling(itemStack.count, random),
        );
        totalPrimary += itemStack.count;
        if (action is FletchingAction) {
          final sold = fletchingSaleCurrency(
            modifiers,
            action,
            itemStack,
            random,
          );
          if (sold != null) {
            builder.addCurrency(sold.currency, sold.amount);
            continue;
          }
        }
      }
      if (!builder.addSkillProduct(action.skill, itemStack)) {
        allItemsAdded = false;
      }
      if (drop is FishingCatchDrop &&
          !rollFishingCookedExtra(builder, itemStack.item, modifiers, random)) {
        allItemsAdded = false;
      }
    }
  }

  // Items that modifiers add on top of the action's own drops.
  if (!rollModifierRewards(
    builder,
    action,
    modifiers,
    random,
    primaryQuantity: totalPrimary,
  )) {
    allItemsAdded = false;
  }
  if (!rollItemsBasedOnPrimaryQuantity(
    builder,
    action,
    modifiers,
    random,
    totalPrimary,
  )) {
    allItemsAdded = false;
  }

  // Roll mastery token drop (separate from other drops, not affected by
  // doubling chance). Mastery tokens drop from non-combat skills only.
  final tokenStack = rollMasteryToken(
    registries,
    action.skill,
    realm: action.placement.realm,
    unlockedActions: builder.unlockedActionsCount(action.skill),
    modifiers: modifiers,
    random: random,
  );
  if (tokenStack != null && !builder.addInventory(tokenStack)) {
    allItemsAdded = false;
  }

  return allItemsAdded;
}

/// craftingEnchantedUrnChance: a crafted urn may come out enchanted, in the
/// same quantity (Melvor: `Crafting.actionRewards`). Rolled only when the
/// chance is positive and [product] is an urn.
ItemStack _rollEnchantedUrn(
  StateUpdateBuilder builder,
  ItemStack product,
  ModifierAccessors modifiers,
  Random random,
) {
  final enchantedId = enchantedUrns[product.item.id];
  if (enchantedId == null) return product;
  final chance = modifiers.craftingEnchantedUrnChance;
  if (chance <= 0 || random.nextDouble() * 100 >= chance) return product;
  final enchanted = builder.registries.items.byId(enchantedId);
  return ItemStack(enchanted, count: product.count);
}

/// How a pickpocket attempt ended.
enum ThievingOutcome {
  /// The pickpocket succeeded and paid out.
  succeeded,

  /// It failed: the player was stunned, or avoided the stun.
  failed,

  /// It failed and the stun damage killed the player.
  died,
}

/// Completes a thieving action with success/fail mechanics.
/// On success: grants XP, each of the NPC's currencies, and rolls for drops.
/// On failure: deals 1-maxHit damage and stuns the player.
ThievingOutcome completeThievingAction(
  StateUpdateBuilder builder,
  ThievingAction action,
  Random random,
) {
  final modifierProvider = builder.state.skillModifiers(action);
  final stealth = builder.state.thievingStealth(
    action,
    modifiers: modifierProvider,
  );
  final success = action.rollSuccess(random, stealth);

  if (success) {
    // Grant XP on success
    final perAction = _xpPerActionCached(builder, action, modifierProvider);
    builder.addActionXp(action, perAction);

    // The Leprechaun synergies change the gold and items (see
    // PickpocketRewards).
    final pickpocket = PickpocketRewards.roll(modifierProvider, action, random);
    if (pickpocket.birdNests > 0) {
      final nests = ItemStack(
        builder.registries.items.byId(birdNestItemId),
        count: pickpocket.birdNests,
      );
      builder.addSkillProduct(action.skill, nests);
    }
    // Each currency: rolled between its minThievingCurrencyGain floor and
    // the NPC's maximum, then raised by flatThievingCurrencyGain and
    // currencyGain (Melvor: `Thieving.actionRewards` over currencyDrops).
    // The Devil synergies may multiply or withhold gold or Abyssal Pieces.
    for (final drop in action.currencyDrops) {
      final currency = drop.currency;
      final isGold = currency == Currency.gp;
      final multiplier = pickpocket.currencyMultiplier(currency);
      if (multiplier == 0) continue;
      final amount =
          thievingCurrencyReward(
            modifierProvider,
            action,
            ThievingAction.rollCurrency(
              drop,
              random,
              minPercent: modifierProvider.minThievingCurrencyGain(
                currency: currency,
              ),
            ),
            currency: currency,
          ) *
          multiplier;
      builder.addCurrency(currency, amount);
      if (isGold) {
        builder.stats.addSkill(action.skill, SkillStat.gpEarned, amount);
      }
    }

    // Roll drops with doubling applied
    final actionState = builder.state.actionState(action.id);
    final selection = actionState.recipeSelection(action);
    // Sleight of hand: stealth adds to the doubling chance unless the mode
    // disables item doubling (Melvor: `Thieving.getUncappedDoublingChance`).
    rollAndCollectDrops(
      builder,
      action,
      modifierProvider,
      random,
      selection,
      bonusDoublingPercent: builder.state.gameMode.disableItemDoubling
          ? 0
          : action.sleightOfHandPercent(stealth),
      pickpocket: pickpocket,
    );
    _rollThievingEasterEgg(builder, action, random);

    return ThievingOutcome.succeeded;
  } else {
    builder.stats.addSkill(action.skill, SkillStat.failures, 1);

    // thievingStunAvoidanceChance: the failed attempt does nothing at all.
    final avoidChance = modifierProvider.thievingStunAvoidanceChance;
    if (avoidChance > 0 && random.nextDouble() * 100 < avoidChance) {
      return ThievingOutcome.failed;
    }

    // ignoreThievingDamage, or a roll of ignoreThievingDamageChance: the
    // failure still stuns, but deals no damage (Thieving.actionRewards).
    final damage = thievingStunDamage(builder.state, action, random);
    final ignoreChance = modifierProvider.ignoreThievingDamageChance;
    final ignoresDamage =
        modifierProvider.ignoreThievingDamage(actionId: action.id.localId) >
            0 ||
        (ignoreChance > 0 && random.nextDouble() * 100 < ignoreChance);
    if (!ignoresDamage) {
      builder.damagePlayer(damage);

      // Try auto-eat after taking damage
      final modifiers = builder.state.createGlobalModifierProvider(
        conditionContext: ConditionContext.empty, // Auto-eat threshold only.
      );
      builder.tryAutoEat(modifiers, random: random);

      // Check if player died (after auto-eat attempt)
      if (builder.state.playerHp <= 0) {
        builder.killPlayer(random, killedBy: Skill.thieving.name);
        return ThievingOutcome.died;
      }
    }

    // Stun the player; thievingStunInterval changes how long.
    builder.setStunned(
      builder.state.stunned.stun(
        intervalPercent: modifierProvider.thievingStunInterval,
      ),
    );

    return ThievingOutcome.failed;
  }
}

/// Completes a cooking action with success/fail mechanics, returning
/// whether the food was cooked rather than burnt.
///
/// Active cooks follow Melvor's `CraftingSkill.action` and
/// `Cooking.actionRewards` (cooking.js): a preservation roll keeps the
/// ingredients; a burnt cook gives no XP, mastery or product (only the
/// `flatCoalGainedOnCookingFailure` coal). Passive cooks
/// (`Cooking.passiveCookingAction`) never burn, never preserve and give only
/// the base product.
bool completeCookingAction(
  StateUpdateBuilder builder,
  CookingAction action,
  Random random, {
  required bool isPassive,
}) {
  final registries = builder.registries;
  final modifiers = builder.state.skillModifiers(action);

  final preserved = !isPassive && _rollPreservation(action, modifiers, random);
  _spendInputs(
    builder,
    action,
    builder.state.effectiveInputs(action),
    preserved: preserved,
  );

  if (isPassive) {
    final product = registries.items.byId(action.productId);
    builder
      ..addInventory(ItemStack(product, count: action.baseQuantity))
      ..stats.addSkill(action.skill, SkillStat.itemsGained, action.baseQuantity)
      ..stats.addSkill(action.skill, SkillStat.passiveActions, 1);
    return true;
  }

  final successChance = builder.state.cookingSuccessChance(action) / 100;
  if (random.nextDouble() >= successChance) {
    // Burnt: Melvor gives no XP and no burnt item.
    builder.stats.addSkill(action.skill, SkillStat.failures, 1);
    // flatCoalGainedOnCookingFailure: coal for a burnt meal.
    final coal = modifiers.flatCoalGainedOnCookingFailure;
    if (coal > 0) {
      builder.addInventory(
        ItemStack(registries.items.byId(smithingCoalId), count: coal),
      );
    }
    return false;
  }

  builder.addActionXp(action, _xpPerActionCached(builder, action, modifiers));

  final perfectCookId = action.perfectCookId;
  final isPerfect =
      perfectCookId != null &&
      random.nextDouble() < builder.state.cookingPerfectChance(action) / 100;
  final outputItem = registries.items.byId(
    isPerfect ? perfectCookId : action.productId,
  );

  // The whole primary product pipeline; a perfect cook may add one more
  // (Cooking.getRandomFlatAdditionalPrimaryProductQuantity).
  final primaryQuantity = PrimaryQuantityModifiers(
    modifiers,
    action,
    extraAdditionalChances: [
      if (isPerfect) (1, modifiers.additionalPerfectItemChance),
    ],
  );
  var quantity = primaryQuantity.beforeDoubling(action.baseQuantity, random);
  final doublingChance = action.doublingChance(modifiers);
  if (doublingChance > 0 && random.nextDouble() < doublingChance) {
    quantity *= 2;
  }
  quantity *= action.itemMultiplier(modifiers);
  quantity = primaryQuantity.afterDoubling(quantity, random);

  final product = ItemStack(outputItem, count: quantity);
  // With the unlock and the setting on, new food goes to the food slots
  // rather than the bank (Cooking.actionRewards).
  final autoEquipped =
      modifiers.autoEquipFoodUnlocked > 0 &&
      builder.state.settings[GameplaySetting.autoEquipFood] &&
      builder.autoEquipFood(product);
  if (!autoEquipped) builder.addInventory(product);
  builder.stats.addSkill(action.skill, SkillStat.itemsGained, quantity);
  if (productBasedCurrency(modifiers, action, outputItem) case final paid?) {
    builder.addCurrency(paid.currency, paid.amount);
  }
  // Rare drops, mastery tokens and the items modifiers give
  // (Cooking.actionRewards calls addCommonRewards).
  rollAndCollectDrops(
    builder,
    action,
    modifiers,
    random,
    const NoSelectedRecipe(),
    primaryGiven: quantity,
  );
  return true;
}

/// Rolls for the skill's pets after completing a skill action.
///
/// Melvor rolls every undiscovered pet of the skill once per completed action,
/// with a chance proportional to the action's interval and the skill level.
void _rollSkillPets(
  StateUpdateBuilder builder,
  SkillAction action,
  Random random,
) {
  // Alt magic is part of Magic as far as pets are concerned.
  final skill = action.skill.leveledSkill;
  if (builder.state.lockedSkillPets(skill).isEmpty) return;
  builder.rollSkillPets(
    skill,
    intervalSeconds: builder.state.displayDurationSeconds(action),
    random: random,
    realm: action.placement.realm,
  );
}

/// Everything that happens once a skill action completes whatever its
/// outcome: item and potion charges and the equipped consumable are spent
/// and, unless the action gave no rewards (a burnt cook), pets are rolled
/// for. [foundArtefact] is whether an excavation found an artefact.
void _onActionCompleted(
  StateUpdateBuilder builder,
  SkillAction action,
  Random random, {
  ModifierProvider? modifiers,
  bool rewarded = true,
  bool foundArtefact = false,
}) {
  final successful = !builder.state.isStunned;
  builder
    ..consumeItemChargesForAction(action, successful: successful)
    ..consumeSummonChargesForSkill(action, random, successful: successful)
    ..consumeConsumableForAction(
      action,
      random,
      successful: successful,
      foundArtefact: foundArtefact,
      modifiers: modifiers,
    );
  final event = consumesOnTypeForAction(action);
  if (event != null) {
    builder
      ..consumePotionCharge(
        event,
        action,
        random,
        successful: successful,
        modifiers: modifiers,
      )
      ..consumeBankItemsOn(event, random);
  }
  if (!rewarded) return;
  _rollSkillPets(builder, action, random);
  _rollAncientRelic(builder, action, random, modifiers: modifiers);
}

/// Rolls once for the action's skill's Ancient Relics in the action's realm
/// (Skill.addCommonRewards calls `rollForAncientRelics`).
void _rollAncientRelic(
  StateUpdateBuilder builder,
  SkillAction action,
  Random random, {
  ModifierProvider? modifiers,
}) {
  final state = builder.state;
  if (!state.findsAncientRelics) return;
  // Alt. Magic never finds relics (AltMagic.action skips addCommonRewards).
  if (action is AltMagicAction) return;
  final skill = action.skill;
  builder.rollAncientRelic(
    skill,
    action.placement.realm,
    level: state.skillState(skill).skillLevel,
    modifiers: modifiers ?? state.skillModifiers(action),
    random: random,
  );
}

/// Rolls for summoning mark discovery after completing a skill action.
void _rollMarkDiscovery(
  StateUpdateBuilder builder,
  SkillAction action,
  Random random, {
  ModifierAccessors? modifiers,
}) {
  if (builder.registries.summoning.familiarsForSkill(action.skill).isEmpty) {
    return;
  }
  // Melvor rolls marks with the skill's masteryModifiedInterval, the same
  // interval the mastery XP formula charges (skill.js addCommonRewards), but
  // Alt. Magic with the cast's own (`currentActionInterval`).
  _rollMarksForSkill(
    builder,
    action.skill,
    realm: action.placement.realm,
    intervalSeconds: action is AltMagicAction
        ? builder.state.displayDurationSeconds(action)
        : builder.state.masteryIntervalSeconds(action, modifiers),
    random: random,
  );
}

/// Rolls once for each of [realm]'s familiars whose mark [skill] can find,
/// over an action of [intervalSeconds] (Melvor: `Summoning.rollMarksForSkill`
/// and `rollForMark`). A familiar at its highest mark level rolls no more.
void _rollMarksForSkill(
  StateUpdateBuilder builder,
  Skill skill, {
  required Realm realm,
  required double intervalSeconds,
  required Random random,
}) {
  for (final (familiarId, chance) in markDiscoveryChances(
    builder.state,
    skill,
    realm: realm,
    intervalSeconds: intervalSeconds,
  )) {
    if (random.nextDouble() < chance) builder.addSummoningMark(familiarId);
  }
}

/// The summoning marks of [realm] one action of [skill] lasting
/// [intervalSeconds] can find, with each one's chance:
/// (intervalSeconds / ((tier + 1)² × 200)) × equipmentModifier.
///
/// A familiar rolls only while the player has its Summoning level (an
/// abyssal mark needs only its abyssal level, `rollForMark`), its discovery
/// is not blocked (a mark found but no tablet crafted yet), and it is below
/// its highest mark level.
List<(MelvorId familiarId, double chance)> markDiscoveryChances(
  GlobalState state,
  Skill skill, {
  required Realm realm,
  required double intervalSeconds,
}) {
  final familiars = state.registries.summoning.familiarsForSkill(skill);
  if (familiars.isEmpty) return const [];
  final summoningSkill = state.skillState(Skill.summoning);
  final summoning = state.summoning;
  bool levelTooLow(SummoningAction familiar) => realm == Realm.abyssal
      ? summoningSkill.abyssalLevel < familiar.placement.abyssalLevel
      : summoningSkill.skillLevel < familiar.unlockLevel;
  return [
    for (final familiar in familiars)
      if (familiar.placement.realm == realm &&
          !levelTooLow(familiar) &&
          !summoning.isMarkDiscoveryBlocked(familiar.productId) &&
          summoning.markLevel(familiar.productId) < maxMarkLevel)
        (
          familiar.productId,
          markDiscoveryChance(
            actionTimeSeconds: intervalSeconds,
            tier: familiar.tier,
            equipmentModifier: familiarMarkChanceModifier(
              familiarEquipped: state.equipment.hasItemEquipped(
                familiar.productId,
              ),
              skillHasMastery: skill.hasMastery,
            ),
          ),
        ),
  ];
}

/// The chance (0 to 1) a completion of [action] keeps its inputs. In
/// Melvor, preservation chance is capped at 80% by default, modified by
/// skillPreservationCap.
double preservationChance(SkillAction action, ModifierAccessors modifiers) {
  // Alt. Magic never preserves its items (AltMagic.getPreservationChance).
  if (action is AltMagicAction) return 0;
  final chance = modifiers.skillPreservationChance(
    skillId: action.skill.id,
    actionId: action.id.localId,
    categoryId: action.categoryId,
  );
  if (chance <= 0) return 0;
  final cap = 80 + modifiers.skillPreservationCap(skillId: action.skill.id);
  return chance.clamp(0, cap).toDouble() / 100.0;
}

/// Spends [inputs] for one completion of [action], counting them as used;
/// with [preserved] keeps them and counts them as preserved.
void _spendInputs(
  StateUpdateBuilder builder,
  SkillAction action,
  Map<MelvorId, int> inputs, {
  required bool preserved,
}) {
  for (final MapEntry(key: id, value: count) in inputs.entries) {
    if (preserved) {
      builder.stats.addSkill(action.skill, SkillStat.itemsPreserved, count);
    } else {
      builder
        ..removeInventory(
          ItemStack(builder.registries.items.byId(id), count: count),
        )
        ..stats.addSkill(action.skill, SkillStat.itemsUsed, count);
    }
  }
}

/// Rolls the skill preservation chance to determine if inputs are preserved.
/// Returns true if inputs should be preserved (not consumed).
bool _rollPreservation(
  SkillAction action,
  ModifierAccessors modifiers,
  Random random,
) {
  final chance = preservationChance(action, modifiers);
  return chance > 0 && random.nextDouble() < chance;
}

/// The damage a failed pickpocket of [action] deals (Thieving.actionRewards):
/// a roll up to the NPC's max hit, which the player's Normal damage
/// reduction lowers for an NPC in the Melvor realm, rounded down.
@visibleForTesting
int thievingStunDamage(
  GlobalState state,
  ThievingAction action,
  Random random,
) {
  final damage = action.rollDamage(
    random,
    numberMultiplier: state.numberMultiplier,
  );
  if (action.placement.realm != Realm.melvor) return damage;
  final reduction = computePlayerStats(
    state,
    conditionContext: ConditionContext.empty,
  ).damageReduction;
  return (damage * (1 - reduction)).floor();
}

/// Completes a skill action, consuming inputs, adding outputs, and awarding XP.
/// Returns true if the action can repeat (no items were dropped).
bool completeAction(
  StateUpdateBuilder builder,
  SkillAction action, {
  required Random random,
}) {
  final registries = builder.registries;
  final actionState = builder.state.actionState(action.id);
  final selection = actionState.recipeSelection(action);

  // Create modifier provider for preservation, doubling, and XP calculations.
  final modifierProvider = builder.state.skillModifiers(action);

  // Check skill preservation chance (chance to not consume inputs).
  final preserved = _rollPreservation(action, modifierProvider, random);

  if (preserved) {
    _spendInputs(
      builder,
      action,
      builder.state.effectiveInputs(action),
      preserved: true,
    );
  } else {
    if (action is AltMagicAction) {
      builder.runesUsed(modifierProvider, random);
    }
    // Rune preservation keeps an Alt. Magic spell's runes, never the items
    // it converts (AltMagic.action).
    final inputs = switch (action) {
      AltMagicAction()
          when rollRunePreservation(modifierProvider, random, altMagic: true) =>
        builder.state.altMagicItemCosts(action),
      _ => builder.state.effectiveInputs(action),
    };
    _spendInputs(builder, action, inputs, preserved: false);
    // Melvor's CraftingSkill.action consumes the currency costs with the
    // items, so a preserved action keeps both.
    for (final cost in builder.state.effectiveCurrencyCosts(action).costs) {
      builder.addCurrency(cost.currency, -cost.amount);
    }
  }

  // A fishing catch is the fish, junk or a special item; junk is worth less
  // XP, so the roll is made here.
  final fishingCatch = action is FishingAction
      ? fishingCatchChances(action, modifierProvider).roll(random)
      : null;

  // Roll drops with doubling applied (using recipe for output multiplier)
  var canRepeatAction = rollAndCollectDrops(
    builder,
    action,
    modifierProvider,
    random,
    selection,
    fishingCatch: fishingCatch,
  );
  if (action is AltMagicAction &&
      !addAltMagicProduct(builder, action, modifierProvider, random)) {
    canRepeatAction = false;
  }

  final perAction = _xpPerActionCached(
    builder,
    action,
    modifierProvider,
    baseXp: action is AltMagicAction
        ? builder.state.altMagicBaseXp(action)
        : null,
  );

  builder.addActionXp(
    action,
    fishingCatch == FishingCatch.junk
        ? junkCatchXp(perAction, modifierProvider)
        : perAction,
  );

  // Barbarian Fishing: a fish or special catch also trains Strength, after
  // Strength's own XP modifiers (Fishing.actionRewards,
  // rewards.addXP(game.strength)).
  if (action is FishingAction &&
      action.strengthXP > 0 &&
      fishingCatch != FishingCatch.junk) {
    builder.addModifiedSkillXp(
      Skill.strength,
      action.strengthXP.toDouble(),
      modifierProvider,
    );
  }

  if (action.skill == Skill.woodcutting) {
    _addWoodcuttingXpToFiremaking(builder, action, modifierProvider);
  }

  if (action is FiremakingAction) {
    final earned = firemakingLogCurrency(
      modifierProvider,
      action,
      registries.items.byId(action.logId),
    );
    if (earned.amount > 0) builder.addCurrency(earned.currency, earned.amount);
  }

  // Roll for summoning mark discovery
  _rollMarkDiscovery(builder, action, random, modifiers: modifierProvider);
  _onActionCompleted(builder, action, random, modifiers: modifierProvider);

  // Mark tablet as crafted when completing a summoning action
  // This unblocks further mark discovery for that familiar.
  if (action is SummoningAction) {
    builder.markTabletCrafted(action.productId);
  }

  // Apply mining swing damage/depletion. Depletion does not short-circuit
  // here; _processMiningForeground handles the respawn wait.
  if (action is MiningAction) {
    _completeMiningSwing(builder, action, modifierProvider, random);
  }
  if (action is AstrologyAction) {
    rollForMeteorite(builder, action, modifierProvider, random);
    rollForStarfall(builder, action, modifierProvider, random);
  }

  return canRepeatAction;
}

// ============================================================================
// Main Tick Processing - New Architecture
// ============================================================================

/// Result of processing a foreground action for one iteration.
enum ForegroundResult {
  /// Action is still in progress, more ticks can be applied.
  continued,

  /// Action ended (no inputs, inventory full, player died, etc.).
  stopped,
}

/// Handles skill action completion, dispatching to skill-specific handlers
/// via switch expression on action type.
ForegroundResult _completeSkillAction(
  StateUpdateBuilder builder,
  SkillAction action,
  Random random,
) {
  builder.stats.addSkill(action.skill, SkillStat.actions, 1);
  return switch (action) {
    ThievingAction() => _completeThievingForeground(builder, action, random),
    DigSite() => _completeExcavationForeground(builder, action, random),
    MapUpgradeAction() => _completeMapUpgradeForeground(
      builder,
      action,
      random,
    ),
    SurveyAction() => _completeSurveyForeground(builder, action, random),
    HarvestingVein() => _completeHarvestingForeground(builder, action, random),
    CookingAction() => _completeCookingForeground(builder, action, random),
    _ => _completeGenericSkillAction(builder, action, random),
  };
}

/// Handles thieving completion with unique stun/death mechanics.
ForegroundResult _completeThievingForeground(
  StateUpdateBuilder builder,
  ThievingAction action,
  Random random,
) {
  // A weapon swap mid-action can leave the NPC out of reach (Melvor:
  // `Thieving.preAction` stops on the wrong damage type).
  if (!action.allowsDamageType(builder.state.playerDamageType)) {
    builder.stopAction(ActionStopReason.wrongDamageType);
    return ForegroundResult.stopped;
  }
  final outcome = completeThievingAction(builder, action, random);
  if (outcome == ThievingOutcome.died) {
    builder.stopAction(ActionStopReason.playerDied);
    return ForegroundResult.stopped;
  }

  // Marks, pets and relics come only with a successful pickpocket
  // (Thieving.actionRewards calls addCommonRewards on success); charges
  // are spent either way.
  final succeeded = outcome == ThievingOutcome.succeeded;
  if (succeeded) _rollMarkDiscovery(builder, action, random);
  _onActionCompleted(builder, action, random, rewarded: succeeded);

  if (builder.state.isStunned) {
    // Failed - leave at remainingTicks=0. The foreground will handle
    // the stun countdown and restart the action when it clears.
    return ForegroundResult.continued;
  }
  return _restartOrStop(builder, action, true, random);
}

/// Handles a Cartography map upgrade: paid, preserved and rewarded like any
/// action (its cost is the map's tier's, see `effectiveInputs`), then the
/// map gains an upgrade action. It stops when no map is left to improve.
ForegroundResult _completeMapUpgradeForeground(
  StateUpdateBuilder builder,
  MapUpgradeAction action,
  Random random,
) {
  final canRepeat = completeAction(builder, action, random: random);
  completeMapUpgrade(builder, action, random);
  return _restartOrStop(builder, action, canRepeat, random);
}

/// Adds one upgrade action to the map [action] upgrades
/// (`DigSiteMap.addUpgradeAction`). A map reaching its best tier hands the
/// upgrades to the site's first map that can still improve
/// (`Cartography.mapUpgradeAction`).
void completeMapUpgrade(
  StateUpdateBuilder builder,
  MapUpgradeAction action,
  Random random,
) {
  final site = action.site;
  final siteId = site.id.localId;
  final siteState = builder.state.archaeology.digSite(siteId);
  final index = siteState.effectiveUpgradeMapIndex!;
  final modifiers = builder.state.skillModifiers(action);
  final upgraded = siteState.maps[index].upgraded(
    random,
    chargeBonusPercent: modifiers.mapUpgradeActions,
  );
  var updated = siteState.replacingMap(index, upgraded);
  if (upgraded.atMaxTier) {
    final next = updated.maps.indexWhere((map) => !map.atMaxTier);
    if (next != -1) updated = updated.selectingUpgradeMap(next);
  }
  builder.setArchaeology(
    builder.state.archaeology.withDigSite(siteId, updated),
  );
}

/// Handles a Cartography survey of one hex, stopping when nothing is
/// left that the player can survey.
ForegroundResult _completeSurveyForeground(
  StateUpdateBuilder builder,
  SurveyAction action,
  Random random,
) {
  final canRepeat = completeSurvey(builder, action, random);
  _onActionCompleted(builder, action, random);
  return _restartOrStop(builder, action, canRepeat, random);
}

/// Surveys the next hex (`Cartography.surveyHex`): one survey XP for the
/// hex, Cartography XP by its level, and a hex that can improve no further
/// leaves the survey queue. Fully surveying Melvor's map gives the Hex pet,
/// and mastering a hex may earn the map's mastery bonuses. Returns false
/// when a reward didn't fit.
bool completeSurvey(
  StateUpdateBuilder builder,
  SurveyAction action,
  Random random,
) {
  final state = builder.state;
  final map = state.activeWorldMap!;
  final progress = state.worldMapProgress(map);
  final hex = state.nextSurveyHex(progress);
  if (hex == null) return true;
  // Melvor scales the hex's survey XP by cartographySurveyXP, which no
  // data grants.
  final after = WorldMapProgress(map, progress.surveyed(hex, baseHexSurveyXp));
  final modifiers = state.skillModifiers(action);
  final perAction = _xpPerActionCached(
    builder,
    action,
    modifiers,
    baseXp: surveySkillXp(hex, fullySurveyed: after.isFullySurveyed(hex)),
  );
  builder.addSkillXp(action.skill, perAction.xp);
  var cartography = state.cartography.withMap(map.id, after.state);
  if (after.isMaxLevel(hex) && cartography.surveyQueue.contains(hex.index)) {
    cartography = cartography.withSurveyQueue([
      for (final index in cartography.surveyQueue)
        if (index != hex.index) index,
    ]);
  }
  // Cartography.onMapFullSurvey and checkForHexPetUnlock.
  if (map.id == melvorWorldMapId &&
      !progress.isFullySurveyed(hex) &&
      after.isFullySurveyed(hex) &&
      after.isMapSurveyed) {
    builder.unlockPet(hexPetId);
  }
  if (!progress.isMastered(hex) && after.isMastered(hex)) {
    final bonuses = cartography.bonuses;
    final earned = bonuses.masteryBonusesEarnedOn(map.id);
    final due = masteryBonusesDue(
      map,
      earned: earned,
      mastered: after.masteredCount,
    ).toList();
    // Cartography.awardMasteryBonus: items go to the bank regardless of
    // space.
    for (final bonus in due) {
      for (final MapEntry(key: id, value: count) in bonus.items.entries) {
        builder.addInventoryIgnoringSpace(
          ItemStack(state.registries.items.byId(id), count: count),
        );
      }
      bonus.petIds.forEach(builder.unlockPet);
    }
    if (due.isNotEmpty) {
      cartography = cartography.withBonuses(
        bonuses.earningMasteryBonuses(map.id, earned + due.length),
      );
    }
  }
  builder.setCartography(cartography);
  final fit = rollAndCollectDrops(
    builder,
    action,
    modifiers,
    random,
    const NoSelectedRecipe(),
  );
  if (cartography.exploration != null) builder.advanceExploration(random);
  return fit;
}

/// Handles an Archaeology excavation, which spends a map charge and may
/// leave the site without a usable map or tool.
ForegroundResult _completeExcavationForeground(
  StateUpdateBuilder builder,
  DigSite site,
  Random random,
) {
  final (:allItemsAdded, :foundArtefact) = completeExcavation(
    builder,
    site,
    random,
  );
  _rollMarkDiscovery(builder, site, random);
  _onActionCompleted(builder, site, random, foundArtefact: foundArtefact);
  return _restartOrStop(builder, site, allItemsAdded, random);
}

ForegroundResult _completeHarvestingForeground(
  StateUpdateBuilder builder,
  HarvestingVein vein,
  Random random,
) {
  final canRepeat = completeHarvest(builder, vein, random);
  _rollMarkDiscovery(builder, vein, random);
  _onActionCompleted(builder, vein, random);
  return _restartOrStop(builder, vein, canRepeat, random);
}

/// Completes one harvest of [vein] (`Harvesting.actionRewards`,
/// `postAction`). A harvest whose product needs more intensity yields
/// nothing and grants no XP, but still builds intensity. Returns false if
/// an item did not fit in the bank.
bool completeHarvest(
  StateUpdateBuilder builder,
  HarvestingVein vein,
  Random random,
) {
  final state = builder.state;
  final items = builder.registries.items;
  final modifiers = state.harvestingModifiers(vein);
  final maximum = state.veinMaxIntensity(vein);
  final intensity = state.veinIntensity(vein);
  final impDevil = ImpDevilResult.roll(modifiers, random);
  if (impDevil == ImpDevilResult.abyssalPieces) {
    final level = state.skillState(Skill.harvesting).skillLevel;
    builder.addCurrency(
      Currency.abyssalPieces,
      skillCurrencyReward(
        modifiers,
        vein,
        2 * level,
        currency: Currency.abyssalPieces,
      ),
    );
  }
  final roll = rollHarvest(
    vein,
    intensity: intensity,
    maximum: maximum,
    modifiers: modifiers,
    random: random,
  );
  final itemMultiplier = impDevil.itemMultiplier;
  var canRepeat = true;
  if (roll.quantity > 0) {
    final quantity = roll.quantity * itemMultiplier;
    if (quantity > 0) {
      canRepeat = builder.addInventory(
        ItemStack(items.byId(roll.product.itemId), count: quantity),
      );
    }
    // Rare drops and mastery tokens (`addCommonRewards`).
    canRepeat &= rollAndCollectDrops(
      builder,
      vein,
      modifiers,
      random,
      const NoSelectedRecipe(),
    );
    builder
      ..addActionXp(vein, _xpPerActionCached(builder, vein, modifiers))
      ..consumeSummonChargesForSkill(vein, random);
  }
  if (roll.unique && itemMultiplier > 0) {
    canRepeat &= builder.addInventory(
      ItemStack(
        items.byId(vein.uniqueProductId),
        count: vein.uniqueProductQuantity * itemMultiplier,
      ),
    );
  }
  // currencyFromHarvestingChanceBasedOnLevel: per currency, a chance of 50
  // per abyssal level of the vein, after the skill's currency modifiers.
  for (final currency in Currency.values) {
    final chance = modifiers.currencyFromHarvestingChanceBasedOnLevel(
      currency: currency,
    );
    if (chance <= 0 || random.nextDouble() * 100 >= chance) continue;
    builder.addCurrency(
      currency,
      skillCurrencyReward(
        modifiers,
        vein,
        50 * vein.placement.abyssalLevel,
        currency: currency,
      ),
    );
  }
  builder.setHarvesting(
    builder.state.harvesting.withIntensity(
      vein.id.localId,
      intensityAfterHarvest(
        intensity,
        maximum: maximum,
        modifiers: modifiers,
        random: random,
      ),
    ),
  );
  return canRepeat;
}

/// Completes one excavation of [site] (`Archaeology.actionRewards`,
/// `consumeMapCharge`): picks one of the chosen tools at random, rolls for
/// an artefact of its size, and spends a charge of the selected map unless
/// it is preserved. Returns whether every found item fit in the bank and
/// whether an artefact was found.
({bool allItemsAdded, bool foundArtefact}) completeExcavation(
  StateUpdateBuilder builder,
  DigSite site,
  Random random,
) {
  final registries = builder.registries;
  final siteId = site.id.localId;
  final siteState = builder.state.archaeology.digSite(siteId);
  final mapIndex = siteState.selectedMapIndex!;
  final map = siteState.maps[mapIndex];
  final modifiers = builder.state.skillModifiers(site);

  final tools = [
    for (final size in ArtefactSize.values)
      if (siteState.selectedTools.contains(size)) size,
  ];
  final size = tools[random.nextInt(tools.length)];
  final chance = artefactChancePercent(
    toolLevel: size.toolLevel(modifiers),
    value: effectiveArtefactValue(map, size, site, modifiers),
  );
  final table = site.artefactTable(size);

  var allItemsAdded = true;
  // Melvor counts the find whenever the chance roll succeeds
  // (Archaeology.actionRewards sets artifactFound).
  final foundArtefact = table != null && random.nextDouble() * 100 < chance;
  if (foundArtefact) {
    var stack = table.roll(registries.items, random);
    final paid = productBasedCurrency(modifiers, site, stack.item);
    if (paid != null) builder.addCurrency(paid.currency, paid.amount);
    if (random.nextDouble() < site.doublingChance(modifiers)) {
      stack = ItemStack(stack.item, count: stack.count * 2);
    }
    stack = withConsumablesDoubled(stack, modifiers);
    if (!builder.addSkillProduct(site.skill, stack)) allItemsAdded = false;
    builder.addActionXp(site, _xpPerActionCached(builder, site, modifiers));
    // Rare drops and mastery tokens come with a find
    // (`Skill.addCommonRewards`); the site itself has no fixed outputs.
    if (!rollAndCollectDrops(
      builder,
      site,
      modifiers,
      random,
      const NoSelectedRecipe(),
    )) {
      allItemsAdded = false;
    }
  } else {
    if (random.nextInt(100) < archaeologyBonesChance) {
      final bones = registries.items.byId(archaeologyBonesId);
      if (!builder.addInventory(ItemStack(bones, count: 1))) {
        allItemsAdded = false;
      }
    }
    final perAction = _xpPerActionCached(
      builder,
      site,
      modifiers,
      baseXp: site.noArtefactXp,
    );
    builder.addSkillXp(site.skill, perAction.xp);
    final gpPerLevel = modifiers.flatCurrencyGainPerArchaeologyLevelNoArtefact(
      currency: Currency.gp,
    );
    if (gpPerLevel > 0) {
      final level = builder.state.skillState(site.skill).skillLevel;
      builder.addCurrency(Currency.gp, gpPerLevel * level);
    }
  }

  // Melvor also preserves the charge under archaeologyVeryRareMapPreservation,
  // which no data grants yet (#439).
  final preserveChance =
      (modifiers.bypassGlobalPreservationChance +
              modifiers.mapChargePreservationChance(actionId: siteId))
          .clamp(0, maxMapChargePreservationChance);
  final preserved = random.nextDouble() * 100 < preserveChance;
  if (!preserved) {
    builder.setArchaeology(
      builder.state.archaeology.withDigSite(
        siteId,
        siteState.replacingMap(mapIndex, map.usingCharge()),
      ),
    );
  }
  return (allItemsAdded: allItemsAdded, foundArtefact: foundArtefact);
}

/// Handles cooking completion with success/fail mechanics.
ForegroundResult _completeCookingForeground(
  StateUpdateBuilder builder,
  CookingAction action,
  Random random,
) {
  final cooked = completeCookingAction(
    builder,
    action,
    random,
    isPassive: false,
  );

  // Melvor's addCommonRewards (marks, pets) runs only for a successful cook.
  if (cooked) _rollMarkDiscovery(builder, action, random);
  _onActionCompleted(builder, action, random, rewarded: cooked);

  return _restartOrStop(builder, action, true, random);
}

/// Handles generic skill completion (woodcutting, fishing, etc.).
ForegroundResult _completeGenericSkillAction(
  StateUpdateBuilder builder,
  SkillAction action,
  Random random,
) {
  final canRepeat = completeAction(builder, action, random: random);

  // Multi-tree woodcutting: also complete the secondary tree
  final activity = builder.state.activeActivity;
  if (canRepeat &&
      activity is SkillActivity &&
      activity.secondaryActionId != null &&
      action.skill == Skill.woodcutting) {
    _completeSecondaryWoodcutting(builder, activity, action, random);
  }

  return _restartOrStop(builder, action, canRepeat, random);
}

/// How many of [tree]'s cuts one Multi-Tree action is worth: the action's
/// interval (the slowest active tree's) over the tree's own, at least 1 and
/// fractional (Melvor: `Woodcutting.getTreeMultiplier`).
double woodcuttingTreeMultiplier(
  GlobalState state,
  SkillAction tree,
  SkillAction slowest,
) {
  final treeTicks = state.meanDurationWithModifiers(tree);
  final actionTicks = state.meanDurationWithModifiers(slowest);
  return treeTicks < actionTicks ? actionTicks / treeTicks : 1;
}

/// Rewards the faster tree of a Multi-Tree action, which the slower
/// [primaryAction]'s completion already ran for (Melvor:
/// `Woodcutting.actionRewards`, each active tree in turn).
///
/// The tree gets what Melvor gives every tree: its logs with the primary
/// quantity modifiers, times the tree multiplier and floored; their sale
/// currency, arrow shafts and the items based on the logs cut; XP, abyssal
/// XP and Firemaking's share of [woodcuttingTreeMultiplier] cuts; and
/// mastery XP for the action's interval. Random products are rolled once
/// per action, so only nests the primary tree cannot give roll here.
/// Rare drops, mastery tokens, marks, pets and charges are once per action
/// and came with the primary.
void _completeSecondaryWoodcutting(
  StateUpdateBuilder builder,
  SkillActivity activity,
  SkillAction primaryAction,
  Random random,
) {
  final state = builder.state;
  final tree = builder.registries.actionById(
    ActionId(activity.skill.id, activity.secondaryActionId!),
  );
  if (tree is! WoodcuttingTree || primaryAction is! WoodcuttingTree) return;
  final multiplier = woodcuttingTreeMultiplier(state, tree, primaryAction);
  final modifiers = state.skillModifiers(tree);
  final items = builder.registries.items;

  void give(ItemStack? stack) {
    if (stack == null || stack.count <= 0) return;
    builder.addSkillProduct(tree.skill, stack);
  }

  // The logs: Skill.modifyPrimaryProductQuantity, then the multiplier.
  final primaryQuantity = PrimaryQuantityModifiers(modifiers, tree);
  final flatBonus = modifiers
      .flatBasePrimaryProductQuantity(
        skillId: tree.skill.id,
        actionId: tree.id.localId,
        categoryId: tree.categoryId,
      )
      .floor();
  var logs = primaryQuantity.beforeDoubling(1 + flatBonus, random);
  final doubling = itemDoublingChance(tree, modifiers);
  if (doubling > 0 && random.nextDouble() < doubling) logs *= 2;
  logs *= tree.itemMultiplier(modifiers);
  logs = (primaryQuantity.afterDoubling(logs, random) * multiplier).floor();
  final logItem = items.byId(tree.productId);
  give(ItemStack(logItem, count: logs));
  if (logs > 0) {
    if (productBasedCurrency(modifiers, tree, logItem) case final paid?) {
      builder.addCurrency(paid.currency, paid.amount);
    }
  }
  give(woodcuttingArrowShafts(builder, tree, modifiers, random));
  rollItemsBasedOnPrimaryQuantity(builder, tree, modifiers, random, logs);

  // Nests the primary tree does not roll for.
  final primaryNests = {for (final d in primaryAction.randomProducts) d.itemId};
  for (final nest in tree.randomProducts) {
    if (primaryNests.contains(nest.itemId)) continue;
    if (random.nextDouble() >= randomProductRate(nest, tree, modifiers)) {
      continue;
    }
    final stack = nest.toItemStack(items);
    give(
      applyNestJewelry(
        builder,
        ItemStack(
          stack.item,
          count: randomProductQuantity(modifiers, tree, stack),
        ),
        modifiers,
        random,
      ),
    );
  }

  // XP for [multiplier] cuts; mastery XP for the slowest tree's modified
  // interval (Woodcutting.addMasteryXPReward, masteryModifiedInterval).
  final xpPercent = skillXpModifierPercent(modifiers, tree.skill);
  final xp = tree.xp > 0 ? _modifiedXp(tree.xp * multiplier, xpPercent) : 0.0;
  final masteryXp = state.masteryXpPerAction(
    tree,
    modifiers: modifiers,
    actionTime: state.masteryIntervalSeconds(primaryAction),
  );
  builder
    ..addActionXp(
      tree,
      XpPerAction(
        xp: xp,
        masteryXp: masteryXp,
        masteryPoolXp: masteryPoolXpForMasteryXp(
          masteryXp,
          skillLevel: state.skillState(tree.skill).skillLevel,
        ),
      ),
    )
    ..addModifiedSkillAbyssalXp(
      tree.skill,
      tree.placement.abyssalXp * multiplier,
      modifiers,
    );
  _addWoodcuttingXpToFiremaking(builder, tree, modifiers, times: multiplier);
}

/// The share of cutting [tree] [times] that Firemaking also earns
/// (Melvor: `Woodcutting.actionRewards`):
///
/// - woodcuttingXPAddedAsFiremakingXP: [firemakingXpPerCut] per cut.
/// - woodcuttingAXPAddedAsFiremakingAXP: that percent of the tree's base
///   abyssal XP, as Firemaking abyssal XP after Firemaking's abyssal XP
///   modifiers.
void _addWoodcuttingXpToFiremaking(
  StateUpdateBuilder builder,
  SkillAction tree,
  ModifierAccessors modifiers, {
  num times = 1,
}) {
  final fmXp = firemakingXpPerCut(tree, modifiers) * times;
  if (fmXp > 0) builder.addSkillXp(Skill.firemaking, fmXp);
  final abyssalPercent = modifiers.woodcuttingAXPAddedAsFiremakingAXP;
  final baseAbyssalXp = tree.placement.abyssalXp;
  if (abyssalPercent > 0 && baseAbyssalXp > 0) {
    builder.addModifiedSkillAbyssalXp(
      Skill.firemaking,
      baseAbyssalXp * times * abyssalPercent / 100,
      modifiers,
    );
  }
}

/// Restarts the action if it can repeat, otherwise stops with the
/// appropriate reason. [canRepeat] is false when the bank had no room for
/// an output; [GameplaySetting.continueIfBankFull] keeps going anyway
/// (`Skill.addActionRewards`).
ForegroundResult _restartOrStop(
  StateUpdateBuilder builder,
  SkillAction action,
  bool canRepeat,
  Random random,
) {
  final keepGoing =
      canRepeat || builder.state.settings[GameplaySetting.continueIfBankFull];
  if (keepGoing && builder.state.canStartAction(action)) {
    builder.restartCurrentAction(action, random: random);
    return ForegroundResult.continued;
  }

  final stopReason = !canRepeat
      ? ActionStopReason.inventoryFull
      : ActionStopReason.outOfInputs;
  builder.stopAction(stopReason);
  return ForegroundResult.stopped;
}

/// Processes one iteration of a SkillAction foreground.
/// Returns how many ticks were consumed and whether to continue.
(ForegroundResult, Tick) _processSkillForeground(
  StateUpdateBuilder builder,
  SkillAction action,
  Tick ticksAvailable,
  Random random,
) {
  var currentActivity = builder.state.activeActivity;
  if (currentActivity == null) {
    return (ForegroundResult.stopped, 0);
  }

  // If stunned, consume stun ticks in the foreground (stun blocks the
  // foreground action, so the foreground owns the countdown).
  if (builder.state.isStunned) {
    final stunRemaining = builder.state.stunned.ticksRemaining;
    final ticksForStun = min(ticksAvailable, stunRemaining);
    builder.setStunned(builder.state.stunned.applyTicks(ticksForStun));

    // If still stunned, return ticks consumed so far.
    if (builder.state.isStunned) {
      return (ForegroundResult.continued, ticksForStun);
    }

    // Stun just cleared. Restart the action if it was waiting
    // (remainingTicks=0 from completing before the stun), unless the
    // player chose to stop thieving on a stun (Thieving.stunned).
    if (currentActivity.remainingTicks == 0) {
      if (action is ThievingAction &&
          !builder.state.settings[GameplaySetting.continueThievingOnStun]) {
        builder.stopAction(ActionStopReason.stunned);
        return (ForegroundResult.stopped, ticksForStun);
      }
      builder.restartCurrentAction(action, random: random);
      currentActivity = builder.state.activeActivity;
    }
    if (currentActivity == null) {
      throw StateError('Active activity is null after stun cleared');
    }

    // Continue processing with any remaining ticks after stun.
    final ticksAfterStun = ticksAvailable - ticksForStun;
    if (ticksAfterStun <= 0) {
      return (ForegroundResult.continued, ticksForStun);
    }

    // Process the action with remaining ticks.
    final ticksToApply = min(ticksAfterStun, currentActivity.remainingTicks);
    final newRemainingTicks = currentActivity.remainingTicks - ticksToApply;
    builder
      ..setActionProgress(action, remainingTicks: newRemainingTicks)
      ..addActionTicks(action.id, ticksToApply);

    if (action is CookingAction) {
      _applyPassiveCookingTicks(builder, ticksToApply, action.id, random);
    }

    if (newRemainingTicks <= 0) {
      final result = _completeSkillAction(builder, action, random);
      return (result, ticksForStun + ticksToApply);
    }

    return (ForegroundResult.continued, ticksForStun + ticksToApply);
  }

  // If action completed (remainingTicks=0), restart it.
  if (currentActivity.remainingTicks == 0) {
    builder.restartCurrentAction(action, random: random);
    currentActivity = builder.state.activeActivity;
  }
  if (currentActivity == null) {
    throw StateError('Active activity is null');
  }

  // Resolve a stretch of identical completions in one step where the skill
  // supports it (logic/doc/batching.md).
  if (builder.batchCompletions) {
    final ticksUsed = batchCompletions(builder, action, ticksAvailable, random);
    if (ticksUsed > 0) return (ForegroundResult.continued, ticksUsed);
  }

  // Process action progress
  final ticksToApply = min(ticksAvailable, currentActivity.remainingTicks);
  final newRemainingTicks = currentActivity.remainingTicks - ticksToApply;
  builder
    ..setActionProgress(action, remainingTicks: newRemainingTicks)
    ..addActionTicks(action.id, ticksToApply);

  // For cooking, process passive cooking areas continuously (not just at
  // completion). This ensures passive cooking completes at the right time
  // even if the passive duration doesn't align with active completion events.
  if (action is CookingAction) {
    _applyPassiveCookingTicks(builder, ticksToApply, action.id, random);
  }

  if (newRemainingTicks <= 0) {
    // Action completed - dispatch to skill-specific completion handler
    final result = _completeSkillAction(builder, action, random);
    return (result, ticksToApply);
  }

  // Action still in progress
  return (ForegroundResult.continued, ticksToApply);
}

/// Adds `base(currency)` of each currency through the combat currency
/// modifiers ([combatCurrencyReward], CombatManager.addCurrency).
void payCombatCurrencies(
  StateUpdateBuilder builder,
  ModifierAccessors modifiers,
  num Function(Currency currency) base,
) {
  for (final currency in Currency.values) {
    final amount = base(currency);
    if (amount <= 0) continue;
    final reward = combatCurrencyReward(modifiers, currency, amount);
    if (reward > 0) builder.addCurrency(currency, reward);
  }
}

/// `currencyGainBasedOnSummonDamage`: a percent of the displayed damage a
/// familiar's attack dealt, as currency (Player.rewardCurrencyForSummonDamage).
/// A familiar's hit of [damage] (after the combat triangle) against a
/// barrier (Player.applySummonDamageModifiers): `barrierSummonDamage`
/// percent more, then [numberMultiplier] times `flatBarrierSummonDamage`
/// and the [combatType]'s flat bonus. (Melvor also adds
/// `barrierSummonDamageIfSlayerTask` on a task, but nothing grants it.)
int familiarBarrierDamage(
  int damage,
  ModifierAccessors modifiers, {
  required CombatType combatType,
  required int numberMultiplier,
}) {
  final percent = modifiers.barrierSummonDamage;
  final flat =
      modifiers.flatBarrierSummonDamage +
      switch (combatType) {
        CombatType.melee => modifiers.flatBarrierSummonDamageMelee,
        CombatType.ranged => modifiers.flatBarrierSummonDamageRanged,
        CombatType.magic => modifiers.flatBarrierSummonDamageMagic,
      };
  return (damage * (1 + percent / 100) + flat * numberMultiplier).floor();
}

/// What a familiar's [damage] to a barrier pays the player
/// (Player.rewardForSummonDamage): `currencyGainBasedOnBarrierDamage`
/// percent of the displayed damage in each currency, and 0.67 Summoning
/// XP per displayed point (Player.rewardXPForSummonBarrierDamage).
void _rewardForSummonBarrierDamage(
  StateUpdateBuilder builder,
  ModifierProvider modifiers,
  int damage,
) {
  if (damage <= 0) return;
  final displayed = damage / builder.state.numberMultiplier;
  const name = 'currencyGainBasedOnBarrierDamage';
  if (modifiers.anyCurrencyModifier(name) != 0) {
    payCombatCurrencies(
      builder,
      modifiers,
      (currency) =>
          displayed * modifiers.currencyModifier(name, currency) / 100,
    );
  }
  final percent = skillXpModifierPercent(modifiers, Skill.summoning);
  builder.addSkillXp(Skill.summoning, displayed * 0.67 * (1 + percent / 100));
}

void _rewardCurrencyForSummonDamage(
  StateUpdateBuilder builder,
  ModifierProvider modifiers,
  int damage,
) {
  const name = 'currencyGainBasedOnSummonDamage';
  if (damage <= 0 || modifiers.anyCurrencyModifier(name) == 0) return;
  payCombatCurrencies(
    builder,
    modifiers,
    (currency) =>
        damage /
        builder.state.numberMultiplier *
        modifiers.currencyModifier(name, currency) /
        100,
  );
}

/// What a hit that lands on [monster] pays the player (Player.onHit):
/// `flatCurrencyGainOnEnemyHit` every hit; on the attack's [firstHit],
/// `flatCurrencyGainOnEnemyHitBasedOnCombatLevel` per monster combat level;
/// [onSlayerTask], `flatCurrencyGainOnHitOnSlayerTask` per point of the
/// monster's gear resistance to the entry's damage type. Each currency goes
/// through the combat currency modifiers (CombatManager.addCurrency). Then,
/// on the [firstHit], `healingOnHitBasedOnTargetResistance` heals that many
/// tenths of a hit point per point of the monster's gear resistance.
void _playerOnHit(
  StateUpdateBuilder builder,
  ModifierProvider modifiers,
  CombatAction monster, {
  required bool firstHit,
  required bool onSlayerTask,
}) {
  final resistances = monster.equipmentStats.resistances;
  bool has(String name) => modifiers.anyCurrencyModifier(name) != 0;
  final perHit = has('flatCurrencyGainOnEnemyHit');
  final perLevel =
      firstHit && has('flatCurrencyGainOnEnemyHitBasedOnCombatLevel');
  final perResistance =
      onSlayerTask &&
      resistances.isNotEmpty &&
      has('flatCurrencyGainOnHitOnSlayerTask');
  if (perHit || perLevel || perResistance) {
    payCombatCurrencies(builder, modifiers, (currency) {
      num of(String name, [DamageType type = DamageType.normal]) =>
          modifiers.currencyModifier(name, currency, damageType: type);
      var base = of('flatCurrencyGainOnEnemyHit');
      if (perLevel) {
        base +=
            of('flatCurrencyGainOnEnemyHitBasedOnCombatLevel') *
            monster.combatLevel;
      }
      if (perResistance) {
        for (final MapEntry(key: type, value: resistance)
            in resistances.entries) {
          base += of('flatCurrencyGainOnHitOnSlayerTask', type) * resistance;
        }
      }
      return base;
    });
  }
  if (!firstHit || resistances.isEmpty) return;
  var healing = 0.0;
  for (final MapEntry(key: type, value: resistance) in resistances.entries) {
    healing +=
        modifiers.damageTypeModifier(
          'healingOnHitBasedOnTargetResistance',
          type,
        ) *
        builder.state.numberMultiplier *
        resistance /
        100;
  }
  final amount = healing.floor();
  if (amount > 0) builder.setHealth(builder.state.health.heal(amount));
}

/// The player takes [damage] outside an enemy attack (reflected or
/// self-inflicted; Player.damage): hit points, then
/// `damageTakenAddedAsPrayerPoints`.
void _damagePlayer(
  StateUpdateBuilder builder,
  ModifierAccessors modifiers,
  int damage,
) {
  if (damage <= 0) return;
  builder
    ..setHealth(builder.state.health.takeDamage(damage))
    ..addPrayerPoints(
      CombatCalculator.prayerPointsForDamageTaken(
        damage,
        modifiers.damageTakenAddedAsPrayerPoints,
        numberMultiplier: builder.state.numberMultiplier,
      ),
    );
}

/// Heals the player by an attack's lifesteal and pays
/// `currencyGainFromLifesteal`: that percent of the displayed HP healed, in
/// each currency, through the combat currency modifiers (Player.lifesteal).
/// [damage] is what the hit took off the monster, capped at its hit points
/// (Character.clampDamageValue);
/// [attackLifesteal] is a special attack's own lifesteal percent.
void _playerLifesteal(
  StateUpdateBuilder builder,
  ModifierProvider modifiers,
  CombatType attackType, {
  required int damage,
  required int targetHp,
  required bool targetCursed,
  num attackLifesteal = 0,
}) {
  final amount = CombatCalculator.attackLifesteal(
    modifiers.getModifier,
    attackType,
    damage,
    targetHp: targetHp,
    targetCursed: targetCursed,
    attackLifesteal: attackLifesteal,
  );
  final health = builder.state.health;
  final healed = min(amount, health.lostHp);
  if (healed <= 0) return;
  builder.setHealth(health.heal(healed));
  if (modifiers.anyCurrencyModifier('currencyGainFromLifesteal') == 0) return;
  payCombatCurrencies(
    builder,
    modifiers,
    (currency) =>
        healed /
        builder.state.numberMultiplier *
        modifiers.currencyGainFromLifesteal(currency: currency) /
        100,
  );
}

/// Grants the XP a player attack dealing [damage] earns
/// (Player.rewardXPAndPetsForDamage): the attack style's skills and
/// Hitpoints, and Prayer for active prayers. Abyssal damage trains abyssal
/// XP instead, and Eternal damage trains neither. Prayer XP comes from
/// the active standard prayers, or with Abyssal damage, abyssal Prayer XP
/// from the active abyssal prayers.
void _grantCombatXp(
  StateUpdateBuilder builder,
  int damage,
  ModifierAccessors modifiers, {
  required bool firstHit,
}) {
  final state = builder.state;
  final damageType = state.playerDamageType;
  final grants = CombatXpGrant.fromDamage(
    damage,
    state.attackStyle,
    numberMultiplier: state.numberMultiplier,
  ).xpGrants;
  for (final MapEntry(key: skill, value: xp) in grants.entries) {
    switch (damageType) {
      case DamageType.normal || DamageType.pure:
        builder.addModifiedSkillXp(skill, xp, modifiers);
      case DamageType.abyssal:
        builder.addModifiedSkillAbyssalXp(skill, xp, modifiers);
      case DamageType.eternal:
        break;
    }
  }
  // Prayer XP comes from an attack's first hit only
  // (Player.rewardXPAndPetsForDamage).
  if (!firstHit) return;
  final prayers = builder.registries.prayers;
  if (damageType == DamageType.abyssal) {
    builder.addModifiedSkillAbyssalXp(
      Skill.prayer,
      state.prayer.abyssalXpForDamage(
        damage,
        prayers,
        numberMultiplier: state.numberMultiplier,
      ),
      modifiers,
    );
  } else {
    builder.addModifiedSkillXp(
      Skill.prayer,
      state.prayer.xpForDamage(
        damage,
        prayers,
        numberMultiplier: state.numberMultiplier,
      ),
      modifiers,
    );
  }
}

/// Rolls the summoning marks, pets and Ancient Relics of every skill a
/// damaging player attack trains (Player.rewardXPAndPetsForDamage): the
/// attack style's skills and Hitpoints, Prayer while a prayer is active,
/// Slayer on a slayer task, and Corruption (marks and pets only) against a
/// [targetCorrupted] monster when the game has Corruption, each with the
/// player's attack interval.
void _rollCombatMarksAndPets(
  StateUpdateBuilder builder,
  int damage, {
  required double intervalSeconds,
  required bool onSlayerTask,
  required ModifierAccessors modifiers,
  required bool targetCorrupted,
  required Random random,
}) {
  final state = builder.state;
  final skills = [
    ...CombatXpGrant.fromDamage(
      damage,
      state.attackStyle,
      numberMultiplier: state.numberMultiplier,
    ).xpGrants.keys,
    if (state.activePrayers.isNotEmpty) Skill.prayer,
    if (onSlayerTask) Skill.slayer,
    if (targetCorrupted && state.registries.hasSkill(Skill.corruption))
      Skill.corruption,
  ];
  // Marks and relics roll in the fight's area realm (manager.areaRealm).
  final realm = state.fightRealm;
  for (final skill in skills) {
    _rollMarksForSkill(
      builder,
      skill,
      realm: realm,
      intervalSeconds: intervalSeconds,
      random: random,
    );
    if (builder.state.lockedSkillPets(skill).isNotEmpty) {
      builder.rollSkillPets(
        skill,
        intervalSeconds: intervalSeconds,
        random: random,
      );
    }
    // Corruption's relics (rolled at its abyssal level) are not rolled.
    if (skill == Skill.corruption || !builder.state.findsAncientRelics) {
      continue;
    }
    builder.rollAncientRelic(
      skill,
      realm,
      level: builder.state.skillState(skill).skillLevel,
      modifiers: modifiers,
      random: random,
    );
  }
}

/// `currencyGainOnRegenBasedOnHPGained`: a percent of the displayed HP
/// regeneration restored, as currency (Player.regen).
void _rewardCurrencyForRegen(StateUpdateBuilder builder, int hpGained) {
  if (hpGained <= 0) return;
  final modifiers = builder.state.createGlobalModifierProvider(
    conditionContext: ConditionContext.empty,
  );
  if (modifiers.anyCurrencyModifier('currencyGainOnRegenBasedOnHPGained') ==
      0) {
    return;
  }
  payCombatCurrencies(
    builder,
    modifiers,
    (currency) =>
        hpGained /
        builder.state.numberMultiplier *
        modifiers.currencyModifier(
          'currencyGainOnRegenBasedOnHPGained',
          currency,
        ) /
        100,
  );
}

/// Currency for a hit that dealt [damage] (Player.rewardCurrencyForDamage):
/// `currencyGainPerDamageDealt` and the attack type's, plus
/// `currencyGainPerMagicDamageDealtOnSlayerTask` on a slayer task, plus
/// `currencyGainPerDamageDealtBasedOnCurrencyAmount` per million held,
/// clamped to `min`/`maxCurrencyMultiplierPerDamage`; each a percent of the
/// displayed damage.
void _rewardCurrencyForDamage(
  StateUpdateBuilder builder,
  ModifierProvider modifiers,
  CombatType attackType,
  int damage, {
  required bool onSlayerTask,
}) {
  final typed = switch (attackType) {
    CombatType.melee => 'currencyGainPerMeleeDamageDealt',
    CombatType.ranged => 'currencyGainPerRangedDamageDealt',
    CombatType.magic => 'currencyGainPerMagicDamageDealt',
  };
  final slayer = attackType == CombatType.magic && onSlayerTask;
  // Skip the per-currency work when nothing applies in any currency, which
  // is nearly always.
  bool has(String name) => modifiers.anyCurrencyModifier(name) != 0;
  final any =
      has('currencyGainPerDamageDealt') ||
      has('currencyGainPerDamageDealtBasedOnCurrencyAmount') ||
      has(typed) ||
      (slayer && has('currencyGainPerMagicDamageDealtOnSlayerTask'));
  if (!any || damage <= 0) return;
  payCombatCurrencies(builder, modifiers, (currency) {
    num of(String name) => modifiers.currencyModifier(name, currency);
    var percent = of('currencyGainPerDamageDealt') + of(typed);
    if (slayer) percent += of('currencyGainPerMagicDamageDealtOnSlayerTask');
    final perMillion = of('currencyGainPerDamageDealtBasedOnCurrencyAmount');
    if (perMillion != 0) {
      percent += (builder.state.currency(currency) / 1e6 * perMillion).clamp(
        of('minCurrencyMultiplierPerDamage'),
        of('maxCurrencyMultiplierPerDamage'),
      );
    }
    return damage / builder.state.numberMultiplier * percent / 100;
  });
}

/// [base] of [currency] earned in combat after the combat currency
/// modifiers for that currency (CombatManager.addCurrency): [percent] plus
/// `currencyGain` and `currencyGainFromCombat`, rounded down, then
/// `flatCurrencyGain`. Never negative.
int combatCurrencyReward(
  ModifierAccessors modifiers,
  Currency currency,
  num base, {
  num percent = 0,
}) {
  final total =
      percent +
      modifiers.currencyGain(
        skillId: null,
        actionId: null,
        currency: currency,
      ) +
      modifiers.currencyGainFromCombat(currency: currency);
  final amount =
      (base * (1 + total / 100)).floor() +
      modifiers.flatCurrencyGain(currency: currency);
  return max(amount, 0);
}

/// The [currency] a monster drops (CombatManager.dropEnemyCurrency): the
/// [roll] plus `flatCurrencyGainFromMonsterDrops`, with
/// `currencyGainFromMonsterDrops`, on a slayer task
/// `currencyGainFromSlayerTaskMonsterDrops`, and
/// `currencyGainFromMonsterDropsBasedOnDebuffs` per debuff effect on the
/// monster ([monsterDebuffs]).
@visibleForTesting
int monsterCurrencyDrop(
  ModifierAccessors modifiers,
  Currency currency,
  int roll, {
  required bool isOnSlayerTask,
  required int monsterDebuffs,
}) {
  final base =
      roll + modifiers.flatCurrencyGainFromMonsterDrops(currency: currency);
  if (base <= 0) return 0;
  num percent = modifiers.currencyGainFromMonsterDrops(currency: currency);
  if (isOnSlayerTask) {
    percent += modifiers.currencyGainFromSlayerTaskMonsterDrops(
      currency: currency,
    );
  }
  percent +=
      modifiers.currencyGainFromMonsterDropsBasedOnDebuffs(currency: currency) *
      monsterDebuffs;
  return combatCurrencyReward(modifiers, currency, base, percent: percent);
}

/// Pays a slayer task kill's currency for [category]
/// (CombatManager.rewardSlayerTaskCurrency): each reward's percent of the
/// monster's [maxHitpoints], plus the monster attack type's
/// `flatCurrencyGainFrom{Melee,Ranged,Magic}SlayerTasksBasedOnCombatLevel`
/// per combat level, with `currencyGainFromSlayerTasks`.
void _paySlayerTaskCurrency(
  StateUpdateBuilder builder,
  ModifierAccessors modifiers,
  SlayerTaskCategory category,
  CombatAction monster,
  int maxHitpoints,
) {
  for (final reward in category.currencyRewards) {
    final currency = reward.currency;
    final perLevel = switch (monster.attackType.combatType) {
      CombatType.melee =>
        modifiers.flatCurrencyGainFromMeleeSlayerTasksBasedOnCombatLevel(
          currency: currency,
        ),
      CombatType.ranged =>
        modifiers.flatCurrencyGainFromRangedSlayerTasksBasedOnCombatLevel(
          currency: currency,
        ),
      CombatType.magic =>
        modifiers.flatCurrencyGainFromMagicSlayerTasksBasedOnCombatLevel(
          currency: currency,
        ),
    };
    // Melvor: (maxHitpoints / numberMultiplier) * percent / 10.
    final base =
        maxHitpoints / builder.state.numberMultiplier * reward.percent / 10 +
        perLevel * monster.combatLevel;
    final amount = combatCurrencyReward(
      modifiers,
      currency,
      base,
      percent: modifiers.currencyGainFromSlayerTasks(currency: currency),
    );
    if (amount > 0) builder.addCurrency(currency, amount);
  }
}

/// Whether the fight against [monster], just spawned, waits for the player
/// to resume it: a boss in a dungeon with `pauseOnBosses` (Melvor:
/// `CombatManager.spawnEnemy`).
bool _pausesBeforeFight(GlobalState state, CombatAction monster) {
  if (!monster.isBoss) return false;
  final activity = state.activeActivity;
  if (activity is! CombatActivity) return false;
  final context = activity.context;
  return context is SequenceCombatContext &&
      context.sequenceType == SequenceType.dungeon &&
      state.registries.dungeons.byId(context.sequenceId).pauseOnBosses;
}

/// Starts the fight against [monster], now spawned: fresh attack timers and
/// both sides' start-of-fight effects.
void _startFight(
  StateUpdateBuilder builder,
  CombatAction monster,
  CombatProgressState combat,
  Random random,
) {
  final spawnHp = builder.state.enemyMaxHitpoints(monster);
  final rolledAttackType = monster.rollAttackType(random);
  final player = PlayerCombatant.facing(
    builder.state,
    monster,
    enemyHp: spawnHp,
    rolledAttackType: rolledAttackType,
  );
  final pStats = player.stats;
  final round = CombatRound(
    builder,
    monster,
    combat.effects,
    monsterHp: spawnHp,
    // Enemy.setStatsFromMonster: the monster spawns with a full barrier.
    monsterBarrier: builder.state.enemyMaxBarrier(monster),
    random: random,
    rolledAttackType: rolledAttackType,
  );
  final monsterHp = round.startFight(spawnHp);
  builder.stats.addMonster(monster.id.localId, MonsterStat.seen);
  builder.updateCombatProgress(
    CombatProgressState(
      monsterHp: monsterHp,
      monsterBarrier: round.monsterBarrier,
      playerAttackTicksRemaining: attackIntervalTicks(pStats.attackSpeed),
      monsterAttackTicksRemaining: attackIntervalTicks(monster.attackSpeed),
      effects: round.battle.state,
      rolledAttackType: rolledAttackType,
      // Enemy.setStatsFromMonster starts the regen timer as it spawns.
      monsterRegen: MonsterRegenState.start(round.monster.modifier),
    ),
  );
}

/// Resumes a dungeon paused before a boss: the fight starts (Melvor:
/// `CombatManager.resumeDungeon`). Does nothing unless the fight is paused.
void resumeDungeon(StateUpdateBuilder builder, Random random) {
  final combat = builder.state.combatProgress;
  final actionId = builder.state.currentActionId;
  if (combat == null || !combat.paused || actionId == null) return;
  final monster = builder.registries.actionById(actionId) as CombatAction;
  _startFight(builder, monster, combat, random);
}

/// Processes one iteration of a CombatAction foreground.
/// Returns how many ticks were consumed and whether to continue.
(ForegroundResult, Tick) _processCombatForeground(
  StateUpdateBuilder builder,
  CombatAction action,
  Tick ticksAvailable,
  Random random,
) {
  final activeActionId = builder.state.currentActionId;
  if (activeActionId == null) {
    return (ForegroundResult.stopped, 0);
  }

  final combatProgress = builder.state.combatProgress;
  if (combatProgress == null) {
    return (ForegroundResult.stopped, 0);
  }

  final remainingTicks = ticksAvailable;
  var currentCombat = combatProgress;
  var health = builder.state.health;

  // A boss waiting for the player to resume the dungeon: time passes, the
  // fight does not (Melvor: CombatManager.activeTick returns while paused).
  if (currentCombat.paused) return (ForegroundResult.continued, remainingTicks);

  // Handle monster spawn
  final spawnTicks = currentCombat.spawnTicksRemaining;
  if (spawnTicks != null) {
    if (remainingTicks >= spawnTicks) {
      // CombatManager.spawnEnemy emits monsterSpawned before a boss pauses
      // the dungeon: the Impenetrable Idol is spent.
      if (builder.consumableFires(ConsumesOnType.monsterSpawned)) {
        builder.consumeConsumable(
          ConsumesOnType.monsterSpawned,
          modifiers: builder.state.createCombatModifierProvider(
            conditionContext: ConditionContext.empty,
          ),
          random: random,
        );
      }
      if (_pausesBeforeFight(builder.state, action)) {
        builder.updateCombatProgress(
          CombatProgressState(
            monsterHp: builder.state.enemyMaxHitpoints(action),
            monsterBarrier: builder.state.enemyMaxBarrier(action),
            playerAttackTicksRemaining:
                currentCombat.playerAttackTicksRemaining,
            monsterAttackTicksRemaining:
                currentCombat.monsterAttackTicksRemaining,
            effects: currentCombat.effects,
            paused: true,
          ),
        );
      } else {
        _startFight(builder, action, currentCombat, random);
      }
      return (ForegroundResult.continued, spawnTicks);
    } else {
      // Still waiting for spawn
      currentCombat = currentCombat.copyWith(
        spawnTicksRemaining: spawnTicks - remainingTicks,
      );
      builder.updateCombatProgress(currentCombat);
      return (ForegroundResult.continued, remainingTicks);
    }
  }

  // Find next event: an attack or an effect timer (a DoT proc).
  final playerTicks = currentCombat.playerAttackTicksRemaining;
  final monsterTicks = currentCombat.monsterAttackTicksRemaining;
  var effects = currentCombat.effects;
  final effectTicks = effects.ticksUntilNextTimer;
  final attackTicks = min(playerTicks, monsterTicks);
  final summonTicks = _familiarTicks(builder.state, currentCombat);
  final monsterRegen = currentCombat.monsterRegen;
  var nextEventTicks = attackTicks;
  if (effectTicks != null) nextEventTicks = min(nextEventTicks, effectTicks);
  if (summonTicks != null) nextEventTicks = min(nextEventTicks, summonTicks);
  if (monsterRegen != null) {
    nextEventTicks = min(nextEventTicks, monsterRegen.ticksRemaining);
  }

  if (remainingTicks < nextEventTicks) {
    // Not enough ticks for any event, just update timers
    currentCombat = currentCombat
        .copyWith(
          playerAttackTicksRemaining: playerTicks - remainingTicks,
          monsterAttackTicksRemaining: monsterTicks - remainingTicks,
          effects: effects.elapse(remainingTicks),
          monsterRegen: monsterRegen?.elapse(remainingTicks),
        )
        .withSummonAttackTicks(
          summonTicks == null ? null : summonTicks - remainingTicks,
        );
    builder.updateCombatProgress(currentCombat);
    return (ForegroundResult.continued, remainingTicks);
  }

  // Advance to next event
  final ticksConsumed = nextEventTicks;
  final newPlayerTicks = playerTicks - nextEventTicks;
  var newMonsterTicks = monsterTicks - nextEventTicks;
  builder.addActionTicks(activeActionId, ticksConsumed);

  // Effect timers fire first.
  final timersDue = effectTicks != null && effectTicks <= nextEventTicks;
  if (!timersDue) effects = effects.elapse(nextEventTicks);
  var monsterHp = currentCombat.monsterHp;
  final round = CombatRound(
    builder,
    action,
    effects,
    monsterHp: monsterHp,
    monsterBarrier: currentCombat.monsterBarrier,
    random: random,
    rolledAttackType: currentCombat.rolledAttackType,
  );
  if (timersDue) {
    monsterHp = round.run(
      monsterHp,
      (battle) => battle.advanceTimers(nextEventTicks),
    );
    health = builder.state.health;
  }

  // The monster regenerates on its own timer (Enemy.regen).
  var regen = monsterRegen;
  if (regen != null) {
    (hp: monsterHp, :regen) = regen.advance(
      nextEventTicks,
      round.monster.modifier,
      hp: monsterHp,
      maxHp: builder.state.enemyMaxHitpoints(action),
      numberMultiplier: builder.state.numberMultiplier,
    );
  }

  // The familiar attacks on its own timer.
  var resetSummonTicks = summonTicks == null
      ? null
      : summonTicks - nextEventTicks;
  if (resetSummonTicks != null && resetSummonTicks <= 0 && monsterHp > 0) {
    final attack = _familiarAttack(builder, action, round, monsterHp, random);
    monsterHp = attack.monsterHp;
    resetSummonTicks = attack.nextTicks;
    health = builder.state.health;
  }

  // Process player attack if ready
  var resetPlayerTicks = newPlayerTicks;
  var attacks = currentCombat.attacks;
  if (newPlayerTicks <= 0 && monsterHp > 0) {
    final player = PlayerCombatant.facing(
      builder.state,
      action,
      enemyHp: monsterHp,
    );
    final combatContext = player.conditionContext;
    final pStats = player.stats;
    final mStats = round.monster.stats;
    final combatModifiers = player.modifiers;
    final playerCombatType = builder.state.attackStyle.combatType;

    // cantAttack (a stun): the turn passes with no attack, ending any
    // special attack under way.
    final canAttack = combatModifiers.cantAttack <= 0;
    final (:attack, hit: hitIndex) = canAttack
        ? nextAttack(
            side: CombatSide.player,
            progress: attacks.player,
            // disabledSpecialAttacks leaves only the normal attack
            // (Player.computeAttackSelection).
            selection: combatModifiers.disabledSpecialAttacks > 0
                ? AttackSelection.none
                : playerAttackSelection(
                    equipment: builder.state.equipment,
                    combatType: playerCombatType,
                    spell: builder.state.attackSpell,
                    registry: builder.registries.combatEffects,
                  ),
            cantSpecialAttack: combatModifiers.cantSpecialAttack > 0,
            effects: round.battle.state,
            registry: builder.registries.combatEffects,
            roll: random.nextDouble,
          )
        : (attack: SpecialAttack.normal, hit: 0);
    final firstHit = hitIndex == 0;

    // Pay this attack's runes, on its first hit or every hit for attacks
    // that use runes per hit; without them the fight ends rather than
    // leaving the player to be hit without hitting back. The aura is paid
    // on that last attack too, as in Melvor.
    final paysSpell =
        firstHit ||
        (playerCombatType == CombatType.magic && attack.usesRunesPerProc);
    if (!builder.payAttackRunes(
      combatModifiers,
      random,
      paySpell: paysSpell,
      extraRunes: attack.extraRunes,
    )) {
      builder.stopAction(ActionStopReason.outOfRunes);
      return (ForegroundResult.stopped, ticksConsumed);
    }

    // A ranged weapon without the ammo it fires can't attack (Player.attack,
    // onRangedAttackFailure); as with runes, the fight ends.
    final equipment = builder.state.equipment;
    if (firstHit &&
        playerCombatType == CombatType.ranged &&
        !(equipment
                .gearInSlot(EquipmentSlot.weapon)
                ?.canFire(equipment.gearInSlot(EquipmentSlot.quiver)) ??
            true)) {
      builder.stopAction(ActionStopReason.outOfAmmo);
      return (ForegroundResult.stopped, ticksConsumed);
    }

    // Consume consumable and potion charges with a PlayerAttack trigger,
    // once per attack.
    if (firstHit) {
      builder
        ..consumeConsumable(
          ConsumesOnType.playerAttack,
          modifiers: combatModifiers,
          random: random,
          attackType: playerCombatType,
        )
        ..consumeCombatPotionCharge(
          ConsumesOnType.playerAttack,
          random,
          modifiers: combatModifiers,
        );
    }

    var continues = false;
    if (canAttack) {
      monsterHp = round.beforeAttack(
        CombatSide.player,
        monsterHp,
        attack: attack,
      );

      // Curse the monster first, so the curse helps this attack.
      final curse = builder.state.activeCurse;
      if (curse != null && !round.monster.isImmuneToOpponent) {
        monsterHp = round.castCurse(
          monsterHp,
          curse,
          payRunes: () => builder.payCurseRunes(curse, combatModifiers, random),
        );
      }

      // Consume ammo from quiver for ranged attacks
      if (firstHit && playerCombatType == CombatType.ranged) {
        builder.consumeAmmo(combatModifiers, random);
      }

      final hitChance = attack.cantMissWith(pStats.accuracy)
          ? 1.0
          : playerHitChance(
              pStats,
              round.monster,
              round.monster.stats,
              playerCombatType,
              monsterHp: monsterHp,
            );

      // attackRolls are extra chances for this one attack to hit. Every
      // attack misses while the area's requirements are unmet, and a
      // monster immune to the player's style or damage type is never hit
      // (Character.attack).
      // convertMissIntoHit turns a miss into a hit (Character.rollToHit).
      final hit =
          builder.state.fightAreaRequirementsMet &&
          !round.monster.isImmuneToOpponent &&
          (CombatCalculator.rollHit(
                random,
                CombatCalculator.withAttackRolls(
                  hitChance,
                  combatModifiers.attackRolls,
                ),
              ) ||
              _rollPercent(random, combatModifiers.convertMissIntoHit));
      var totalDamage = 0;
      // disableAttackDamage: the attack hits but deals no damage, so no XP.
      if (hit && combatModifiers.disableAttackDamage <= 0) {
        final skipsDamageModifiers = builder.state.attacksSkipDamageModifiers;
        final rolledDamage =
            (attack.isNormal
                ? pStats.rollDamage(random)
                : round.rollAttackDamage(
                    CombatSide.player,
                    attack,
                    hitIndex,
                    monsterHp,
                  )) +
            (skipsDamageModifiers
                    ? 0
                    : CombatCalculator.flatAttackDamageBonus(
                        combatModifiers.getModifier,
                        targetHp: max(0, monsterHp),
                        targetMaxHp: round.monster.maxHitpoints,
                        selfMaxHp: round.player.maxHitpoints,
                        numberMultiplier: builder.state.numberMultiplier,
                      ))
                .floor();
        final baseDamage = rollCrit(
          rolledDamage,
          modifier: combatModifiers.getModifier,
          combatType: playerCombatType,
          random: random,
        );
        // damageDealt, damageDealtToAllMonsters, damageDealtToBosses,
        // damageDealtToSlayerTasks and damageDealtToMonstersInArea, plus
        // the monster's damageTaken (a stun's +30%); none of them for a
        // spell from a book without damage modifiers.
        var damage = CombatCalculator.playerHitDamage(
          baseDamage,
          triangle: round.triangle,
          target: mStats,
          damageDealtPercent: skipsDamageModifiers
              ? 0
              : combatModifiers.damageDealt,
          damageModifierPercent: skipsDamageModifiers
              ? 0
              : round.playerDamageModifier(player) +
                    round.situationalDamageModifier(
                      CombatSide.player,
                      monsterHp: monsterHp,
                    ),
          dragonBreathDamage: attack.isDragonbreath
              ? round.monster.modifier('dragonBreathDamage')
              : 0,
        );
        // Character.clampDamageValue: a barrier takes the whole hit, and
        // the hit counts only the monster's remaining HP. Lifesteal, reflect,
        // regen, currency, statistics and XP all read the capped damage.
        damage = round.monsterBarrierActive
            ? 0
            : min(damage, max(0, monsterHp));
        _playerLifesteal(
          builder,
          combatModifiers,
          playerCombatType,
          damage: damage,
          targetHp: monsterHp,
          targetCursed: round.battle.hasGroup(
            CombatSide.monster,
            EffectGroupIds.curse,
          ),
          attackLifesteal: attack.lifesteal,
        );
        // Character.attack buffers regen from the damage the hit dealt.
        regen = regen?.afterHit(
          damage,
          round.monster.modifier('regenPerDamageTaken'),
        );
        monsterHp -= damage;
        totalDamage += damage;
        builder.stats.recordPlayerHit(action.id.localId, damage);
        final first = firstHit || (attacks.player?.hitsLanded ?? 0) == 0;
        if (first) {
          final reflected = monsterReflect(
            round.monster,
            damage: damage,
            rawDamage: baseDamage,
            playerResistance: pStats.damageReduction,
            playerHp: builder.state.playerHp,
            random: random,
            numberMultiplier: builder.state.numberMultiplier,
          );
          _damagePlayer(builder, combatModifiers, reflected);
          // flatBarrierDamage strips the barrier on the attack's first
          // hit (Character.attack).
          round.monsterBarrier -= min(
            builder.state.numberMultiplier * combatModifiers.flatBarrierDamage,
            round.monsterBarrier,
          ).floor();
        }
        monsterHp = round.onHit(
          CombatSide.player,
          monsterHp,
          damage: damage,
          first: first,
          attack: attack,
        );

        _rewardCurrencyForDamage(
          builder,
          combatModifiers,
          playerCombatType,
          damage,
          onSlayerTask: combatContext.isFightingSlayerTask,
        );

        _playerOnHit(
          builder,
          combatModifiers,
          action,
          firstHit: first,
          onSlayerTask: combatContext.isFightingSlayerTask,
        );

        _grantCombatXp(builder, damage, combatModifiers, firstHit: firstHit);
      } else if (!hit) {
        // Miss: no damage dealt, no XP granted
        builder.stats.recordPlayerMiss(action.id.localId);
        monsterHp = round.onMiss(CombatSide.player, monsterHp);
      }
      monsterHp = round.afterAttack(
        CombatSide.player,
        monsterHp,
        damage: totalDamage,
      );
      if (totalDamage > 0) {
        _rollCombatMarksAndPets(
          builder,
          totalDamage,
          intervalSeconds: pStats.attackSpeed,
          onSlayerTask: combatContext.isFightingSlayerTask,
          modifiers: combatModifiers,
          targetCorrupted: round.battle.hasGroup(
            CombatSide.monster,
            EffectGroupIds.corruption,
          ),
          random: random,
        );
      }
      // Prayers are paid for after the attack, so they help it
      // (Player.attack): once per attack, or every hit for attacks that
      // use prayer points per hit; unholy prayers every hit.
      monsterHp = round.prayerPointsUsed(
        monsterHp,
        builder.drainPrayer(
          PrayerTrigger.playerAttack,
          random,
          unholyOnly: !firstHit && !attack.usesPrayerPointsPerProc,
        ),
      );

      // Heal on attack based on resistance.
      if (firstHit) {
        final healOnAttackCtx = builder.state.createCombatModifierProvider(
          conditionContext: combatContext,
        );
        final healResistPct = healOnAttackCtx.healingOnAttackBasedOnResistance;
        if (healResistPct > 0) {
          final resistance = pStats.damageReduction * 100;
          // Player.attack: a percent of the resistance, in displayed hit
          // points.
          final healAmount =
              (resistance *
                      healResistPct /
                      100 *
                      builder.state.numberMultiplier)
                  .floor();
          if (healAmount > 0) {
            builder.setHealth(builder.state.health.heal(healAmount));
          }
        }
      }
      final selfDamage = round.attackSelfDamage(
        CombatSide.player,
        attacks.player,
        hitpoints: builder.state.playerHp,
        hitIndex: hitIndex,
        landed: hit,
      );
      _damagePlayer(builder, combatModifiers, selfDamage);
      (attacks, continues) = round.afterHit(
        attacks,
        CombatSide.player,
        attack,
        hitIndex: hitIndex,
        landed: hit,
      );
      monsterHp = continues
          ? monsterHp
          : round.consumeEffect(CombatSide.player, attack, monsterHp);
    } else {
      attacks = attacks.withSide(CombatSide.player, null);
    }
    if (!continues) monsterHp = round.endTurn(CombatSide.player, monsterHp);
    health = builder.state.health;

    resetPlayerTicks = continues
        ? hitIntervalTicks(attack)
        : attackIntervalTicks(pStats.attackSpeed);
  }

  // A monster with rebirthChance may come back at full health
  // (Character.damage).
  if (monsterHp <= 0) {
    final rebirth = round.monster.modifier('rebirthChance');
    if (rebirth > 0 && random.nextDouble() * 100 < rebirth) {
      monsterHp = round.monster.maxHitpoints;
    }
  }

  // Check if monster died
  if (monsterHp <= 0) {
    // Character.debuffCount, before the fight's end clears the effects.
    final monsterDebuffs = round.battle.effectCountInGroup(
      CombatSide.monster,
      EffectGroupIds.debuff,
    );
    // The corruptions the monster dies with, before its effects go.
    final corrupted = round.battle.hasGroup(
      CombatSide.monster,
      EffectGroupIds.corruption,
    );
    if (corrupted) {
      builder.unlockCorruptions(round.battle.state.monster.effects);
    }
    round.endFight(monsterHp);
    final carriedEffects = round.battle.state;
    // Detect dungeon/stronghold context early — it affects drop behavior.
    final seqContext = switch (builder.state.activeActivity) {
      CombatActivity(:final context) when context is SequenceCombatContext =>
        context,
      _ => null,
    };
    final isDungeon = seqContext?.sequenceType == SequenceType.dungeon;
    final dungeon = isDungeon
        ? builder.registries.dungeons.byId(seqContext!.sequenceId)
        : null;
    // Combat event kills give no GP, bones or loot: Melvor skips
    // rewardForEnemyDeath for them (CombatManager.onEnemyDeath).
    final isEvent = seqContext?.sequenceType == SequenceType.event;

    // Create combat modifier provider early -- used for GP, looting, etc.
    final combatModifiers = builder.state.createCombatModifierProvider(
      conditionContext: ConditionContext.empty,
    );

    // Determine slayer task status for modifier bonuses.
    final slayerTask = builder.state.slayerTask;
    final isOnSlayerTask = slayerTask != null && builder.state.isOnSlayerTask;

    // Player.rewardPrayerPointsForKill (Player.rewardForKill runs for
    // event kills too).
    builder
      ..addPrayerPoints(max(0, combatModifiers.flatPrayerPointsPerMonsterKill))
      ..addSoulPoints(max(0, combatModifiers.flatSoulPointsPerMonsterKill));

    if (corrupted && !isEvent) {
      _grantCorruptionXp(builder, action, combatModifiers);
    }

    if (!isEvent) {
      _dropKillRewards(
        builder,
        action,
        random,
        dungeon: dungeon,
        // A dungeon pays only its last monster's drop, on completion
        // (Melvor: a Dungeon's dropsCurrency is false;
        // increaseDungeonProgress calls dropEnemyCurrency).
        paysCurrency: !isDungeon || seqContext!.isLastMonster,
        combatModifiers: combatModifiers,
        isOnSlayerTask: isOnSlayerTask,
        monsterDebuffs: monsterDebuffs,
        monsterStats: round.monster.stats,
      );
    }

    // Track monster kill for task progress
    builder
      ..trackMonsterKill(action.id.localId)
      ..rewardKillPets(
        action,
        random,
        slayerArea: switch (builder.state.activeActivity) {
          CombatActivity(:final SlayerAreaCombatContext context) =>
            builder.registries.slayer.areas.byId(context.slayerAreaId),
          _ => null,
        },
      );

    // The kill spends consumables that consume on MonsterKilled (the Lesser
    // Relics; CombatManager.onEnemyDeath emits monsterKilled).
    builder.consumeConsumable(
      ConsumesOnType.monsterKilled,
      modifiers: combatModifiers,
      random: random,
    );

    // Handle dungeon/stronghold/event area sequence progression
    if (seqContext != null) {
      if (seqContext.isLastMonster) {
        builder.completeSequence(seqContext, random);
        // An event area ends with its last monster
        // (CombatManager.onEnemyDeath stops combat).
        if (isEvent) {
          builder.stopAction(ActionStopReason.combatEventAreaComplete);
          return (ForegroundResult.stopped, ticksConsumed);
        }
        if (!sequenceRestarts(builder.state.settings, seqContext.sequenceId)) {
          builder.stopAction(ActionStopReason.sequenceComplete);
          return (ForegroundResult.stopped, ticksConsumed);
        }
      }

      // Advance to the next monster (wraps to 0 after last). A new run
      // re-rolls any random monster slots.
      var nextContext = seqContext.advanceToNextMonster();
      if (seqContext.isLastMonster) {
        final combat = builder.registries.combat;
        final definition = switch (seqContext.sequenceType) {
          SequenceType.dungeon => dungeon!.monsterIds,
          SequenceType.stronghold =>
            combat.strongholds.byId(seqContext.sequenceId).monsterIds,
          SequenceType.event => throw StateError('Event areas do not repeat'),
        };
        nextContext = nextContext.copyWith(
          monsterIds: combat.rollMonsterIds(definition, random),
        );
      }
      final nextMonsterId = nextContext.currentMonsterId;
      final nextMonster = builder.registries.combat.monsterById(nextMonsterId);
      final fullMonsterAttackTicks = attackIntervalTicks(
        nextMonster.attackSpeed,
      );
      // Calculate spawn ticks with modifiers (e.g., Monster Hunter Scroll)
      builder.advanceSequence(nextContext, remainingTicks: resetPlayerTicks);
      final respawnCtx = builder.state.buildCombatConditionContext(
        enemyAction: nextMonster,
        enemyCurrentHp: builder.state.enemyMaxHitpoints(nextMonster),
      );
      final modifiers = builder.state.createCombatModifierProvider(
        conditionContext: respawnCtx,
      );
      final spawnTicks = calculateMonsterSpawnTicks(
        modifiers.flatMonsterRespawnInterval,
      );
      // Update to the next monster's combat state
      builder.updateCombatProgress(
        CombatProgressState(
          monsterHp: 0,
          playerAttackTicksRemaining: resetPlayerTicks,
          monsterAttackTicksRemaining: fullMonsterAttackTicks,
          spawnTicksRemaining: spawnTicks,
          effects: carriedEffects,
        ),
      );
      return (ForegroundResult.continued, ticksConsumed);
    }

    // Determine if we're in a slayer area.
    final isInSlayerArea = switch (builder.state.activeActivity) {
      CombatActivity(:final context) when context is SlayerAreaCombatContext =>
        true,
      _ => false,
    };

    final taskCategory = isOnSlayerTask
        ? builder.registries.slayer.categoryById(slayerTask.categoryId)
        : null;
    final killXp = SlayerKillXp.of(
      maxHitpoints: round.monster.maxHitpoints,
      numberMultiplier: builder.state.numberMultiplier,
      inSlayerArea: isInSlayerArea,
      inAbyssalArea: builder.state.fightZone?.rules.realm == Realm.abyssal,
      taskCategory: taskCategory,
      damageType: builder.state.playerDamageType,
    );
    builder
      ..addModifiedSkillXp(Skill.slayer, killXp.xp, combatModifiers)
      ..addModifiedSkillAbyssalXp(
        Skill.slayer,
        killXp.abyssalXp,
        combatModifiers,
      );
    // Pay for and count the kill toward the task and handle completion.
    // CombatManager.onEnemyDeath: with doubleSlayerTaskKillChance the kill
    // is paid and counted again, unless the first finished the task.
    if (isOnSlayerTask) {
      var updatedTask = slayerTask;
      void rewardTaskKill() {
        _paySlayerTaskCurrency(
          builder,
          combatModifiers,
          taskCategory!,
          action,
          round.monster.maxHitpoints,
        );
        builder.stats.addGeneral(GeneralStat.slayerTaskKills, 1);
        updatedTask = updatedTask.recordKill();
      }

      rewardTaskKill();
      final doubleChance = combatModifiers.doubleSlayerTaskKillChance;
      if (doubleChance > 0 &&
          random.nextDouble() * 100 < doubleChance &&
          !updatedTask.isComplete) {
        rewardTaskKill();
      }

      if (updatedTask.isComplete) {
        final category = builder.registries.slayer.categoryById(
          updatedTask.categoryId,
        );
        builder.incrementSlayerTaskCompletion(category.id);

        // A finished task always rolls the next one from its category, free
        // (SlayerTask.addKill). Auto Slayer also moves the fight to it.
        final taskModifiers = builder.state.createCombatModifierProvider(
          conditionContext: ConditionContext.empty,
        );
        if (taskModifiers.autoSlayerUnlocked > 0 &&
            builder.state.settings[GameplaySetting.autoSlayer]) {
          // Switch to the new task's monster. Return early to avoid
          // the respawn-timer update below for the old monster.
          builder.autoRollSlayerTask(category: category, random: random);
          return (ForegroundResult.continued, ticksConsumed);
        } else {
          builder.rollNextSlayerTask(category: category, random: random);
        }
      } else {
        builder.updateSlayerTask(updatedTask);
      }
    }

    // Respawn the same monster
    final fullMonsterAttackTicks = attackIntervalTicks(action.attackSpeed);
    // Calculate spawn ticks with modifiers (e.g., Monster Hunter Scroll)
    final regularRespawnCtx = builder.state.buildCombatConditionContext(
      enemyAction: action,
      enemyCurrentHp: round.monster.maxHitpoints,
    );
    final modifiers = builder.state.createCombatModifierProvider(
      conditionContext: regularRespawnCtx,
    );
    final respawnTicks = calculateMonsterSpawnTicks(
      modifiers.flatMonsterRespawnInterval,
    );
    currentCombat = currentCombat.copyWith(
      monsterHp: 0,
      monsterBarrier: 0,
      playerAttackTicksRemaining: resetPlayerTicks,
      monsterAttackTicksRemaining: fullMonsterAttackTicks,
      spawnTicksRemaining: respawnTicks,
      effects: carriedEffects,
      attacks: CombatAttacksState.none,
    );
    builder.updateCombatProgress(currentCombat);
    return (ForegroundResult.continued, ticksConsumed);
  }

  // A monster stunned this event starts its attack timer over.
  if (round.battle.wasInterrupted(CombatSide.monster)) {
    newMonsterTicks = round.attackTicks(CombatSide.monster);
  }

  // Process monster attack if ready
  var resetMonsterTicks = newMonsterTicks;
  if (newMonsterTicks <= 0) {
    final mStats = round.monster.stats;
    final defender = PlayerCombatant.facing(
      builder.state,
      action,
      enemyHp: monsterHp,
    );
    final pStats = defender.stats;
    final defenceModifiers = defender.modifiers;

    // cantAttack (a stun): the monster's turn passes without an attack,
    // ending any special attack under way.
    final monsterAttacks = round.monster.modifier('cantAttack') <= 0;
    final (:attack, hit: hitIndex) = monsterAttacks
        ? nextAttack(
            side: CombatSide.monster,
            progress: attacks.monster,
            selection: action.attacks,
            cantSpecialAttack: round.monster.modifier('cantSpecialAttack') > 0,
            effects: round.battle.state,
            registry: builder.registries.combatEffects,
            roll: random.nextDouble,
          )
        : (attack: SpecialAttack.normal, hit: 0);
    final firstHit = hitIndex == 0;

    // Consume consumable if equipped with EnemyAttack trigger
    // Monster attack type is the same as its combat type
    if (firstHit) {
      builder
        ..consumeConsumable(
          ConsumesOnType.enemyAttack,
          modifiers: defenceModifiers,
          random: random,
          attackType: round.monster.attackType.combatType,
        )
        ..consumeCombatPotionCharge(
          ConsumesOnType.enemyAttack,
          random,
          modifiers: defenceModifiers,
        );
    }

    // Calculate hit chance and roll to see if monster hits.
    final hitChance = monsterHitChanceAgainstPlayer(
      defenceModifiers,
      round.monster.attackType,
      cantMiss: attack.cantMissWith(mStats.accuracy),
      evasionHitChance: () => CombatCalculator.monsterHitChance(
        mStats,
        pStats,
        round.monster.attackType,
      ),
    );

    if (monsterAttacks) {
      monsterHp = round.beforeAttack(
        CombatSide.monster,
        monsterHp,
        attack: attack,
      );
    }
    health = builder.state.health;
    var monsterDamage = 0;
    var landed = false;
    // A player immune to the monster's damage type is never hit.
    final playerImmune = builder.registries.damageTypes.isImmune(
      defender: builder.state.playerDamageType,
      attacker: action.damageType,
    );
    if (!monsterAttacks) {
      // No attack this turn.
    } else if (!playerImmune && CombatCalculator.rollHit(random, hitChance)) {
      landed = true;
      final baseDamage = rollCrit(
        (attack.isNormal
                ? mStats.rollDamage(random)
                : round.rollAttackDamage(
                    CombatSide.monster,
                    attack,
                    hitIndex,
                    monsterHp,
                  )) +
            CombatCalculator.flatAttackDamageBonus(
              round.monster.modifier,
              targetHp: max(0, builder.state.playerHp),
              targetMaxHp: round.player.maxHitpoints,
              selfMaxHp: round.monster.maxHitpoints,
              numberMultiplier: builder.state.numberMultiplier,
            ).floor(),
        modifier: round.monster.modifier,
        combatType: round.monster.attackType.combatType,
        random: random,
      );
      // Type-specific damage reduction includes flatResistanceAgainst* and
      // flatResistanceAgainstSlayerTasks.
      final reducedDamage = CombatCalculator.enemyHitDamage(
        baseDamage,
        damageDealtPercent: round.monster.modifier('damageDealt'),
        damageModifierPercent: round.situationalDamageModifier(
          CombatSide.monster,
          monsterHp: monsterHp,
        ),
        resistance: pStats.damageReductionAgainst(round.monster.attackType),
        resistanceCap: pStats.resistanceCap / 100,
        triangle: round.triangle,
        defender: defenceModifiers,
        dragonBreathDamage: attack.isDragonbreath
            ? defenceModifiers.dragonBreathDamage
            : 0,
      );
      final healing = CombatCalculator.attackLifesteal(
        round.monster.modifier,
        action.attackType.combatType,
        min(reducedDamage, max(builder.state.playerHp, 0)),
        targetHp: max(builder.state.playerHp, 0),
        targetCursed: round.battle.hasGroup(
          CombatSide.player,
          EffectGroupIds.curse,
        ),
        attackLifesteal: attack.lifesteal,
      );
      if (healing > 0) {
        monsterHp = min(round.monster.maxHitpoints, monsterHp + healing);
      }
      health = health.takeDamage(
        reducedDamage,
        regenPerDamageTaken: defenceModifiers.regenPerDamageTaken,
      );
      builder
        ..setHealth(health)
        ..stats.recordMonsterHit(action.id.localId, reducedDamage)
        ..addPrayerPoints(
          CombatCalculator.prayerPointsForDamageTaken(
            reducedDamage,
            defenceModifiers.damageTakenAddedAsPrayerPoints,
            numberMultiplier: builder.state.numberMultiplier,
          ),
        )
        // Player.onBeingHit: points for every hit taken.
        ..addPrayerPoints(max(0, defenceModifiers.flatPrayerPointsWhenHit))
        ..addSoulPoints(max(0, defenceModifiers.flatSoulPointsWhenHit));
      // Player.onBeingHit: currency per point of resistance.
      if (defenceModifiers.anyCurrencyModifier(
            'flatCurrencyGainWhenHitBasedOnResistance',
          ) !=
          0) {
        final resistance = pStats.damageReduction * 100;
        payCombatCurrencies(
          builder,
          defenceModifiers,
          (currency) =>
              resistance *
              defenceModifiers.currencyModifier(
                'flatCurrencyGainWhenHitBasedOnResistance',
                currency,
              ),
        );
      }

      // Reflect damage answers the first hit of an attack that lands
      // (Character.attack).
      final first = firstHit || (attacks.monster?.hitsLanded ?? 0) == 0;
      // A barrier shields the monster from reflected damage
      // (Character.damage).
      if (first && !round.monsterBarrierActive) {
        monsterHp -= CombatCalculator.reflectDamage(
          defenceModifiers,
          numberMultiplier: builder.state.numberMultiplier,
          damageTaken: reducedDamage,
          triangle: round.triangle,
          damageDealtPercent: defenceModifiers.damageDealt,
          damageModifierPercent:
              round.playerDamageModifier(defender) +
              round.situationalDamageModifier(
                CombatSide.player,
                monsterHp: monsterHp,
              ),
          resistance: pStats.damageReductionAgainst(round.monster.attackType),
          enemyHp: monsterHp,
          random: random,
        );
      }
      monsterDamage = reducedDamage;
      monsterHp = round.onHit(
        CombatSide.monster,
        monsterHp,
        damage: reducedDamage,
        first: first,
        attack: attack,
      );
    } else {
      // Miss: no damage taken
      builder.stats.addMonster(action.id.localId, MonsterStat.monsterMisses);
      monsterHp = round.onMiss(CombatSide.monster, monsterHp);
    }
    var continues = false;
    if (monsterAttacks) {
      monsterHp = round.afterAttack(
        CombatSide.monster,
        monsterHp,
        damage: monsterDamage,
      );
      final selfDamage = round.attackSelfDamage(
        CombatSide.monster,
        attacks.monster,
        hitpoints: max(0, monsterHp),
        hitIndex: hitIndex,
        landed: landed,
      );
      if (!round.monsterBarrierActive) monsterHp -= selfDamage;
      (attacks, continues) = round.afterHit(
        attacks,
        CombatSide.monster,
        attack,
        hitIndex: hitIndex,
        landed: landed,
      );
      if (!continues) {
        monsterHp = round.consumeEffect(CombatSide.monster, attack, monsterHp);
      }
    } else {
      attacks = attacks.withSide(CombatSide.monster, null);
    }
    if (!continues) monsterHp = round.endTurn(CombatSide.monster, monsterHp);

    // Prayers are paid for after each enemy attack, hit or miss
    // (Player.postAttack).
    monsterHp = round.prayerPointsUsed(
      monsterHp,
      builder.drainPrayer(PrayerTrigger.enemyAttack, random),
    );

    resetMonsterTicks = continues
        ? hitIntervalTicks(attack)
        : attackIntervalTicks(mStats.attackSpeed);

    // Try auto-eat after attack (whether hit or miss, player may need
    // healing). Combat modifiers, so a slayer area's effect (Arid Plains'
    // autoEatEfficiency) and prayers apply as they do to every player
    // modifier in Melvor.
    final modifiers = builder.state.createCombatModifierProvider(
      conditionContext: ConditionContext.empty, // Auto-eat threshold only.
    );
    builder.tryAutoEat(modifiers, random: random);
  }

  // Check if player died (lostHp >= maxHp means playerHp <= 0)
  // This happens AFTER auto-eat, so player can survive if food available
  if (builder.state.playerHp <= 0) {
    builder
      ..killPlayer(random, killedBy: action.name)
      ..stats.recordKilledBy(action.id.localId)
      ..stopAction(ActionStopReason.playerDied);
    return (ForegroundResult.stopped, ticksConsumed);
  }

  // An interrupted turn (a stun) starts the attack timer over and ends a
  // multi-hit special attack.
  for (final side in CombatSide.values) {
    if (!round.battle.wasInterrupted(side)) continue;
    attacks = attacks.withSide(side, attacks[side]?.stopped);
    if (side == CombatSide.player) {
      resetPlayerTicks = round.attackTicks(side);
    } else {
      resetMonsterTicks = round.attackTicks(side);
    }
  }

  // Update combat state
  currentCombat = currentCombat
      .copyWith(
        monsterHp: monsterHp,
        monsterBarrier: round.monsterBarrier,
        playerAttackTicksRemaining: resetPlayerTicks,
        monsterAttackTicksRemaining: resetMonsterTicks,
        effects: round.battle.state,
        attacks: attacks,
        monsterRegen: regen,
      )
      .withSummonAttackTicks(resetSummonTicks);
  builder.updateCombatProgress(currentCombat);
  return (ForegroundResult.continued, ticksConsumed);
}

/// Ticks until the familiar attacks, or null when no familiar attacks.
///
/// Starts the timer at a full interval when a familiar is equipped and the
/// timer isn't running (a new monster, or a familiar equipped mid-fight).
Tick? _familiarTicks(GlobalState state, CombatProgressState combat) {
  if (!state.hasAttackingFamiliar) return null;
  return combat.summonAttackTicksRemaining ??
      state.familiarAttackTicks(
        state.createCombatModifierProvider(
          conditionContext: ConditionContext.empty,
        ),
      );
}

/// One familiar attack on the monster (Player.summonAttack).
///
/// Rolls the player's hit chance; a hit deals 1 to the familiars' max hit,
/// through the combat triangle and the monster's resistance, capped at the
/// monster's HP, and heals the player by summoningAttackLifesteal. Against
/// a barrier the hit lands on the barrier instead, with the barrier
/// summon damage modifiers ([familiarBarrierDamage]), and grants Summoning
/// XP. A hit then tries the player's SummonAttack applicators. Hit or
/// miss, the tablets that attack spend a charge. Returns the monster's HP
/// and the ticks until the next familiar attack.
({int monsterHp, Tick nextTicks}) _familiarAttack(
  StateUpdateBuilder builder,
  CombatAction action,
  CombatRound round,
  int monsterHp,
  Random random,
) {
  final state = builder.state;
  final player = PlayerCombatant.facing(state, action, enemyHp: monsterHp);
  final modifiers = player.modifiers;
  final pStats = player.stats;
  final combatType = state.attackStyle.combatType;
  final maxHit = state.familiarMaxHit(modifiers);
  final nextTicks = state.familiarAttackTicks(modifiers);

  var hpLeft = monsterHp;
  if (maxHit > 0 &&
      state.fightAreaRequirementsMet &&
      !round.monster.isImmuneToOpponent &&
      CombatCalculator.rollHit(
        random,
        playerHitChance(
          pStats,
          round.monster,
          round.monster.stats,
          combatType,
          monsterHp: monsterHp,
        ),
      )) {
    final rolled = 1 + random.nextInt(maxHit);
    final barrier = round.monsterBarrier;
    final damage = min(
      barrier > 0
          ? round.monster.stats.applyDamageReduction(
              familiarBarrierDamage(
                CombatTriangle.applyDamageModifier(rolled, round.triangle),
                modifiers,
                combatType: combatType,
                numberMultiplier: state.numberMultiplier,
              ),
            )
          : CombatCalculator.playerHitDamage(
              rolled,
              triangle: round.triangle,
              target: round.monster.stats,
            ),
      barrier > 0 ? barrier : monsterHp,
    );
    if (barrier > 0) {
      round.monsterBarrier -= damage;
    } else {
      hpLeft -= damage;
    }
    builder.stats.recordDamageToMonster(action.id.localId, damage);
    final lifesteal = (modifiers.summoningAttackLifesteal / 100 * damage)
        .floor();
    if (lifesteal > 0) {
      builder.setHealth(builder.state.health.heal(lifesteal));
    }
    if (barrier > 0) {
      _rewardForSummonBarrierDamage(builder, modifiers, damage);
    } else {
      _rewardCurrencyForSummonDamage(builder, modifiers, damage);
    }
    // Player.assignEffectApplicatorListeners: a familiar hit tries the
    // SummonAttack applicators (Barrier Bleed, Barrier Burn).
    hpLeft = round.run(
      hpLeft,
      (_) =>
          round.applicators(CombatSide.player, ApplicatorTrigger.summonAttack),
    );
  }

  builder.consumeSummonChargesForFamiliarAttack(
    intervalSeconds: nextTicks * msPerTick / 1000,
    random: random,
  );
  return (monsterHp: hpLeft, nextTicks: nextTicks);
}

/// Whether a roll at [chance] percent succeeds; rolls only when it can.
bool _rollPercent(Random random, num chance) =>
    chance > 0 && random.nextDouble() * 100 < chance;

/// Processes one iteration of an AgilityActivity foreground.
/// Returns how many ticks were consumed and whether to continue.
(ForegroundResult, Tick) _processAgilityForeground(
  StateUpdateBuilder builder,
  AgilityObstacle obstacle,
  AgilityActivity activity,
  Tick ticksAvailable,
  Random random,
) {
  // Process obstacle progress
  final ticksToApply = min(ticksAvailable, activity.remainingTicks);
  final newRemainingTicks = activity.remainingTicks - ticksToApply;

  // Update progress
  final updatedActivity = activity.withProgress(
    progressTicks: activity.progressTicks + ticksToApply,
  );
  builder
    ..updateActivity(updatedActivity)
    ..addActionTicks(obstacle.id, ticksToApply);

  if (newRemainingTicks <= 0) {
    // Obstacle completed - award XP, mastery, and currency
    final modifiers = builder.state.skillModifiers(obstacle);
    final perAction = _xpPerActionCached(builder, obstacle, modifiers);

    builder.addActionXp(obstacle, perAction);

    // The obstacle's currency through Skill.modifyCurrencyReward. Its
    // provider already holds Agility.getCurrencyModifier's negative-obstacle
    // and per-active-obstacle bonuses (agilityObstacleModifiers).
    for (final reward in obstacle.currencyRewards) {
      final amount = skillCurrencyReward(
        modifiers,
        obstacle,
        reward.amount,
        currency: reward.currency,
      );
      if (amount > 0) builder.addCurrency(reward.currency, amount);
    }

    // Skill.addCommonRewards: the skill's rare drops, modifier items and a
    // mastery token roll, as for any skill action (Agility.actionRewards).
    // Obstacles have no items of their own.
    rollAndCollectDrops(
      builder,
      obstacle,
      modifiers,
      random,
      const NoSelectedRecipe(),
    );

    // Roll for summoning mark discovery
    _rollMarkDiscovery(builder, obstacle, random);
    _onActionCompleted(builder, obstacle, random);

    // Advance to next obstacle
    final nextIndex =
        (activity.currentObstacleIndex + 1) % activity.obstacleCount;
    builder.stats.addSkill(Skill.agility, SkillStat.actions, 1);
    if (nextIndex == 0) {
      builder.stats.addGeneral(GeneralStat.agilityCoursesCompleted, 1);
    }
    final nextObstacleId = activity.obstacleIds[nextIndex];
    final nextObstacle = builder.registries.agility.byId(
      nextObstacleId.localId,
    );
    if (nextObstacle == null) {
      // Obstacle no longer exists (was destroyed) - stop course
      builder.stopAction(ActionStopReason.outOfInputs);
      return (ForegroundResult.stopped, ticksToApply);
    }

    // Roll duration for next obstacle with modifiers
    final nextTotalTicks = builder.state.rollDurationWithModifiers(
      nextObstacle,
      random,
      builder.registries.shop,
    );

    // Advance activity to next obstacle (index is tracked in AgilityActivity)
    final newActivity = activity.advanceToNextObstacle(
      newTotalTicks: nextTotalTicks,
    );
    builder.advanceAgilityObstacle(newActivity);

    return (ForegroundResult.continued, ticksToApply);
  }

  // Obstacle still in progress
  return (ForegroundResult.continued, ticksToApply);
}

/// Processes one iteration of a MiningAction foreground.
/// Handles mining-specific respawn waiting and node depletion, delegating
/// to the generic skill path for normal swing progress.
(ForegroundResult, Tick) _processMiningForeground(
  StateUpdateBuilder builder,
  MiningAction action,
  Tick ticksAvailable,
  Random random,
) {
  final currentActivity = builder.state.activeActivity;
  if (currentActivity == null) {
    return (ForegroundResult.stopped, 0);
  }

  // If the node is depleted, wait for respawn before doing anything else.
  final miningState = builder.state.miningState.rockState(action.id.localId);
  if (miningState.isDepleted) {
    final respawnResult = _applyRespawnTicks(miningState, ticksAvailable);
    builder.updateMiningState(action.id, respawnResult.state);

    if (respawnResult.state.isDepleted) {
      // Still depleted, consumed all available ticks waiting.
      return (ForegroundResult.continued, ticksAvailable);
    }
    // Respawn complete, restart action and continue.
    builder.restartCurrentAction(action, random: random);
    return (ForegroundResult.continued, respawnResult.ticksConsumed);
  }

  // Delegate normal swing progress to the generic skill processor.
  // If the node depletes, the action restarts normally and the next
  // iteration handles respawn waiting at the top of this function.
  return _processSkillForeground(builder, action, ticksAvailable, random);
}

/// Applies mining swing damage. If the node's HP reaches zero, depletes
/// it and sets the respawn timer. [_processMiningForeground] handles the
/// respawn wait on the next iteration. A vein ([MiningAction.isVein])
/// loses HP instead and never respawns; the action stops once it's empty.
/// Then the swing may find a gem vein (Melvor: `Mining.postAction`).
///
/// noMiningNodeDamageChance spares the node the swing's damage entirely
/// (Melvor: `Mining.postAction`). The roll only happens when the chance is
/// positive, so runs without the modifier keep their random sequence.
void _completeMiningSwing(
  StateUpdateBuilder builder,
  MiningAction action,
  ModifierAccessors modifiers,
  Random random,
) {
  _damageMiningNode(builder, action, modifiers, random);
  rollForGemVein(builder, action, modifiers, random);
}

void _damageMiningNode(
  StateUpdateBuilder builder,
  MiningAction action,
  ModifierAccessors modifiers,
  Random random,
) {
  final noDamageChance = modifiers.noMiningNodeDamageChance(
    categoryId: action.categoryId,
  );
  if (noDamageChance > 0 && random.nextDouble() * 100 < noDamageChance) {
    return;
  }

  final miningState = builder.state.miningState.rockState(action.id.localId);
  if (action.isVein) {
    builder.addVeinHp(action, -min(1, miningState.veinHp));
    return;
  }
  final newTotalHpLost = miningState.totalHpLost + 1;
  final newMiningState = miningState.copyWith(totalHpLost: newTotalHpLost);

  if (newMiningState.currentHp(action, modifiers) <= 0) {
    builder.depleteResourceNode(
      action.id,
      action,
      newTotalHpLost,
      respawnIntervalPercent: modifiers.miningNodeRespawnInterval,
    );
    return;
  }
  builder.damageResourceNode(action.id, newTotalHpLost);
}

/// Dispatches foreground processing based on activity type.
///
/// Uses pattern matching on [ActiveActivity] sealed class for type-safe
/// dispatch. The [action] parameter is still needed for accessing action
/// properties during processing.
(ForegroundResult, Tick) _processForegroundAction(
  StateUpdateBuilder builder,
  Action action,
  Tick ticksAvailable,
  Random random,
) {
  final activity = builder.state.activeActivity;

  // Pattern match on the sealed ActiveActivity class
  return switch (activity) {
    SkillActivity() when action is MiningAction => _processMiningForeground(
      builder,
      action,
      ticksAvailable,
      random,
    ),
    SkillActivity() when action is SkillAction => _processSkillForeground(
      builder,
      action,
      ticksAvailable,
      random,
    ),
    // CookingActivity uses the same processing as SkillActivity
    // (CookingAction extends SkillAction)
    CookingActivity() when action is CookingAction => _processSkillForeground(
      builder,
      action,
      ticksAvailable,
      random,
    ),
    CombatActivity() when action is CombatAction => _processCombatForeground(
      builder,
      action,
      ticksAvailable,
      random,
    ),
    AgilityActivity() when action is AgilityObstacle =>
      _processAgilityForeground(
        builder,
        action,
        activity,
        ticksAvailable,
        random,
      ),
    // Fallback for mismatched state (shouldn't happen in normal operation)
    _ => throw StateError(
      'Activity/action type mismatch: '
      'activity=${activity.runtimeType}, action=${action.runtimeType}',
    ),
  };
}

/// Condition function that determines when to stop consuming ticks.
/// Called after each action iteration with the current state.
/// Returns true to stop, false to continue.
typedef StopCondition = bool Function(GlobalState state);

/// Core tick processing loop - handles foreground action (if any) and all
/// background actions in parallel.
///
/// Processes ticks until one of:
/// - [maxTicks] is reached
/// - [stopCondition] returns true (if provided)
/// - The foreground action stops (death, inventory full, etc.)
/// - No progress can be made
///
/// Returns why processing stopped.
ConsumeTicksStopReason _consumeTicksCore(
  StateUpdateBuilder builder,
  Tick maxTicks, {
  required Random random,
  StopCondition? stopCondition,
}) {
  var ticksRemaining = maxTicks;
  final registries = builder.registries;

  while (ticksRemaining > 0) {
    // Check stop condition at the start of each iteration
    if (stopCondition != null && stopCondition(builder.state)) {
      builder.advanceClock(maxTicks - ticksRemaining);
      return ConsumeTicksStopReason.conditionSatisfied;
    }
    // A character that died for good stops the world: no background
    // timers, no growing crops.
    if (builder.state.isGameOver) {
      return ConsumeTicksStopReason.gameOver;
    }

    final activeActionId = builder.state.currentActionId;

    // 1. Compute current background actions (may change each iteration)
    // Pass active action name so we can exclude respawn handling for it
    // (foreground handles respawn synchronously for the active action)
    final backgroundActions = _getBackgroundActions(
      builder.state,
      activeActionId: activeActionId,
    );

    // 2. Determine how many ticks to process this iteration
    Tick ticksThisIteration;

    if (activeActionId != null) {
      // Process foreground action until next "event"
      final action = registries.actionById(activeActionId);
      final (foregroundResult, ticksUsed) = _processForegroundAction(
        builder,
        action,
        ticksRemaining,
        random,
      );

      // Handle foreground result
      if (foregroundResult == ForegroundResult.stopped) {
        if (builder.state.isGameOver) return ConsumeTicksStopReason.gameOver;
        if (stopCondition != null) {
          // Running until a condition: the caller acts as soon as the
          // action stops, so time ends with the completion it stopped on
          // (the last log burnt, the steal that left HP too low). Counting
          // the rest of maxTicks would hand the caller free HP regen and
          // respawns.
          _applyBackgroundTicks(
            builder,
            backgroundActions,
            ticksUsed,
            random,
            activeActionId: activeActionId,
          );
          builder
            ..addElapsedTicks(ticksUsed)
            ..advanceClock(maxTicks - ticksRemaining + ticksUsed);
          return ConsumeTicksStopReason.actionStopped;
        }
        // Apply remaining ticks to background before exiting
        // Note: activeAction is now null after stopped, so pass null
        _applyBackgroundTicks(
          builder,
          backgroundActions,
          ticksRemaining,
          random,
        );
        builder.advanceClock(maxTicks);
        return ConsumeTicksStopReason.actionStopped;
      }
      ticksThisIteration = ticksUsed;
    } else {
      // No foreground action - consume all ticks for background actions
      ticksThisIteration = ticksRemaining;
    }

    // 3. Apply same ticks to ALL background actions
    _applyBackgroundTicks(
      builder,
      backgroundActions,
      ticksThisIteration,
      random,
      activeActionId: activeActionId,
    );

    ticksRemaining -= ticksThisIteration;
    builder.addElapsedTicks(ticksThisIteration);

    // If no foreground action, no mining background actions, and player is
    // fully healed, we're done
    final hasPlayerHpRegen = builder.state.isRegeneratingHp;
    if (activeActionId == null &&
        backgroundActions.isEmpty &&
        !hasPlayerHpRegen) {
      // Nothing more can happen, but the time still passes.
      builder.advanceClock(maxTicks);
      return ConsumeTicksStopReason.noProgressPossible;
    }

    // Safety: if no ticks were consumed, break to avoid infinite loop
    if (ticksThisIteration == 0) {
      builder.advanceClock(maxTicks);
      return ConsumeTicksStopReason.noProgressPossible;
    }
  }

  // Exhausted all ticks without condition being satisfied
  builder.advanceClock(maxTicks);
  return ConsumeTicksStopReason.maxTicksReached;
}

/// Main tick processing - handles foreground action (if any) and all
/// background actions in parallel.
///
/// Consumes exactly [ticks] ticks (or stops early if the action stops).
/// Returns ticks until the next scheduled event (for scheduling next wake).
Tick? consumeTicks(
  StateUpdateBuilder builder,
  Tick ticks, {
  required Random random,
}) {
  _consumeTicksCore(builder, ticks, random: random);
  return builder.calculateTicksUntilNextEvent();
}

/// Consumes ticks until a condition is met.
///
/// Unlike [consumeTicks] which processes a fixed number of ticks, this function
/// runs until [stopCondition] returns true. It checks the condition after each
/// action iteration (typically after each action completes).
///
/// [maxTicks] provides a safety limit to prevent infinite loops.
///
/// Returns why processing stopped, which callers can use to detect when
/// maxTicks was hit without the condition being satisfied.
///
/// Example:
/// ```dart
/// final reason = consumeTicksUntil(
///   builder,
///   random: random,
///   stopCondition: (state) => state.skillState(Skill.woodcutting).xp >= 100,
/// );
/// if (reason == ConsumeTicksStopReason.maxTicksReached) {
///   // Handle stuck state
/// }
/// ```
ConsumeTicksStopReason consumeTicksUntil(
  StateUpdateBuilder builder, {
  required Random random,
  required StopCondition stopCondition,
  Tick maxTicks = 360000, // 10 hours of game time
}) {
  return _consumeTicksCore(
    builder,
    maxTicks,
    random: random,
    stopCondition: stopCondition,
  );
}

/// Consumes a specified number of ticks and returns the changes.
///
/// With [batch], stretches of identical completions of the skills that
/// support it are resolved in one step (logic/doc/batching.md): the same
/// distribution of outcomes, far faster, but a different random sequence
/// than stepping each completion.
(TimeAway, GlobalState) consumeManyTicks(
  GlobalState state,
  Tick ticks, {
  required Random random,
  DateTime? endTime,
  bool batch = true,
}) {
  final registries = state.registries;
  final builder = StateUpdateBuilder(state, batchCompletions: batch);
  consumeTicks(builder, ticks, random: random);

  final startTime = state.updatedAt;
  final calculatedEndTime =
      endTime ??
      startTime.add(
        Duration(milliseconds: ticks * tickDuration.inMilliseconds),
      );

  // Build TimeAway with action details if there was an active action
  final activeActionId = state.currentActionId;
  // For TimeAway, we only need the action for predictions.
  // Combat actions return empty predictions anyway, so null is fine.
  final action = activeActionId != null
      ? registries.actionById(activeActionId)
      : null;
  // Convert stoppedAtTick to Duration if action stopped
  final stoppedAfter = builder.stoppedAtTick != null
      ? durationFromTicks(builder.stoppedAtTick!)
      : null;
  // Compute doubling chance and recipe selection for predictions
  var doublingChance = 0.0;
  RecipeSelection recipeSelection = const NoSelectedRecipe();
  Map<MelvorId, int>? effectiveInputs;
  if (action is SkillAction) {
    final modifierProvider = state.skillModifiers(action);
    doublingChance = action.expectedPrimaryMultiplier(modifierProvider) - 1;
    final actionState = state.actionState(action.id);
    recipeSelection = actionState.recipeSelection(action);
    effectiveInputs = state.effectiveInputs(action);
  }
  final timeAway = TimeAway(
    registries: registries,
    startTime: startTime,
    endTime: calculatedEndTime,
    activeSkill: state.activeSkill(),
    // Only pass SkillActions - CombatActions don't support predictions
    activeAction: action is SkillAction ? action : null,
    recipeSelection: recipeSelection,
    changes: builder.changes,
    masteryLevels: builder.state.actionStates.map(
      (key, value) => MapEntry(key, value.masteryLevel),
    ),
    stopReason: builder.stopReason,
    stoppedAfter: stoppedAfter,
    doublingChance: doublingChance,
    pendingLoot: builder.state.loot,
    effectiveInputs: effectiveInputs,
  );
  return (timeAway, builder.build());
}

/// Into the Mist, the one dungeon that never restarts on its own.
const _intoTheMist = MelvorId('melvorF:Into_the_Mist');

/// Whether a cleared dungeon or stronghold [sequenceId] starts again: only
/// with [GameplaySetting.autoRestartDungeon] on, and never Into the Mist
/// (CombatManager.onEnemyDeath).
bool sequenceRestarts(GameplaySettings settings, MelvorId sequenceId) =>
    settings[GameplaySetting.autoRestartDungeon] && sequenceId != _intoTheMist;

/// Swaps [catch_] for the easter egg's reward 0.01% of the time when it is
/// the egg's fish, its item is equipped, the Fishing mastery pool is full
/// and the fish is at mastery 99 (Melvor: fishing.js `easterEgg`). Rolls
/// only when the rest holds, so other rolls keep their sequence.
ItemStack _rollFishingEasterEgg(
  StateUpdateBuilder builder,
  FishingAction action,
  ItemStack catch_,
  Random random,
) {
  final state = builder.state;
  final egg = state.registries.fishing.easterEgg;
  if (egg == null ||
      catch_.item.id != egg.originalId ||
      !state.equipment.hasItemEquipped(egg.equippedId) ||
      state.actionState(action.id).masteryLevel < 99 ||
      state
              .skillState(Skill.fishing)
              .masteryPoolPercent(state.registries, Skill.fishing) <
          100 ||
      random.nextDouble() >= FishingEasterEgg.chance) {
    return catch_;
  }
  return ItemStack(
    state.registries.items.byId(egg.rewardId),
    count: catch_.count,
  );
}

/// Gives the Abnormal Log 0.01% of the time when a Lumberjack at mastery 99
/// has its pocket picked with the Thieving mastery pool full, the egg's item
/// equipped and its other item in the bank's first slot (Melvor:
/// thieving2.js `easterEgg`). Rolls only when the rest holds, so other
/// rolls keep their sequence.
void _rollThievingEasterEgg(
  StateUpdateBuilder builder,
  ThievingAction action,
  Random random,
) {
  final state = builder.state;
  final egg = thievingEasterEggFor(state, action);
  if (egg == null || random.nextDouble() >= ThievingEasterEgg.chance) return;
  builder.addInventory(
    ItemStack(state.registries.items.byId(egg.rewardId), count: 1),
  );
}

/// The easter egg a successful pickpocket of [action] rolls for, if its
/// conditions hold (see [ThievingEasterEgg]).
ThievingEasterEgg? thievingEasterEggFor(
  GlobalState state,
  ThievingAction action,
) {
  final egg = state.registries.thieving.easterEgg;
  if (egg == null ||
      action.id.localId != ThievingEasterEgg.npcId ||
      state.actionState(action.id).masteryLevel < 99 ||
      state
              .skillState(Skill.thieving)
              .masteryPoolPercent(state.registries, Skill.thieving) <
          100 ||
      !state.equipment.hasItemEquipped(egg.equippedId) ||
      state.stacksInTab(0).firstOrNull?.item.id != egg.positionedId) {
    return null;
  }
  return egg;
}

/// Drops what killing [action] gives outside a combat event: GP, bones and
/// (outside dungeons) its loot table. Melvor: `rewardForEnemyDeath`.
void _dropKillRewards(
  StateUpdateBuilder builder,
  CombatAction action,
  Random random, {
  required Dungeon? dungeon,
  required bool paysCurrency,
  required ModifierProvider combatModifiers,
  required bool isOnSlayerTask,
  required int monsterDebuffs,
  required MonsterCombatStats monsterStats,
}) {
  final isDungeon = dungeon != null;

  // Grant GP drop with combat currency modifiers applied.
  if (paysCurrency) {
    final gp = monsterCurrencyDrop(
      combatModifiers,
      Currency.gp,
      action.rollGpDrop(random),
      isOnSlayerTask: isOnSlayerTask,
      monsterDebuffs: monsterDebuffs,
    );
    if (gp > 0) builder.addCurrency(Currency.gp, gp);
  }
  // Player.rewardCurrencyForKill: a percent of the monster's best evasion.
  if (combatModifiers.anyCurrencyModifier(
        'currencyGainOnMonsterKillBasedOnEvasion',
      ) !=
      0) {
    final maxEvasion = max(
      monsterStats.meleeEvasion,
      max(monsterStats.rangedEvasion, monsterStats.magicEvasion),
    );
    payCombatCurrencies(
      builder,
      combatModifiers,
      (currency) =>
          maxEvasion *
          combatModifiers.currencyModifier(
            'currencyGainOnMonsterKillBasedOnEvasion',
            currency,
          ) /
          100,
    );
  }
  // ... and a flat amount per monster combat level (an Into the Abyss
  // synergy's Abyssal Pieces).
  const perLevel = 'flatCurrencyGainOnMonsterKillBasedOnCombatLevel';
  if (combatModifiers.anyCurrencyModifier(perLevel) != 0) {
    payCombatCurrencies(
      builder,
      combatModifiers,
      (currency) =>
          action.combatLevel *
          combatModifiers.currencyModifier(perLevel, currency),
    );
  }

  // Check if the player has the Amulet of Looting equipped.
  // When active, drops go directly to inventory instead of loot.
  // If inventory is full, items fall back to the loot container.
  final hasAutoLooting = combatModifiers.autoLooting > 0;

  // Ordinary drops share a loot slot only with this modifier
  // (CombatManager.dropEnemyLoot).
  final stackLoot = combatModifiers.allowLootContainerStacking > 0;

  final combatDoublingPercent = combatLootDoublingPercent(
    combatModifiers,
    action,
  );

  // Helper to apply loot doubling at [percent] (combat loot doubling by
  // default) to an item stack.
  ItemStack applyLootDoubling(ItemStack stack, {num? percent}) {
    final chance = percent ?? combatDoublingPercent;
    if (chance > 0 && random.nextDouble() * 100 < chance) {
      return ItemStack(stack.item, count: stack.count * 2);
    }
    return stack;
  }

  // noCombatDropChance: no bones, loot or signet half this kill; the
  // currency above is still paid.
  if (rollNoCombatDrops(combatModifiers, random)) return;

  // Drop bones if the monster has them (bones stack in loot).
  // In dungeons, bones only drop when the dungeon's dropBones flag is true.
  final bones = action.bones;
  if (bones != null && (dungeon?.dropBones ?? true)) {
    // convertBoneDropsIntoCake swaps the bones for cake before they are
    // buried or looted (CombatManager.dropEnemyBones).
    final boneItem = builder.registries.items.byId(bones.itemId);
    final quantity = boneDropQuantity(
      boneItem,
      bones.quantity,
      combatModifiers,
    );
    final item = combatModifiers.convertBoneDropsIntoCake > 0
        ? builder.registries.items.byId(_birthdayCakeSliceId)
        : boneItem;
    var stack = ItemStack(item, count: quantity);
    stack = applyLootDoubling(
      stack,
      percent: boneDropDoublingPercent(
        boneItem,
        combatDoublingPercent,
        combatModifiers,
      ),
    );
    final autoBurying = combatModifiers.autoBurying;
    if (autoBurying > 0 && item.isBone) {
      // Auto-buried bones never reach the loot
      // (CombatManager.dropEnemyBones).
      builder.addPrayerPoints(
        builder.state.autoBuryPoints(stack, autoBurying: autoBurying),
      );
    } else if (hasAutoLooting) {
      if (!builder.tryAddToInventory(stack)) {
        builder.addToLoot(stack, merge: true);
      }
    } else {
      builder.addToLoot(stack, merge: true);
    }
  }

  // Roll loot table if present (regular loot does NOT stack).
  // Dungeon monsters never drop their personal loot tables.
  if (!isDungeon) {
    final lootTable = action.lootTable;
    if (lootTable != null) {
      var loot = lootTable.roll(builder.registries.items, random);
      if (loot != null) {
        // CombatManager.dropEnemyLoot fires MonsterDrop, noting whether
        // the drop was a herb seed.
        builder.consumeCombatPotionCharge(
          ConsumesOnType.monsterDrop,
          random,
          herbSeedDrop:
              builder.registries.farming.herbForSeed(loot.item.id) != null,
          modifiers: combatModifiers,
        );
        loot = applySeedConversion(
          builder.registries,
          loot,
          combatModifiers,
          random,
        );
        loot = applyLootDoubling(loot);
        if (hasAutoLooting) {
          if (!builder.tryAddToInventory(loot)) {
            builder.addToLoot(loot, merge: stackLoot);
          }
        } else {
          builder.addToLoot(loot, merge: stackLoot);
        }
      }
    }
    // A monster with a barrier drops Barrier Dust with its loot, a
    // MonsterDrop like any other (CombatManager.dropBarrierDust).
    final dustCount = barrierDustDrop(action);
    if (dustCount > 0) {
      builder.consumeCombatPotionCharge(
        ConsumesOnType.monsterDrop,
        random,
        modifiers: combatModifiers,
      );
      final dust = applyLootDoubling(
        ItemStack(
          builder.registries.items.byId(barrierDustId),
          count: dustCount,
        ),
      );
      if (!hasAutoLooting || !builder.tryAddToInventory(dust)) {
        builder.addToLoot(dust, merge: stackLoot);
      }
    }
  }
  // The signet half goes straight to the bank; a full bank loses it.
  final signet = rollSignetDrop(
    action,
    combatModifiers,
    random,
    playerDamageType: builder.state.playerDamageType,
  );
  if (signet != null) {
    builder.addInventory(
      ItemStack(builder.registries.items.byId(signet), count: 1),
    );
  }
}
