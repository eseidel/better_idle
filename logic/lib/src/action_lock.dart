import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/realm.dart';

/// What keeps the player from a skill action (`GlobalState.actionLock`).
/// Logic decides; the UI only words it.
sealed class ActionLock {
  const ActionLock();

  /// Why the action is locked, as a sentence ("Need ...").
  String get reason;
}

/// The action needs [skill] level [level].
class SkillLevelLock extends ActionLock {
  const SkillLevelLock(this.skill, this.level);

  final Skill skill;
  final int level;

  @override
  String get reason => 'Need ${skill.name} level $level';
}

/// The action needs abyssal [skill] level [level].
class AbyssalLevelLock extends ActionLock {
  const AbyssalLevelLock(this.skill, this.level);

  final Skill skill;
  final int level;

  @override
  String get reason => 'Need ${skill.name} abyssal level $level';
}

/// The action needs [level] total mastery in [skill] (Mining's Dragonite).
class TotalMasteryLock extends ActionLock {
  const TotalMasteryLock(this.skill, this.level);

  final Skill skill;
  final int level;

  @override
  String get reason => 'Need $level total ${skill.name} mastery';
}

/// The action is in [realm], which the player hasn't opened.
class RealmLock extends ActionLock {
  const RealmLock(this.realm);

  final Realm realm;

  @override
  String get reason => 'The ${realm.name} realm is locked';
}
