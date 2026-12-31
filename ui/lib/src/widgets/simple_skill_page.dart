import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/widgets/action_grid.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/realm_selector.dart';
import 'package:ui/src/widgets/skill_fab.dart';
import 'package:ui/src/widgets/skill_overflow_menu.dart';
import 'package:ui/src/widgets/skill_progress.dart';

/// A simple skill page that displays actions in a grid layout.
///
/// Used by Woodcutting, Mining, and Firemaking screens which share the same
/// layout: skill progress, mastery pool progress, mastery unlocks button,
/// and an action grid. Once the skill can be trained in another realm, a
/// realm picker chooses which realm's actions, level and pool are shown.
class SimpleSkillPage extends StatefulWidget {
  const SimpleSkillPage({
    required this.skill,
    required this.skillName,
    this.cellSize = const Size(300, 150),
    super.key,
  });

  final Skill skill;
  final String skillName;
  final Size cellSize;

  @override
  State<SimpleSkillPage> createState() => _SimpleSkillPageState();
}

class _SimpleSkillPageState extends State<SimpleSkillPage> {
  Realm? _realm;

  @override
  Widget build(BuildContext context) {
    final skill = widget.skill;
    final state = context.state;
    final realms = state.realmsForSkill(skill);
    final realm = _realm ??= initialRealm(state, skill);
    final actions = state.registries
        .actionsForSkill(skill)
        .where((a) => a.placement.realm == realm)
        .inUnlockOrder();
    final skillState = state.skillState(skill);

    return GameScaffold(
      title: Text(widget.skillName),
      actions: [SkillOverflowMenu(skill: skill)],
      floatingActionButton: SkillFab(skill: skill),
      body: Column(
        children: [
          RealmSelector(
            skill: skill,
            realms: realms,
            selected: realm,
            onChanged: (realm) => setState(() => _realm = realm),
          ),
          SkillProgress(skillState: skillState, realm: realm, skill: skill),
          MasteryPoolProgress(skill: skill, realm: realm),
          Expanded(
            child: ActionGrid(
              actions: actions,
              cellSize: widget.cellSize,
              scrollPreferenceKey: '${skill.name}Scroll',
            ),
          ),
        ],
      ),
    );
  }
}
