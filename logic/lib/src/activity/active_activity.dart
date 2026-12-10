import 'package:logic/src/activity/combat_context.dart';
import 'package:logic/src/combat_effects/effects_state.dart';
import 'package:logic/src/combat_effects/special_attacks.dart';
import 'package:logic/src/consume_ticks.dart' show HpRegenParams;
import 'package:logic/src/cooking_state.dart';
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/tick.dart';
import 'package:meta/meta.dart';

/// Base class for tracking the currently active activity.
///
/// Provides a type-safe model:
/// - [SkillActivity] for skill-based actions (woodcutting, mining, etc.)
/// - [CookingActivity] for cooking (multi-area progress tracking)
/// - [CombatActivity] for combat (monsters, dungeons)
/// - [AgilityActivity] for running an agility course (sequence of obstacles)
///
/// The key insight is that switching between skills is a top-level state
/// change, while switching within a skill (e.g., different recipes, different
/// monsters in a dungeon) is sub-state that doesn't change the activity
/// identity.
@immutable
sealed class ActiveActivity {
  const ActiveActivity({required this.progressTicks, required this.totalTicks});

  /// How many ticks have been spent on the current action/activity.
  final Tick progressTicks;

  /// Total ticks needed to complete the current action (for skill actions).
  /// For combat, this represents the attack timer.
  final Tick totalTicks;

  /// How many ticks remain until the current action completes.
  Tick get remainingTicks => totalTicks - progressTicks;

  /// Creates a copy with updated progress.
  ActiveActivity withProgress({required Tick progressTicks});

  /// Creates a restarted activity with progress reset but internal state
  /// preserved. Used when an action completes and needs to restart.
  ///
  /// Each activity type decides what state to preserve vs reset:
  /// - [SkillActivity]: Just resets progress
  /// - [CookingActivity]: Resets progress but preserves area progress
  /// - [CombatActivity]: Resets progress
  /// - [AgilityActivity]: Should not be restarted (uses advanceToNextObstacle)
  ActiveActivity restarted({required Tick newTotalTicks});

  /// Serializes the activity to JSON.
  Map<String, dynamic> toJson();

  /// Deserializes an activity from JSON.
  static ActiveActivity fromJson(Map<String, dynamic> json) {
    final type = json['type'] as String;
    return switch (type) {
      'skill' => SkillActivity.fromJson(json),
      'cooking' => CookingActivity.fromJson(json),
      'combat' => CombatActivity.fromJson(json),
      'agility' => AgilityActivity.fromJson(json),
      _ => throw ArgumentError('Unknown activity type: $type'),
    };
  }

  /// Deserializes an activity from JSON, returning null if [json] is null.
  static ActiveActivity? maybeFromJson(dynamic json) {
    if (json == null) return null;
    return fromJson(json as Map<String, dynamic>);
  }
}

/// Activity state for performing a skill action.
///
/// This represents actively performing a skill action like woodcutting,
/// mining, cooking, etc. The [skill] identifies which skill is active,
/// and [actionId] identifies the specific action within that skill.
///
/// The recipe choice for actions with alternative costs is not stored here:
/// it is a remembered player choice and lives on `ActionState`.
@immutable
class SkillActivity extends ActiveActivity {
  const SkillActivity({
    required this.skill,
    required this.actionId,
    required super.progressTicks,
    required super.totalTicks,
    this.secondaryActionId,
  });

  factory SkillActivity.fromJson(Map<String, dynamic> json) {
    return SkillActivity(
      skill: Skill.values.firstWhere((s) => s.id.toJson() == json['skill']),
      actionId: MelvorId.fromJson(json['actionId'] as String),
      progressTicks: json['progressTicks'] as int,
      totalTicks: json['totalTicks'] as int,
      secondaryActionId: json['secondaryActionId'] != null
          ? MelvorId.fromJson(json['secondaryActionId'] as String)
          : null,
    );
  }

  /// The skill being performed.
  final Skill skill;

  /// The specific action within the skill (e.g., Oak_Tree for Woodcutting).
  final MelvorId actionId;

  /// Secondary action for multi-tree woodcutting.
  /// When set, both the primary and secondary trees are cut each cycle.
  /// The primary tree (actionId) is the slower tree that sets the timer.
  /// The secondary tree produces logs scaled by M_Action multiplier.
  final MelvorId? secondaryActionId;

