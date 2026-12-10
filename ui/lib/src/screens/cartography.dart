import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/categorized_action_list.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/production_action_display.dart';
import 'package:ui/src/widgets/selected_action.dart';
import 'package:ui/src/widgets/skill_fab.dart';
import 'package:ui/src/widgets/skill_overflow_menu.dart';
import 'package:ui/src/widgets/skill_progress.dart';

/// Cartography: paper making, which dig site maps are made from.
// TODO(eseidel): Add map upgrades and the world map (#295).
class CartographyPage extends StatefulWidget {
  const CartographyPage({super.key});

  @override
  State<CartographyPage> createState() => _CartographyPageState();
}

/// The one section paper recipes are listed under.
const _paperMaking = 'Paper Making';

class _CartographyPageState extends State<CartographyPage> {
  final Set<MelvorId> _collapsed = {};
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const skill = Skill.cartography;
    final state = context.state;
    final recipes = state.registries.cartography.paperRecipes;
    final skillState = state.skillState(skill);
    final selected = resolveSelectedAction(state, skill, recipes);
    final paperMedia = recipes.isEmpty
        ? ''
        : state.registries.items.byId(recipes.first.productId).media ?? '';

    return GameScaffold(
      title: const Text('Cartography'),
      actions: const [SkillOverflowMenu(skill: skill)],
      floatingActionButton: const SkillFab(skill: skill),
      body: Column(
        children: [
          SkillProgress(skillState: skillState),
          Expanded(
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  if (selected != null)
                    ProductionActionDisplay(
                      action: selected,
                      productId: selected.productId,
                      skill: skill,
                      headerText: 'Make Paper',
                      buttonText: 'Make',
                      showRecycleBadge: true,
                      showMastery: false,
                      skillLevel: skillState.skillLevel,
                      onStart: () => context.dispatch(
                        ToggleActionAction(action: selected),
                      ),
                    ),
                  const SizedBox(height: 24),
                  CategorizedActionList<String, PaperRecipe>(
                    actionsByCategory: {_paperMaking: recipes},
                    selectedAction: selected,
                    collapsedCategories: _collapsed,
                    skill: skill,
                    skillLevel: skillState.skillLevel,
                    onSelect: (recipe) {
                      context.dispatch(
                        SetSelectedSkillAction(
                          skill: skill,
                          actionId: recipe.id.localId,
                        ),
                      );
                      _scrollController.animateTo(
                        0,
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOut,
                      );
                    },
                    onToggleCategory: (_) => setState(() {
                      if (!_collapsed.remove(_paperMakingId)) {
                        _collapsed.add(_paperMakingId);
                      }
                    }),
                    categoryId: (_) => _paperMakingId,
                    categoryName: (name) => name,
                    categoryMedia: (_) => paperMedia,
                    actionProductId: (recipe) => recipe.productId,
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

const _paperMakingId = MelvorId('melvorAoD:PaperMaking');
