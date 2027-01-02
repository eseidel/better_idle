import 'package:collection/collection.dart';
import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/screens/township_resources.dart';
import 'package:ui/src/screens/township_summary.dart';
import 'package:ui/src/screens/township_trade.dart';
import 'package:ui/src/screens/township_waves.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/currency_display.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/remembered_tab_controller.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/requirements.dart' show describeRequirement;
import 'package:ui/src/widgets/skill_progress.dart';
import 'package:ui/src/widgets/skill_tree_dialog.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/wide_layout.dart';

/// Township statistics that can be displayed with icons.
enum TownshipStat {
  population(
    'Population',
    'population',
    'Citizens pay taxes and give Township XP every update, and some '
        'buildings need a big enough town.',
  ),
  health(
    'Health',
    'health',
    'The share of your citizens who work: only they pay taxes and give '
        'Township XP.',
  ),
  happiness(
    'Happiness',
    'happiness',
    'Raises your population by this percentage.',
  ),
  education(
    'Education',
    'education',
    'Raises the resources your buildings make by this percentage.',
  ),
  worship('Worship', 'worship', "Unlocks more of your deity's bonuses."),
  storage(
    'Storage',
    'storage',
    'How much your town can hold, all resources together.',
  ),
  soulStorage(
    'Soul storage',
    'soul_storage',
    'How much your town can hold of abyssal resources, all together.',
  ),
  fortification(
    'Fortification',
    'protected',
    'Needed for abyssal buildings, and raises the Abyssal XP for winning '
        'waves.',
  );

  const TownshipStat(this.label, this._icon, this.effect);

  /// The display label for this stat.
  final String label;

  final String _icon;

  /// What the stat does for the town.
  final String effect;

  /// Returns the asset path for this stat's icon (township.js
  /// `townshipIcons`).
  String get assetPath => 'assets/media/skills/township/$_icon.png';
}

class TownshipPage extends StatefulWidget {
  const TownshipPage({super.key});

  @override
  State<TownshipPage> createState() => _TownshipPageState();
}

class _TownshipPageState extends State<TownshipPage>
    with SingleTickerProviderStateMixin {
  // Created up front, not lazily: before a deity is chosen no tab reads
  // it, and creating it first in dispose reads preferences too late.
  late final TabController _tabController;
  final _collapsed = CollapsedSections(preferenceKey: 'townshipCollapsed');
  _BuildingFilter _buildingFilter =
      uiPreferences.getEnum(
        _BuildingFilter.preferenceKey,
        _BuildingFilter.values,
      ) ??
      _BuildingFilter.all;
  BuildQuantity _buildQuantity =
      uiPreferences.getEnum(
        BuildQuantity.preferenceKey,
        BuildQuantity.values,
      ) ??
      BuildQuantity.one;

  @override
  void initState() {
    super.initState();
    _tabController = createRememberedTabController(
      vsync: this,
      length: 4,
      preferenceKey: 'townshipTab',
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    _collapsed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StoreConnector<GlobalState, TownshipViewModel>(
      converter: (store) => TownshipViewModel(store.state),
      builder: (context, viewModel) {
        if (!viewModel.hasSelectedDeity) {
          return GameScaffold(
            title: const Text('Township'),
            body: _DeitySelectionView(viewModel: viewModel),
          );
        }

        return GameScaffold(
          title: const Text('Township'),
          actions: [
            // Into the Abyss's Township skill tree; Township has no mastery
            // or milestones for the usual skill menu to show.
            if (viewModel.state.skillTreesFor(Skill.town).isNotEmpty)
              IconButton(
                icon: const Icon(Icons.account_tree),
                tooltip: 'Skill Tree',
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) =>
                      const SkillTreeDialog(skill: Skill.town),
                ),
              ),
          ],
          bottom: TabBar(
            controller: _tabController,
            tabs: const [
              Tab(
                icon: CachedImage(
                  assetPath: 'assets/media/skills/township/menu_town.png',
                  size: 24,
                ),
                text: 'Town',
              ),
              Tab(
                icon: CachedImage(
                  assetPath: 'assets/media/skills/township/menu_tasks.png',
                  size: 24,
                ),
                text: 'Tasks',
              ),
              Tab(icon: Icon(Icons.storefront, size: 24), text: 'Trade'),
              Tab(icon: Icon(Icons.insights, size: 24), text: 'Summary'),
            ],
          ),
          body: TabBarView(
            controller: _tabController,
            children: [
              _TownView(
                viewModel: viewModel,
                collapsed: _collapsed,
                onToggleBiome: (biomeId) =>
                    setState(() => _collapsed.toggle(biomeId)),
                buildingFilter: _buildingFilter,
                onFilterChanged: (filter) {
                  uiPreferences.setEnum(_BuildingFilter.preferenceKey, filter);
                  setState(() => _buildingFilter = filter);
                },
                buildQuantity: _buildQuantity,
                onBuildQuantityChanged: (quantity) {
                  uiPreferences.setEnum(BuildQuantity.preferenceKey, quantity);
                  setState(() => _buildQuantity = quantity);
                },
              ),
              _TasksView(viewModel: viewModel),
              TownshipTradeView(state: viewModel.state),
              TownshipSummaryView(state: viewModel.state),
            ],
          ),
        );
      },
    );
  }
}

/// The main town view with biomes and buildings.
class _TownView extends StatelessWidget {
  const _TownView({
    required this.viewModel,
    required this.collapsed,
    required this.onToggleBiome,
    required this.buildingFilter,
    required this.onFilterChanged,
    required this.buildQuantity,
    required this.onBuildQuantityChanged,
  });

  final TownshipViewModel viewModel;
  final CollapsedSections collapsed;
  final void Function(String biomeId) onToggleBiome;
  final _BuildingFilter buildingFilter;
  final void Function(_BuildingFilter) onFilterChanged;
  final BuildQuantity buildQuantity;
  final void Function(BuildQuantity) onBuildQuantityChanged;

  @override
  Widget build(BuildContext context) {
    return RememberedScroll(
      preferenceKey: 'townshipTownScroll',
      builder: _buildList,
    );
  }

  Widget _buildList(BuildContext context, ScrollController controller) {
    return ListView(
      controller: controller,
      children: [
        SkillProgress(skillState: viewModel.townshipState),
        _TownshipStatsCard(viewModel: viewModel),
        _TownshipResourcesCard(viewModel: viewModel),
        if (viewModel.state.canFightAbyssalWaves)
          AbyssalWaveCard(state: viewModel.state),
        _BuildingFilterHeader(
          filter: buildingFilter,
          onFilterChanged: onFilterChanged,
          buildQuantity: buildQuantity,
          onBuildQuantityChanged: onBuildQuantityChanged,
        ),
        const Divider(),
        if (buildingFilter == _BuildingFilter.affordable)
          _AffordableBuildingsGrid(
            viewModel: viewModel,
            buildQuantity: buildQuantity,
          )
        else
          ...viewModel.township.registry.biomes.map(
            (TownshipBiome biome) => _BiomeSection(
              viewModel: viewModel,
              biome: biome,
              buildQuantity: buildQuantity,
              isCollapsed: collapsed.isCollapsed(biome.id.toJson()),
              onToggleCollapse: () => onToggleBiome(biome.id.toJson()),
            ),
          ),
      ],
    );
  }
}

/// How many copies a tap on a building's Build button builds (Melvor:
/// `buildQty`). Each is held to what the biome has room for and the player
/// can pay for, so "Max" is one tap.
enum BuildQuantity {
  one('1', 1),
  ten('10', 10),
  hundred('100', 100),
  max('Max', null);

  const BuildQuantity(this.label, this._count);

  final String label;
  final int? _count;

  /// [UiPreferences] key the chosen quantity is remembered under.
  static const preferenceKey = 'townshipBuildQuantity';

  /// Copies to build when [buildable] can be built and paid for: at least
  /// one, so a card can say why it can't be built.
  int countFor(int buildable) {
    final count = _count;
    final limit = buildable < 1 ? 1 : buildable;
    return count == null || count > limit ? limit : count;
  }
}

