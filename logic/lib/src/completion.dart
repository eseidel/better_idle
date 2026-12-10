import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/expansion.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/data/xp.dart';
import 'package:logic/src/state.dart';
import 'package:meta/meta.dart';

/// The highest mastery level of a single action.
const int completionMasteryLevelCap = 99;

/// Which part of the game a completion figure covers (Melvor's
/// `visibleCompletion`, completionLog.js `CompletionMap.getCompValue`).
///
/// Every object counts toward the scope of its namespace; skill levels
/// 100-120 count toward Throne of the Herald and 1-99 toward the base game.
enum CompletionScope {
  /// The base game (`melvorD` and `melvorF`): what Cape of Completion and
  /// every `Completion` requirement in the data measure.
  baseGame('Base Game'),
  throneOfTheHerald('Throne of the Herald', Expansion.throneOfTheHerald),
  atlasOfDiscovery('Atlas of Discovery', Expansion.atlasOfDiscovery),
  intoTheAbyss('Into the Abyss', Expansion.intoTheAbyss),

  /// Everything loaded (Melvor's "true" completion).
  everything('True Completion');

  const CompletionScope(this.label, [this.expansion]);

  final String label;

  /// The expansion this scope covers, if it covers exactly one.
  final Expansion? expansion;

  /// Scopes worth showing for [registries]: the base game, each loaded
  /// expansion, and everything when any expansion is loaded.
  static List<CompletionScope> available(Registries registries) {
    final expansions = registries.expansions;
    if (expansions.isEmpty) return const [baseGame];
    return [
      baseGame,
      for (final scope in values)
        if (scope.expansion case final e? when expansions.contains(e)) scope,
      everything,
    ];
  }

  /// Whether objects registered under [namespace] count toward this scope.
  bool includes(String namespace) => switch (this) {
    baseGame => namespace == 'melvorD' || namespace == 'melvorF',
    everything => true,
    _ => namespace == expansion!.namespace,
  };

  /// The levels of [skill] (exclusive start, inclusive end) this scope
  /// counts, given the game's [levelCap]. Levels up to 99 count toward the
  /// package that adds the skill; levels past 99 toward Throne of the
  /// Herald.
  ({int from, int to}) _levelRange(Skill skill, int levelCap) {
    if (this == everything) return (from: 0, to: levelCap);
    if (this == throneOfTheHerald) {
      return (from: baseSkillLevelCap, to: levelCap);
    }
    final ownsSkill = expansion == skill.expansion;
    return ownsSkill ? (from: 0, to: baseSkillLevelCap) : (from: 0, to: 0);
  }
}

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
/// - skills: levels gained, each skill up to the level cap;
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

  /// Completion of [scope] (the base game unless given).
  factory Completion.of(
    GlobalState state, {
    CompletionScope scope = CompletionScope.baseGame,
  }) {
    final registries = state.registries;
    var skills = CompletionProgress.zero;
    for (final skill in registries.leveledSkills) {
      skills += skillProgress(state, skill, scope: scope);
    }
    var mastery = CompletionProgress.zero;
    for (final skill in registries.masterySkills) {
      mastery += masteryProgress(state, skill, scope: scope);
    }
    CompletionProgress count<T>(
      Iterable<T> all,
      String Function(T) namespace,
      bool Function(T) done,
    ) {
      var current = 0;
      var maximum = 0;
      for (final entry in all) {
        if (!scope.includes(namespace(entry))) continue;
        maximum++;
        if (done(entry)) current++;
      }
      return CompletionProgress(current, maximum);
    }

    return Completion(
      skills: skills,
      mastery: mastery,
      items: count(
        registries.completionItems,
        (item) => item.id.namespace,
        (item) => state.hasFoundItem(item.id),
      ),
      monsters: count(
        registries.completionMonsters,
        (monster) => monster.id.localId.namespace,
        (monster) => state.hasKilledMonster(monster.id.localId),
      ),
      pets: count(
        registries.pets.completionPets,
        (pet) => pet.id.namespace,
        (pet) => state.unlockedPets.contains(pet.id),
      ),
    );
  }

  /// Levels gained in [skill] toward [scope]'s share of its level cap
  /// (completionLog.js `updateSkillProgress`, `levelCompletionBreakdown`).
  static CompletionProgress skillProgress(
    GlobalState state,
    Skill skill, {
    CompletionScope scope = CompletionScope.baseGame,
  }) {
    final (:from, :to) = scope._levelRange(
      skill,
      state.registries.skillLevelCap,
    );
    if (to <= from) return CompletionProgress.zero;
    final level = state.skillState(skill).skillLevel;
    return CompletionProgress((level - from).clamp(0, to - from), to - from);
  }

  /// Mastery levels summed over every mastery action in [skill] that
  /// counts toward [scope].
  static CompletionProgress masteryProgress(
    GlobalState state,
    Skill skill, {
    CompletionScope scope = CompletionScope.baseGame,
  }) {
    if (!skill.hasMastery) return CompletionProgress.zero;
    var current = 0;
    var actions = 0;
    for (final action in state.registries.allMasteryActionsForSkill(skill)) {
      if (!scope.includes(action.id.localId.namespace)) continue;
      // The Eternal realm doesn't count toward completion (its
      // `ignoreCompletion`).
      if (action.placement.realm == Realm.eternal) continue;
      actions++;
      current += state
          .actionState(action.id)
          .masteryLevel
          .clamp(1, completionMasteryLevelCap);
    }
    return CompletionProgress(current, actions * completionMasteryLevelCap);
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
