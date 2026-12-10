import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/action_grid.dart' show levelRequirementText;
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/cost_row.dart';
import 'package:ui/src/widgets/count_badge_cell.dart';
import 'package:ui/src/widgets/double_chance_badge_cell.dart';
import 'package:ui/src/widgets/duration_badge_cell.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/item_count_badge_cell.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/realm_selector.dart';
import 'package:ui/src/widgets/recycle_chance_badge_cell.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/skill_fab.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/skill_overflow_menu.dart';
import 'package:ui/src/widgets/skill_progress.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/tweened_progress_indicator.dart';
import 'package:ui/src/widgets/xp_badges_row.dart';

class CookingPage extends StatefulWidget {
  const CookingPage({super.key});

  @override
  State<CookingPage> createState() => _CookingPageState();
}

class _CookingPageState extends State<CookingPage> {
  Realm? _realm;

  @override
  Widget build(BuildContext context) {
    const skill = Skill.cooking;
    final state = context.state;
    final skillState = state.skillState(skill);
    final realm = _realm ??= initialRealm(state, skill);

    return GameScaffold(
      title: const Text('Cooking'),
      actions: const [SkillOverflowMenu(skill: skill)],
      floatingActionButton: const SkillFab(skill: skill),
      body: RememberedScroll(
        preferenceKey: 'cookingScroll',
        builder: (context, controller) => SingleChildScrollView(
          controller: controller,
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              RealmSelector(
                skill: skill,
                realms: state.realmsForSkill(skill),
                selected: realm,
                onChanged: (realm) => setState(() => _realm = realm),
              ),
              SkillProgress(skillState: skillState, realm: realm),
              MasteryPoolProgress(skill: skill, realm: realm),
              const SizedBox(height: 16),
              Wrap(
                spacing: 16,
                runSpacing: 16,
                children: [
                  for (final area in CookingArea.values)
                    _CookingAreaCard(area: area, realm: realm),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CookingAreaCard extends StatefulWidget {
  const _CookingAreaCard({required this.area, required this.realm});

  final CookingArea area;

  /// The realm whose recipes the area offers. The assigned recipe shows
  /// whichever realm it is from (Melvor keeps one recipe per category).
  final Realm realm;

  /// Maximum width for each cooking area card.
  static const double maxWidth = 400;

  @override
  State<_CookingAreaCard> createState() => _CookingAreaCardState();
}

class _CookingAreaCardState extends State<_CookingAreaCard> {
  CookingArea get area => widget.area;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final areaState = state.cooking.areaState(area);

    // This area's recipes in every realm, sorted by level, then those of
    // the realm shown (Cooking.onRecipeSelectionOpenClick).
    final areaRecipes =
        state.registries.cooking.actions
            .where((a) => a.categoryId?.localId == area.name.capitalize())
            .toList()
          ..sort(
            (CookingAction a, CookingAction b) =>
                a.placement.abyssalLevel != b.placement.abyssalLevel
                ? a.placement.abyssalLevel.compareTo(b.placement.abyssalLevel)
                : a.unlockLevel.compareTo(b.unlockLevel),
          );
    final recipes = areaRecipes
        .where((r) => r.placement.realm == widget.realm)
        .toList();

    // Get unlocked recipes
    final unlockedRecipes = recipes
        .where(state.meetsLevelRequirements)
        .toList();

    // Auto-select the first unlocked recipe if none is selected
    if (areaState.recipeId == null && unlockedRecipes.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.dispatch(
          AssignCookingRecipeAction(area: area, recipe: unlockedRecipes.first),
        );
      });
    }

    // Get the currently assigned recipe
    final assignedRecipe = areaState.recipeId != null
        ? areaRecipes.firstWhere(
            (CookingAction r) => r.id == areaState.recipeId,
            orElse: () => areaRecipes.first,
          )
        : null;

    // Check if this area is actively cooking
    final activeActionId = state.currentActionId;
    CookingAction? activeCookingAction;
    if (activeActionId != null) {
      final action = state.registries.actionById(activeActionId);
      if (action is CookingAction) {
        activeCookingAction = action;
      }
    }
    final isActivelyCooking =
        activeCookingAction != null &&
        activeCookingAction.categoryId?.localId == area.name.capitalize();

    // Check if this area is passively cooking (has progress in CookingActivity)
    final activity = state.activeActivity;
    final isPassivelyCooking =
        !isActivelyCooking &&
        activity is CookingActivity &&
        activity.progressForArea(area) != null;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _CookingAreaCard.maxWidth),
      child: _AreaStatusCard(
        area: area,
        areaState: areaState,
        assignedRecipe: assignedRecipe,
        isActivelyCooking: isActivelyCooking,
        isPassivelyCooking: isPassivelyCooking,
        recipes: recipes,
      ),
    );
  }
}

class _AreaStatusCard extends StatelessWidget {
  const _AreaStatusCard({
    required this.area,
    required this.areaState,
    required this.assignedRecipe,
    required this.isActivelyCooking,
    required this.isPassivelyCooking,
    required this.recipes,
  });

  final CookingArea area;
  final CookingAreaState areaState;
  final CookingAction? assignedRecipe;
  final bool isActivelyCooking;
  final bool isPassivelyCooking;
  final List<CookingAction> recipes;

  /// Returns the cooking category for this area.
  CookingCategory? _getCategory(GlobalState state) {
    return state.registries.cooking.categoryById(area.categoryId);
  }

  /// Returns true if this cooking area is available to use.
  /// Fire is always available, but furnace/pot require purchasing upgrades.
  bool _isAreaAvailable(GlobalState state) {
    final category = _getCategory(state);
    if (category == null) return false;
    // If no upgrade required, area is always available (fire)
    if (!category.upgradeRequired) return true;
    // Otherwise, check if player has purchased an upgrade
    final id = switch (area) {
      CookingArea.fire => state.highestCookingFireId,
      CookingArea.furnace => state.highestCookingFurnaceId,
      CookingArea.pot => state.highestCookingPotId,
    };
    return id != null;
  }

  /// Returns the display name for the cooking area equipment level.
  String _getCookingAreaName(GlobalState state) {
    final category = _getCategory(state);
    final id = switch (area) {
      CookingArea.fire => state.highestCookingFireId,
      CookingArea.furnace => state.highestCookingFurnaceId,
      CookingArea.pot => state.highestCookingPotId,
    };
    if (id == null) {
      // Use category name for base level (e.g., "Basic" for fire)
      // If upgradeRequired, show "No {displayName}" instead
      if (category != null && !category.upgradeRequired) {
        return category.name;
      }
      return 'No ${area.displayName}';
    }
    return state.registries.shop.byId(id)?.name ?? area.displayName;
  }

  /// Returns the asset path for the cooking area icon.
  String _getCookingAreaIconPath(GlobalState state) {
    final category = _getCategory(state);
    final id = switch (area) {
      CookingArea.fire => state.highestCookingFireId,
      CookingArea.furnace => state.highestCookingFurnaceId,
      CookingArea.pot => state.highestCookingPotId,
    };
    // Use category media for base level, otherwise use default cooking icon
    if (id == null && category != null) {
      return category.media;
    }
    return 'assets/media/skills/cooking/cooking.png';
  }

  @override
  Widget build(BuildContext context) {
    final state = context.state;

    // If equipment is not available, show a prompt to purchase it
    if (!_isAreaAvailable(state)) {
      return _buildUnavailableCard(context, state);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header row: Fire icon + name, Select Recipe button
        _buildHeader(context, state),
        const SizedBox(height: 16),
        // Recipe details card (only if recipe assigned)
        if (assignedRecipe != null)
          _buildRecipeCard(context, state)
        else
          _buildEmptyRecipeCard(context),
      ],
    );
  }

  /// Returns the first un-purchased equipment upgrade for this area.
  ShopPurchase? _getNextPurchase(GlobalState state) {
    final chain = switch (area) {
      CookingArea.fire => state.registries.shop.cookingFireChain,
      CookingArea.furnace => state.registries.shop.cookingFurnaceChain,
      CookingArea.pot => state.registries.shop.cookingPotChain,
    };
    for (final id in chain) {
      if ((state.shop.purchaseCounts[id] ?? 0) == 0) {
        return state.registries.shop.byId(id);
      }
    }
    return null;
  }

  Widget _buildUnavailableCard(BuildContext context, GlobalState state) {
    final purchase = _getNextPurchase(state);
    if (purchase == null) {
      // All equipment purchased but still not available - shouldn't happen
      return const SizedBox.shrink();
    }

    final resolved = state.resolveShopCost(purchase);

    return Card(
      color: Style.cellBackgroundColorLocked,
      child: InkWell(
        onTap: resolved.canPurchase
            ? () => _showPurchaseDialog(context, state, purchase)
            : null,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              if (purchase.media != null)
                CachedImage(assetPath: purchase.media, size: 64)
              else
                CachedImage(
                  assetPath: _getCookingAreaIconPath(state),
                  size: 64,
                ),
              const SizedBox(height: 16),
              Text(
                purchase.name,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              if (resolved.unmetRequirements.isNotEmpty) ...[
                _buildUnmetRequirements(context, resolved.unmetRequirements),
                const SizedBox(height: 8),
              ],
              CostRow.fromResolved(resolved),
              const SizedBox(height: 12),
              Text(
                resolved.canPurchase ? 'Tap to purchase' : 'Cannot afford',
                style: TextStyle(
                  color: resolved.canPurchase
                      ? Style.selectedColor
                      : Style.textColorSecondary,
                  fontStyle: resolved.canPurchase
                      ? FontStyle.normal
                      : FontStyle.italic,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUnmetRequirements(
    BuildContext context,
    List<ShopRequirement> unmetReqs,
  ) {
    final color = Style.unmetRequirementColor;
    return Column(
      children: unmetReqs.map((req) {
        if (req is SkillLevelRequirement) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Requires ', style: TextStyle(color: color, fontSize: 12)),
              SkillImage(skill: req.skill, size: 14),
              const SizedBox(width: 4),
              Text(
                'Level ${req.level}',
                style: TextStyle(color: color, fontSize: 12),
              ),
            ],
          );
        }
        return const SizedBox.shrink();
      }).toList(),
    );
  }

  void _showPurchaseDialog(
    BuildContext context,
    GlobalState state,
    ShopPurchase purchase,
  ) {
    final resolved = state.resolveShopCost(purchase);

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Purchase ${purchase.name}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (purchase.media != null)
              CachedImage(assetPath: purchase.media, size: 64),
            const SizedBox(height: 16),
            const Text('Cost:'),
            const SizedBox(height: 8),
            CostRow.fromResolved(resolved),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              context.dispatch(PurchaseShopItemAction(purchaseId: purchase.id));
              Navigator.of(dialogContext).pop();
            },
            child: const Text('Purchase'),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, GlobalState state) {
    return Row(
      children: [
        // Fire/Furnace/Pot icon
        CachedImage(assetPath: _getCookingAreaIconPath(state), size: 48),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            _getCookingAreaName(state),
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        // Select Recipe button
        ElevatedButton(
          onPressed: _isAreaAvailable(state)
              ? () {
                  showRecipeSelectionDialog(
                    context: context,
                    area: area,
                    recipes: recipes,
                    assignedRecipe: assignedRecipe,
                  );
                }
              : null,
          child: const Text('Select Recipe to Cook'),
        ),
      ],
    );
  }

  Widget _buildEmptyRecipeCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Text(
            'Select a recipe to start cooking',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(color: Style.textColorSecondary),
          ),
        ),
      ),
    );
  }

  Widget _buildRecipeCard(BuildContext context, GlobalState state) {
    final recipe = assignedRecipe!;
    final productItem = state.registries.items.byId(recipe.productId);
    final healsFor = productItem.healsFor;
    final actionState = state.actionState(recipe.id);

    // Check if player has inputs
    final hasInputs = recipe.recipe.inputs.entries.every((entry) {
      final item = state.registries.items.byId(entry.key);
      return state.inventory.countOfItem(item) >= entry.value;
    });

    final canCook = state.meetsLevelRequirements(recipe) && hasInputs;

    // Get inventory count of the product
    final productCount = state.inventory.countOfItem(productItem);

    return Card(
      color: isActivelyCooking ? Style.activeColorLight : null,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Product icon + name + healing value
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Product icon with count badge (left)
                CountBadgeCell(
                  count: productCount > 0 ? productCount : null,
                  backgroundColor: Style.xpBadgeBackgroundColor,
                  child: Center(child: ItemImage(item: productItem)),
                ),
                const SizedBox(width: 16),
                // Name and healing value (center)
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        '${recipe.baseQuantity}x ${recipe.name}',
                        style: Theme.of(context).textTheme.titleLarge,
                        textAlign: TextAlign.center,
                      ),
                      if (healsFor != null)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const CachedImage(
                              assetPath:
                                  'assets/media/skills/hitpoints/hitpoints.png',
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '+$healsFor',
                                    style: const TextStyle(
                                      color: Style.healColor,
                                    ),
                                  ),
                                  const TextSpan(text: ' Base Healing Value'),
                                ],
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Requires section
            const Text(
              'Requires:',
              style: TextStyle(fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Center(
              child: ItemCountBadgesRow.required(items: recipe.recipe.inputs),
            ),
            const SizedBox(height: 16),

            // Grants section
            const Text(
              'Grants:',
              style: TextStyle(fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Center(child: XpBadgesRow(action: recipe)),
            const SizedBox(height: 16),

            // Mastery progress
            MasteryProgressCell(masteryXp: actionState.masteryXp),
            const SizedBox(height: 16),

            // You Have section
            const Text(
              'You Have:',
              style: TextStyle(fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Center(
              child: ItemCountBadgesRow.inventory(items: recipe.recipe.inputs),
            ),
            const SizedBox(height: 16),

            // Bonuses section
            const Text(
              'Bonuses:',
              style: TextStyle(fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                RecycleChanceBadgeCell(
                  chance: formatChance(state.displayPreservationChance(recipe)),
                ),
                const SizedBox(width: 8),
                DoubleChanceBadgeCell(
                  chance: formatChance(state.displayDoublingChance(recipe)),
                ),
                const SizedBox(width: 8),
                _PerfectCookChanceBadgeCell(
                  chance: formatChance(state.cookingPerfectChance(recipe)),
                ),
                const SizedBox(width: 8),
                _CookSuccessChanceBadgeCell(
                  chance: formatChance(state.cookingSuccessChance(recipe)),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Active cooking progress bar
            if (isActivelyCooking) ...[
              TweenedProgressIndicator(
                progress: ProgressAt(
                  lastUpdateTime: state.updatedAt,
                  progressTicks: state.activeProgress(recipe),
                  totalTicks: ticksFromDuration(recipe.minDuration),
                ),
                animate: true,
                backgroundColor: Style.progressBackgroundColor,
                color: Style.successColor,
              ),
              const SizedBox(height: 16),
            ],

            // Passive cooking progress bar
            if (isPassivelyCooking) ...[
              Builder(
                builder: (context) {
                  final activity = state.activeActivity! as CookingActivity;
                  final areaProgress = activity.progressForArea(area)!;
                  final done =
                      areaProgress.totalTicks - areaProgress.ticksRemaining;
                  return TweenedProgressIndicator(
                    progress: ProgressAt(
                      lastUpdateTime: state.updatedAt,
                      progressTicks: done,
                      totalTicks: areaProgress.totalTicks,
                    ),
                    animate: true,
                    backgroundColor: Style.progressBackgroundColor,
                    color: Style.selectedColor,
                  );
                },
              ),
              const SizedBox(height: 16),
            ],

            // Active Cook / Passive Cook buttons
            Row(
              children: [
                Expanded(
                  child: _CookButton(
                    label: 'Active Cook',
                    duration: recipe.minDuration,
                    isActive: isActivelyCooking,
                    isEnabled: canCook,
                    color: Style.successColor,
                    onPressed: () {
                      if (isActivelyCooking) {
                        context.dispatch(StopCombatAction());
                      } else {
                        context.dispatch(StartCookingAction(area: area));
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _CookButton(
                    label: 'Passive Cook',
                    duration: recipe.minDuration * 5,
                    isActive: isPassivelyCooking,
                    isEnabled: canCook && !isActivelyCooking,
                    color: Style.selectedColor,
                    onPressed: () {
                      // Passive cooking starts when another area is active
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Badge cell showing perfect cook chance with a star icon.
class _PerfectCookChanceBadgeCell extends StatelessWidget {
  const _PerfectCookChanceBadgeCell({required this.chance});

  final String chance;

  @override
  Widget build(BuildContext context) {
    const iconSize = TextBadgeCell.defaultInradius * 0.6;

    return TextBadgeCell(
      backgroundColor: Style.xpBadgeBackgroundColor,
      text: chance,
      child: const Center(
        child: Icon(Icons.star, size: iconSize, color: Colors.amber),
      ),
    );
  }
}

/// Badge cell showing cook success chance with a checkmark icon.
class _CookSuccessChanceBadgeCell extends StatelessWidget {
  const _CookSuccessChanceBadgeCell({required this.chance});

  final String chance;

  @override
  Widget build(BuildContext context) {
    const iconSize = TextBadgeCell.defaultInradius * 0.6;

    return TextBadgeCell(
      backgroundColor: Style.xpBadgeBackgroundColor,
      text: chance,
      child: const Center(
        child: Icon(
          Icons.check_circle,
          size: iconSize,
          color: Style.successColor,
        ),
      ),
    );
  }
}

/// A cook button with a duration badge overlay.
class _CookButton extends StatelessWidget {
  const _CookButton({
    required this.label,
    required this.duration,
    required this.isActive,
    required this.isEnabled,
    required this.color,
    required this.onPressed,
  });

  final String label;
  final Duration duration;
  final bool isActive;
  final bool isEnabled;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final seconds = duration.inMilliseconds / 1000;
    final durationText = '${seconds.toStringAsFixed(2)}s';

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.bottomCenter,
      children: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: isEnabled ? onPressed : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: isActive ? color : color.withValues(alpha: 0.7),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            child: Text(label),
          ),
        ),
        // Duration badge positioned below the button
        Positioned(
          bottom: -10,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: Style.badgeBackgroundColor,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              durationText,
              style: const TextStyle(
                color: Style.badgeTextColor,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shows a dialog for selecting a recipe to cook in a specific area.
Future<void> showRecipeSelectionDialog({
  required BuildContext context,
  required CookingArea area,
  required List<CookingAction> recipes,
  required CookingAction? assignedRecipe,
}) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => _RecipeSelectionDialog(
      area: area,
      recipes: recipes,
      assignedRecipe: assignedRecipe,
    ),
  );
}

class _RecipeSelectionDialog extends StatelessWidget {
  const _RecipeSelectionDialog({
    required this.area,
    required this.recipes,
    required this.assignedRecipe,
  });

  final CookingArea area;
  final List<CookingAction> recipes;
  final CookingAction? assignedRecipe;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Select ${area.displayName} Recipe'),
      content: SizedBox(
        width: 800,
        child: SingleChildScrollView(
          child: Wrap(
            spacing: 16,
            runSpacing: 16,
            children: recipes.map((recipe) {
              return _RecipeCard(
                recipe: recipe,
                area: area,
                isSelected: recipe.id == assignedRecipe?.id,
                isUnlocked: context.state.meetsLevelRequirements(recipe),
              );
            }).toList(),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

/// A card displaying a cooking recipe in the selection dialog.
class _RecipeCard extends StatelessWidget {
  const _RecipeCard({
    required this.recipe,
    required this.area,
    required this.isSelected,
    required this.isUnlocked,
  });

  final CookingAction recipe;
  final CookingArea area;
  final bool isSelected;
  final bool isUnlocked;

  static const double _cardWidth = 380;

  @override
  Widget build(BuildContext context) {
    if (!isUnlocked) {
      return SizedBox(
        width: _cardWidth,
        child: Card(
          color: Style.cellBackgroundColorLocked,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const Icon(Icons.lock, color: Style.textColorSecondary),
                const SizedBox(width: 8),
                const Text(
                  'Unlocked at ',
                  style: TextStyle(color: Style.textColorSecondary),
                ),
                const SkillImage(skill: Skill.cooking, size: 14),
                Text(
                  ' ${levelRequirementText(context.state, recipe)}',
                  style: const TextStyle(color: Style.textColorSecondary),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final state = context.state;
    final productItem = state.registries.items.byId(recipe.productId);
    final healsFor = productItem.healsFor;
    final actionState = state.actionState(recipe.id);
    final masteryProgress = masteryProgressForXp(actionState.masteryXp);
    final perAction = xpPerAction(
      state,
      recipe,
      state.createActionModifierProvider(
        recipe,
        conditionContext: ConditionContext.empty, // UI display only.
        consumesOnType: null,
      ),
    );
    final durationSeconds = recipe.minDuration.inSeconds;

    return SizedBox(
      width: _cardWidth,
      child: Card(
        color: isSelected ? Style.selectedColorLight : null,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header: Title + Select button
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${recipe.baseQuantity} x ${recipe.name}',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Style.successColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                    ),
                    onPressed: () {
                      context.dispatch(
                        AssignCookingRecipeAction(area: area, recipe: recipe),
                      );
                      Navigator.of(context).pop();
                    },
                    child: const Text('Select'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // Main content row: Image with mastery + details
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Product image with mastery below
                  Column(
                    children: [
                      ItemImage(
                        item: productItem,
                        size: Style.featuredImageSize,
                      ),
                      const SizedBox(height: 8),
                      // Mastery level with trophy
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.emoji_events,
                            size: 16,
                            color: Colors.amber,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${masteryProgress.level}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      Text(
                        '(${_formatPercent(masteryProgress.progress)})',
                        style: const TextStyle(
                          color: Style.textColorSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 16),
                  // Details column
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Duration badge + Output item badge
                        Row(
                          children: [
                            DurationBadgeCell(
                              seconds: durationSeconds,
                              inradius: TextBadgeCell.smallInradius,
                            ),
                            const SizedBox(width: 8),
                            ItemCountBadgeCell(
                              item: productItem,
                              count: recipe.baseQuantity,
                              inradius: TextBadgeCell.smallInradius,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        // Skill XP + Healing value
                        Row(
                          children: [
                            const SkillImage(skill: Skill.cooking, size: 14),
                            const SizedBox(width: 4),
                            Text(
                              perAction.abyssalXp > 0
                                  ? '${perAction.abyssalXp} Abyssal XP'
                                  : '${perAction.xp} Skill XP',
                            ),
                          ],
                        ),
                        if (healsFor != null) ...[
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const CachedImage(
                                assetPath:
                                    'assets/media/skills/hitpoints/hitpoints.png',
                                size: 14,
                              ),
                              const SizedBox(width: 4),
                              Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: '+$healsFor',
                                      style: const TextStyle(
                                        color: Style.healColor,
                                      ),
                                    ),
                                    const TextSpan(text: ' Base Healing Value'),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _formatPercent(double progress) {
  return '${(progress * 100).toStringAsFixed(2)}%';
}

extension on String {
  String capitalize() {
    if (isEmpty) return this;
    return this[0].toUpperCase() + substring(1);
  }
}
