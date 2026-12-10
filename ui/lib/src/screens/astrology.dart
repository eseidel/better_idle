import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/widgets/simple_skill_page.dart';

class AstrologyPage extends StatelessWidget {
  const AstrologyPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const SimpleSkillPage(
      skill: Skill.astrology,
      skillName: 'Astrology',
      cellSize: Size(300, 235),
    );
  }
}
