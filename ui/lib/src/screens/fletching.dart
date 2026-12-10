import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/categorized_skill_page.dart';
import 'package:ui/src/widgets/context_extensions.dart';

class FletchingPage extends StatelessWidget {
  const FletchingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final fletching = context.state.registries.fletching;
    return CategorizedSkillPage<FletchingCategory, FletchingAction>(
      skill: Skill.fletching,
      actions: fletching.actions,
      categoryOf: (action) => switch (action.categoryId) {
        final id? => fletching.categoryById(id),
        null => null,
      },
      categoryId: (c) => c.id,
      categoryName: (c) => c.name,
      categoryMedia: (c) => c.media,
      verb: 'Fletch',
      showRecycleBadge: true,
    );
  }
}
