import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/categorized_skill_page.dart';
import 'package:ui/src/widgets/context_extensions.dart';

class HerblorePage extends StatelessWidget {
  const HerblorePage({super.key});

  @override
  Widget build(BuildContext context) {
    final herblore = context.state.registries.herblore;
    return CategorizedSkillPage<HerbloreCategory, HerbloreAction>(
      skill: Skill.herblore,
      actions: herblore.actions,
      categoryOf: (action) => switch (action.categoryId) {
        final id? => herblore.categoryById(id),
        null => null,
      },
      categoryId: (c) => c.id,
      categoryName: (c) => c.name,
      categoryMedia: (c) => c.media,
      verb: 'Brew',
      showRecycleBadge: false,
      listTitle: 'Available Potions',
      // The potion tier a brew makes follows the recipe's mastery.
      productId: (state, action) => action.productIdForMasteryLevel(
        state.actionState(action.id).masteryLevel,
      ),
    );
  }
}
