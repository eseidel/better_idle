import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/categorized_action_list.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/production_action_display.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/selected_action.dart';
import 'package:ui/src/widgets/skill_fab.dart';
import 'package:ui/src/widgets/skill_overflow_menu.dart';
import 'package:ui/src/widgets/skill_progress.dart';

class HerblorePage extends StatefulWidget {
  const HerblorePage({super.key});

  @override
  State<HerblorePage> createState() => _HerblorePageState();
}

class _HerblorePageState extends State<HerblorePage> {
  final _collapsed = CollapsedSections(preferenceKey: 'herbloreCollapsed');
  final _scrollController = RememberedScrollController(
    preferenceKey: 'herbloreScroll',
  );

  @override
  void dispose() {
    _scrollController.dispose();
    _collapsed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const skill = Skill.herblore;
    final registries = context.state.registries;
    final actions = registries.herblore.actions;
    final skillState = context.state.skillState(skill);
    final skillLevel = skillState.skillLevel;

    // Group actions by category
    final actionsByCategory = <HerbloreCategory, List<HerbloreAction>>{};
    for (final action in actions) {
      final category = action.categoryId != null
          ? registries.herblore.categoryById(action.categoryId!)
          : null;
      if (category != null) {
        actionsByCategory.putIfAbsent(category, () => []).add(action);
      }
    }

    final selectedAction = resolveSelectedAction(context.state, skill, actions);
    final selectedMasteryLevel = selectedAction != null
        ? context.state.actionState(selectedAction.id).masteryLevel
        : 1;

    return GameScaffold(
      title: const Text('Herblore'),
      actions: const [SkillOverflowMenu(skill: skill)],
      floatingActionButton: const SkillFab(skill: skill),
      body: Column(
        children: [
          SkillProgress(skillState: skillState),
          const MasteryPoolProgress(skill: skill),
          Expanded(
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  ProductionActionDisplay(
                    action: selectedAction!,
                    productId: selectedAction.productIdForMasteryLevel(
                      selectedMasteryLevel,
                    ),
                    skill: Skill.herblore,
                    headerText: 'Brew',
                    buttonText: 'Brew',
                    showRecycleBadge: false,
                    skillLevel: skillLevel,
                    onStart: () {
                      context.dispatch(
                        ToggleActionAction(action: selectedAction),
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                  CategorizedActionList<HerbloreCategory, HerbloreAction>(
                    actionsByCategory: actionsByCategory,
                    selectedAction: selectedAction,
                    collapsed: _collapsed,
                    skill: skill,
                    skillLevel: skillLevel,
                    title: 'Available Potions',
                    onSelect: (action) {
                      context.dispatch(
                        SetSelectedSkillAction(
                          skill: skill,
                          actionId: action.id.localId,
                        ),
                      );
                      _scrollController.animateTo(
                        0,
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOut,
                      );
                    },
                    categoryId: (c) => c.id,
                    categoryName: (c) => c.name,
                    categoryMedia: (c) => c.media,
                    actionProductId: (a) => a.productIdForMasteryLevel(
                      context.state.actionState(a.id).masteryLevel,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
