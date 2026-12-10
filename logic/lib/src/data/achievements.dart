import 'package:logic/src/completion.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/state.dart';
import 'package:meta/meta.dart';

/// A kind of state change that can earn an achievement.
///
/// Each condition lists the triggers that can flip it from unmet to met, so
/// a change re-checks only the achievements that could have been earned by
/// it rather than all of them.
enum AchievementTrigger {
  /// Any skill gained a level.
  skillLevel,

  /// A skill reached level 99.
  skill99,

  /// An action reached mastery level 99.
  mastery99,

  /// An item was found for the first time.
  itemFound,

  /// The player killed a monster.
  monsterKill,

  /// The player killed a monster for the first time.
  newMonster,

  /// A monster killed the player.
  playerDied,

  /// A pet was unlocked.
  pet,

  /// The bank grew.
  bankSlots,
}

/// The completion categories an achievement can ask to finish.
enum CompletionCategory {
  skills('skill'),
  mastery('mastery'),
  items('item'),
  monsters('monster'),
  pets('pet');

  const CompletionCategory(this.noun);

  /// Singular noun used in descriptions, such as "item".
  final String noun;

  CompletionProgress progressIn(Completion completion) => switch (this) {
    skills => completion.skills,
    mastery => completion.mastery,
    items => completion.items,
    monsters => completion.monsters,
    pets => completion.pets,
  };
}

/// One thing an achievement asks for.
@immutable
sealed class AchievementCondition {
  const AchievementCondition();

  /// Whether [state] satisfies this condition.
  bool isMet(GlobalState state);

  /// The changes that can make this condition become met.
  Set<AchievementTrigger> get triggers;
}

/// A condition Melvor expresses as a data requirement (`SkillLevel`,
/// `MonsterKilled`, `ItemFound`, `AllSkillLevels`, `Completion`).
class RequirementCondition extends AchievementCondition {
  const RequirementCondition(this.requirement);

  final ShopRequirement requirement;

  @override
  bool isMet(GlobalState state) => requirement.isMet(state);

  @override
  Set<AchievementTrigger> get triggers => switch (requirement) {
    SkillLevelRequirement() => const {AchievementTrigger.skillLevel},
    AllSkillLevelsRequirement() => const {AchievementTrigger.skillLevel},
    ItemFoundRequirement() => const {AchievementTrigger.itemFound},
    MonsterKilledRequirement() => const {AchievementTrigger.monsterKill},
    CompletionRequirement() => _completionTriggers,
    // Never met, so nothing needs to re-check it.
    _ => const {},
  };
}

/// Everything that can raise completion to 100% in some category.
const Set<AchievementTrigger> _completionTriggers = {
  AchievementTrigger.skill99,
  AchievementTrigger.mastery99,
  AchievementTrigger.itemFound,
  AchievementTrigger.newMonster,
  AchievementTrigger.pet,
};

/// Always met: Melvor's "character created" achievement.
class AlwaysCondition extends AchievementCondition {
  const AlwaysCondition();

  @override
  bool isMet(GlobalState state) => true;

  @override
  Set<AchievementTrigger> get triggers => const {};
}

/// Any skill above its starting level.
class AnySkillLeveledCondition extends AchievementCondition {
  const AnySkillLeveledCondition();

  @override
  bool isMet(GlobalState state) => Skill.leveled.any(
    (skill) => state.skillState(skill).skillLevel > skill.startingLevel,
  );

  @override
  Set<AchievementTrigger> get triggers => const {AchievementTrigger.skillLevel};
}

/// Any skill at or above [level].
class AnySkillAtLevelCondition extends AchievementCondition {
  const AnySkillAtLevelCondition(this.level);

  final int level;

  @override
  bool isMet(GlobalState state) =>
      Skill.leveled.any((skill) => state.skillState(skill).skillLevel >= level);

  @override
  Set<AchievementTrigger> get triggers => const {AchievementTrigger.skillLevel};
}

/// Any action at or above mastery [level].
class AnyMasteryAtLevelCondition extends AchievementCondition {
  const AnyMasteryAtLevelCondition(this.level);

  final int level;

  @override
  bool isMet(GlobalState state) =>
      state.actionStates.values.any((action) => action.masteryLevel >= level);

  @override
  Set<AchievementTrigger> get triggers => const {AchievementTrigger.mastery99};
}

/// At least one pet unlocked.
class AnyPetCondition extends AchievementCondition {
  const AnyPetCondition();

  @override
  bool isMet(GlobalState state) => state.unlockedPets.isNotEmpty;

  @override
  Set<AchievementTrigger> get triggers => const {AchievementTrigger.pet};
}

/// [category] of the completion log at 100%.
class CategoryCompletedCondition extends AchievementCondition {
  const CategoryCompletedCondition(this.category);

  final CompletionCategory category;

  @override
  bool isMet(GlobalState state) {
    final progress = category.progressIn(state.completion);
    return progress.maximum > 0 && progress.isComplete;
  }