  SkillActivity copyWith({
    Skill? skill,
    MelvorId? actionId,
    Tick? progressTicks,
    Tick? totalTicks,
    MelvorId? secondaryActionId,
  }) {
    return SkillActivity(
      skill: skill ?? this.skill,
      actionId: actionId ?? this.actionId,
      progressTicks: progressTicks ?? this.progressTicks,
      totalTicks: totalTicks ?? this.totalTicks,
      secondaryActionId: secondaryActionId ?? this.secondaryActionId,
    );
  }

  @override
  SkillActivity withProgress({required Tick progressTicks}) {
    return SkillActivity(
      skill: skill,
      actionId: actionId,
      progressTicks: progressTicks,
      totalTicks: totalTicks,
      secondaryActionId: secondaryActionId,
    );
  }

  @override
  SkillActivity restarted({required Tick newTotalTicks}) {
    return SkillActivity(
      skill: skill,
      actionId: actionId,
      progressTicks: 0,
      totalTicks: newTotalTicks,
      secondaryActionId: secondaryActionId,
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'type': 'skill',
      'skill': skill.id.toJson(),
      'actionId': actionId.toJson(),
      'progressTicks': progressTicks,
      'totalTicks': totalTicks,
      if (secondaryActionId != null)
        'secondaryActionId': secondaryActionId!.toJson(),
    };
  }
}

/// Activity state for cooking with multi-area progress tracking.
///
/// Unlike [SkillActivity], cooking tracks progress for ALL three cooking areas:
/// - One "active" area with full XP/bonuses
/// - Other "passive" areas cooking at 5x slower rate (no XP/mastery)
///
/// This is separate from [SkillActivity] because:
/// - Cooking has parallel progress across multiple areas
/// - Progress for all areas must persist during a cooking session
/// - All area progress is automatically cleared when switching away
///   (the [CookingActivity] is replaced, taking all progress with it)
@immutable
class CookingActivity extends ActiveActivity {
  const CookingActivity({
    required this.activeArea,
    required this.activeRecipeId,
    required this.areaProgress,
    required super.progressTicks,
    required super.totalTicks,
  });

  factory CookingActivity.fromJson(Map<String, dynamic> json) {
    final areaProgressJson =
        json['areaProgress'] as Map<String, dynamic>? ?? {};
    final areaProgress = <CookingArea, CookingAreaProgress>{};
    for (final entry in areaProgressJson.entries) {
      final area = CookingArea.values.firstWhere((a) => a.name == entry.key);
      areaProgress[area] = CookingAreaProgress.fromJson(
        entry.value as Map<String, dynamic>,
      );
    }
    return CookingActivity(
      activeArea: CookingArea.values.firstWhere(
        (a) => a.name == json['activeArea'],
      ),
      activeRecipeId: ActionId.fromJson(json['activeRecipeId'] as String),
      areaProgress: areaProgress,
      progressTicks: json['progressTicks'] as int,
      totalTicks: json['totalTicks'] as int,
    );
  }

  /// The active cooking area (Fire, Furnace, or Pot).
  final CookingArea activeArea;

  /// The recipe being actively cooked (in the active area).
  final ActionId activeRecipeId;

  /// Progress state for each cooking area that has a recipe assigned.
  /// Only includes areas with recipes; empty areas are not tracked.
  final Map<CookingArea, CookingAreaProgress> areaProgress;

  /// Returns progress for a specific area, or null if not active.
  CookingAreaProgress? progressForArea(CookingArea area) => areaProgress[area];

  @override
  CookingActivity withProgress({required Tick progressTicks}) {
    return CookingActivity(
      activeArea: activeArea,
      activeRecipeId: activeRecipeId,
      areaProgress: areaProgress,
      progressTicks: progressTicks,
      totalTicks: totalTicks,
    );
  }

  @override
  CookingActivity restarted({required Tick newTotalTicks}) {
    // Preserve areaProgress so passive cooking areas keep their progress
    return CookingActivity(
      activeArea: activeArea,
      activeRecipeId: activeRecipeId,
      areaProgress: areaProgress,
      progressTicks: 0,
      totalTicks: newTotalTicks,
    );
  }

  /// Returns a copy with updated progress for a specific area.
  CookingActivity withAreaProgress(
    CookingArea area,
    CookingAreaProgress progress,
  ) {
    final newProgress = Map<CookingArea, CookingAreaProgress>.from(areaProgress)
      ..[area] = progress;
    return CookingActivity(
      activeArea: activeArea,
      activeRecipeId: activeRecipeId,
      areaProgress: newProgress,
      progressTicks: progressTicks,
      totalTicks: totalTicks,
    );
  }

