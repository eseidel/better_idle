import 'package:logic/src/activity/active_activity.dart';
import 'package:logic/src/activity/combat_context.dart';
import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/combat_effects/special_attacks.dart';
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/xp.dart';
import 'package:logic/src/tick.dart';
import 'package:meta/meta.dart';

/// Base spawn time for monsters (3 seconds).
const Duration monsterSpawnDuration = Duration(seconds: 3);

/// Minimum monster spawn time (0.25 seconds = 250ms).
/// Even with maximum modifiers, spawn time cannot go below this.
const int minMonsterSpawnTicks = 3; // 0.25 seconds at 100ms/tick rounded up

/// Calculates the monster spawn ticks after applying modifiers.
///
/// [flatModifierMs] is the flatMonsterRespawnInterval modifier in milliseconds
/// (negative values reduce spawn time, e.g., -200 means -0.2s).
/// [base] is the unmodified spawn time: [monsterSpawnDuration] for the
/// main player, half that for Golbin Raid's (RaidPlayer.baseSpawnInterval).
Tick calculateMonsterSpawnTicks(
  int flatModifierMs, {
  Duration base = monsterSpawnDuration,
}) {
  final modifiedMs = base.inMilliseconds + flatModifierMs;
  // Convert to ticks (100ms per tick), clamping to minimum
  final ticks = (modifiedMs / 100).ceil();
  return ticks.clamp(minMonsterSpawnTicks, 1000); // Max ~100 seconds
}

/// Combat-specific state for fighting a monster.
///
/// A working view of the in-flight fight used by the tick loop. It is not
/// stored: [CombatActivity] holds it (its `progress` and `context`), and
/// [CombatActionState.fromActivity] reads it back out.
@immutable
class CombatActionState {
  const CombatActionState({
    required this.monsterId,
    required this.monsterHp,
    required this.playerAttackTicksRemaining,
    required this.monsterAttackTicksRemaining,
    this.spawnTicksRemaining,
    this.dungeonId,
    this.dungeonMonsterIndex,
    this.effects = CombatEffectsState.none,
    this.summonAttackTicksRemaining,
    this.attacks = CombatAttacksState.none,
    this.paused = false,
    this.rolledAttackType,
    this.monsterRegen,
  });

  /// Start a new combat against a monster, beginning with a spawn timer.
  ///
  /// [spawnTicks] is the number of ticks until the monster spawns,
  /// calculated using [calculateMonsterSpawnTicks] with modifiers.
  factory CombatActionState.start(
    CombatAction action,
    Stats playerStats, {
    required Tick spawnTicks,
  }) {
    final playerAttackTicks = secondsToTicks(playerStats.attackSpeed);
    final monsterAttackTicks = secondsToTicks(action.attackSpeed);
    return CombatActionState(
      monsterId: action.id,
      monsterHp: 0,
      playerAttackTicksRemaining: playerAttackTicks,
      monsterAttackTicksRemaining: monsterAttackTicks,
      spawnTicksRemaining: spawnTicks,
    );
  }

  /// Start a new dungeon run, fighting monsters in order.
  ///
  /// [spawnTicks] is the number of ticks until the first monster spawns,
  /// calculated using [calculateMonsterSpawnTicks] with modifiers.
  factory CombatActionState.startDungeon(
    CombatAction firstMonster,
    Stats playerStats,
    MelvorId dungeonId, {
    required Tick spawnTicks,
  }) {
    final playerAttackTicks = secondsToTicks(playerStats.attackSpeed);
    final monsterAttackTicks = secondsToTicks(firstMonster.attackSpeed);
    return CombatActionState(
      monsterId: firstMonster.id,
      monsterHp: 0,
      playerAttackTicksRemaining: playerAttackTicks,
      monsterAttackTicksRemaining: monsterAttackTicks,
      spawnTicksRemaining: spawnTicks,
      dungeonId: dungeonId,
      dungeonMonsterIndex: 0,
    );
  }

