import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/categorized_skill_page.dart';
import 'package:ui/src/widgets/context_extensions.dart';

class SmithingPage extends StatelessWidget {
  const SmithingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final smithing = context.state.registries.smithing;
    return CategorizedSkillPage<SmithingCategory, SmithingAction>(
      skill: Skill.smithing,
      actions: smithing.actions,
      categoryOf: (action) => switch (action.categoryId) {
        final id? => smithing.categoryById(id),
        null => null,
      },
      categoryId: (c) => c.id,
      categoryName: (c) => c.name,
      categoryMedia: (c) => c.media,
      verb: 'Create',
      showRecycleBadge: true,
    );
  }
}