  CookingActivity copyWith({
    CookingArea? activeArea,
    ActionId? activeRecipeId,
    Map<CookingArea, CookingAreaProgress>? areaProgress,
    Tick? progressTicks,
    Tick? totalTicks,
  }) {
    return CookingActivity(
      activeArea: activeArea ?? this.activeArea,
      activeRecipeId: activeRecipeId ?? this.activeRecipeId,
      areaProgress: areaProgress ?? this.areaProgress,
      progressTicks: progressTicks ?? this.progressTicks,
      totalTicks: totalTicks ?? this.totalTicks,
    );
  }

  @override
  Map<String, dynamic> toJson() {
    final areaProgressJson = <String, dynamic>{};
    for (final entry in areaProgress.entries) {
      areaProgressJson[entry.key.name] = entry.value.toJson();
    }
    return {
      'type': 'cooking',
      'activeArea': activeArea.name,
      'activeRecipeId': activeRecipeId.toJson(),
      'areaProgress': areaProgressJson,
      'progressTicks': progressTicks,
      'totalTicks': totalTicks,
    };
  }
}

/// Progress state for a single cooking area during active cooking.
///
/// Tracks the countdown timer for the current recipe being cooked in this area.
@immutable
class CookingAreaProgress {
  const CookingAreaProgress({
    required this.recipeId,
    required this.ticksRemaining,
    required this.totalTicks,
  });

  factory CookingAreaProgress.fromJson(Map<String, dynamic> json) {
    return CookingAreaProgress(
      recipeId: ActionId.fromJson(json['recipeId'] as String),
      ticksRemaining: json['ticksRemaining'] as int,
      totalTicks: json['totalTicks'] as int,
    );
  }

  /// The recipe being cooked in this area.
  final ActionId recipeId;

  /// Ticks remaining until this cook completes (countdown).
  final Tick ticksRemaining;

  /// Total ticks for the recipe (for progress bar display).
  final Tick totalTicks;

  /// Returns the completed fraction (0.0 to 1.0).
  double get completedFraction => 1.0 - (ticksRemaining / totalTicks);

  CookingAreaProgress copyWith({
    ActionId? recipeId,
    Tick? ticksRemaining,
    Tick? totalTicks,
  }) {
    return CookingAreaProgress(
      recipeId: recipeId ?? this.recipeId,
      ticksRemaining: ticksRemaining ?? this.ticksRemaining,
      totalTicks: totalTicks ?? this.totalTicks,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'recipeId': recipeId.toJson(),
      'ticksRemaining': ticksRemaining,
      'totalTicks': totalTicks,
    };
  }
}

/// Activity state for combat (monsters and dungeons).
///
/// This represents actively fighting, either a single monster or
/// progressing through a dungeon. The [context] identifies what type
/// of combat we're in, and [progress] tracks the combat state.
@immutable
class CombatActivity extends ActiveActivity {
  const CombatActivity({
    required this.context,
    required this.progress,
    required super.progressTicks,
    required super.totalTicks,
  });

  factory CombatActivity.fromJson(Map<String, dynamic> json) {
    return CombatActivity(
      context: CombatContext.fromJson(json['context'] as Map<String, dynamic>),
      progress: CombatProgressState.fromJson(
        json['progress'] as Map<String, dynamic>,
      ),
      progressTicks: json['progressTicks'] as int,
      totalTicks: json['totalTicks'] as int,
    );
  }

  /// The combat context (monster, dungeon, etc.).
  final CombatContext context;

  /// Combat progress state (HP, attack timers, etc.).
  final CombatProgressState progress;

  @override
  CombatActivity withProgress({required Tick progressTicks}) {
    return CombatActivity(
      context: context,
      progress: progress,
      progressTicks: progressTicks,
      totalTicks: totalTicks,
    );
  }

  @override
  CombatActivity restarted({required Tick newTotalTicks}) {
    return CombatActivity(
      context: context,
      progress: progress,
      progressTicks: 0,
      totalTicks: newTotalTicks,
    );
  }

  CombatActivity copyWith({
    CombatContext? context,
    CombatProgressState? progress,
    Tick? progressTicks,
    Tick? totalTicks,
  }) {
    return CombatActivity(
      context: context ?? this.context,
      progress: progress ?? this.progress,
      progressTicks: progressTicks ?? this.progressTicks,
      totalTicks: totalTicks ?? this.totalTicks,
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'type': 'combat',
      'context': context.toJson(),
      'progress': progress.toJson(),
      'progressTicks': progressTicks,
      'totalTicks': totalTicks,
    };
  }
}

