import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/mastery_unlocks_dialog.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/skill_milestones_dialog.dart';
import 'package:ui/src/widgets/skill_pets.dart';
import 'package:ui/src/widgets/skill_tree_dialog.dart';

/// A skill page's own app bar actions: the pets the skill can find
/// ([SkillPets]), then an overflow menu with mastery unlocks, skill
/// milestones and, with Into the Abyss, the skill tree.
class SkillOverflowMenu extends StatelessWidget {
  const SkillOverflowMenu({required this.skill, super.key});

  final Skill skill;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SkillPets(skill: skill),
        _menu(context),
      ],
    );
  }

  Widget _menu(BuildContext context) {
    return PopupMenuButton<_SkillMenuItem>(
      icon: const Icon(Icons.more_vert),
      onSelected: (item) => _onItemSelected(context, item),
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: _SkillMenuItem.masteryUnlocks,
          child: Row(
            children: [
              CachedImage(
                assetPath: 'assets/media/main/mastery_header.png',
                size: 20,
              ),
              SizedBox(width: 12),
              Flexible(child: Text('Mastery Unlocks')),
            ],
          ),
        ),
        PopupMenuItem(
          value: _SkillMenuItem.skillMilestones,
          child: Row(
            children: [
              SkillImage(skill: skill, size: 20),
              const SizedBox(width: 12),
              const Flexible(child: Text('Skill Milestones')),
            ],
          ),
        ),
        if (context.state.skillTreesFor(skill).isNotEmpty)
          const PopupMenuItem(
            value: _SkillMenuItem.skillTree,
            child: Row(
              children: [
                Icon(Icons.account_tree, size: 20),
                SizedBox(width: 12),
                Flexible(child: Text('Skill Tree')),
              ],
            ),
          ),
      ],
    );
  }

  void _onItemSelected(BuildContext context, _SkillMenuItem item) {
    switch (item) {
      case _SkillMenuItem.masteryUnlocks:
        showDialog<void>(
          context: context,
          builder: (context) => MasteryUnlocksDialog(skill: skill),
        );
      case _SkillMenuItem.skillMilestones:
        showDialog<void>(
          context: context,
          builder: (context) => SkillMilestonesDialog(skill: skill),
        );
      case _SkillMenuItem.skillTree:
        showDialog<void>(
          context: context,
          builder: (context) => SkillTreeDialog(skill: skill),
        );
    }
  }
}

enum _SkillMenuItem { masteryUnlocks, skillMilestones, skillTree }