  @override
  Set<AchievementTrigger> get triggers => _completionTriggers;
}

/// A bank of at least [slots] slots.
class BankSlotsCondition extends AchievementCondition {
  const BankSlotsCondition(this.slots);

  final int slots;

  @override
  bool isMet(GlobalState state) => state.inventoryCapacity >= slots;

  @override
  Set<AchievementTrigger> get triggers => const {AchievementTrigger.bankSlots};
}

/// Killed by [monsterId] at least once.
class KilledByMonsterCondition extends AchievementCondition {
  const KilledByMonsterCondition(this.monsterId);

  final MelvorId monsterId;

  @override
  bool isMet(GlobalState state) =>
      state.statistics.killedByCount(monsterId) > 0;

  @override
  Set<AchievementTrigger> get triggers => const {AchievementTrigger.playerDied};
}

/// The character died in a permadeath mode (Melvor unlocks this one in
/// `CombatManager.onPlayerDeath` rather than through `isAchievementMet`).
class PermadeathCondition extends AchievementCondition {
  const PermadeathCondition();

  @override
  bool isMet(GlobalState state) => state.gravestone != null;

  @override
  Set<AchievementTrigger> get triggers => const {AchievementTrigger.playerDied};
}

/// One of Melvor's achievements (its Steam achievements, `steamAchievements`
/// in melvorFull.json).
///
/// Melvor keeps their names on Steam, not in the game data, so [name] and
/// [description] are written from the conditions when the data is loaded.
@immutable
class Achievement {
  const Achievement({
    required this.id,
    required this.name,
    required this.description,
    required this.conditions,
    this.requiredGameModeId,
  });

  final MelvorId id;
  final String name;
  final String description;

  /// All must hold. Empty conditions mean an achievement whose rule Melvor
  /// hardcodes and this game does not implement; it is never earned.
  final List<AchievementCondition> conditions;

  /// The game mode the save must be playing, or null for any mode.
  final MelvorId? requiredGameModeId;

  /// Whether the save's game mode allows earning this achievement.
  bool isAvailableIn(GlobalState state) =>
      requiredGameModeId == null || requiredGameModeId == state.gameMode.id;

  /// Whether [state] has earned this achievement (Melvor
  /// `Game.isAchievementMet`).
  bool isMet(GlobalState state) =>
      conditions.isNotEmpty &&
      isAvailableIn(state) &&
      conditions.every((c) => c.isMet(state));

  /// The changes that can earn this achievement.
  Set<AchievementTrigger> get triggers => {
    for (final condition in conditions) ...condition.triggers,
  };
}

/// Every achievement, indexed by the triggers that can earn it.
class AchievementRegistry {
  AchievementRegistry(this.all)
    : _byId = {for (final a in all) a.id: a},
      _byTrigger = _indexByTrigger(all);

  const AchievementRegistry.empty()
    : all = const [],
      _byId = const {},
      _byTrigger = const {};

  /// Every achievement, in data order.
  final List<Achievement> all;
  final Map<MelvorId, Achievement> _byId;
  final Map<AchievementTrigger, List<Achievement>> _byTrigger;

  static Map<AchievementTrigger, List<Achievement>> _indexByTrigger(
    List<Achievement> all,
  ) {
    final index = <AchievementTrigger, List<Achievement>>{};
    for (final achievement in all) {
      for (final trigger in achievement.triggers) {
        (index[trigger] ??= []).add(achievement);
      }
    }
    return index;
  }

  /// The achievement with [id], or null.
  Achievement? byId(MelvorId id) => _byId[id];

  /// Achievements that [trigger] could earn.
  List<Achievement> triggeredBy(AchievementTrigger trigger) =>
      _byTrigger[trigger] ?? const [];
}

/// The rules Melvor hardcodes for achievements whose data has no
/// requirements (`Game.isAchievementMet`), keyed by local ID.
const Map<String, AchievementCondition> _hardcodedConditions = {
  'NEW_ACHIEVEMENT_1_0': AlwaysCondition(),
  'NEW_ACHIEVEMENT_1_1': AnySkillLeveledCondition(),
  'NEW_ACHIEVEMENT_1_2': AnyPetCondition(),
  'NEW_ACHIEVEMENT_1_3': AnySkillAtLevelCondition(99),
  'NEW_ACHIEVEMENT_1_4': AnyMasteryAtLevelCondition(99),
  'NEW_ACHIEVEMENT_1_26': CategoryCompletedCondition(CompletionCategory.items),
  'NEW_ACHIEVEMENT_3_20': CategoryCompletedCondition(CompletionCategory.items),
  'NEW_ACHIEVEMENT_1_27': CategoryCompletedCondition(CompletionCategory.pets),
  'NEW_ACHIEVEMENT_3_21': CategoryCompletedCondition(CompletionCategory.pets),
  'NEW_ACHIEVEMENT_1_28': CategoryCompletedCondition(
    CompletionCategory.mastery,
  ),
  'NEW_ACHIEVEMENT_3_22': CategoryCompletedCondition(
    CompletionCategory.mastery,
  ),
  'NEW_ACHIEVEMENT_1_29': CategoryCompletedCondition(
    CompletionCategory.monsters,
  ),
  'NEW_ACHIEVEMENT_3_23': CategoryCompletedCondition(
    CompletionCategory.monsters,
  ),
  'NEW_ACHIEVEMENT_2_24': BankSlotsCondition(80),
  'NEW_ACHIEVEMENT_2_25': BankSlotsCondition(100),
  'NEW_ACHIEVEMENT_2_26': BankSlotsCondition(200),
  'NEW_ACHIEVEMENT_2_27': KilledByMonsterCondition(MelvorId('melvorD:Plant')),
  'NEW_ACHIEVEMENT_2_29': PermadeathCondition(),
};