/// Combat progress state tracking HP and attack timers.
@immutable
class CombatProgressState {
  const CombatProgressState({
    required this.monsterHp,
    required this.playerAttackTicksRemaining,
    required this.monsterAttackTicksRemaining,
    this.monsterBarrier = 0,
    this.spawnTicksRemaining,
    this.effects = CombatEffectsState.none,
    this.summonAttackTicksRemaining,
    this.attacks = CombatAttacksState.none,
    this.paused = false,
    this.rolledAttackType,
    this.monsterRegen,
  });

  /// A fight against [monster] that has yet to start: the monster spawns
  /// in [spawnTicks] and both attack timers are full.
  factory CombatProgressState.start(
    CombatAction monster,
    Stats playerStats, {
    required Tick spawnTicks,
  }) {
    return CombatProgressState(
      monsterHp: 0,
      playerAttackTicksRemaining: attackIntervalTicks(playerStats.attackSpeed),
      monsterAttackTicksRemaining: attackIntervalTicks(monster.attackSpeed),
      spawnTicksRemaining: spawnTicks,
    );
  }

  factory CombatProgressState.fromJson(Map<String, dynamic> json) {
    return CombatProgressState(
      monsterHp: json['monsterHp'] as int,
      monsterBarrier: json['monsterBarrier'] as int? ?? 0,
      playerAttackTicksRemaining: json['playerAttackTicksRemaining'] as int,
      monsterAttackTicksRemaining: json['monsterAttackTicksRemaining'] as int,
      spawnTicksRemaining: json['spawnTicksRemaining'] as int?,
      effects: CombatEffectsState.maybeFromJson(json['effects']),
      summonAttackTicksRemaining: json['summonAttackTicksRemaining'] as int?,
      attacks: CombatAttacksState.maybeFromJson(json['attacks']),
      paused: json['paused'] as bool? ?? false,
      rolledAttackType: switch (json['rolledAttackType']) {
        final String type => AttackType.fromJson(type),
        _ => null,
      },
      monsterRegen: MonsterRegenState.maybeFromJson(json['monsterRegen']),
    );
  }

  /// Current HP of the monster being fought.
  final int monsterHp;

  /// The monster's barrier left (Atlas of Discovery): while above 0, only
  /// the familiar and barrier damage-over-time hurt it.
  final int monsterBarrier;

  /// Ticks until the player's next attack.
  final int playerAttackTicksRemaining;

  /// Ticks until the monster's next attack.
  final int monsterAttackTicksRemaining;

  /// Ticks until the monster spawns (null if already spawned).
  final int? spawnTicksRemaining;

  /// Combat effects active on the player and the monster.
  final CombatEffectsState effects;

  /// Ticks until the player's familiar attacks (null if none attacks).
  final int? summonAttackTicksRemaining;

  /// The special attacks each side is making or made last.
  final CombatAttacksState attacks;

  /// Whether a boss has spawned and waits for the player to resume the
  /// dungeon before the fight starts.
  final bool paused;

  /// The attack type a monster with a `random` one rolled at spawn; null
  /// for every other monster.
  final AttackType? rolledAttackType;

  /// The monster's regeneration timer, or null before it spawns.
  final MonsterRegenState? monsterRegen;

  /// Returns true if the monster is currently spawning.
  bool get isSpawning => spawnTicksRemaining != null;

  CombatProgressState copyWith({
    int? monsterHp,
    int? monsterBarrier,
    int? playerAttackTicksRemaining,
    int? monsterAttackTicksRemaining,
    int? spawnTicksRemaining,
    CombatEffectsState? effects,
    CombatAttacksState? attacks,
    AttackType? rolledAttackType,
    MonsterRegenState? monsterRegen,
  }) {
    return CombatProgressState(
      monsterHp: monsterHp ?? this.monsterHp,
      monsterBarrier: monsterBarrier ?? this.monsterBarrier,
      playerAttackTicksRemaining:
          playerAttackTicksRemaining ?? this.playerAttackTicksRemaining,
      monsterAttackTicksRemaining:
          monsterAttackTicksRemaining ?? this.monsterAttackTicksRemaining,
      spawnTicksRemaining: spawnTicksRemaining ?? this.spawnTicksRemaining,
      effects: effects ?? this.effects,
      summonAttackTicksRemaining: summonAttackTicksRemaining,
      attacks: attacks ?? this.attacks,
      paused: paused,
      rolledAttackType: rolledAttackType ?? this.rolledAttackType,
      monsterRegen: monsterRegen ?? this.monsterRegen,
    );
  }

