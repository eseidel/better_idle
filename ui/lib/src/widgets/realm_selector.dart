import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/context_extensions.dart';

/// The UI preference key remembering which realm [skill]'s page shows.
String realmPreferenceKey(Skill skill) => 'realm.${skill.name}';

/// The realm [skill]'s page opens on: the one the player last picked there,
/// else the realm of the action they are running in it, else Melvor. Only
/// realms the player can train the skill in count.
Realm initialRealm(GlobalState state, Skill skill) {
  final realms = state.realmsForSkill(skill);
  final saved = uiPreferences.getEnum(realmPreferenceKey(skill), Realm.values);
  if (saved != null && realms.contains(saved)) return saved;
  final activeId = state.currentActionId;
  final active = activeId == null
      ? null
      : state.registries.actionById(activeId);
  if (active is SkillAction && active.skill == skill) {
    final realm = active.placement.realm;
    if (realms.contains(realm)) return realm;
  }
  // Harvesting has no Melvor veins: open on its first realm.
  if (realms.isNotEmpty && !realms.contains(Realm.melvor)) return realms.first;
  return Realm.melvor;
}

/// A skill page's realm picker, as Melvor's realm buttons above a skill.
///
/// Shows nothing until the skill can be trained in a second realm, so a
/// base-game page is unchanged. Every pick is remembered for [skill].
class RealmSelector extends StatelessWidget {
  const RealmSelector({
    required this.skill,
    required this.realms,
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final Skill skill;

  /// The realms to offer, from [GlobalState.realmsForSkill].
  final List<Realm> realms;
  final Realm selected;
  final ValueChanged<Realm> onChanged;

  @override
  Widget build(BuildContext context) {
    if (realms.length < 2) return const SizedBox.shrink();
    final registries = context.state.registries;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: SegmentedButton<Realm>(
        segments: [
          for (final realm in realms)
            ButtonSegment(
              value: realm,
              label: Text(registries.realms[realm]?.name ?? realm.name),
            ),
        ],
        selected: {selected},
        showSelectedIcon: false,
        onSelectionChanged: (selection) {
          final realm = selection.single;
          uiPreferences.setEnum(realmPreferenceKey(skill), realm);
          onChanged(realm);
        },
      ),
    );
  }
}
