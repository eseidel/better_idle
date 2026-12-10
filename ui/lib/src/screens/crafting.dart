import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/categorized_skill_page.dart';
import 'package:ui/src/widgets/context_extensions.dart';

class CraftingPage extends StatelessWidget {
  const CraftingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final crafting = context.state.registries.crafting;
    return CategorizedSkillPage<CraftingCategory, CraftingAction>(
      skill: Skill.crafting,
      actions: crafting.actions,
      categoryOf: (action) => switch (action.categoryId) {
        final id? => crafting.categoryById(id),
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
