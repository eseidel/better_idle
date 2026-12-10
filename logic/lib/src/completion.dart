import 'package:logic/src/data/actions.dart';
import 'package:logic/src/state.dart';
import 'package:meta/meta.dart';

/// The highest skill level the completion log counts.
///
/// Every base-game skill caps at 99. Throne of the Herald raises the cap to
/// 120, with levels 100-120 counted toward that expansion's completion; that
/// split arrives with expansion data.
const int completionSkillLevelCap = 99;

/// The highest mastery level of a single action.
const int completionMasteryLevelCap = 99;

/// Progress toward one completion goal: [current] out of [maximum].
@immutable
class CompletionProgress {
  const CompletionProgress(this.current, this.maximum);

  static const CompletionProgress zero = CompletionProgress(0, 0);

  final int current;
  final int maximum;

  /// Progress from 0 to 100. Nothing to do counts as done, as in Melvor.
  double get percent => maximum == 0 ? 100 : 100 * current / maximum;

  bool get isComplete => current >= maximum;

  CompletionProgress operator +(CompletionProgress other) =>
      CompletionProgress(current + other.current, maximum + other.maximum);

  @override
  bool operator ==(Object other) =>
      other is CompletionProgress &&
      other.current == current &&
      other.maximum == maximum;

  @override
  int get hashCode => Object.hash(current, maximum);

  @override
  String toString() => 'CompletionProgress($current/$maximum)';
}

/// The player's progress through Melvor's completion log.
///
/// Overall completion is the unweighted mean of five categories' percents
/// (completionLog.js `computeTotalProgressPercent`):
/// - skills: levels gained, each skill up to [completionSkillLevelCap];
/// - mastery: mastery levels across every mastery action, each up to
///   [completionMasteryLevelCap] (an untrained action counts as level 1);
/// - items: items ever found;
/// - monsters: monsters ever killed;
/// - pets: pets unlocked.
///
/// Items, monsters and pets flagged `ignoreCompletion` don't count.
@immutable
class Completion {
  const Completion({
    required this.skills,
    required this.mastery,
    required this.items,
    required this.monsters,
    required this.pets,
  });

  factory Completion.of(GlobalState state) {
    final registries = state.registries;
    var skills = CompletionProgress.zero;
    for (final skill in Skill.leveled) {
      skills += skillProgress(state, skill);
    }
    var mastery = CompletionProgress.zero;
    for (final skill in Skill.withMastery) {
      mastery += masteryProgress(state, skill);
    }
    final items = registries.completionItems;
    final monsters = registries.completionMonsters;
    final pets = registries.pets.completionPets;
    return Completion(
      skills: skills,
      mastery: mastery,
      items: CompletionProgress(
        items.where((item) => state.hasFoundItem(item.id)).length,
        items.length,
      ),
      monsters: CompletionProgress(
        monsters.where((m) => state.hasKilledMonster(m.id.localId)).length,
        monsters.length,
      ),
      pets: CompletionProgress(
        pets.where((pet) => state.unlockedPets.contains(pet.id)).length,
        pets.length,
      ),
    );
  }

  /// Levels gained in [skill] toward its completion cap.
  static CompletionProgress skillProgress(GlobalState state, Skill skill) {
    final level = state.skillState(skill).skillLevel;
    return CompletionProgress(
      level.clamp(0, completionSkillLevelCap),
      completionSkillLevelCap,
    );
  }

  /// Mastery levels summed over every mastery action in [skill].
  static CompletionProgress masteryProgress(GlobalState state, Skill skill) {
    if (!skill.hasMastery) return CompletionProgress.zero;
    final actions = state.registries.masteryActionsForSkill(skill);
    var current = 0;
    for (final action in actions) {
      current += state
          .actionState(action.id)
          .masteryLevel
          .clamp(1, completionMasteryLevelCap);
    }
    return CompletionProgress(
      current,
      actions.length * completionMasteryLevelCap,
    );
  }

  final CompletionProgress skills;
  final CompletionProgress mastery;
  final CompletionProgress items;
  final CompletionProgress monsters;
  final CompletionProgress pets;

  /// Overall completion, 0 to 100.
  double get percent =>
      (skills.percent +
          mastery.percent +
          items.percent +
          monsters.percent +
          pets.percent) /
      5;
}