/// Filter modes for buildings.
enum _BuildingFilter {
  all,
  affordable;

  /// [UiPreferences] key the chosen filter is remembered under.
  static const preferenceKey = 'townshipBuildingFilter';

  String get label => switch (this) {
    all => 'All',
    affordable => 'Affordable',
  };
}

/// Sort modes for main tasks.
enum TaskSortMode {
  difficulty,
  completion;

  String get label => switch (this) {
    difficulty => 'Difficulty',
    completion => 'Completion',
  };

  /// [UiPreferences] key the chosen mode is remembered under.
  static const preferenceKey = 'townshipTaskSort';
}

/// The tasks view showing township tasks.
class _TasksView extends StatefulWidget {
  const _TasksView({required this.viewModel});

  final TownshipViewModel viewModel;

  @override
  State<_TasksView> createState() => _TasksViewState();
}

class _TasksViewState extends State<_TasksView> {
  TaskSortMode _sortMode =
      uiPreferences.getEnum(TaskSortMode.preferenceKey, TaskSortMode.values) ??
      TaskSortMode.difficulty;

  void _setSortMode(TaskSortMode mode) {
    uiPreferences.setEnum(TaskSortMode.preferenceKey, mode);
    setState(() => _sortMode = mode);
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    final allTasks = <TownshipTask>[];
    for (final category in TaskCategory.values) {
      allTasks.addAll(viewModel.township.registry.tasksForCategory(category));
    }

    // Filter out completed tasks.
    final completedTasks = viewModel.township.completedMainTasks;
    final incompleteTasks = allTasks
        .where((t) => !completedTasks.contains(t.id))
        .toList();

    // Sort based on mode.
    if (_sortMode == TaskSortMode.completion) {
      incompleteTasks.sort((a, b) {
        final aProgress = _taskCompletionProgress(viewModel, a);
        final bProgress = _taskCompletionProgress(viewModel, b);
        return bProgress.compareTo(aProgress); // Higher progress first.
      });
    }
    // For difficulty mode, tasks are already in category order.

    final totalCount = allTasks.length;
    final completedCount = completedTasks.length;

    return ListView(
      children: [
        SkillProgress(skillState: viewModel.townshipState),
        _CasualTasksHeader(viewModel: viewModel),
        TileColumns(
          children: [
            for (final task in viewModel.claimableFirst(
              viewModel.activeCasualTasks,
            ))
              _TaskCard(viewModel: viewModel, task: task),
          ],
        ),

        const Divider(),
        _TaskSortHeader(
          sortMode: _sortMode,
          onSortChanged: _setSortMode,
          completedCount: completedCount,
          totalCount: totalCount,
        ),
        TileColumns(
          children: [
            for (final task in viewModel.claimableFirst(incompleteTasks))
              _TaskCard(viewModel: viewModel, task: task),
          ],
        ),
      ],
    );
  }

  /// Returns completion progress as a ratio (0.0 to 1.0).
  double _taskCompletionProgress(
    TownshipViewModel viewModel,
    TownshipTask task,
  ) {
    if (task.goals.isEmpty) return 0;
    var totalProgress = 0.0;
    for (final goal in task.goals) {
      final current = viewModel.getGoalProgress(task.id, goal);
      final progress = (current / goal.quantity).clamp(0.0, 1.0);
      totalProgress += progress;
    }
    return totalProgress / task.goals.length;
  }
}

/// Header for the casual tasks section: how many are assigned and when the
/// next one arrives.
class _CasualTasksHeader extends StatelessWidget {
  const _CasualTasksHeader({required this.viewModel});

  final TownshipViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final activeCount = viewModel.township.activeCasualTasks.length;
    final status = activeCount >= maxActiveCasualTasks
        ? 'Complete or skip a task to receive more'
        : 'Next task in ${viewModel.nextCasualTaskTime}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Casual Tasks ($activeCount / $maxActiveCasualTasks)',
            style: textTheme.titleSmall,
          ),
          Text(status, style: textTheme.bodySmall),
          if (activeCount == 0)
            Text(
              'Casual tasks reward Township resources. New ones are '
              'assigned every 5 hours.',
              style: textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}

/// Header with sort toggle for tasks.
class _TaskSortHeader extends StatelessWidget {
  const _TaskSortHeader({
    required this.sortMode,
    required this.onSortChanged,
    required this.completedCount,
    required this.totalCount,
  });

  final TaskSortMode sortMode;
  final void Function(TaskSortMode) onSortChanged;
  final int completedCount;
  final int totalCount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Text(
            '$completedCount / $totalCount completed',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const Spacer(),
          PopupMenuButton<TaskSortMode>(
            initialValue: sortMode,
            onSelected: onSortChanged,
            itemBuilder: (context) => [
              for (final mode in TaskSortMode.values)
                PopupMenuItem(value: mode, child: Text(mode.label)),
            ],
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.sort, size: 18),
                const SizedBox(width: 4),
                Text(
                  sortMode.label,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const Icon(Icons.arrow_drop_down, size: 18),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Header with filter toggle for buildings.
class _BuildingFilterHeader extends StatelessWidget {
  const _BuildingFilterHeader({
    required this.filter,
    required this.onFilterChanged,
    required this.buildQuantity,
    required this.onBuildQuantityChanged,
  });

  final _BuildingFilter filter;
  final void Function(_BuildingFilter) onFilterChanged;
  final BuildQuantity buildQuantity;
  final void Function(BuildQuantity) onBuildQuantityChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          SegmentedButton<BuildQuantity>(
            segments: [
              for (final quantity in BuildQuantity.values)
                ButtonSegment(value: quantity, label: Text(quantity.label)),
            ],
            selected: {buildQuantity},
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            onSelectionChanged: (selected) =>
                onBuildQuantityChanged(selected.single),
          ),
          const Spacer(),
          PopupMenuButton<_BuildingFilter>(
            initialValue: filter,
            onSelected: onFilterChanged,
            itemBuilder: (context) => [
              for (final f in _BuildingFilter.values)
                PopupMenuItem(value: f, child: Text(f.label)),
            ],
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.filter_list, size: 18),
                const SizedBox(width: 4),
                Text(
                  filter.label,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const Icon(Icons.arrow_drop_down, size: 18),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A card showing a single task with its goals and rewards.
class _TaskCard extends StatelessWidget {
  const _TaskCard({required this.viewModel, required this.task});

  final TownshipViewModel viewModel;
  final TownshipTask task;

  @override
  Widget build(BuildContext context) {
    final canClaim = viewModel.isTaskClaimable(task.id);
    final categoryName = '${task.category.displayName} Task';
    final rewards = viewModel.taskRewards(task);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      // A green border marks a task that's ready to claim.
      shape: canClaim
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: Style.successColor, width: 2),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Category header (e.g., "Easy Task")
            Text(categoryName, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final goal in task.goals)
                  _GoalChip(viewModel: viewModel, task: task, goal: goal),
              ],
            ),
            const SizedBox(height: 8),

            Text('Rewards:', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                // Show currencies first, then other rewards.
                for (final reward in rewards.where(
                  (r) => r.type == TaskRewardType.currency,
                ))
                  _RewardChip(reward: reward, viewModel: viewModel),
                for (final reward in rewards.where(
                  (r) => r.type != TaskRewardType.currency,
                ))
                  _RewardChip(reward: reward, viewModel: viewModel),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                // Skipping a claimable task would pay GP to throw away its
                // rewards; claiming frees the slot too.
                if (task.isCasual && !canClaim) ...[
                  _SkipCasualTaskButton(viewModel: viewModel, task: task),
                  const SizedBox(width: 8),
                ],
                StoreConnector<GlobalState, VoidCallback?>(
                  converter: (store) => canClaim
                      ? () => store.dispatch(ClaimTownshipTaskAction(task.id))
                      : null,
                  builder: (context, onPressed) => ElevatedButton(
                    onPressed: onPressed,
                    child: const Text('Claim'),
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

/// Skips a casual task for GP, after confirming.
class _SkipCasualTaskButton extends StatelessWidget {
  const _SkipCasualTaskButton({required this.viewModel, required this.task});

  final TownshipViewModel viewModel;
  final TownshipTask task;

  @override
  Widget build(BuildContext context) {
    final cost = viewModel.casualTaskSkipCost;
    return OutlinedButton(
      onPressed: viewModel.canAffordGp(cost)
          ? () => _confirmSkip(context, cost)
          : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Skip'),
          const SizedBox(width: 8),
          CurrencyDisplay(
            currency: Currency.gp,
            amount: cost,
            // Green would read as a gain here, so only a shortfall is colored.
            canAfford: viewModel.canAffordGp(cost) ? null : false,
          ),
        ],
      ),
    );
  }

  void _confirmSkip(BuildContext context, int cost) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Skip this task?'),
        content: Row(
          children: [
            const Text('Skipping costs '),
            CurrencyDisplay(currency: Currency.gp, amount: cost),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              context.dispatch(SkipCasualTaskAction(task.id));
              Navigator.of(dialogContext).pop();
            },
            child: const Text('Skip'),
          ),
        ],
      ),
    );
  }
}

/// Shows a single goal as a chip.
/// Format: "Defeat 0 / 50 icon Kraken" or "Give 0 / 300 icon Bones"
class _GoalChip extends StatelessWidget {
  const _GoalChip({
    required this.viewModel,
    required this.task,
    required this.goal,
  });

