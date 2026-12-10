import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/action_grid.dart' show levelRequirementText;
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/input_items_row.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/production_action_display.dart';
import 'package:ui/src/widgets/realm_selector.dart';
import 'package:ui/src/widgets/remembered_tab_controller.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/selected_action.dart';
import 'package:ui/src/widgets/skill_fab.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/skill_overflow_menu.dart';
import 'package:ui/src/widgets/skill_progress.dart';
import 'package:ui/src/widgets/style.dart';

class RunecraftingPage extends StatefulWidget {
  const RunecraftingPage({super.key});

  @override
  State<RunecraftingPage> createState() => _RunecraftingPageState();
}

class _RunecraftingPageState extends State<RunecraftingPage>
    with TickerProviderStateMixin {
  Realm? _realm;

  /// The tab controller for [_tabsRealm]'s categories; each realm
  /// remembers its own tab.
  TabController? _tabController;
  Realm? _tabsRealm;

  TabController _tabsFor(Realm realm, int length) {
    final controller = _tabController;
    if (controller != null && _tabsRealm == realm) return controller;
    controller?.dispose();
    _tabsRealm = realm;
    return _tabController = createRememberedTabController(
      vsync: this,
      length: length,
      preferenceKey: realm == Realm.melvor
          ? 'runecraftingTab'
          : 'runecraftingTab.${realm.name}',
    );
  }

  @override
  void dispose() {
    _tabController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const skill = Skill.runecrafting;
    final state = context.state;
    final runecrafting = state.registries.runecrafting;
    final realm = _realm ??= initialRealm(state, skill);
    final categories = [
      for (final category in runecrafting.categories)
        if (category.realm == realm) category,
    ];
    final actions = [
      for (final action in runecrafting.actions)
        if (action.placement.realm == realm) action,
    ];

    final actionsByCategory =
        <RunecraftingCategory, List<RunecraftingAction>>{};
    for (final action in actions) {
      final category = action.categoryId != null
          ? runecrafting.categoryById(action.categoryId!)
          : null;
      if (category != null) {
        actionsByCategory.putIfAbsent(category, () => []).add(action);
      }
    }

    final selectedAction = resolveSelectedAction(state, skill, actions);
    final tabController = _tabsFor(realm, categories.length);

    return GameScaffold(
      title: const Text('Runecrafting'),
      actions: const [SkillOverflowMenu(skill: skill)],
      floatingActionButton: const SkillFab(skill: skill),
      body: Column(
        children: [
          RealmSelector(
            skill: skill,
            realms: state.realmsForSkill(skill),
            selected: realm,
            onChanged: (realm) => setState(() => _realm = realm),
          ),
          SkillProgress(
            skillState: state.skillState(skill),
            realm: realm,
            skill: skill,
          ),
          MasteryPoolProgress(skill: skill, realm: realm),
          TabBar(
            controller: tabController,
            isScrollable: true,
            tabs: [
              for (final category in categories)
                Tab(
                  icon: CachedImage(assetPath: category.media, size: 24),
                  text: category.name,
                ),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: tabController,
              children: [
                for (final category in categories)
                  _CategoryTab(
                    scrollPreferenceKey:
                        'runecraftingScroll.${category.id.toJson()}',
                    actions: actionsByCategory[category] ?? const [],
                    selectedAction: selectedAction,
                    onSelectAction: (action) {
                      context.dispatch(
                        SetSelectedSkillAction(
                          skill: skill,
                          actionId: action.id.localId,
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Tab content showing recipes for a single runecrafting category.
class _CategoryTab extends StatelessWidget {
  const _CategoryTab({
    required this.scrollPreferenceKey,
    required this.actions,
    required this.selectedAction,
    required this.onSelectAction,
  });

  /// The `UiPreferences` key this tab's scroll offset is remembered under.
  final String scrollPreferenceKey;
  final List<RunecraftingAction> actions;
  final RunecraftingAction? selectedAction;
  final void Function(RunecraftingAction) onSelectAction;

  @override
  Widget build(BuildContext context) {
    return RememberedScroll(
      preferenceKey: scrollPreferenceKey,
      builder: (context, controller) => SingleChildScrollView(
        controller: controller,
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            if (selectedAction != null)
              ProductionActionDisplay(
                action: selectedAction!,
                productId: selectedAction!.productId,
                skill: Skill.runecrafting,
                headerText: 'Create',
                buttonText: 'Create',
                showRecycleBadge: false,
                onStart: () {
                  context.dispatch(ToggleActionAction(action: selectedAction!));
                },
              ),
            const SizedBox(height: 24),
            _RecipeList(
              actions: actions,
              selectedAction: selectedAction,
              onSelect: onSelectAction,
            ),
          ],
        ),
      ),
    );
  }
}

/// List of recipes within a category tab.
class _RecipeList extends StatelessWidget {
  const _RecipeList({
    required this.actions,
    required this.selectedAction,
    required this.onSelect,
  });

  final List<RunecraftingAction> actions;
  final RunecraftingAction? selectedAction;
  final void Function(RunecraftingAction) onSelect;

  @override
  Widget build(BuildContext context) {
    final state = context.state;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: actions.map((action) {
        final isSelected = action.id == selectedAction?.id;
        final isUnlocked = state.meetsLevelRequirements(action);

        if (!isUnlocked) {
          return Card(
            color: Style.cellBackgroundColorLocked,
            child: ListTile(
              leading: const Icon(Icons.lock, color: Style.textColorSecondary),
              title: Row(
                children: [
                  const Text(
                    'Unlocked at ',
                    style: TextStyle(color: Style.textColorSecondary),
                  ),
                  const SkillImage(skill: Skill.runecrafting, size: 14),
                  Text(
                    ' ${levelRequirementText(state, action)}',
                    style: const TextStyle(color: Style.textColorSecondary),
                  ),
                ],
              ),
            ),
          );
        }

        final productItem = state.registries.items.byId(action.productId);
        return Card(
          color: isSelected ? Style.selectedColorLight : null,
          child: ListTile(
            leading: ItemImage(item: productItem),
            title: Text(action.name),
            subtitle: InputItemsRow(items: action.recipe.inputs),
            trailing: isSelected
                ? const Icon(Icons.check_circle, color: Style.selectedColor)
                : null,
            onTap: () => onSelect(action),
          ),
        );
      }).toList(),
    );
  }
}
