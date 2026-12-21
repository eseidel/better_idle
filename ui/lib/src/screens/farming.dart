import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/cost_row.dart';
import 'package:ui/src/widgets/currency_display.dart';
import 'package:ui/src/widgets/disabled_button_tooltip.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/item_count_badge_cell.dart';
import 'package:ui/src/widgets/item_image.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/realm_selector.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/shard_purchase_dialog.dart';
import 'package:ui/src/widgets/skill_fab.dart';
import 'package:ui/src/widgets/skill_image.dart';
import 'package:ui/src/widgets/skill_overflow_menu.dart';
import 'package:ui/src/widgets/skill_progress.dart';
import 'package:ui/src/widgets/style.dart';

class FarmingPage extends StatefulWidget {
  const FarmingPage({super.key});

  @override
  State<FarmingPage> createState() => _FarmingPageState();
}

class _FarmingPageState extends State<FarmingPage> {
  Realm? _realm;

  @override
  Widget build(BuildContext context) {
    const skill = Skill.farming;
    final state = context.state;
    final skillState = state.skillState(skill);
    final registries = state.registries;
    final realms = state.realmsForSkill(skill);
    final realm = _realm ??= initialRealm(state, skill);

    // Group the realm's plots by category, in category order.
    final categories = registries.farming.categoriesForRealm(realm);
    final plotsByCategory = <FarmingCategory, List<FarmingPlot>>{
      for (final category in categories) category: [],
    };
    for (final plot in registries.farmingPlots) {
      final category = registries.farming.categoryById(plot.categoryId);
      plotsByCategory[category]?.add(plot);
    }

    return GameScaffold(
      title: const Text('Farming'),
      actions: const [SkillOverflowMenu(skill: skill)],
      floatingActionButton: const SkillFab(skill: skill),
      body: Column(
        children: [
          RealmSelector(
            skill: skill,
            realms: realms,
            selected: realm,
            onChanged: (realm) => setState(() => _realm = realm),
          ),
          SkillProgress(skillState: skillState, realm: realm, skill: skill),
          MasteryPoolProgress(skill: skill, realm: realm),
          _CompostIndicators(registries: registries),
          Expanded(
            child: RememberedScroll(
              preferenceKey: 'farmingScroll',
              builder: (context, controller) => SingleChildScrollView(
                controller: controller,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final entry in plotsByCategory.entries)
                      _CategorySection(
                        category: entry.key,
                        plots: entry.value,
                        realm: realm,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompostIndicators extends StatelessWidget {
  const _CompostIndicators({required this.registries});

  final Registries registries;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final compostItems = registries.items.all
        .where((item) => item.compostValue != null && item.compostValue != 0)
        .toList();

    if (compostItems.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final item in compostItems)
            GestureDetector(
              onTap: () {
                final purchases = registries.shop.purchasesContainingItem(
                  item.id,
                );
                if (purchases.isNotEmpty) {
                  showShardPurchaseDialog(context, item);
                }
              },
              child: ItemCountBadgeCell(
                item: item,
                count: state.inventory.countOfItem(item),
                showShopBadge: true,
              ),
            ),
        ],
      ),
    );
  }
}

class _CategorySection extends StatelessWidget {
  const _CategorySection({
    required this.category,
    required this.plots,
    required this.realm,
  });

  final FarmingCategory category;
  final List<FarmingPlot> plots;

  /// The realm whose crops this page plants.
  final Realm realm;

  @override
  Widget build(BuildContext context) {
    final state = context.state;

    // Filter plots to show:
    // 1. All unlocked plots
    // 2. All locked plots where player has met the level requirement
    // 3. One additional locked plot (the next closest in level)
    final unlockedPlots = <FarmingPlot>[];
    final lockedWithLevel = <FarmingPlot>[];
    final lockedWithoutLevel = <FarmingPlot>[];

    for (final plot in plots) {
      if (state.unlockedPlots.contains(plot.id)) {
        unlockedPlots.add(plot);
      } else if (state.unmetPlotRequirement(plot) == null) {
        lockedWithLevel.add(plot);
      } else {
        lockedWithoutLevel.add(plot);
      }
    }

    // Sort locked plots without level by their level requirement
    lockedWithoutLevel.sort((a, b) => a.level.compareTo(b.level));

    // Build the list of visible plots, sorted by level for consistent display
    final visiblePlots = <FarmingPlot>[
      ...unlockedPlots,
      ...lockedWithLevel,
      // Add only the next closest locked plot (if any)
      if (lockedWithoutLevel.isNotEmpty) lockedWithoutLevel.first,
    ]..sort((a, b) => a.level.compareTo(b.level));

    // Count ready and empty plots for bulk action buttons
    final readyCount = unlockedPlots.where((plot) {
      final ps = state.plotStates[plot.id];
      return ps != null && ps.isReadyToHarvest;
    }).length;
    final emptyCount = unlockedPlots.where((plot) {
      final ps = state.plotStates[plot.id];
      return ps == null || ps.isEmpty;
    }).length;

    final canAffordHarvest = state.gp >= GlobalState.harvestAllGpCost;
    final canAffordReplant = state.canAffordCosts(state.harvestAndReplantCost);
    final canAffordPlant = state.canAffordCosts(state.plantAllCost(null));

    const replantGp = GlobalState.harvestAllGpCost + GlobalState.plantAllGpCost;

    Widget harvestButton({required bool replant}) {
      final canAfford = replant ? canAffordReplant : canAffordHarvest;
      final enabled = readyCount > 0 && canAfford;
      return DisabledButtonTooltip(
        message: readyCount == 0
            ? 'No crops ready to harvest'
            : !canAfford
            ? 'Not enough GP'
            : null,
        child: Tooltip(
          message: replant
              ? 'Harvest ready crops, then plant the same seed in each plot '
                    'again (${preciseNumberString(replantGp)} GP)'
              : 'Harvest ready crops '
                    '(${preciseNumberString(GlobalState.harvestAllGpCost)} GP)',
          child: FilledButton.tonal(
            onPressed: enabled
                ? () => context.dispatch(
                    HarvestAllCropsAction(
                      categoryId: category.id,
                      replant: replant,
                    ),
                  )
                : null,
            child: Text(
              replant
                  ? 'Harvest & Replant Same ($readyCount)'
                  : 'Harvest All ($readyCount)',
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                category.name,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              harvestButton(replant: false),
              harvestButton(replant: true),
              DisabledButtonTooltip(
                message: emptyCount == 0
                    ? 'No empty plots'
                    : !canAffordPlant
                    ? 'Not enough GP'
                    : null,
                child: FilledButton.tonal(
                  onPressed: emptyCount > 0 && canAffordPlant
                      ? () => showDialog<void>(
                          context: context,
                          builder: (dialogContext) => _PlantAllDialog(
                            category: category,
                            realm: realm,
                            state: state,
                            emptyCount: emptyCount,
                            outerContext: context,
                          ),
                        )
                      : null,
                  child: Text('Plant All ($emptyCount)'),
                ),
              ),
            ],
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final plot in visiblePlots)
              _PlotCard(plot: plot, category: category, realm: realm),
          ],
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

class _PlotCard extends StatelessWidget {
  const _PlotCard({
    required this.plot,
    required this.category,
    required this.realm,
  });

  final FarmingPlot plot;
  final FarmingCategory category;
  final Realm realm;

  void _handlePlotTap(
    BuildContext context,
    GlobalState state,
    bool isUnlocked,
    PlotState? plotState,
  ) {
    if (!isUnlocked) {
      _showUnlockDialog(context, state);
    } else if (plotState == null || plotState.isEmpty) {
      _showCropSelectionDialog(context, state);
    } else if (plotState.isReadyToHarvest) {
      context.dispatch(HarvestCropAction(plotId: plot.id));
    }
    // If growing, do nothing for now (could show details in the future)
  }

  void _showUnlockDialog(BuildContext context, GlobalState state) {
    final farming = state.skillState(Skill.farming);
    final farmingLevel = farming.skillLevel;
    final hasLevel = farmingLevel >= plot.level;
    final hasAbyssalLevel = farming.abyssalLevel >= plot.abyssalLevel;

    // Build canAfford map for each currency cost
    final canAffordCosts = <Currency, bool>{};
    for (final cost in plot.currencyCosts.costs) {
      canAffordCosts[cost.currency] =
          state.currency(cost.currency) >= cost.amount;
    }

    final canUnlock = state.cannotUnlockPlotReason(plot) == null;

    // Colors for level display
    final levelColor = hasLevel ? Style.successColor : Style.errorColor;

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Unlock Plot'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text('Required Level: '),
                Text(
                  '${plot.level}',
                  style: TextStyle(
                    color: levelColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  ' (yours: $farmingLevel)',
                  style: const TextStyle(color: Style.textColorSecondary),
                ),
              ],
            ),
            if (plot.abyssalLevel > 0)
              Row(
                children: [
                  const Text('Required Abyssal Level: '),
                  Text(
                    '${plot.abyssalLevel}',
                    style: TextStyle(
                      color: hasAbyssalLevel
                          ? Style.successColor
                          : Style.errorColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    ' (yours: ${farming.abyssalLevel})',
                    style: const TextStyle(color: Style.textColorSecondary),
                  ),
                ],
              ),
            if (plot.currencyCosts.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('Cost:'),
              CostRow(
                currencyCosts: plot.currencyCosts.costs
                    .map((c) => (c.currency, c.amount))
                    .toList(),
                canAffordCosts: canAffordCosts,
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: canUnlock
                ? () {
                    context.dispatch(UnlockPlotAction(plotId: plot.id));
                    Navigator.of(dialogContext).pop();
                  }
                : null,
            child: const Text('Unlock'),
          ),
        ],
      ),
    );
  }

  void _showCropSelectionDialog(BuildContext context, GlobalState state) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => _CropSelectionDialog(
        plot: plot,
        category: category,
        realm: realm,
        state: state,
        outerContext: context,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final isUnlocked = state.unlockedPlots.contains(plot.id);
    final plotState = state.plotStates[plot.id];

    // Check if locked plot can be unlocked (has level and can afford)
    final canUnlock = state.cannotUnlockPlotReason(plot) == null;

    // Determine if plot should be tappable:
    // - Locked plots: only when can unlock
    // - Empty plots: always tappable
    // - Growing plots: not tappable (only trash icon is clickable)
    // - Ready to harvest: tappable
    final isGrowing = plotState?.isGrowing ?? false;
    final isTappable = !isGrowing && (isUnlocked || canUnlock);

    return SizedBox(
      width: 200,
      height: 200,
      child: Card(
        child: InkWell(
          onTap: isTappable
              ? () => _handlePlotTap(context, state, isUnlocked, plotState)
              : null,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!isUnlocked)
                  _LockedPlotContent(plot: plot)
                else if (plotState == null || plotState.isEmpty)
                  const _EmptyPlotContent()
                else if (plotState.isGrowing)
                  _GrowingPlotContent(plot: plot, plotState: plotState)
                else if (plotState.isReadyToHarvest)
                  _ReadyPlotContent(plotState: plotState)
                else
                  const _EmptyPlotContent(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LockedPlotContent extends StatelessWidget {
  const _LockedPlotContent({required this.plot});

  final FarmingPlot plot;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final hasLevel = state.unmetPlotRequirement(plot) == null;

    // Build canAfford map for each currency cost
    final canAffordCosts = <Currency, bool>{};
    for (final cost in plot.currencyCosts.costs) {
      canAffordCosts[cost.currency] =
          state.currency(cost.currency) >= cost.amount;
    }

    final levelColor = hasLevel
        ? Style.successColor
        : Style.unmetRequirementColor;

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.lock, size: 48),
        const SizedBox(height: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SkillImage(skill: Skill.farming, size: 16),
            const SizedBox(width: 4),
            Text(
              plot.abyssalLevel > 0
                  ? 'Abyssal Level ${plot.abyssalLevel}'
                  : 'Level ${plot.level}',
              style: TextStyle(color: levelColor, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        if (plot.currencyCosts.isNotEmpty)
          CostRow(
            currencyCosts: plot.currencyCosts.costs
                .map((c) => (c.currency, c.amount))
                .toList(),
            canAffordCosts: canAffordCosts,
          ),
      ],
    );
  }
}

class _EmptyPlotContent extends StatelessWidget {
  const _EmptyPlotContent();

  @override
  Widget build(BuildContext context) {
    return const Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.add_circle_outline, size: 48),
        SizedBox(height: 8),
        Text('Plant Crop'),
      ],
    );
  }
}

/// A growth time as hours and minutes, e.g. "1h 48m".
String _formatGrowthTime(int ticks) {
  final totalMinutes = (durationFromTicks(ticks).inSeconds / 60).round();
  if (totalMinutes < 1) return '< 1 min';
  if (totalMinutes < 60) return '$totalMinutes min';
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  return minutes == 0 ? '${hours}h' : '${hours}h ${minutes}m';
}

class _GrowingPlotContent extends StatelessWidget {
  const _GrowingPlotContent({required this.plot, required this.plotState});

  final FarmingPlot plot;
  final PlotState plotState;

  int _getSuccessChance(int compostValue) {
    // Base success chance is 50%, compost value is already in percent
    return (50 + compostValue).clamp(0, 100);
  }

  void _showDestroyDialog(BuildContext context, Item product) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Destroy Crop?'),
        content: Text(
          'This will destroy the growing ${product.name} and any compost '
          'applied to this plot.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              context.dispatch(ClearPlotAction(plotId: plot.id));
              Navigator.of(dialogContext).pop();
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Destroy'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final crop = state.registries.farming.cropById(plotState.cropId!);

    if (crop == null) {
      return const Text('Unknown crop');
    }

    final product = state.registries.items.byId(crop.productId);
    // A growing plot shows its seed; the crop shows once it's grown
    // (Melvor FarmingPlotElement.updatePlotState).
    final seed = state.registries.items.byId(crop.seedId);
    final ticks = plotState.growthTicksRemaining ?? 0;
    final timeRemaining = _formatGrowthTime(ticks);
    final successChance = _getSuccessChance(plotState.compostApplied);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ItemImage(item: seed, size: 48),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  product.name,
                  style: Theme.of(context).textTheme.titleMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text('$timeRemaining remaining'),
          // A sure harvest needs no line.
          if (successChance < 100) Text('Success: $successChance%'),
          const Spacer(),
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              onPressed: () => _showDestroyDialog(context, product),
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Destroy crop',
              color: Colors.red,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReadyPlotContent extends StatelessWidget {
  const _ReadyPlotContent({required this.plotState});

  final PlotState plotState;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final crop = state.registries.farming.cropById(plotState.cropId!);

    if (crop == null) {
      return const Text('Unknown crop');
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (plotState.isDead)
          const Icon(Icons.cancel, size: 48, color: Colors.red)
        else
          ItemImage(
            item: state.registries.items.byId(crop.productId),
            size: 48,
          ),
        const SizedBox(height: 8),
        Text(
          crop.name,
          style: Theme.of(context).textTheme.titleMedium,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        Text(plotState.isDead ? 'Died: tap to clear' : 'Ready to Harvest!'),
      ],
    );
  }
}

/// A crop row in the planting dialogs, showing the crop's mastery progress
/// alongside its seed requirements.
class _CropListTile extends StatelessWidget {
  const _CropListTile({
    required this.crop,
    required this.detail,
    required this.enabled,
    required this.onTap,
  });

  final FarmingCrop crop;
  final String detail;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final product = state.registries.items.byId(crop.productId);
    final actionState = state.actionState(crop.id);

    return ListTile(
      leading: ItemImage(item: product, size: 40),
      title: Text(product.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(detail),
          const SizedBox(height: 4),
          MasteryProgressCell(masteryXp: actionState.masteryXp),
        ],
      ),
      isThreeLine: true,
      enabled: enabled,
      onTap: onTap,
    );
  }
}

/// Represents a compost option for the crop selection dialog.
class _CompostOption {
  const _CompostOption({
    required this.item,
    required this.count,
    required this.available,
  });

  final Item? item; // null for "None"
  final int count; // number to apply (e.g., 5 for Compost, 1 for Weird Gloop)
  final int available; // how many the player has

  bool get hasEnough => item == null || available >= count;
  int get successBoost => (item?.compostValue ?? 0) * count;
  // A plot's harvest bonus applies once, however much compost it has.
  int get harvestBonus => item?.harvestBonus ?? 0;
}

List<_CompostOption> _getCompostOptions(GlobalState state) {
  final registries = state.registries;
  final inventory = state.inventory;
  final options = <_CompostOption>[
    const _CompostOption(item: null, count: 0, available: 0),
  ];

  for (final item in registries.items.all) {
    final compostValue = item.compostValue;
    if (compostValue == null || compostValue == 0) continue;

    final available = inventory.countOfItem(item);
    if (compostValue <= 10) {
      options.add(_CompostOption(item: item, count: 5, available: available));
    } else {
      options.add(_CompostOption(item: item, count: 1, available: available));
    }
  }

  return options;
}

/// Base success chance is 50%; each point of compost adds 1%.
int _compostSuccessChance(_CompostOption option) =>
    (50 + option.successBoost).clamp(0, 100);

/// Remembers the player's compost choice across both planting dialogs, the
/// farming screen and app restarts, so planting the next crop with the same
/// compost is a single tap.
mixin _RememberedCompost<T extends StatefulWidget> on State<T> {
  /// Saves the chosen compost's item id, or '' for none.
  static const preferenceKey = 'farmingCompost';

  late final List<_CompostOption> compostOptions;
  late int selectedCompostIndex;

  /// The options to choose between; read once when the dialog opens.
  List<_CompostOption> buildCompostOptions();

  @override
  void initState() {
    super.initState();
    compostOptions = buildCompostOptions();
    final saved = uiPreferences.getString(preferenceKey);
    final index = compostOptions.indexWhere(
      (option) => (option.item?.id.toJson() ?? '') == saved,
    );
    selectedCompostIndex = index < 0 ? 0 : index;
  }

  _CompostOption get selectedCompost => compostOptions[selectedCompostIndex];

  void selectCompost(int index) {
    setState(() => selectedCompostIndex = index);
    uiPreferences.setString(
      preferenceKey,
      compostOptions[index].item?.id.toJson() ?? '',
    );
  }

  /// The compost picker and its success chance and harvest bonus, or nothing
  /// when the player owns no kind of compost.
  List<Widget> compostPicker({List<Widget> details = const []}) {
    if (compostOptions.length <= 1) return const [];
    final selected = selectedCompost;
    return [
      const Text('Compost:'),
      const SizedBox(height: 4),
      SegmentedButton<int>(
        segments: [
          for (var i = 0; i < compostOptions.length; i++)
            ButtonSegment(
              value: i,
              label: _CompostLabel(option: compostOptions[i]),
            ),
        ],
        selected: {selectedCompostIndex},
        onSelectionChanged: (selected) => selectCompost(selected.first),
      ),
      const SizedBox(height: 8),
      Text('Success chance: ${_compostSuccessChance(selected)}%'),
      if (selected.harvestBonus > 0)
        Text('Harvest bonus: +${selected.harvestBonus}%'),
      ...details,
      const Divider(),
    ];
  }
}

class _CompostLabel extends StatelessWidget {
  const _CompostLabel({required this.option});

  final _CompostOption option;

  @override
  Widget build(BuildContext context) {
    final item = option.item;
    if (item == null) {
      return const Text('None', style: TextStyle(fontSize: 12));
    }
    final countColor = option.hasEnough ? null : Style.errorColor;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${option.count}',
          style: TextStyle(fontSize: 12, color: countColor),
        ),
        const SizedBox(width: 4),
        ItemImage(item: item, size: 16),
      ],
    );
  }
}

/// Dialog for selecting a crop to plant with optional compost.
class _CropSelectionDialog extends StatefulWidget {
  const _CropSelectionDialog({
    required this.plot,
    required this.category,
    required this.realm,
    required this.state,
    required this.outerContext,
  });

  final FarmingPlot plot;
  final FarmingCategory category;
  final Realm realm;
  final GlobalState state;
  final BuildContext outerContext;

  @override
  State<_CropSelectionDialog> createState() => _CropSelectionDialogState();
}

class _CropSelectionDialogState extends State<_CropSelectionDialog>
    with _RememberedCompost {
  @override
  List<_CompostOption> buildCompostOptions() =>
      _getCompostOptions(widget.state);

  @override
  Widget build(BuildContext context) {
    final registries = widget.state.registries;

    // The realm's crops the player can plant (has the levels and seeds).
    final availableCrops = widget.state.plantableCrops(
      widget.category.id,
      realm: widget.realm,
    );

    final selectedCompost = this.selectedCompost;

    return AlertDialog(
      title: const Text('Select Crop'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...compostPicker(),
            // Crop list
            Flexible(
              child: availableCrops.isEmpty
                  ? const Text(
                      'No crops available. You need seeds and the required '
                      'farming level to plant crops.',
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: availableCrops.length,
                      itemBuilder: (context, index) {
                        final crop = availableCrops[index];
                        final seed = registries.items.byId(crop.seedId);
                        final seedCount = widget.state.inventory.countOfItem(
                          seed,
                        );
                        final seedCost = widget.state.cropSeedCost(crop);

                        final canPlant = selectedCompost.hasEnough;
                        final growth = _formatGrowthTime(
                          widget.state.cropGrowthTicks(crop),
                        );

                        return _CropListTile(
                          crop: crop,
                          detail:
                              'Level ${crop.unlockLevel} · '
                              '$seedCost ${seed.name} '
                              '(have $seedCount) · '
                              '$growth',
                          enabled: canPlant,
                          onTap: canPlant
                              ? () => _plantCrop(crop, selectedCompost)
                              : null,
                        );
                      },
                    ),
            ),
          ],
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

  void _plantCrop(FarmingCrop crop, _CompostOption compostOption) {
    final outerContext = widget.outerContext;

    // Apply compost first if selected
    if (compostOption.item != null) {
      for (var i = 0; i < compostOption.count; i++) {
        outerContext.dispatch(
          ApplyCompostAction(
            plotId: widget.plot.id,
            compost: compostOption.item!,
          ),
        );
      }
    }

    // Then plant the crop
    outerContext.dispatch(PlantCropAction(plotId: widget.plot.id, crop: crop));

    Navigator.of(context).pop();
  }
}

/// Dialog for selecting a crop to plant in all empty plots.
class _PlantAllDialog extends StatefulWidget {
  const _PlantAllDialog({
    required this.category,
    required this.realm,
    required this.state,
    required this.emptyCount,
    required this.outerContext,
  });

  final FarmingCategory category;
  final Realm realm;
  final GlobalState state;
  final int emptyCount;
  final BuildContext outerContext;

  @override
  State<_PlantAllDialog> createState() => _PlantAllDialogState();
}

class _PlantAllDialogState extends State<_PlantAllDialog>
    with _RememberedCompost {
  @override
  List<_CompostOption> buildCompostOptions() =>
      _getCompostOptions(widget.state);

  @override
  Widget build(BuildContext context) {
    final registries = widget.state.registries;
    final availableCrops = widget.state.plantableCrops(
      widget.category.id,
      realm: widget.realm,
    );

    final selectedCompost = this.selectedCompost;

    final cost = widget.state.plantAllCost(selectedCompost.item);
    final canAfford = widget.state.canAffordCosts(cost);

    // Total compost needed for all empty plots
    final totalCompostNeeded = selectedCompost.count * widget.emptyCount;

    return AlertDialog(
      title: const Text('Plant All'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text('Cost: '),
                CurrencyListDisplay.fromCosts(
                  cost,
                  canAfford: {
                    for (final c in cost.costs)
                      c.currency: widget.state.currency(c.currency) >= c.amount,
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            ...compostPicker(
              details: [
                if (selectedCompost.item != null)
                  Text(
                    'Need $totalCompostNeeded ${selectedCompost.item!.name} '
                    '(have ${selectedCompost.available})',
                    style: TextStyle(
                      color: selectedCompost.available >= totalCompostNeeded
                          ? null
                          : Style.errorColor,
                    ),
                  ),
              ],
            ),
            // Crop list
            Flexible(
              child: availableCrops.isEmpty
                  ? const Text(
                      'No crops available. You need seeds and the required '
                      'farming level to plant crops.',
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: availableCrops.length,
                      itemBuilder: (context, index) {
                        final crop = availableCrops[index];
                        final seed = registries.items.byId(crop.seedId);
                        final seedCount = widget.state.inventory.countOfItem(
                          seed,
                        );
                        final seedCost = widget.state.cropSeedCost(crop);
                        final totalSeedsNeeded = seedCost * widget.emptyCount;
                        final plotsPlantable = seedCount ~/ seedCost;

                        return _CropListTile(
                          crop: crop,
                          detail:
                              'Level ${crop.unlockLevel} · '
                              '$seedCost seeds each · '
                              'need $totalSeedsNeeded '
                              '(have $seedCount, '
                              'enough for $plotsPlantable)',
                          enabled: canAfford,
                          onTap: canAfford
                              ? () => _plantAll(crop, selectedCompost)
                              : null,
                        );
                      },
                    ),
            ),
          ],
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

  void _plantAll(FarmingCrop crop, _CompostOption compostOption) {
    widget.outerContext.dispatch(
      PlantAllCropsAction(
        categoryId: widget.category.id,
        crop: crop,
        compost: compostOption.item,
        compostCount: compostOption.count,
      ),
    );
    Navigator.of(context).pop();
  }
}