  final TownshipViewModel viewModel;
  final TownshipTask task;
  final TaskGoal goal;

  @override
  Widget build(BuildContext context) {
    final current = viewModel.getGoalProgress(task.id, goal);
    final isMet = current >= goal.quantity;
    final registries = viewModel.registries;
    final goalName = goal.displayName(
      registries.items,
      registries.combat,
      cartography: registries.cartography,
    );
    final goalAsset = goal.asset(registries.items, registries.combat);

    final progress = _formatProgress(current, goal.quantity);
    final verb = switch (goal.type) {
      TaskGoalType.monsters || TaskGoalType.monsterWithItems => 'Defeat',
      TaskGoalType.items => 'Donate',
      TaskGoalType.skillXP => 'Earn',
      TaskGoalType.pointsDiscovered => 'Discover',
      TaskGoalType.mapRefinements => 'Buy',
    };
    final equippedNames = goal.itemIds
        .map((id) => registries.items.byId(id).name)
        .join(', ');
    final suffix = equippedNames.isEmpty ? '' : ' wearing $equippedNames';

    final textStyle = TextStyle(
      fontSize: 12,
      decoration: isMet ? TextDecoration.lineThrough : null,
      color: isMet ? Colors.grey : Style.textColorPrimary,
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Style.containerBackgroundLight,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$verb $progress ', style: textStyle),
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: CachedImage(assetPath: goalAsset, size: 20),
            ),
            TextSpan(text: ' $goalName$suffix', style: textStyle),
          ],
        ),
      ),
    );
  }

  String _formatProgress(int current, int total) {
    return '${formatCount(current)} / '
        '${formatCount(total)}';
  }
}

/// Shows a reward as a chip.
/// Currencies display as "icon 5,000", others as "25 icon Stardust".
class _RewardChip extends StatelessWidget {
  const _RewardChip({required this.reward, required this.viewModel});

  final TaskReward reward;
  final TownshipViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final registries = viewModel.registries;
    final rewardName = reward.displayName(
      registries.items,
      registries.township,
    );
    final rewardAsset = reward.asset(registries.items, registries.township);