  /// Reads the fight in progress out of [activity].
  factory CombatActionState.fromActivity(CombatActivity activity) {
    final context = activity.context;
    final progress = activity.progress;
    final sequence = context is SequenceCombatContext ? context : null;
    return CombatActionState(
      monsterId: ActionId(Skill.combat.id, context.currentMonsterId),
      monsterHp: progress.monsterHp,
      playerAttackTicksRemaining: progress.playerAttackTicksRemaining,
      monsterAttackTicksRemaining: progress.monsterAttackTicksRemaining,
      spawnTicksRemaining: progress.spawnTicksRemaining,
      dungeonId: sequence?.sequenceId,
      dungeonMonsterIndex: sequence?.currentMonsterIndex,
      effects: progress.effects,
      summonAttackTicksRemaining: progress.summonAttackTicksRemaining,
      attacks: progress.attacks,
      paused: progress.paused,
      rolledAttackType: progress.rolledAttackType,
      monsterRegen: progress.monsterRegen,
    );
  }

  /// The ID of the monster being fought.
  final ActionId monsterId;
  final int monsterHp;
  final int playerAttackTicksRemaining;
  final int monsterAttackTicksRemaining;
  final int? spawnTicksRemaining;

  /// The dungeon ID if fighting in a dungeon (null for regular combat).
  final MelvorId? dungeonId;

  /// Current monster index in the dungeon (0-based). Null for regular combat.
  final int? dungeonMonsterIndex;

  /// Combat effects active on the player and the monster.
  final CombatEffectsState effects;

  /// Ticks until the player's familiar attacks, or null while no familiar
  /// attacks (none equipped, or the fight has just started and its timer
  /// is yet to be started).
  final int? summonAttackTicksRemaining;

  /// The special attacks each side is making or made last.
  final CombatAttacksState attacks;

  /// Whether a boss has spawned and the fight waits for the player to
  /// resume the dungeon (Melvor: `CombatManager.paused`).
  final bool paused;

  /// The attack type a monster with a `random` one rolled at spawn; null
  /// for every other monster.
  final AttackType? rolledAttackType;

  /// The monster's regeneration timer, or null before it spawns.
  final MonsterRegenState? monsterRegen;

  bool get isSpawning => spawnTicksRemaining != null;

  /// Returns true if currently in a dungeon run.
  bool get isInDungeon => dungeonId != null;

  CombatActionState copyWith({
    ActionId? monsterId,
    int? monsterHp,
    int? playerAttackTicksRemaining,
    int? monsterAttackTicksRemaining,
    int? spawnTicksRemaining,
    MelvorId? dungeonId,
    int? dungeonMonsterIndex,
    CombatEffectsState? effects,
    CombatAttacksState? attacks,
    AttackType? rolledAttackType,
    MonsterRegenState? monsterRegen,
  }) {
    return CombatActionState(
      monsterId: monsterId ?? this.monsterId,
      monsterHp: monsterHp ?? this.monsterHp,
      playerAttackTicksRemaining:
          playerAttackTicksRemaining ?? this.playerAttackTicksRemaining,
      monsterAttackTicksRemaining:
          monsterAttackTicksRemaining ?? this.monsterAttackTicksRemaining,
      spawnTicksRemaining: spawnTicksRemaining ?? this.spawnTicksRemaining,
      dungeonId: dungeonId ?? this.dungeonId,
      dungeonMonsterIndex: dungeonMonsterIndex ?? this.dungeonMonsterIndex,
      effects: effects ?? this.effects,
      summonAttackTicksRemaining: summonAttackTicksRemaining,
      attacks: attacks ?? this.attacks,
      paused: paused,
      rolledAttackType: rolledAttackType ?? this.rolledAttackType,
      monsterRegen: monsterRegen ?? this.monsterRegen,
    );
  }

  /// A copy whose familiar attacks in [ticks], or never when null.
  CombatActionState withSummonAttackTicks(int? ticks) => CombatActionState(
    monsterId: monsterId,
    monsterHp: monsterHp,
    playerAttackTicksRemaining: playerAttackTicksRemaining,
    monsterAttackTicksRemaining: monsterAttackTicksRemaining,
    spawnTicksRemaining: spawnTicksRemaining,
    dungeonId: dungeonId,
    dungeonMonsterIndex: dungeonMonsterIndex,
    effects: effects,
    summonAttackTicksRemaining: ticks,
    attacks: attacks,
    paused: paused,
    rolledAttackType: rolledAttackType,
    monsterRegen: monsterRegen,
  );
}

