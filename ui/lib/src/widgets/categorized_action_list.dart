import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/widgets/action_display_parts.dart';
import 'package:ui/src/widgets/action_grid.dart' show levelRequirementText;
import 'package:ui/src/widgets/action_inputs_row.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/wide_layout.dart';

/// A generic widget for displaying skill actions grouped by category.
///
/// Used by Smithing, Fletching, Herblore, and Runecrafting screens which share
/// the same layout: collapsible category headers with action cards underneath.
///
/// Type parameters:
/// - [C] - The category type (e.g., SmithingCategory, FletchingCategory)
/// - [A] - The action type (e.g., SmithingAction, FletchingAction)
class CategorizedActionList<C, A extends SkillAction> extends StatelessWidget {
  const CategorizedActionList({
    required this.actionsByCategory,
    required this.selectedAction,
    required this.collapsed,
    required this.onSelect,
    required this.categoryId,
    required this.categoryName,
    required this.categoryMedia,
    required this.actionProductId,
    this.onStart,
    this.skill,
    this.title = 'Available Actions',
    super.key,
  });

  final Map<C, List<A>> actionsByCategory;
  final A? selectedAction;

  /// The categories the player has collapsed, keyed by [categoryId].
  final CollapsedSections collapsed;
  final void Function(A) onSelect;

  /// Selects and toggles an action from its row's play button, one tap
  /// instead of select-then-Start. No button when null.
  final void Function(A)? onStart;

  /// Extracts the ID from a category.
  final MelvorId Function(C) categoryId;

  /// Extracts the name from a category.
  final String Function(C) categoryName;

  /// Extracts the media path from a category.
  final String Function(C) categoryMedia;

  /// Extracts the product ID from an action.
  final MelvorId Function(A) actionProductId;

  /// The skill for showing lock icons. If null, every action is shown
  /// unlocked; otherwise an action is locked until the player meets its
  /// level and abyssal level ([GlobalState.meetsLevelRequirements]).
  final Skill? skill;

  /// The title shown above the action list.
  final String title;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: collapsed,
      builder: (context, _) => _buildList(context),
    );
  }

  Widget _buildList(BuildContext context) {
    final state = context.state;
    bool isUnlocked(A action) =>
        skill == null || state.meetsLevelRequirements(action);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        ...actionsByCategory.entries.map((entry) {
          final category = entry.key;
          final actions = entry.value;
          final sectionId = categoryId(category).toJson();
          final isCollapsed = collapsed.isCollapsed(sectionId);

          // Split actions into unlocked and locked.
          final unlockedActions = <A>[];
          final lockedActions = <A>[];
          for (final action in actions) {
            if (isUnlocked(action)) {
              unlockedActions.add(action);
            } else {
              lockedActions.add(action);
            }
          }

          // The next locked action: the lowest abyssal level, then level.
          A? nextLocked;
          if (lockedActions.isNotEmpty && skill != null) {
            nextLocked = lockedActions.reduce(
              (a, b) => _requirement(a) <= _requirement(b) ? a : b,
            );
          }

          final isFullyLocked = unlockedActions.isEmpty;

          // Build the visible action list: all unlocked + at most one locked.
          final visibleActions = [
            ...unlockedActions,
            if (nextLocked != null && !isFullyLocked) nextLocked,
          ];

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Category header
              InkWell(
                onTap: isFullyLocked ? null : () => collapsed.toggle(sectionId),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Style.categoryHeaderColor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(
                    children: [
                      if (!isFullyLocked)
                        Icon(
                          isCollapsed
                              ? Icons.arrow_right
                              : Icons.arrow_drop_down,
                          size: 24,
                        ),
                      if (isFullyLocked)
                        const Icon(
                          Icons.lock,
                          size: 20,
                          color: Style.textColorSecondary,
                        ),
                      const SizedBox(width: 8),
                      CachedImage(assetPath: categoryMedia(category), size: 24),
                      const SizedBox(width: 8),
                      Text(
                        categoryName(category),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: isFullyLocked
                              ? Style.textColorSecondary
                              : null,
                        ),
                      ),
                      if (isFullyLocked && nextLocked != null) ...[
                        const Spacer(),
                        Text(
                          levelRequirementText(state, nextLocked),
                          style: const TextStyle(
                            color: Style.textColorSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              // Actions list (if not collapsed and not fully locked)
              if (!isCollapsed && !isFullyLocked)
                TileColumns(
                  children: visibleActions.map((action) {
                    final isSelected = action.id == selectedAction?.id;
                    if (!isUnlocked(action)) {
                      return Card(
                        margin: const EdgeInsets.only(
                          left: 16,
                          top: 4,
                          bottom: 4,
                        ),
                        color: Style.cellBackgroundColorLocked,
                        child: ListTile(
                          leading: const Icon(
                            Icons.lock,
                            color: Style.textColorSecondary,
                          ),
                          title: Row(
                            children: [
                              const Text(
                                'Unlocked at ',
                                style: TextStyle(
                                  color: Style.textColorSecondary,
                                ),
                              ),
                              SkillImage(skill: skill!, size: 14),
                              Text(
                                ' ${levelRequirementText(state, action)}',
                                style: const TextStyle(
                                  color: Style.textColorSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    final productItem = state.registries.items.byId(
                      actionProductId(action),
                    );
                    return Card(
                      margin: const EdgeInsets.only(
                        left: 16,
                        top: 4,
                        bottom: 4,
                      ),
                      color: isSelected ? Style.selectedColorLight : null,
                      child: ListTile(
                        leading: ItemImage(item: productItem),
                        title: Text(action.name),
                        subtitle: ActionInputsRow(action: action),
                        trailing: ActionRowTrailing(
                          action: action,
                          isSelected: isSelected,
                          onStart: onStart == null
                              ? null
                              : () => onStart!(action),
                        ),
                        onTap: () => onSelect(action),
                      ),
                    );
                  }).toList(),
                ),
              const SizedBox(height: 8),
            ],
          );
        }),
      ],
    );
  }
}

/// Orders locked actions by what unlocks them: abyssal level, then level.
int _requirement(SkillAction action) =>
    action.placement.abyssalLevel * 1000 + action.unlockLevel;
