import 'package:go_router/go_router.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/screens/dig_site_maps.dart';
import 'package:ui/src/screens/world_map.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/categorized_action_list.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/production_action_display.dart';
import 'package:ui/src/widgets/remembered_tab_controller.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/selected_action.dart';
import 'package:ui/src/widgets/skill_fab.dart';
import 'package:ui/src/widgets/skill_overflow_menu.dart';
import 'package:ui/src/widgets/skill_progress.dart';

/// Cartography: the world map, paper making, and upgrading and refining
/// dig site maps.
class CartographyPage extends StatefulWidget {
  const CartographyPage({super.key});

  static const _tabKey = 'cartographyTab';

  /// Goes to the world map, whichever tab was open last.
  static void goToWorldMap(BuildContext context) {
    uiPreferences.setInt(_tabKey, 0);
    context.go('/cartography');
  }

  @override
  State<CartographyPage> createState() => _CartographyPageState();
}

class _CartographyPageState extends State<CartographyPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController = createRememberedTabController(
    vsync: this,
    length: 3,
    preferenceKey: CartographyPage._tabKey,
  );

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const skill = Skill.cartography;
    return GameScaffold(
      title: const Text('Cartography'),
      actions: const [SkillOverflowMenu(skill: skill)],
      // The world map has its own Quick Equip, clear of the survey control.
      floatingActionButton: ListenableBuilder(
        listenable: _tabController,
        builder: (context, child) =>
            _tabController.index == 0 ? const SizedBox.shrink() : child!,
        child: const SkillFab(skill: skill),
      ),
      bottom: TabBar(
        controller: _tabController,
        tabs: const [
          Tab(text: 'World Map'),
          Tab(text: 'Paper'),
          Tab(text: 'Maps'),
        ],
      ),
      body: Column(
        children: [
          SkillProgress(skillState: context.state.skillState(skill)),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              // Swiping would fight the map's panning; tabs switch by tap.
              physics: const NeverScrollableScrollPhysics(),
              children: const [WorldMapTab(), _PaperTab(), DigSiteMapsTab()],
            ),
          ),
        ],
      ),
    );
  }
}

/// The one section paper recipes are listed under.
const _paperMaking = 'Paper Making';

/// Making paper from logs.
class _PaperTab extends StatefulWidget {
  const _PaperTab();

  @override
  State<_PaperTab> createState() => _PaperTabState();
}

class _PaperTabState extends State<_PaperTab> {
  final _collapsed = CollapsedSections(preferenceKey: 'cartographyCollapsed');
  final _scrollController = RememberedScrollController(
    preferenceKey: 'cartographyScroll',
  );

  @override
  void dispose() {
    _scrollController.dispose();
    _collapsed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const skill = Skill.cartography;
    final state = context.state;
    final recipes = state.registries.cartography.paperRecipes;
    final selected = resolveSelectedAction(state, skill, recipes);
    final paperMedia = recipes.isEmpty
        ? ''
        : state.registries.items.byId(recipes.first.productId).media ?? '';

    return SingleChildScrollView(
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
              onStart: () =>
                  context.dispatch(ToggleActionAction(action: selected)),
            ),
          const SizedBox(height: 24),
          CategorizedActionList<String, PaperRecipe>(
            actionsByCategory: {_paperMaking: recipes},
            selectedAction: selected,
            collapsed: _collapsed,
            skill: skill,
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
            categoryId: (_) => _paperMakingId,
            categoryName: (name) => name,
            categoryMedia: (_) => paperMedia,
            actionProductId: (recipe) => recipe.productId,
          ),
        ],
      ),
    );
  }
}

const _paperMakingId = MelvorId('melvorAoD:PaperMaking');