/// Looks up display names for IDs that achievement text mentions.
typedef AchievementNames = ({
  String Function(MelvorId itemId) item,
  String Function(MelvorId monsterId) monster,
  String Function(MelvorId gameModeId) gameMode,
});

/// Builds an [Achievement] from its `steamAchievements` entry.
Achievement parseAchievement(
  Map<String, dynamic> json, {
  required String namespace,
  required AchievementNames names,
}) {
  final localId = json['id'] as String;
  final requirements = [
    for (final requirementJson in json['requirements'] as List<dynamic>)
      ?ShopRequirement.fromJson(
        requirementJson as Map<String, dynamic>,
        namespace: namespace,
      ),
  ];
  final hardcoded = _hardcodedConditions[localId];
  final conditions = <AchievementCondition>[
    for (final requirement in requirements) RequirementCondition(requirement),
    ?hardcoded,
  ];
  final modeId = json['requiredGamemodeID'] as String?;
  final requiredGameModeId = modeId == null
      ? null
      : MelvorId.fromJsonWithNamespace(modeId, defaultNamespace: namespace);

  final (:name, :description) = conditions.isEmpty
      ? (name: localId, description: 'Not available yet.')
      : _describe(conditions.first, names);
  return Achievement(
    id: MelvorId.fromJsonWithNamespace(localId, defaultNamespace: namespace),
    name: requiredGameModeId == null
        ? name
        : '${names.gameMode(requiredGameModeId)}: $name',
    description: description,
    conditions: conditions,
    requiredGameModeId: requiredGameModeId,
  );
}

({String name, String description}) _describe(
  AchievementCondition condition,
  AchievementNames names,
) => switch (condition) {
  RequirementCondition(:final requirement) => switch (requirement) {
    SkillLevelRequirement(:final skill, :final level) => (
      name: '$level ${skill.name}',
      description: 'Reach level $level ${skill.name}.',
    ),
    AllSkillLevelsRequirement(:final level) => (
      name: 'All $level',
      description: 'Reach level $level in every skill.',
    ),
    CompletionRequirement(:final percent) => (
      name: 'Completionist',
      description: 'Reach $percent% overall completion.',
    ),
    MonsterKilledRequirement(:final monsterId, :final count) => (
      name: 'Defeat ${names.monster(monsterId)}',
      description: count == 1
          ? 'Kill ${names.monster(monsterId)}.'
          : 'Kill ${names.monster(monsterId)} $count times.',
    ),
    ItemFoundRequirement(:final itemId) => (
      name: names.item(itemId),
      description: 'Find ${names.item(itemId)}.',
    ),
    UnsupportedRequirement(:final description) => (
      name: description,
      description: 'Requires $description, which this game lacks.',
    ),
    _ => (name: '$requirement', description: '$requirement'),
  },
  AlwaysCondition() => (
    name: 'Welcome to Melvor',
    description: 'Create a character.',
  ),
  AnySkillLeveledCondition() => (
    name: 'Level Up',
    description: 'Gain a level in any skill.',
  ),
  AnySkillAtLevelCondition(:final level) => (
    name: 'First $level',
    description: 'Reach level $level in any skill.',
  ),
  AnyMasteryAtLevelCondition(:final level) => (
    name: 'Mastered',
    description: 'Reach mastery level $level on any action.',
  ),
  AnyPetCondition() => (name: 'Companion', description: 'Unlock a pet.'),
  CategoryCompletedCondition(:final category) => (
    name: 'Every ${category.noun.capitalized}',
    description: 'Complete the ${category.noun} log.',
  ),
  BankSlotsCondition(:final slots) => (
    name: '$slots Bank Slots',
    description: 'Have $slots bank slots.',
  ),
  KilledByMonsterCondition(:final monsterId) => (
    name: 'Humbled',
    description: 'Be killed by ${names.monster(monsterId)}.',
  ),
  PermadeathCondition() => (
    name: 'Rest in Peace',
    description: 'Die with no second chances.',
  ),
};

extension on String {
  String get capitalized =>
      isEmpty ? this : '${this[0].toUpperCase()}${substring(1)}';
}