    final qty = formatCount(reward.quantity);
    final isCurrency = reward.type == TaskRewardType.currency;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Style.containerBackgroundLight,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isCurrency) ...[
            // Currencies: [icon] 5,000
            CachedImage(assetPath: rewardAsset, size: 20),
            const SizedBox(width: 4),
            Text(
              qty,
              style: const TextStyle(
                fontSize: 12,
                color: Style.textColorPrimary,
              ),
            ),
          ] else ...[
            // Others: 25 [icon] Stardust
            Text(
              qty,
              style: const TextStyle(
                fontSize: 12,
                color: Style.textColorPrimary,
              ),
            ),
            const SizedBox(width: 4),
            CachedImage(assetPath: rewardAsset, size: 20),
            const SizedBox(width: 4),
            Text(
              rewardName,
              style: const TextStyle(
                fontSize: 12,
                color: Style.textColorPrimary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class TownshipViewModel {
  TownshipViewModel(this._state);

  final GlobalState _state;

  /// The whole game state, for views that need more than township data.
  GlobalState get state => _state;

  /// The township state - use this for direct access to township data.
  TownshipState get township => _state.township;

  /// Township stats with player modifiers (equipment, potions, pets).
  late final TownshipStats stats = _state.townshipStats;

  /// Access to all game registries.
  Registries get registries => _state.registries;

  SkillState get townshipState => _state.skillState(Skill.town);
  int get townshipLevel => _state.skillState(Skill.town).skillLevel;

  int get gp => _state.gp;

  bool get hasSelectedDeity => township.worshipId != null;

  /// The worshipped deity's name, or null before one is chosen.
  String? get deityName {
    final id = township.worshipId;
    return id == null ? null : township.registry.deityById(id)?.name;
  }

  /// Why the town can't worship [deityId] now, or null if it can. A
  /// locked deity names what unlocks it.
  String? cannotSelectWorshipReason(MelvorId deityId) {
    final unmet = _state.unmetDeityRequirements(deityId);
    if (unmet.isNotEmpty) {
      return 'Locked: '
          '${unmet.map((r) => describeRequirement(r, registries)).join(', ')}';
    }
    return _state.cannotSelectWorshipReason(deityId);
  }

  String? get seasonMedia => township.season?.media;

  /// Happiness and education the player's modifiers add, the season's
  /// included.
  TownshipModifiers get townshipModifiers => _state.townshipModifiers;

  String get seasonTimeRemaining =>
      compactDurationFromTicks(township.seasonTicksRemaining);

  String get nextUpdateTime =>
      compactDurationFromTicks(township.ticksUntilUpdate);

  List<TownshipBuilding> buildingsForBiome(MelvorId biomeId) =>
      township.activeBuildingsForBiome(biomeId);

  /// What the town still lacks to build in [biome], in words.
  List<String> biomeLocks(TownshipBiome biome) => [
    for (final unmet in _state.unmetTownshipBiomeRequirements(
      biome,
      describe: _describe,
      stats: stats,
    ))
      unmet.message,
  ];

  /// What the town still lacks to build [building] anywhere, in words.
  List<String> buildingLocks(TownshipBuilding building) => [
    for (final unmet in _state.unmetTownshipBuildingRequirements(
      building,
      describe: _describe,
      stats: stats,
    ))
      unmet.message,
  ];

  String _describe(ShopRequirement requirement) =>
      describeRequirement(requirement, registries);

  /// What is missing to pay [costs], such as "Need 1,200 more Stone".
  List<String> shortfalls(Map<MelvorId, int> costs) => [
    for (final MapEntry(key: id, value: cost) in costs.entries)
      if (cost > _available(id)) _shortfall(id, cost - _available(id)),
  ];

  String _shortfall(MelvorId id, int missing) =>
      'Need ${preciseNumberString(missing)} more ${_costName(id)}';

  int _available(MelvorId id) => switch (Currency.forTownshipResource(id)) {
    final currency? => _state.currency(currency),
    null => township.resourceAmount(id),
  };

  String _costName(MelvorId id) =>
      Currency.forTownshipResource(id)?.abbreviation ??
      township.registry.resourceById(id).name;

  String? canBuild(MelvorId biomeId, MelvorId buildingId, {int count = 1}) =>
      _state.cannotBuildTownshipBuildingReason(
        biomeId,
        buildingId,
        count: count,
      );

  bool canAffordRepair(MelvorId biomeId, MelvorId buildingId) =>
      _state.canAffordTownshipRepair(biomeId, buildingId);

  /// Returns true if the player can afford the building costs (ignoring level
  /// requirements).
  bool canAffordBuildingCosts(MelvorId biomeId, MelvorId buildingId) =>
      _state.canAffordTownshipBuildingCosts(biomeId, buildingId);

  bool canAffordGp(int cost) => gp >= cost;

  bool canAffordResource(MelvorId resourceId, int cost) =>
      township.resourceAmount(resourceId) >= cost;

  bool get canAffordAllRepairs => _state.canAffordAllTownshipRepairs();

  bool get needsHealing => township.health < modifiers.maxHealth;

  // Task-related methods

  /// Returns whether a task can be claimed (all goals met, not completed).
  bool isTaskClaimable(MelvorId taskId) => _state.isTaskComplete(taskId);

  /// [tasks] with the claimable ones first, each group in its given order.
  List<TownshipTask> claimableFirst(Iterable<TownshipTask> tasks) => [
    ...tasks.where((t) => isTaskClaimable(t.id)),
    ...tasks.where((t) => !isTaskClaimable(t.id)),
  ];

  /// The rewards claiming [task] would grant right now.
  List<TaskReward> taskRewards(TownshipTask task) => _state.taskRewards(task);

  /// The casual tasks currently assigned, oldest first.
  List<TownshipTask> get activeCasualTasks => [
    for (final id in township.activeCasualTasks) township.registry.taskById(id),
  ];

  String get nextCasualTaskTime =>
      compactDurationFromTicks(township.casualTaskTicksRemaining);

  int get casualTaskSkipCost => _state.casualTaskSkipCost;

  /// Gets the current progress toward a specific goal within a task.
  int getGoalProgress(MelvorId taskId, TaskGoal goal) =>
      _state.taskGoalProgress(taskId, goal);

  /// Township modifiers (equipment, potions, pets) that scale production and
  /// so the cost of healing.
  TownshipModifiers get modifiers => _state.townshipModifiers;

  bool canHealOneWith(HealingResource resource) =>
      township.healingResourceAmount(resource) >=
      township.costPerHealthPercent(resource, modifiers: modifiers);

  bool hasHealingResource(HealingResource resource) =>
      township.healingResourceAmount(resource) > 0;

  TownshipResource healingResourceData(HealingResource resource) =>
      township.registry.resourceById(resource.id);
}

class _DeitySelectionView extends StatelessWidget {
  const _DeitySelectionView({required this.viewModel});

  final TownshipViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final deities = viewModel.township.registry.visibleDeities;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Choose Your Deity',
          style: Theme.of(context).textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'Select a deity to begin your township. Each deity provides '
          'unique bonuses as your worship increases.',
          style: Theme.of(context).textTheme.bodyMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        if (deities.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'No deities available. Township data may not be loaded.',
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          TileColumns(
            spacing: 12,
            children: [
              for (final deity in deities)
                _DeityCard(
                  deity: deity,
                  registry: viewModel.township.registry,
                  modifierMetadata: viewModel.registries.modifierMetadata,
                  lockReason: viewModel.cannotSelectWorshipReason(deity.id),
                ),
            ],
          ),
      ],
    );
  }
}

class _DeityCard extends StatelessWidget {
  const _DeityCard({
    required this.deity,
    required this.registry,
    required this.modifierMetadata,
    required this.lockReason,
  });

  final TownshipDeity deity;
  final TownshipRegistry registry;
  final ModifierMetadataRegistry modifierMetadata;

  /// Why this deity can't be chosen yet, or null if it can.
  final String? lockReason;

  @override
  Widget build(BuildContext context) {
    final benefits = deity.describeModifiers(
      (id) => registry.biomeById(id)?.name ?? id.name,
      describeOthers: (modifiers) => modifierMetadata.describeModifiers(
        modifiers,
        numberMultiplier: context.state.numberMultiplier,
      ),
    );
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: lockReason == null ? () => _selectDeity(context) : null,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                deity.name,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (benefits.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final line in benefits)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      line,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 8),
              Text(
                lockReason ??
                    'Tap to select this deity and begin your township.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: lockReason == null ? null : theme.colorScheme.error,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _selectDeity(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Select ${deity.name}?'),
        content: const Text(
          'Are you sure you want to choose this deity? '
          'You can change your deity later, but changing it tears '
          'down your Statues and Chapels and drops every other '
          'building to 50% efficiency.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              context.dispatch(SelectTownshipDeityAction(deityId: deity.id));
              Navigator.of(dialogContext).pop();
            },
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
  }
}

/// Lists the other deities; one tap changes to one the town can afford.
/// The cost and what a change tears down are stated up front, so there is
/// no second confirmation.
class _ChangeDeityDialog extends StatelessWidget {
  const _ChangeDeityDialog({required this.viewModel});

  final TownshipViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final township = viewModel.township;
    final theme = Theme.of(context);
    final others = township.registry.visibleDeities
        .where((deity) => deity.id != township.worshipId)
        .toList();
    return SimpleDialog(
      title: const Text('Change deity'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(
            'Costs ${formatCredits(GlobalState.worshipChangeCost)} '
            'GP. Changing tears down your Statues and Chapels and drops '
            'every other building to 50% efficiency.',
            style: theme.textTheme.bodySmall,
          ),
        ),
        for (final deity in others)
          Builder(
            builder: (context) {
              final reason = viewModel.cannotSelectWorshipReason(deity.id);
              return ListTile(
                title: Text(deity.name),
                subtitle: reason == null ? null : Text(reason),
                enabled: reason == null,
                onTap: () {
                  context.dispatch(
                    SelectTownshipDeityAction(deityId: deity.id),
                  );
                  Navigator.of(context).pop();
                },
              );
            },
          ),
      ],
    );
  }
}

String _oneDecimalPercent(double value) =>
    compactPercentString(value, maxDecimals: 1);

class _TownshipStatsCard extends StatelessWidget {
  const _TownshipStatsCard({required this.viewModel});

  final TownshipViewModel viewModel;

  /// What [stat] does, with what it comes to now and how to raise it.
  String _explain(TownshipStat stat) {
    final stats = viewModel.stats;
    final modifiers = viewModel.townshipModifiers;
    String bonusNote(int bonus) => bonus == 0
        ? ''
        : '\n${signedCountString(bonus)} of it comes from the season and your '
              'own bonuses.';
    final healthDecay = modifiers.disableHealthDegradation
        ? 'Yours never falls.'
        : 'From Township level 15 it falls by about 1% every 4 updates, down '
              'to ${percentValueToString(TownshipStats.minHealth)}.';
    final more = switch (stat) {
      TownshipStat.population =>
        "It doesn't grow by itself: build more housing or raise Happiness.",
      TownshipStat.health =>
        '${preciseNumberString(stats.effectivePopulation)} of '
            '${preciseNumberString(stats.population)} work now. '
            '$healthDecay Herbs and Potions restore it.',
      TownshipStat.happiness =>
        'Below zero it lowers it.${bonusNote(modifiers.flatHappiness)}',
      TownshipStat.education =>
        'Below zero it lowers them.${bonusNote(modifiers.flatEducation)}',
      TownshipStat.worship =>
        'Statues and Chapels raise it, up to '
            '${preciseNumberString(TownshipState.maxWorship)}.',
      TownshipStat.fortification =>
        'Low Health lowers it: '
            '${compactPercentString(stats.currentFortification)} of '
            '${compactPercentString(stats.fortification)} counts now.',
      TownshipStat.storage || TownshipStat.soulStorage => '',
    };
    return '${stat.effect}\n$more'.trim();
  }