@immutable
sealed class RecipeSelection {
  const RecipeSelection();
}

/// This is used for actions without alternative recipes.
@immutable
class NoSelectedRecipe extends RecipeSelection {
  const NoSelectedRecipe();
}

/// This is used for actions with alternative recipes.
@immutable
class SelectedRecipe extends RecipeSelection {
  const SelectedRecipe({required this.index});
  final int index;
}

/// The serialized state of an Action in progress.
@immutable
class ActionState {
  // Not const: pre-computes masteryLevel from masteryXp for performance.
  ActionState({
    required this.masteryXp,
    this.cumulativeTicks = 0,
    this.selectedRecipeIndex,
    this.selectedItemId,
  }) : masteryLevel = levelForXp(masteryXp).clamp(1, 99);

  // Not const: matches primary constructor which pre-computes masteryLevel.
  // ignore: prefer_const_constructors_in_immutables
  ActionState._empty()
    : masteryXp = 0,
      cumulativeTicks = 0,
      selectedRecipeIndex = null,
      selectedItemId = null,
      masteryLevel = 1;

  /// Shared empty instance (immutable, safe to reuse).
  static final ActionState empty = ActionState._empty();

  factory ActionState.fromJson(Map<String, dynamic> json) {
    return ActionState(
      masteryXp: json['masteryXp'] as int,
      cumulativeTicks: json['cumulativeTicks'] as int? ?? 0,
      selectedRecipeIndex: json['selectedRecipeIndex'] as int?,
      selectedItemId: MelvorId.maybeFromJson(json['selectedItemId'] as String?),
    );
  }

  /// How much accumulated mastery xp this action has.
  final int masteryXp;

  /// Cumulative ticks spent performing this action.
  final int cumulativeTicks;

  /// The selected recipe index for actions with alternativeCosts.
  /// Null means no recipe has been selected, which can either be that
  /// this state is brand new and hasn't been written to disk yet, or that
  /// the action has no alternative recipes.
  /// Either way, the correct way to read this value is through recipeSelection.
  final int? selectedRecipeIndex;

  /// The item an Alt. Magic spell works on: the item it consumes, or the bar
  /// it superheats. Null until the player picks one.
  final MelvorId? selectedItemId;

  RecipeSelection recipeSelection(Action action) {
    if (action is SkillAction && action.recipe.hasAlternatives) {
      final existingIndex = selectedRecipeIndex;
      assert(
        existingIndex == null ||
            (existingIndex >= 0 &&
                existingIndex < action.recipe.alternatives!.length),
        'Selected recipe index $existingIndex '
        'is out of range for action ${action.id}',
      );
      return SelectedRecipe(index: selectedRecipeIndex ?? 0);
    }
    return const NoSelectedRecipe();
  }

  /// The mastery level for this action, derived from mastery XP.
  /// Capped at 99 even if XP exceeds the level 99 threshold.
  /// Pre-computed in the constructor for performance.
  final int masteryLevel;

  ActionState copyWith({
    int? masteryXp,
    int? cumulativeTicks,
    int? selectedRecipeIndex,
    MelvorId? selectedItemId,
  }) {
    return ActionState(
      masteryXp: masteryXp ?? this.masteryXp,
      cumulativeTicks: cumulativeTicks ?? this.cumulativeTicks,
      selectedRecipeIndex: selectedRecipeIndex ?? this.selectedRecipeIndex,
      selectedItemId: selectedItemId ?? this.selectedItemId,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'masteryXp': masteryXp,
      'cumulativeTicks': cumulativeTicks,
      if (selectedRecipeIndex != null)
        'selectedRecipeIndex': selectedRecipeIndex,
      if (selectedItemId != null) 'selectedItemId': selectedItemId!.toJson(),
    };
  }
}
