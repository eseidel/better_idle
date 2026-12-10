import 'package:logic/logic.dart';

/// The action a skill screen should show as selected.
///
/// Prefers the action the player last picked on this skill's screen (see
/// `GlobalState.selectedSkillActions`), then the action currently running,
/// then the first unlocked action. Returns null only when [actions] is empty.
T? resolveSelectedAction<T extends SkillAction>(
  GlobalState state,
  Skill skill,
  List<T> actions,
) {
  final remembered =
      state.selectedSkillAction(skill) ?? state.currentActionId?.localId;
  if (remembered != null) {
    for (final action in actions) {
      if (action.id.localId == remembered) return action;
    }
  }
  final level = state.skillState(skill).skillLevel;
  for (final action in actions) {
    if (level >= action.unlockLevel) return action;
  }
  return actions.isEmpty ? null : actions.first;
}