  @override
  Widget build(BuildContext context) {
    final township = viewModel.township;
    final stats = viewModel.stats;
    final modifiers = viewModel.townshipModifiers;
    final happinessIndicator = _formatModifier(modifiers.flatHappiness);
    final educationIndicator = _formatModifier(modifiers.flatEducation);
    final deityName = viewModel.deityName;

    return Card(
      margin: const EdgeInsets.all(8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Town Statistics',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _StatItem(
                    stat: TownshipStat.population,
                    explanation: _explain(TownshipStat.population),
                    value:
                        '${stats.population} '
                        '(eff: ${stats.effectivePopulation})',
                  ),
                ),
                Expanded(
                  child: _StatItem(
                    stat: TownshipStat.health,
                    explanation: _explain(TownshipStat.health),
                    value: percentValueToString(stats.health),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: _StatItem(
                    stat: TownshipStat.happiness,
                    explanation: _explain(TownshipStat.happiness),
                    value:
                        '${_oneDecimalPercent(stats.happiness)}'
                        '$happinessIndicator',
                  ),
                ),
                Expanded(
                  child: _StatItem(
                    stat: TownshipStat.education,
                    explanation: _explain(TownshipStat.education),
                    value:
                        '${percentValueToString(stats.education)}'
                        '$educationIndicator',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: _StatItem(
                    stat: TownshipStat.worship,
                    explanation: _explain(TownshipStat.worship),
                    value:
                        '${stats.worship} / 2000'
                        '${deityName == null ? '' : ' ($deityName)'}',
                  ),
                ),
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => _ChangeDeityDialog(viewModel: viewModel),
                  ),
                  child: const Text('Change deity'),
                ),
              ],
            ),
            if (stats.fortification > 0) ...[
              const SizedBox(height: 4),
              _StatItem(
                stat: TownshipStat.fortification,
                explanation: _explain(TownshipStat.fortification),
                value:
                    '${compactPercentString(stats.currentFortification)} '
                    '(of ${compactPercentString(stats.fortification)})',
              ),
            ],
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: _StatItem(
                    label: 'Tax Rate',
                    explanation:
                        'The share of ${TownshipStats.gpPerCitizen} GP each '
                        'working citizen pays every update. The Town Hall '
                        'raises it, up to ${TownshipStats.maxTaxRate}%.',
                    value: percentValueToString(stats.taxRate),
                  ),
                ),
                Expanded(
                  child: _StatItem(
                    label: 'Taxes per Update',
                    value: preciseNumberString(stats.gpPerUpdate),
                    valueIconPath: Currency.gp.assetPath,
                  ),
                ),
              ],
            ),
            const Divider(),
            Row(
              children: [
                Expanded(
                  child: _StatItem(
                    label: 'Season',
                    value: _formatSeason(viewModel),
                    valueIconPath: viewModel.seasonMedia,
                  ),
                ),
                Expanded(
                  child: _StatItem(
                    label: 'Next Update',
                    value: viewModel.nextUpdateTime,
                  ),
                ),
              ],
            ),
            if (township.hasAnyBuildingNeedingRepair) ...[
              const Divider(),
              _RepairSection(
                viewModel: viewModel,
                label: 'Repair All',
                costs: viewModel.state.totalTownshipRepairCosts,
                onRepair: () =>
                    context.dispatch(RepairAllTownshipBuildingsAction()),
              ),
              // Into the Abyss repairs each storage's buildings on their
              // own, so abyssal resources need not wait on base ones.
              if (township.registry.resources.any(
                (r) => r.storage == TownshipStorage.soul,
              ))
                for (final storage in TownshipStorage.values)
                  if (viewModel.state.townshipStorageRepairCosts(storage)
                      case final costs when costs.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: _RepairSection(
                        viewModel: viewModel,
                        label: switch (storage) {
                          TownshipStorage.normal => 'Repair Normal',
                          TownshipStorage.soul => 'Repair Soul',
                        },
                        costs: costs,
                        onRepair: () => context.dispatch(
                          RepairTownshipStorageAction(storage),
                        ),
                      ),
                    ),
            ],
            if (viewModel.needsHealing) ...[
              const Divider(),
              _HealSection(viewModel: viewModel),
            ],
          ],
        ),
      ),
    );
  }

  String _formatModifier(int modifier) {
    if (modifier == 0) return '';
    return ' (${signedCountString(modifier)})';
  }

  String _formatSeason(TownshipViewModel viewModel) {
    final name = viewModel.township.season?.name ?? 'No season';
    return '$name (${viewModel.seasonTimeRemaining})';
  }
}

class _StatItem extends StatelessWidget {
  const _StatItem({
    required this.value,
    this.stat,
    this.label,
    this.valueIconPath,
    this.explanation,
  }) : assert(stat != null || label != null, 'Either stat or label required');

  final TownshipStat? stat;
  final String? label;
  final String value;
  final String? valueIconPath;

  /// Shown when hovering or tapping the stat.
  final String? explanation;

  @override
  Widget build(BuildContext context) {
    final labelStyle = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: Style.textColorSecondary);
    final valueStyle = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold);

    final item = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (stat != null) ...[
              CachedImage(assetPath: stat!.assetPath, size: 14),
              const SizedBox(width: 4),
            ],
            Text(stat?.label ?? label!, style: labelStyle),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (valueIconPath != null) ...[
              CachedImage(assetPath: valueIconPath, size: 14),
              const SizedBox(width: 4),
            ],
            Text(value, style: valueStyle),
          ],
        ),
      ],
    );
    final explanation = this.explanation;
    if (explanation == null) return item;
    // As wide as the text, so the tooltip points at what it explains.
    return Align(
      alignment: Alignment.centerLeft,
      child: Tooltip(
        message: explanation,
        triggerMode: TooltipTriggerMode.tap,
        showDuration: const Duration(seconds: 10),
        constraints: const BoxConstraints(maxWidth: 320),
        child: item,
      ),
    );
  }
}

/// A repair button with what it costs: for the whole town, or one biome.
class _RepairSection extends StatelessWidget {
  const _RepairSection({
    required this.viewModel,
    required this.label,
    required this.costs,
    required this.onRepair,
  });

  final TownshipViewModel viewModel;
  final String label;
  final Map<MelvorId, int> costs;
  final VoidCallback onRepair;

  @override
  Widget build(BuildContext context) {
    final canAfford = viewModel.state.canAffordTownshipCosts(costs);
    final registry = viewModel.township.registry;

    return Row(
      children: [
        ElevatedButton(
          onPressed: canAfford ? onRepair : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: canAfford ? Colors.orange : Colors.grey,
          ),
          child: Text(label, style: const TextStyle(color: Colors.white)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final MapEntry(key: resourceId, value: amount)
                  in costs.entries)
                _CostChip(
                  assetPath: Currency.isGpId(resourceId)
                      ? Currency.gp.assetPath
                      : registry.resourceById(resourceId).media,
                  value: formatCredits(amount),
                  isAffordable: Currency.isGpId(resourceId)
                      ? viewModel.canAffordGp(amount)
                      : viewModel.canAffordResource(resourceId, amount),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HealSection extends StatelessWidget {
  const _HealSection({required this.viewModel});

  final TownshipViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final hasHerbs = viewModel.hasHealingResource(HealingResource.herbs);
    final hasPotions = viewModel.hasHealingResource(HealingResource.potions);
    final hasResources = hasHerbs || hasPotions;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Heal Town (${viewModel.township.health.toStringAsFixed(0)}%)',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        if (!hasResources)
          _buildNeedResourcesMessage(context)
        else ...[
          if (hasHerbs) _buildResourceRow(context, HealingResource.herbs),
          if (hasPotions) ...[
            if (hasHerbs) const SizedBox(height: 8),
            _buildResourceRow(context, HealingResource.potions),
          ],
        ],
      ],
    );
  }

  Widget _buildNeedResourcesMessage(BuildContext context) {
    final textStyle = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: Style.textColorSecondary);

    return Row(
      children: [
        Text('Need ', style: textStyle),
        CachedImage(
          assetPath: viewModel.healingResourceData(HealingResource.herbs).media,
          size: 16,
        ),
        Text(' or ', style: textStyle),
        CachedImage(
          assetPath: viewModel
              .healingResourceData(HealingResource.potions)
              .media,
          size: 16,
        ),
        Text(' to heal', style: textStyle),
      ],
    );
  }

  Widget _buildResourceRow(BuildContext context, HealingResource resource) {
    final township = viewModel.township;
    final maxHeal = township.maxHealableWith(
      resource,
      modifiers: viewModel.modifiers,
    );
    final canHealOne = viewModel.canHealOneWith(resource);
    final costPerPercent = township.costPerHealthPercent(
      resource,
      modifiers: viewModel.modifiers,
    );
    final resourceData = viewModel.healingResourceData(resource);

    return Row(
      children: [
        _HealButton(
          healAmount: 1,
          costPerPercent: costPerPercent,
          resource: resourceData,
          onPressed: canHealOne ? () => _healWith(context, resource, 1) : null,
        ),
        if (maxHeal > 1) ...[
          const SizedBox(width: 8),
          _HealButton(
            healAmount: maxHeal,
            costPerPercent: costPerPercent,
            resource: resourceData,
            onPressed: () => _healWith(context, resource, maxHeal),
          ),
        ],
      ],
    );
  }

  void _healWith(BuildContext context, HealingResource resource, int amount) {
    try {
      context.dispatch(HealTownshipAction(resource: resource, amount: amount));
    } on Exception catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }
}

class _HealButton extends StatelessWidget {
  const _HealButton({
    required this.healAmount,
    required this.costPerPercent,
    required this.resource,
    required this.onPressed,
  });