  /// A copy whose familiar attacks in [ticks], or never when null.
  CombatProgressState withSummonAttackTicks(int? ticks) => CombatProgressState(
    monsterHp: monsterHp,
    monsterBarrier: monsterBarrier,
    playerAttackTicksRemaining: playerAttackTicksRemaining,
    monsterAttackTicksRemaining: monsterAttackTicksRemaining,
    spawnTicksRemaining: spawnTicksRemaining,
    effects: effects,
    summonAttackTicksRemaining: ticks,
    attacks: attacks,
    paused: paused,
    rolledAttackType: rolledAttackType,
    monsterRegen: monsterRegen,
  );

  Map<String, dynamic> toJson() {
    final effectsJson = effects.toJson();
    final attacksJson = attacks.toJson();
    return {
      'monsterHp': monsterHp,
      if (monsterBarrier != 0) 'monsterBarrier': monsterBarrier,
      'playerAttackTicksRemaining': playerAttackTicksRemaining,
      'monsterAttackTicksRemaining': monsterAttackTicksRemaining,
      if (spawnTicksRemaining != null)
        'spawnTicksRemaining': spawnTicksRemaining,
      'effects': ?effectsJson,
      'summonAttackTicksRemaining': ?summonAttackTicksRemaining,
      'attacks': ?attacksJson,
      if (paused) 'paused': true,
      'rolledAttackType': ?rolledAttackType?.name,
      'monsterRegen': ?monsterRegen?.toJson(),
    };
  }
}

/// A monster's hit point regeneration in a fight (Enemy.regen, enemy.js):
/// its timer and the regeneration buffered from damage taken
/// (`regenPerDamageTaken`), added to the next.
@immutable
class MonsterRegenState {
  const MonsterRegenState({required this.ticksRemaining, this.buffered = 0});

  /// A timer just started for a monster read through [modifier]: one
  /// regeneration interval (Character.hpRegenInterval) away.
  MonsterRegenState.start(num Function(String name) modifier)
    : this(ticksRemaining: intervalTicks(modifier));

  /// Ticks between a monster's regenerations.
  static Tick intervalTicks(num Function(String name) modifier) =>
      HpRegenParams.intervalTicks(modifier('flatRegenerationInterval'));

  static MonsterRegenState? maybeFromJson(dynamic json) {
    if (json is! Map<String, dynamic>) return null;
    return MonsterRegenState(
      ticksRemaining: json['ticksRemaining'] as int,
      buffered: json['buffered'] as int? ?? 0,
    );
  }

  /// Ticks until the monster next regenerates.
  final Tick ticksRemaining;

  /// Hit points added to the next regeneration.
  final int buffered;

  /// This timer [ticks] later, with no regeneration due.
  MonsterRegenState elapse(Tick ticks) => MonsterRegenState(
    ticksRemaining: ticksRemaining - ticks,
    buffered: buffered,
  );

  /// This state after an attack hit the monster for [damage], buffering
  /// `regenPerDamageTaken` percent of it (Character.attack).
  MonsterRegenState afterHit(int damage, num regenPerDamageTaken) =>
      MonsterRegenState(
        ticksRemaining: ticksRemaining,
        buffered: buffered + (damage * regenPerDamageTaken / 100).floor(),
      );

