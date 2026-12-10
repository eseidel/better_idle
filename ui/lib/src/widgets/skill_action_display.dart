import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/widgets/action_display_parts.dart';
import 'package:ui/src/widgets/action_grid.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/count_badge_cell.dart';
import 'package:ui/src/widgets/double_chance_badge_cell.dart';
import 'package:ui/src/widgets/duration_badge_cell.dart';
import 'package:ui/src/widgets/item_count_badge_cell.dart';
import 'package:ui/src/widgets/labeled_section.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/production_action_display.dart';
import 'package:ui/src/widgets/recycle_chance_badge_cell.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/xp_badges_row.dart';

/// Configuration for badge display in the action display.
enum BadgeStyle {
  /// No badges (e.g., Fishing, Cooking)
  none,

  /// Only double chance badge (e.g., Herblore, Runecrafting)
  doubleOnly,

  /// Both recycle and double chance badges
  /// (e.g., Smithing, Crafting, Fletching)
  recycleAndDouble,
}

/// The selected action's panel for skills without a single product to
/// headline (Fishing, Alt. Magic). Built from the same parts as
/// [ProductionActionDisplay] (see `action_display_parts.dart`), so the two
/// look alike.
class SkillActionDisplay extends StatelessWidget {
  const SkillActionDisplay({
    required this.action,
    required this.onStart,
    this.skill,
    this.skillLevel,
    this.headerText = 'Action',
    this.buttonText = 'Start',
    this.badgeStyle = BadgeStyle.none,
    this.showInputsOutputs = true,
    this.additionalContent,
    this.durationBuilder,
    this.productId,
    this.showProgressBar = false,
    this.onInputItemTap,
    super.key,
  });

  final SkillAction action;
  final VoidCallback onStart;

  /// The skill for showing lock icons. If null, action is always unlocked.
  final Skill? skill;

  /// The current skill level. If null, action is always unlocked.
  final int? skillLevel;

  /// Header text shown above the action name (e.g., "Create", "Cook", "Brew").
  final String headerText;

  /// The button text when not active (e.g., "Create", "Cook", "Brew", "Fish").
  final String buttonText;

  /// What style of badges to show (recycle/double chance).
  final BadgeStyle badgeStyle;

  /// Whether to show inputs/outputs sections.
  final bool showInputsOutputs;

  /// Additional content to show after the outputs section.
  final Widget? additionalContent;

  /// Custom duration builder. If null, shows default duration.
  final Widget Function(SkillAction action)? durationBuilder;

  /// The product item ID to show with inventory count badge in the header.
  /// If null, no product icon is shown.
  final MelvorId? productId;

  /// Whether to show the action progress bar when active.
  final bool showProgressBar;

  /// Callback when an input item is tapped. Used to show purchase dialogs.
  final void Function(Item item)? onInputItemTap;

  bool get _isUnlocked =>
      skill == null || skillLevel == null || skillLevel! >= action.unlockLevel;

  @override
  Widget build(BuildContext context) {
    if (!_isUnlocked) {
      return LockedActionCard(action: action, skill: skill!);
    }
    return _buildUnlocked(context);
  }

  Widget _buildHeader(BuildContext context, GlobalState state) {
    final headerColumn = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          headerText,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, color: Style.textColorSecondary),
        ),
        Text(
          action.name,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
      ],
    );

    // If no productId, just show the centered header.
    if (productId == null) {
      return headerColumn;
    }

    // Show product icon with inventory count badge to the left.
    final productItem = state.registries.items.byId(productId!);
    final inventoryCount = state.inventory.countOfItem(productItem);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CountBadgeCell(
          count: inventoryCount > 0 ? inventoryCount : null,
          child: CachedImage(
            assetPath: productItem.media ?? '',
            size: TextBadgeCell.defaultInradius - 8,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: headerColumn),
        // Balance the layout with an invisible spacer.
        const SizedBox(width: TextBadgeCell.defaultInradius + 12),
      ],
    );
  }

  Widget _buildUnlocked(BuildContext context) {
    final state = context.state;
    final actionState = state.actionState(action.id);
    final selection = actionState.recipeSelection(action);
    final isActive = state.isActionActive(action);

    final inputs = state.effectiveInputs(action);
    final outputs = state.displayOutputs(action);
    final modifiedSeconds = state.displayDurationSeconds(action).round();

    return ActionDisplayFrame(
      isActive: isActive,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header with optional product icon
          _buildHeader(context, state),
          const SizedBox(height: 12),

          // Badges
          if (badgeStyle != BadgeStyle.none) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (badgeStyle == BadgeStyle.recycleAndDouble) ...[
                  RecycleChanceBadgeCell(
                    chance: formatChance(
                      state.displayPreservationChance(action),
                    ),
                  ),
                  const SizedBox(width: 24),
                ],
                DoubleChanceBadgeCell(
                  chance: formatChance(state.displayDoublingChance(action)),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],

          // Recipe selector (if action has alternative recipes)
          if (selection case SelectedRecipe(:final index)) ...[
            RecipeSelector(
              action: action,
              selectedIndex: index,
              onItemTap: onInputItemTap,
            ),
            const SizedBox(height: 12),
          ],

          // Mastery progress
          MasteryProgressCell(masteryXp: actionState.masteryXp),
          const SizedBox(height: 12),

          if (showInputsOutputs) ...[
            if (inputs.isNotEmpty) ...[
              RequiresHaveRow(inputs: inputs, onItemTap: onInputItemTap),
              const SizedBox(height: 8),
            ],
            if (outputs.isNotEmpty) ...[
              LabeledSection(
                label: 'Produces',
                child: ItemCountBadgesRow.required(items: outputs),
              ),
              const SizedBox(height: 8),
            ],
          ],

          // Additional content (e.g., heals info for cooking)
          if (additionalContent != null) ...[
            additionalContent!,
            const SizedBox(height: 8),
          ],

          LabeledSection(
            label: 'Grants',
            child: XpBadgesRow(action: action),
          ),
          const SizedBox(height: 16),

          // A custom duration (e.g. a fishing range) sits above the button.
          if (durationBuilder != null) ...[
            durationBuilder!(action),
            const SizedBox(height: 8),
          ],

          // Action progress bar (shown when active)
          if (showProgressBar && isActive) ...[
            ActionProgressBar(action: action),
            const SizedBox(height: 8),
          ],

          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ActionStartButton(
                action: action,
                buttonText: buttonText,
                onStart: onStart,
              ),
              if (durationBuilder == null) ...[
                const SizedBox(width: 16),
                DurationBadgeCell(seconds: modifiedSeconds),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