  final int healAmount;
  final int costPerPercent;
  final TownshipResource? resource;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final borderColor = enabled ? Style.successColor : Colors.grey;
    final textColor = enabled ? Style.textColorPrimary : Style.textColorMuted;
    final totalCost = costPerPercent * healAmount;

    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        side: BorderSide(color: borderColor),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '+$healAmount%',
            style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
          ),
          const SizedBox(width: 8),
          CachedImage(assetPath: resource?.media, size: 14),
          const SizedBox(width: 4),
          Text(
            '$totalCost',
            style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}

class _TownshipResourcesCard extends StatelessWidget {
  const _TownshipResourcesCard({required this.viewModel});

  final TownshipViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final township = viewModel.township;
    final rates = township.productionRatesPerHour(
      modifiers: viewModel.modifiers,
    );
    // GP (depositsToBank) is shown elsewhere. A resource shows once the town
    // stores or produces it, or the player has capped it.
    final nonZeroResources = township.registry.resources
        .where(
          (r) =>
              !r.depositsToBank &&
              (township.resourceAmount(r.id) > 0 ||
                  (rates[r.id] ?? 0) > 0 ||
                  township.resourceCap(r.id) < TownshipState.maxResourceCap),
        )
        .toList();

    final storageTitle = _buildStorageTitle(context);

    if (nonZeroResources.isEmpty) {
      return Card(
        margin: const EdgeInsets.all(8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              storageTitle,
              const SizedBox(height: 8),
              Text(
                'No resources yet. Build production buildings to '
                'start gathering resources.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      );
    }

    final resourceIds = [for (final r in nonZeroResources) r.id];
    return Card(
      margin: const EdgeInsets.all(8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: storageTitle),
                TextButton.icon(
                  onPressed: () =>
                      showTownshipStorageManager(context, resourceIds),
                  icon: const Icon(townshipManageIcon, size: 18),
                  label: const Text('Manage storage'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: nonZeroResources.map((resource) {
                final cap = township.resourceCap(resource.id);
                return _ResourceChip(
                  name: resource.name,
                  media: resource.media,
                  amount: township.resourceAmount(resource.id),
                  ratePerHour: rates[resource.id] ?? 0,
                  cap: cap < TownshipState.maxResourceCap ? cap : null,
                  onTap: () => showTownshipResourceDialog(
                    context,
                    resource.id,
                    resourceIds: resourceIds,
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  /// How full each storage is; soul storage only once the town has some.
  Widget _buildStorageTitle(BuildContext context) {
    final township = viewModel.township;
    final stats = viewModel.stats;
    Widget fill(TownshipStat stat, TownshipStorage kind) {
      final used = formatCredits(township.resourcesStoredIn(kind));
      final capacity = formatCredits(stats.capacity(kind));
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CachedImage(assetPath: stat.assetPath, size: 20),
          const SizedBox(width: 6),
          Text(
            '${stat.label} ($used / $capacity)',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
      );
    }

    final hasSoulStorage =
        stats.soulStorage > 1 ||
        township.resourcesStoredIn(TownshipStorage.soul) > 0;
    return Wrap(
      spacing: 16,
      runSpacing: 4,
      children: [
        fill(TownshipStat.storage, TownshipStorage.normal),
        if (hasSoulStorage)
          fill(TownshipStat.soulStorage, TownshipStorage.soul),
      ],
    );
  }
}

class _ResourceChip extends StatelessWidget {
  const _ResourceChip({
    required this.name,
    required this.media,
    required this.amount,
    required this.onTap,
    this.ratePerHour = 0,
    this.cap,
  });

  final String name;
  final String? media;
  final int amount;
  final double ratePerHour;

  /// The resource's storage cap in percent, or null when uncapped.
  final int? cap;

  /// Opens the resource's manager.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Manage $name',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: _buildChip(),
      ),
    );
  }

  Widget _buildChip() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Style.containerBackgroundLight,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (media != null)
            CachedImage(assetPath: media, size: 16)
          else
            const Icon(Icons.inventory_2, size: 16),
          const SizedBox(width: 4),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                formatCount(amount),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              if (ratePerHour > 0)
                Text(
                  '+${formatCount(ratePerHour.round())}/hr',
                  style: TextStyle(
                    fontSize: 9,
                    color: Style.successColor.withValues(alpha: 0.8),
                  ),
                ),
              if (cap != null)
                Text(
                  'Cap $cap%',
                  style: const TextStyle(
                    fontSize: 9,
                    color: Style.textColorSecondary,
                  ),
                ),
            ],
          ),
          const SizedBox(width: 6),
          const Icon(
            townshipManageIcon,
            size: 14,
            color: Style.textColorSecondary,
          ),
        ],
      ),
    );
  }
}

class _AffordableBuildingsGrid extends StatelessWidget {
  const _AffordableBuildingsGrid({
    required this.viewModel,
    required this.buildQuantity,
  });

  final TownshipViewModel viewModel;
  final BuildQuantity buildQuantity;

  bool _isAffordable(MelvorId biomeId, TownshipBuilding building) {
    final township = viewModel.township;
    if (township.isBuildingMaxed(biomeId, building.id)) return false;
    final needsRepair = township.buildingNeedsRepair(biomeId, building.id);
    return needsRepair
        ? viewModel.canAffordRepair(biomeId, building.id)
        : viewModel.canAffordBuildingCosts(biomeId, building.id) &&
              viewModel.buildingLocks(building).isEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final cards = <Widget>[];
    for (final biome in viewModel.township.registry.biomes) {
      if (viewModel.biomeLocks(biome).isNotEmpty) continue;
      for (final building in viewModel.buildingsForBiome(biome.id)) {
        if (_isAffordable(biome.id, building)) {
          cards.add(
            _BuildingCard(
              viewModel: viewModel,
              biomeId: biome.id,
              building: building,
              buildQuantity: buildQuantity,
            ),
          );
        }
      }
    }
    if (cards.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: Text('No affordable buildings')),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Wrap(spacing: 8, runSpacing: 8, children: cards),
    );
  }
}

class _BiomeSection extends StatelessWidget {
  const _BiomeSection({
    required this.viewModel,
    required this.biome,
    required this.buildQuantity,
    required this.isCollapsed,
    required this.onToggleCollapse,
  });

