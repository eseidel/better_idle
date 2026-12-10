import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/widgets/action_display_parts.dart';
import 'package:ui/src/widgets/action_grid.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/cost_row.dart';
import 'package:ui/src/widgets/count_badge_cell.dart';
import 'package:ui/src/widgets/double_chance_badge_cell.dart';
import 'package:ui/src/widgets/duration_badge_cell.dart';
import 'package:ui/src/widgets/item_count_badge_cell.dart';
import 'package:ui/src/widgets/labeled_section.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/recycle_chance_badge_cell.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/xp_badges_row.dart';

/// A generic action display widget for production-based skills.
///
/// Supports smithing, fletching, crafting, runecrafting, herblore, and
/// summoning.
///
/// Layout:
/// - Row 1: 1/3 product icon with count, 2/3 "Action\nName" + effect + badges
/// - Row 2: Mastery progress bar
/// - Row 3: Recipe selector (if action has alternative recipes)
/// - Row 4: Two columns - "Requires:" with items | "You Have:" with items
/// - Row 5: Two columns - "Produces:" with items | "Grants:" with XP badges
/// - Row 6: Action progress bar (shown when action is active)
/// - Row 7: Action button with duration badge
class ProductionActionDisplay extends StatelessWidget {
  const ProductionActionDisplay({
    required this.action,
    required this.productId,
    required this.skill,
    required this.onStart,
    required this.headerText,
    required this.buttonText,
    required this.showRecycleBadge,
    this.skillLevel,
    this.effectText,
    this.showInputShopBadge = false,
    this.onInputItemTap,
    this.showMastery = true,
    super.key,
  });

  final SkillAction action;
  final MelvorId productId;
  final Skill skill;
  final VoidCallback onStart;
  final String headerText;
  final String buttonText;
  final bool showRecycleBadge;
  final int? skillLevel;

  /// Optional effect text shown below the action name (e.g., for summoning).
  final String? effectText;

  /// Whether to show shop badge icons on input items that are purchasable.
  final bool showInputShopBadge;

  /// Optional callback when an input item is tapped
  /// (e.g., for purchase dialog).
  final void Function(Item item)? onInputItemTap;

  /// Whether to show the action's mastery progress; false for skills with
  /// no per-action mastery, such as Cartography's paper making.
  final bool showMastery;

  bool get _isUnlocked =>
      skillLevel == null || skillLevel! >= action.unlockLevel;

  @override
  Widget build(BuildContext context) {
    if (!_isUnlocked) {
      return LockedActionCard(action: action, skill: skill);
    }
    return _buildUnlocked(context);
  }

  Widget _buildUnlocked(BuildContext context) {
    final state = context.state;
    final actionState = state.actionState(action.id);
    final selection = actionState.recipeSelection(action);
    final isActive = state.isActionActive(action);

    final inputs = state.effectiveInputs(action);
    final outputs = state.displayOutputs(action);

    // Get product for the icon
    final productItem = state.registries.items.byId(productId);
    final inventoryCount = state.inventory.countOfItem(productItem);

    return ActionDisplayFrame(
      isActive: isActive,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Row 1: Product icon (1/3) | Name + effect + badges (2/3)
          _buildHeaderRow(context, state, productItem, inventoryCount),
          const SizedBox(height: 12),

          // Row 2: Mastery progress
          if (showMastery) ...[
            MasteryProgressCell(masteryXp: actionState.masteryXp),
            const SizedBox(height: 12),
          ],

          // Row 3: Recipe selector (if action has alternative recipes)
          if (selection case SelectedRecipe(:final index)) ...[
            RecipeSelector(
              action: action,
              selectedIndex: index,
              onItemTap: onInputItemTap,
            ),
            const SizedBox(height: 12),
          ],

          // Row 4: Requires | You Have
          RequiresHaveRow(
            inputs: inputs,
            showShopBadge: showInputShopBadge,
            onItemTap: onInputItemTap,
          ),
          const SizedBox(height: 12),

          if (state.effectiveCurrencyCosts(action).isNotEmpty) ...[
            _buildCostRow(state, state.effectiveCurrencyCosts(action)),
            const SizedBox(height: 12),
          ],

          // Row 5: Produces | Grants
          _buildProducesGrantsRow(outputs),
          const SizedBox(height: 16),

          // Row 6: Action progress bar (shown when active)
          if (isActive) ...[
            ActionProgressBar(action: action),
            const SizedBox(height: 12),
          ],

          // Row 7: Action button with duration
          _buildButtonRow(state),
        ],
      ),
    );
  }

  Widget _buildHeaderRow(
    BuildContext context,
    GlobalState state,
    Item productItem,
    int inventoryCount,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Fixed-size product icon with count badge
        CountBadgeCell(
          count: inventoryCount > 0 ? inventoryCount : null,
          inradius: 64,
          child: CachedImage(assetPath: productItem.media ?? '', size: 40),
        ),
        const SizedBox(width: 12),
        // Name, effect text, and badges take remaining space
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                headerText,
                style: const TextStyle(
                  fontSize: 14,
                  color: Style.textColorSecondary,
                ),
              ),
              Text(
                action.name,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              // Effect text (e.g., for summoning familiars)
              if (effectText != null) ...[
                const SizedBox(height: 4),
                Text(
                  effectText!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Style.textColorSecondary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  if (showRecycleBadge) ...[
                    RecycleChanceBadgeCell(
                      chance: formatChance(
                        state.displayPreservationChance(action),
                      ),
                    ),
                    const SizedBox(width: 16),
                  ],
                  DoubleChanceBadgeCell(
                    chance: formatChance(state.displayDoublingChance(action)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Currency (e.g. GP) charged each time the action completes, shown as a
  /// "Cost:" row below "Requires:".
  Widget _buildCostRow(GlobalState state, CurrencyCosts currencyCosts) {
    final canAffordCosts = {
      for (final cost in currencyCosts.costs)
        cost.currency: state.currency(cost.currency) >= cost.amount,
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Cost: ', style: TextStyle(fontWeight: FontWeight.bold)),
        Expanded(
          child: CostRow(
            currencyCosts: [
              for (final cost in currencyCosts.costs)
                (cost.currency, cost.amount),
            ],
            canAffordCosts: canAffordCosts,
          ),
        ),
      ],
    );
  }

  Widget _buildProducesGrantsRow(Map<MelvorId, int> outputs) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: LabeledSection(
            label: 'Produces',
            child: ItemCountBadgesRow.required(items: outputs),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: LabeledSection(
            label: 'Grants',
            child: XpBadgesRow(action: action),
          ),
        ),
      ],
    );
  }

  Widget _buildButtonRow(GlobalState state) {
    final modifiedSeconds = state.displayDurationSeconds(action).round();
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ActionStartButton(
          action: action,
          buttonText: buttonText,
          onStart: onStart,
        ),
        const SizedBox(width: 16),
        DurationBadgeCell(seconds: modifiedSeconds),
      ],
    );
  }
}
