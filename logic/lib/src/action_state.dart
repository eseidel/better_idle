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
  // Takes any number (a level's start XP is an int) and stores a double.
  ActionState({
    required num masteryXp,
    this.cumulativeTicks = 0,
    this.selectedRecipeIndex,
    this.selectedItemId,
  }) : masteryXp = masteryXp.toDouble(),
       masteryLevel = levelForXp(masteryXp).clamp(1, 99);

  // Not const: matches primary constructor which pre-computes masteryLevel.
  // ignore: prefer_const_constructors_in_immutables
  ActionState._empty()
    : masteryXp = 0.0,
      cumulativeTicks = 0,
      selectedRecipeIndex = null,
      selectedItemId = null,
      masteryLevel = 1;

  /// Shared empty instance (immutable, safe to reuse).
  static final ActionState empty = ActionState._empty();

  factory ActionState.fromJson(Map<String, dynamic> json) {
    return ActionState(
      masteryXp: (json['masteryXp'] as num).toDouble(),
      cumulativeTicks: json['cumulativeTicks'] as int? ?? 0,
      selectedRecipeIndex: json['selectedRecipeIndex'] as int?,
      selectedItemId: MelvorId.maybeFromJson(json['selectedItemId'] as String?),
    );
  }

  /// How much accumulated mastery xp this action has. Fractional, like
  /// Melvor's (`SkillWithMastery.encode` writes it as a float64).
  final double masteryXp;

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
    num? masteryXp,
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