  final TownshipViewModel viewModel;
  final TownshipBiome biome;
  final BuildQuantity buildQuantity;
  final bool isCollapsed;
  final VoidCallback onToggleCollapse;

  @override
  Widget build(BuildContext context) {
    final locks = viewModel.biomeLocks(biome);
    final isUnlocked = locks.isEmpty;
    final buildings = viewModel.buildingsForBiome(biome.id);

    return Column(
      children: [
        InkWell(
          onTap: isUnlocked ? onToggleCollapse : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Style.categoryHeaderColor,
              border: Border(bottom: BorderSide(color: Colors.grey.shade300)),
            ),
            child: Row(
              children: [
                Icon(
                  isCollapsed || !isUnlocked
                      ? Icons.arrow_right
                      : Icons.arrow_drop_down,
                  size: 24,
                  color: isUnlocked
                      ? Style.textColorPrimary
                      : Style.textColorMuted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    biome.name,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: isUnlocked
                          ? Style.textColorPrimary
                          : Style.textColorMuted,
                    ),
                  ),
                ),
                if (!isUnlocked)
                  Flexible(
                    flex: 2,
                    child: Text(
                      locks.join('\n'),
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        color: Style.unmetRequirementColor,
                        fontSize: 12,
                      ),
                    ),
                  )
                else
                  Text(
                    '${buildings.length} buildings',
                    style: TextStyle(color: Colors.grey.shade400, fontSize: 12),
                  ),
              ],
            ),
          ),
        ),
        if (isUnlocked &&
            !isCollapsed &&
            viewModel.township.biomeNeedsRepair(biome.id))
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: _RepairSection(
              viewModel: viewModel,
              label: 'Repair ${biome.name}',
              costs: viewModel.state.townshipBiomeRepairCosts(biome.id),
              onRepair: () => context.dispatch(
                RepairTownshipBiomeAction(biomeId: biome.id),
              ),
            ),
          ),
        if (isUnlocked && !isCollapsed)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: buildings
                  .map(
                    (building) => _BuildingCard(
                      viewModel: viewModel,
                      biomeId: biome.id,
                      building: building,
                      buildQuantity: buildQuantity,
                    ),
                  )
                  .toList(),
            ),
          ),
      ],
    );
  }
}

class _BuildingCard extends StatelessWidget {
  const _BuildingCard({
    required this.viewModel,
    required this.biomeId,
    required this.building,
    required this.buildQuantity,
  });

  final TownshipViewModel viewModel;
  final MelvorId biomeId;
  final TownshipBuilding building;
  final BuildQuantity buildQuantity;

  @override
  Widget build(BuildContext context) {
    final township = viewModel.township;
    final buildingState = township.buildingState(biomeId, building.id);
    final needsRepair = township.buildingNeedsRepair(biomeId, building.id);
    final efficiencyStr = _oneDecimalPercent(buildingState.efficiency);

    // Resolve statue building name/media based on selected deity
    final registry = township.registry;
    final deity = township.selectedDeity;
    final displayName = registry.buildingDisplayName(building, deity);
    final displayMedia = registry.buildingDisplayMedia(building, deity);

    final buildCount = buildQuantity.countFor(
      viewModel.state.maxTownshipBuildQuantity(biomeId, building.id),
    );

    final isMaxed = township.isBuildingMaxed(biomeId, building.id);
    final locks = needsRepair || isMaxed
        ? const <String>[]
        : viewModel.buildingLocks(building);

    // Why the button is off. A lock comes first: until it is met, being
    // short of resources doesn't matter.
    final blockers = isMaxed && !needsRepair
        ? const <String>[]
        : locks.isNotEmpty
        ? locks
        : viewModel.shortfalls(
            needsRepair
                ? viewModel.state.townshipRepairCosts(biomeId, building.id)
                : {
                    for (final MapEntry(:key, :value)
                        in viewModel.state
                            .townshipBuildingCosts(
                              building.dataForBiome(biomeId)!,
                            )
                            .entries)
                      key: value * buildCount,
                  },
          );

    // Determine if we can perform the action (build or repair)
    final canPerformAction = needsRepair
        ? viewModel.canAffordRepair(biomeId, building.id)
        : viewModel.canBuild(biomeId, building.id, count: buildCount) == null;

    final biomeCount = buildingState.count;
    final maxUpgrades = building.maxUpgrades;

    final actionLabel = needsRepair
        ? 'Repair'
        : isMaxed
        ? 'Maxed'
        : locks.isNotEmpty
        ? 'Locked'
        : buildCount > 1
        ? 'Build $buildCount'
        : 'Build';

    return SizedBox(
      width: 140,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header row: building image + tier indicator
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Building image
                  Expanded(
                    child: Center(
                      child: displayMedia != null
                          ? CachedImage(assetPath: displayMedia, size: 48)
                          : const Icon(Icons.home, size: 48),
                    ),
                  ),
                  // Tier indicator (segmented bar)
                  _TierIndicator(tier: building.tier),
                ],
              ),
              const SizedBox(height: 4),
              // Building name
              Text(
                displayName,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: canPerformAction
                      ? Style.textColorPrimary
                      : Style.textColorMuted,
                ),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              // Count progress bar
              if (maxUpgrades > 0) ...[
                _BuildCountBar(
                  count: biomeCount,
                  max: maxUpgrades,
                  needsRepair: needsRepair,
                  efficiencyStr: efficiencyStr,
                ),
              ] else if (buildingState.count > 0)
                Text(
                  needsRepair
                      ? '${buildingState.count} built ($efficiencyStr)'
                      : '${buildingState.count} built',
                  style: TextStyle(
                    fontSize: 10,
                    color: needsRepair
                        ? Style.unmetRequirementColor
                        : Style.textColorSecondary,
                  ),
                ),
              const SizedBox(height: 4),
              // Costs section (repair costs if needs repair)
              if (needsRepair)
                _buildRepairCostsSection(context)
              else
                _buildCostsSection(context, buildCount),
              const SizedBox(height: 4),
              // Benefits section (hide when repairing)
              if (!needsRepair) _buildBenefitsSection(context),
              if (!needsRepair) const SizedBox(height: 4),
              for (final blocker in blockers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    blocker,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: Style.unmetRequirementColor,
                    ),
                  ),
                ),
              // Build/Repair button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: canPerformAction
                      ? () {
                          if (needsRepair) {
                            context.dispatch(
                              RepairTownshipBuildingAction(
                                biomeId: biomeId,
                                buildingId: building.id,
                              ),
                            );
                          } else {
                            context.dispatch(
                              BuildTownshipBuildingAction(
                                biomeId: biomeId,
                                buildingId: building.id,
                                count: buildCount,
                              ),
                            );
                          }
                        }
                      : null,
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  child: Text(actionLabel),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The cost of [count] copies.
  Widget _buildCostsSection(BuildContext context, int count) {
    final biomeData = building.dataForBiome(biomeId);
    if (biomeData == null || biomeData.costs.isEmpty) {
      return const SizedBox.shrink();
    }

    final registry = viewModel.township.registry;
    final costWidgets = <Widget>[
      const Text(
        'Cost:',
        style: TextStyle(fontSize: 9, color: Style.textColorSecondary),
      ),
    ];
    final costs = viewModel.state.townshipBuildingCosts(biomeData);
    for (final entry in costs.entries) {
      final resourceId = entry.key;
      final amount = entry.value * count;

      if (Currency.isGpId(resourceId)) {
        final canAfford = viewModel.canAffordGp(amount);
        costWidgets.add(
          _CostChip(
            assetPath: Currency.gp.assetPath,
            value: formatCredits(amount),
            isAffordable: canAfford,
          ),
        );
      } else {
        final resource = registry.resourceById(resourceId);
        final canAfford = viewModel.canAffordResource(resourceId, amount);
        costWidgets.add(
          _CostChip(
            assetPath: resource.media,
            value: formatCount(amount),
            isAffordable: canAfford,
          ),
        );
      }
    }

    return Wrap(
      spacing: 4,
      runSpacing: 2,
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: costWidgets,
    );
  }

  Widget _buildBenefitsSection(BuildContext context) {
    final biomeData = building.dataForBiome(biomeId);
    if (biomeData == null) return const SizedBox.shrink();

    final registry = viewModel.township.registry;
    final benefitWidgets = <Widget>[
      const Text(
        'Per Upgrade:',
        style: TextStyle(fontSize: 9, color: Style.textColorSecondary),
      ),
    ];

    // Population bonus
    if (biomeData.population > 0) {
      benefitWidgets.add(
        _BenefitChip.stat(
          TownshipStat.population,
          value: '+${biomeData.population}',
        ),
      );
    }

    // Storage bonus
    if (biomeData.storage > 0) {
      benefitWidgets.add(
        _BenefitChip.stat(
          TownshipStat.storage,
          value: '+${formatCredits(biomeData.storage)}',
        ),
      );
    }

    if (biomeData.soulStorage > 0) {
      benefitWidgets.add(
        _BenefitChip.stat(
          TownshipStat.soulStorage,
          value: '+${formatCredits(biomeData.soulStorage)}',
        ),
      );
    }

    if (biomeData.fortification > 0) {
      benefitWidgets.add(
        _BenefitChip.stat(
          TownshipStat.fortification,
          value: '+${compactPercentString(biomeData.fortification)}',
        ),
      );
    }

    // Production bonuses
    for (final entry in biomeData.production.entries) {
      final resource = registry.resourceById(entry.key);
      final perHour = fractionalNumberString(entry.value);
      benefitWidgets.add(
        _BenefitChip(
          assetPath: resource.media,
          value: '+$perHour/h',
          tooltip: '${resource.name} per hour',
        ),
      );
    }

    // Happiness bonus
    if (biomeData.happiness != 0) {
      final sign = biomeData.happiness > 0 ? '+' : '';
      benefitWidgets.add(
        _BenefitChip.stat(
          TownshipStat.happiness,
          value: '$sign${compactPercentString(biomeData.happiness)}',
        ),
      );
    }

    // Education bonus
    if (biomeData.education != 0) {
      final sign = biomeData.education > 0 ? '+' : '';
      benefitWidgets.add(
        _BenefitChip.stat(
          TownshipStat.education,
          value: '$sign${compactPercentString(biomeData.education)}',
        ),
      );
    }

    if (biomeData.worship > 0) {
      benefitWidgets.add(
        _BenefitChip.stat(
          TownshipStat.worship,
          value: '+${fractionalNumberString(biomeData.worship)}',
        ),
      );
    }

    // Some buildings (the Market, the Town Hall) only give modifiers.
    final state = viewModel.state;
    List<String> describe(ModifierDataSet modifiers) =>
        state.registries.modifierMetadata.describeModifiers(
          modifiers,
          numberMultiplier: state.numberMultiplier,
          actionName: (id) =>
              registry.resources.firstWhereOrNull((r) => r.id == id)?.name,
        );
    final effects = [
      ...describe(building.modifiers),
      for (final conditional in building.conditionalModifiers)
        for (final line in describe(conditional.modifiers))
          switch (conditional.condition) {
            DamageTypeCondition(:final damageType) =>
              '$line (with ${damageType.name} damage)',
            _ => line,
          },
    ];
    if (benefitWidgets.length == 1 && effects.isEmpty) {
      // Prats Hats and the like.
      return const Text(
        'Decoration: no effect',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 11, color: Style.textColorSecondary),
      );
    }

    return Column(
      children: [
        Wrap(
          spacing: 4,
          runSpacing: 2,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: benefitWidgets,
        ),
        for (final effect in effects)
          Text(
            effect,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, color: Style.successColor),
          ),
      ],
    );
  }

  Widget _buildRepairCostsSection(BuildContext context) {
    final township = viewModel.township;
    final repairCosts = viewModel.state.townshipRepairCosts(
      biomeId,
      building.id,
    );
    if (repairCosts.isEmpty) {
      return const SizedBox.shrink();
    }

    final costWidgets = <Widget>[
      const Text(
        'Repair:',
        style: TextStyle(fontSize: 9, color: Style.textColorSecondary),
      ),
    ];

    for (final entry in repairCosts.entries) {
      final resourceId = entry.key;
      final amount = entry.value;

      if (Currency.isGpId(resourceId)) {
        final canAfford = viewModel.canAffordGp(amount);
        costWidgets.add(
          _CostChip(
            assetPath: Currency.gp.assetPath,
            value: formatCredits(amount),
            isAffordable: canAfford,
          ),
        );
      } else {
        final resource = township.registry.resourceById(resourceId);
        final canAfford = viewModel.canAffordResource(resourceId, amount);
        costWidgets.add(
          _CostChip(
            assetPath: resource.media,
            value: formatCredits(amount),
            isAffordable: canAfford,
          ),
        );
      }
    }

    return Wrap(
      spacing: 4,
      runSpacing: 2,
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: costWidgets,
    );
  }
}

