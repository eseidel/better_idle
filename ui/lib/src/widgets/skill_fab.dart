import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/quick_equip_dialog.dart';

/// The skill page's equip button: one tap opens Quick Equip, which also
/// leads to the full Equipment grid and to Summons.
class SkillFab extends StatelessWidget {
  const SkillFab({required this.skill, super.key});

  final Skill skill;

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton(
      tooltip: 'Quick Equip',
      onPressed: () => showQuickEquipDialog(context, skill),
      child: const Icon(Icons.shield),
    );
  }
}
