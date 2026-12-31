import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/categorized_action_list.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/production_action_display.dart';
import 'package:ui/src/widgets/realm_selector.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/selected_action.dart';
import 'package:ui/src/widgets/skill_fab.dart';
import 'package:ui/src/widgets/skill_overflow_menu.dart';
import 'package:ui/src/widgets/skill_progress.dart';

/// The page of an artisan skill whose recipes are grouped by category
/// (Smithing, Fletching, Crafting, Herblore): the selected recipe on top,
/// the realm's recipes by category below, as Melvor's artisan skill page.
///
/// With Into the Abyss the realm picker chooses which realm's categories
/// show; the choice is remembered per skill.
class CategorizedSkillPage<C, A extends SkillAction> extends StatefulWidget {
  const CategorizedSkillPage({
    required this.skill,
    required this.actions,
    required this.categoryOf,
    required this.categoryId,
    required this.categoryName,
    required this.categoryMedia,
    required this.verb,
    required this.showRecycleBadge,
    this.productId = _defaultProductId,
    this.listTitle = 'Available Actions',
    super.key,
  });

  final Skill skill;

  /// Every recipe of [skill], in every realm.
  final List<A> actions;

  /// The category [A] is listed under, or null to leave it out.
  final C? Function(A action) categoryOf;
  final MelvorId Function(C category) categoryId;
  final String Function(C category) categoryName;
  final String Function(C category) categoryMedia;

  /// What making one is called, on the header and the button ("Create").
  final String verb;
  final bool showRecycleBadge;

  /// The item a recipe makes for the player in [GlobalState]: Herblore's
  /// potion tier follows the recipe's mastery.
  final MelvorId Function(GlobalState state, A action) productId;

  /// The heading above the recipe list.
  final String listTitle;

  static MelvorId _defaultProductId(GlobalState state, SkillAction action) =>
      action.recipe.outputs.keys.first;

  @override
  State<CategorizedSkillPage<C, A>> createState() =>
      _CategorizedSkillPageState<C, A>();
}

class _CategorizedSkillPageState<C, A extends SkillAction>
    extends State<CategorizedSkillPage<C, A>> {
  late final String _key = widget.skill.name.toLowerCase();
  late final _collapsed = CollapsedSections(preferenceKey: '${_key}Collapsed');
  late final _scrollController = RememberedScrollController(
    preferenceKey: '${_key}Scroll',
  );
  Realm? _realm;

  @override
  void dispose() {
    _scrollController.dispose();
    _collapsed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skill = widget.skill;
    final state = context.state;
    final realm = _realm ??= initialRealm(state, skill);
    final actions = widget.actions
        .where((action) => action.placement.realm == realm)
        .byCategoryInUnlockOrder();

    final actionsByCategory = <C, List<A>>{};
    for (final action in actions) {
      if (widget.categoryOf(action) case final category?) {
        actionsByCategory.putIfAbsent(category, () => []).add(action);
      }
    }

    final selectedAction = resolveSelectedAction(state, skill, actions);

    return GameScaffold(
      title: Text(skill.name),
      actions: [SkillOverflowMenu(skill: skill)],
      floatingActionButton: SkillFab(skill: skill),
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
          Expanded(
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  if (selectedAction != null) ...[
                    ProductionActionDisplay(
                      action: selectedAction,
                      productId: widget.productId(state, selectedAction),
                      skill: skill,
                      headerText: widget.verb,
                      buttonText: widget.verb,
                      showRecycleBadge: widget.showRecycleBadge,
                      onStart: () {
                        context.dispatch(
                          ToggleActionAction(action: selectedAction),
                        );
                      },
                    ),
                    const SizedBox(height: 24),
                  ],
                  CategorizedActionList<C, A>(
                    actionsByCategory: actionsByCategory,
                    selectedAction: selectedAction,
                    collapsed: _collapsed,
                    skill: skill,
                    title: widget.listTitle,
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
                    // Remembered as the selection, like a row tap, so the
                    // page reopens on it.
                    onStart: (action) {
                      context
                        ..dispatch(
                          SetSelectedSkillAction(
                            skill: skill,
                            actionId: action.id.localId,
                          ),
                        )
                        ..dispatch(ToggleActionAction(action: action));
                    },
                    categoryId: widget.categoryId,
                    categoryName: widget.categoryName,
                    categoryMedia: widget.categoryMedia,
                    actionProductId: (action) =>
                        widget.productId(state, action),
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