/// Segmented tier indicator shown in the top-right of a building card.
class _TierIndicator extends StatelessWidget {
  const _TierIndicator({required this.tier});

  final int tier;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = tier; i >= 1; i--)
          Container(
            width: 6,
            height: 6,
            margin: const EdgeInsets.only(bottom: 1),
            decoration: BoxDecoration(
              color: Style.successColor,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
      ],
    );
  }
}

/// Progress bar showing count/max for a building with optional efficiency.
class _BuildCountBar extends StatelessWidget {
  const _BuildCountBar({
    required this.count,
    required this.max,
    required this.needsRepair,
    required this.efficiencyStr,
  });

  final int count;
  final int max;
  final bool needsRepair;
  final String efficiencyStr;

  @override
  Widget build(BuildContext context) {
    final progress = max > 0 ? (count / max).clamp(0.0, 1.0) : 0.0;
    final label = needsRepair ? '$count/$max ($efficiencyStr)' : '$count/$max';
    final barColor = needsRepair
        ? Style.unmetRequirementColor
        : Style.successColor;
    final textColor = needsRepair
        ? Style.unmetRequirementColor
        : Style.textColorSecondary;

    return Column(
      children: [
        Text(label, style: TextStyle(fontSize: 10, color: textColor)),
        const SizedBox(height: 2),
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 4,
            backgroundColor: Style.progressBackgroundColor,
            color: barColor,
          ),
        ),
      ],
    );
  }
}

/// A compact chip showing a benefit with an image (always green).
class _BenefitChip extends StatelessWidget {
  const _BenefitChip({
    required this.assetPath,
    required this.value,
    required this.tooltip,
  });

  /// [stat]'s benefit, explained when hovered or held.
  _BenefitChip.stat(TownshipStat stat, {required this.value})
    : assetPath = stat.assetPath,
      tooltip = '${stat.label}: ${stat.effect}';

  final String? assetPath;
  final String tooltip;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      constraints: const BoxConstraints(maxWidth: 320),
      child: _IconValueChip(
        assetPath: assetPath,
        value: value,
        color: Style.successColor,
      ),
    );
  }
}

/// A compact chip showing a cost with an image.
/// Green if affordable, red if not.
class _CostChip extends StatelessWidget {
  const _CostChip({
    required this.assetPath,
    required this.value,
    required this.isAffordable,
  });

  final String? assetPath;
  final String value;
  final bool isAffordable;

  @override
  Widget build(BuildContext context) {
    return _IconValueChip(
      assetPath: assetPath,
      value: value,
      color: isAffordable ? Style.successColor : Style.errorColor,
    );
  }
}

/// Base chip widget showing an icon and value with a specified color.
class _IconValueChip extends StatelessWidget {
  const _IconValueChip({
    required this.assetPath,
    required this.value,
    required this.color,
  });

  final String? assetPath;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CachedImage(
          assetPath: assetPath,
          size: 14,
          fallback: const Icon(Icons.inventory_2, size: 14),
        ),
        const SizedBox(width: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }
}