  /// Advances the timer [ticks] for a monster at [hp] of [maxHp], read
  /// through [modifier], in a game mode with [numberMultiplier]. When it
  /// runs out on a living monster, the monster regenerates
  /// ([HpRegenParams.monsterHeal], spending [buffered]) and the timer starts
  /// over (Enemy.regen).
  ({int hp, MonsterRegenState regen}) advance(
    Tick ticks,
    num Function(String name) modifier, {
    required int hp,
    required int maxHp,
    required int numberMultiplier,
  }) {
    final left = ticksRemaining - ticks;
    if (left > 0 || hp <= 0) {
      return (
        hp: hp,
        regen: MonsterRegenState(ticksRemaining: left, buffered: buffered),
      );
    }
    final heal = HpRegenParams.monsterHeal(
      modifier,
      hp: hp,
      maxHp: maxHp,
      buffered: buffered,
      numberMultiplier: numberMultiplier,
    );
    return (
      hp: hp + (heal ?? 0),
      regen: MonsterRegenState(
        ticksRemaining: intervalTicks(modifier),
        buffered: heal == null ? buffered : 0,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MonsterRegenState &&
      other.ticksRemaining == ticksRemaining &&
      other.buffered == buffered;

  @override
  int get hashCode => Object.hash(ticksRemaining, buffered);

  Map<String, dynamic> toJson() => {
    'ticksRemaining': ticksRemaining,
    if (buffered != 0) 'buffered': buffered,
  };
}

/// Activity state for running an agility course.
///
/// This represents actively running through a sequence of obstacles.
/// Like dungeons, the course loops through obstacles in order.
/// XP and GP are awarded after each obstacle completes.
///
/// This is separate from [SkillActivity] because agility courses are
/// fundamentally different from other skills:
/// - [SkillActivity] repeats a single action over and over (e.g., chop Oak
///   trees repeatedly). All iterations have the same duration and rewards.
/// - [AgilityActivity] progresses through a sequence of *different* actions
///   (obstacles), each with its own duration and rewards. It tracks which
///   obstacle in the sequence is currently being performed.
///
/// This pattern is similar to how dungeons work in combat - you fight through
/// a sequence of different monsters rather than the same one repeatedly.
@immutable
class AgilityActivity extends ActiveActivity {
  const AgilityActivity({
    required this.obstacleIds,
    required this.currentObstacleIndex,
    required super.progressTicks,
    required super.totalTicks,
  });

  factory AgilityActivity.fromJson(Map<String, dynamic> json) {
    return AgilityActivity(
      obstacleIds: (json['obstacleIds'] as List<dynamic>)
          .map((e) => ActionId.fromJson(e as String))
          .toList(),
      currentObstacleIndex: json['currentObstacleIndex'] as int,
      progressTicks: json['progressTicks'] as int,
      totalTicks: json['totalTicks'] as int,
    );
  }

  /// The list of obstacle ActionIds in the course, in slot order.
  final List<ActionId> obstacleIds;

  /// The current obstacle index (0-based).
  final int currentObstacleIndex;

  /// Returns the ActionId of the current obstacle.
  ActionId get currentObstacleId => obstacleIds[currentObstacleIndex];

  /// Returns true if currently on the last obstacle in the course.
  bool get isLastObstacle => currentObstacleIndex == obstacleIds.length - 1;

  /// Returns the total number of obstacles in the course.
  int get obstacleCount => obstacleIds.length;

  /// Returns a new activity with the obstacle index advanced by one.
  /// Wraps around to 0 if at the end (for course restart).
  AgilityActivity advanceToNextObstacle({required int newTotalTicks}) {
    final nextIndex = (currentObstacleIndex + 1) % obstacleIds.length;
    return AgilityActivity(
      obstacleIds: obstacleIds,
      currentObstacleIndex: nextIndex,
      progressTicks: 0,
      totalTicks: newTotalTicks,
    );
  }

  @override
  AgilityActivity withProgress({required Tick progressTicks}) {
    return AgilityActivity(
      obstacleIds: obstacleIds,
      currentObstacleIndex: currentObstacleIndex,
      progressTicks: progressTicks,
      totalTicks: totalTicks,
    );
  }

  @override
  AgilityActivity restarted({required Tick newTotalTicks}) {
    // For agility, restart means reset progress on the current obstacle.
    // Use advanceToNextObstacle for course progression.
    return AgilityActivity(
      obstacleIds: obstacleIds,
      currentObstacleIndex: currentObstacleIndex,
      progressTicks: 0,
      totalTicks: newTotalTicks,
    );
  }

  AgilityActivity copyWith({
    List<ActionId>? obstacleIds,
    int? currentObstacleIndex,
    Tick? progressTicks,
    Tick? totalTicks,
  }) {
    return AgilityActivity(
      obstacleIds: obstacleIds ?? this.obstacleIds,
      currentObstacleIndex: currentObstacleIndex ?? this.currentObstacleIndex,
      progressTicks: progressTicks ?? this.progressTicks,
      totalTicks: totalTicks ?? this.totalTicks,
    );
  }

  @override
  Map<String, dynamic> toJson() {
    return {
      'type': 'agility',
      'obstacleIds': obstacleIds.map((e) => e.toJson()).toList(),
      'currentObstacleIndex': currentObstacleIndex,
      'progressTicks': progressTicks,
      'totalTicks': totalTicks,
    };
  }
}
