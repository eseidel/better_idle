import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart' hide Action;
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/game_scaffold.dart';
import 'package:ui/src/widgets/mastery_pool.dart';
import 'package:ui/src/widgets/realm_selector.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/requirements.dart';
import 'package:ui/src/widgets/skill_fab.dart';
import 'package:ui/src/widgets/skill_overflow_menu.dart';
import 'package:ui/src/widgets/skill_progress.dart';
import 'package:ui/src/widgets/style.dart';

class AgilityPage extends StatefulWidget {
  const AgilityPage({super.key});

  @override
  State<AgilityPage> createState() => _AgilityPageState();
}

class _AgilityPageState extends State<AgilityPage> {
  Realm? _realm;

  @override
  Widget build(BuildContext context) {
    const skill = Skill.agility;
    final state = context.state;
    final skillState = state.skillState(skill);
    final registries = state.registries;
    final realms = state.realmsForSkill(skill);
    final realm = _realm ??= initialRealm(state, skill);
    final courseState = state.agility.course(realm);

    // Get course configuration
    final course = registries.agility.courseForRealm(realm);
    final slotCount = course?.obstacleSlots.length ?? 0;

    // Calculate course totals from built obstacles
    var totalDuration = Duration.zero;
    var totalXp = 0;
    var totalAbyssalXp = 0;
    final currencyTotals = <Currency, int>{};
    final builtObstacles = <int, AgilityObstacle>{};

    for (var slot = 0; slot < slotCount; slot++) {
      final obstacleId = courseState.obstacleInSlot(slot);
      if (obstacleId != null) {
        final obstacle = registries.agility.byId(obstacleId.localId);
        if (obstacle != null) {
          builtObstacles[slot] = obstacle;
          totalDuration += obstacle.minDuration;
          totalXp += obstacle.xp;
          totalAbyssalXp += obstacle.placement.abyssalXp;
          for (final reward in obstacle.currencyRewards) {
            currencyTotals[reward.currency] =
                (currencyTotals[reward.currency] ?? 0) + reward.amount;
          }
        }
      }
    }

    final hasBuiltObstacles = builtObstacles.isNotEmpty;

    // Determine which slots to show: built slots + next empty slot
    final slotsToShow = <int>[];
    int? nextEmptySlot;
    for (var slot = 0; slot < slotCount; slot++) {
      if (builtObstacles.containsKey(slot)) {
        slotsToShow.add(slot);
      } else if (nextEmptySlot == null) {
        // First empty slot - show it as the "next" slot
        nextEmptySlot = slot;
        slotsToShow.add(slot);
      }
    }

    return GameScaffold(
      title: const Text('Agility'),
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
          Expanded(
            child: RememberedScroll(
              preferenceKey: 'agilityScroll',
              builder: (context, controller) => SingleChildScrollView(
                controller: controller,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Course Summary Header
                    _CourseSummaryHeader(
                      realm: realm,
                      totalDuration: totalDuration,
                      totalXp: totalXp,
                      totalAbyssalXp: totalAbyssalXp,
                      currencyTotals: currencyTotals,
                      hasBuiltObstacles: hasBuiltObstacles,
                      builtObstacles: builtObstacles.values.toList(),
                    ),
                    const SizedBox(height: 16),

                    // Course progress bar (when running)
                    _CourseProgressBar(builtObstacles: builtObstacles),
                    const SizedBox(height: 16),

                    // Slot cards
                    const Text(
                      'Course Obstacles',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...slotsToShow.map((slot) {
                      return _ObstacleSlotCard(
                        realm: realm,
                        slot: slot,
                        slotLevels: course!.obstacleSlots[slot],
                        obstacle: builtObstacles[slot],
                      );
                    }),
                    if (course != null)
                      for (final (slot, pillarSlot)
                          in course.pillarSlots.indexed)
                        if (state.isAgilityPillarSlotUnlocked(slot, realm))
                          _PillarSlotCard(
                            realm: realm,
                            slot: slot,
                            pillarSlot: pillarSlot,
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

/// Course summary header showing totals and action buttons.
class _CourseSummaryHeader extends StatelessWidget {
  const _CourseSummaryHeader({
    required this.realm,
    required this.totalDuration,
    required this.totalXp,
    required this.totalAbyssalXp,
    required this.currencyTotals,
    required this.hasBuiltObstacles,
    required this.builtObstacles,
  });

  final Realm realm;
  final Duration totalDuration;
  final int totalXp;
  final int totalAbyssalXp;

  /// Each currency the course's obstacles reward, summed.
  final Map<Currency, int> currencyTotals;
  final bool hasBuiltObstacles;
  final List<AgilityObstacle> builtObstacles;

  @override
  Widget build(BuildContext context) {
    final totalSeconds = totalDuration.inMilliseconds / 1000;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Style.containerBackgroundLight,
        border: Border.all(color: Style.iconColorDefault),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Agility course breakdown (inclusive of modifiers):',
            style: TextStyle(fontSize: 14, color: Style.textColorSecondary),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _StatBadge(
                icon: Icons.timer_outlined,
                value: '${totalSeconds.toStringAsFixed(2)}s',
                label: 'Time',
              ),
              if (realm == Realm.melvor)
                _StatBadge(
                  assetPath: Skill.agility.assetPath,
                  value: '$totalXp',
                  label: 'Skill XP',
                )
              else
                _StatBadge(
                  assetPath: Skill.agility.assetPath,
                  value: '$totalAbyssalXp',
                  label: 'Abyssal XP',
                ),
              for (final MapEntry(key: currency, value: amount)
                  in (currencyTotals.isEmpty
                          ? const {Currency.gp: 0}
                          : currencyTotals)
                      .entries)
                _StatBadge(
                  assetPath: currency.assetPath,
                  value: '$amount',
                  label: currency.abbreviation,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceEvenly,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton.icon(
                onPressed: builtObstacles.isEmpty
                    ? null
                    : () => _showGlobalModifiersDialog(context),
                icon: const Icon(Icons.list_alt, size: 18),
                label: const Text('View Global Modifiers'),
              ),
              TextButton.icon(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => _BlueprintsDialog(realm: realm),
                ),
                icon: const Icon(Icons.architecture, size: 18),
                label: const Text('Blueprints'),
              ),
              _CourseActionButton(
                realm: realm,
                hasBuiltObstacles: hasBuiltObstacles,
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showGlobalModifiersDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) =>
          _GlobalModifiersDialog(builtObstacles: builtObstacles),
    );
  }
}

/// The course's saved layouts: save the course as one, or rebuild the
/// course from one (Melvor: the agility blueprint menu).
class _BlueprintsDialog extends StatelessWidget {
  const _BlueprintsDialog({required this.realm});

  final Realm realm;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final hasCourse = !state.agility.course(realm).isEmpty;
    return AlertDialog(
      title: const Text('Blueprints'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var index = 0; index < maxAgilityBlueprints; index++)
              _BlueprintTile(
                realm: realm,
                index: index,
                blueprint: state.agility.blueprint(realm, index),
                canSave: hasCourse,
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _BlueprintTile extends StatelessWidget {
  const _BlueprintTile({
    required this.realm,
    required this.index,
    required this.blueprint,
    required this.canSave,
  });

  final Realm realm;
  final int index;
  final AgilityBlueprint? blueprint;
  final bool canSave;

  @override
  Widget build(BuildContext context) {
    final saved = blueprint;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(saved?.name ?? 'Empty'),
      subtitle: saved == null
          ? null
          : Text('${saved.obstacles.length} obstacles'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
            onPressed: canSave ? () => _save(context) : null,
            child: const Text('Save'),
          ),
          TextButton(
            onPressed: saved == null || saved.obstacles.isEmpty
                ? null
                : () => showDialog<void>(
                    context: context,
                    builder: (_) => _LoadBlueprintDialog(
                      realm: realm,
                      index: index,
                      blueprint: saved,
                    ),
                  ),
            child: const Text('Load'),
          ),
        ],
      ),
    );
  }

  Future<void> _save(BuildContext context) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _BlueprintNameDialog(initial: blueprint?.name ?? ''),
    );
    if (name == null || !context.mounted) return;
    context.dispatch(
      SaveAgilityBlueprintAction(
        realm: realm,
        index: index,
        name: name.trim().isEmpty ? 'No name' : name.trim(),
      ),
    );
  }
}

/// Asks for a blueprint's name.
class _BlueprintNameDialog extends StatefulWidget {
  const _BlueprintNameDialog({required this.initial});

  final String initial;

  @override
  State<_BlueprintNameDialog> createState() => _BlueprintNameDialogState();
}

class _BlueprintNameDialogState extends State<_BlueprintNameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Save Blueprint'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Name'),
        onSubmitted: (name) => Navigator.of(context).pop(name),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// What rebuilding the course from a blueprint builds and costs.
class _LoadBlueprintDialog extends StatelessWidget {
  const _LoadBlueprintDialog({
    required this.realm,
    required this.index,
    required this.blueprint,
  });

  final Realm realm;
  final int index;
  final AgilityBlueprint blueprint;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final registries = state.registries;
    final costs = state.agilityBlueprintBuildCosts(realm, blueprint);
    final canAfford = state.canAffordAgilityBuild(costs);
    final slots = blueprint.obstacles.keys.toList()..sort();
    return AlertDialog(
      title: Text(blueprint.name),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final slot in slots)
              Text(
                '${slot + 1}. '
                '${_obstacleName(registries, blueprint.obstacles[slot]!)}',
              ),
            const SizedBox(height: 8),
            _BuildCosts(costs: costs),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: canAfford
              ? () {
                  context.dispatch(
                    LoadAgilityBlueprintAction(realm: realm, index: index),
                  );
                  Navigator.of(context).pop();
                }
              : null,
          child: const Text('Build'),
        ),
      ],
    );
  }
}

String _obstacleName(Registries registries, ActionId id) =>
    registries.agility.byId(id.localId)?.name ?? id.localId.name;

/// Button to start/stop the agility course.
class _CourseActionButton extends StatelessWidget {
  const _CourseActionButton({
    required this.realm,
    required this.hasBuiltObstacles,
  });

  final Realm realm;
  final bool hasBuiltObstacles;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final isRunning = state.activeActivity is AgilityActivity;

    if (isRunning) {
      return ElevatedButton.icon(
        onPressed: () {
          context.dispatch(StopAgilityCourseAction());
        },
        style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade700),
        icon: const Icon(Icons.stop, size: 18),
        label: const Text('Stop Course'),
      );
    }

    return ElevatedButton.icon(
      onPressed: hasBuiltObstacles
          ? () {
              context.dispatch(StartAgilityCourseAction(realm: realm));
            }
          : null,
      icon: const Icon(Icons.play_arrow, size: 18),
      label: const Text('Start Course'),
    );
  }
}

/// Small stat badge for course summary.
class _StatBadge extends StatelessWidget {
  const _StatBadge({
    required this.value,
    required this.label,
    this.icon,
    this.assetPath,
  });

  final IconData? icon;
  final String? assetPath;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (assetPath != null)
              CachedImage(assetPath: assetPath, size: 16)
            else if (icon != null)
              Icon(icon, size: 16, color: Style.textColorSecondary),
            const SizedBox(width: 4),
            Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 10, color: Style.textColorSecondary),
        ),
      ],
    );
  }
}

/// Animated course progress bar with alternating colors for each obstacle.
class _CourseProgressBar extends StatefulWidget {
  const _CourseProgressBar({required this.builtObstacles});

  final Map<int, AgilityObstacle> builtObstacles;

  @override
  State<_CourseProgressBar> createState() => _CourseProgressBarState();
}

class _CourseProgressBarState extends State<_CourseProgressBar>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 16), // ~60fps
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.builtObstacles.isEmpty) {
      return const SizedBox.shrink();
    }

    final state = context.state;
    final activity = state.activeActivity;
    final isRunning = activity is AgilityActivity;

    // Calculate total duration
    var totalMs = 0;
    for (final obstacle in widget.builtObstacles.values) {
      totalMs += obstacle.minDuration.inMilliseconds;
    }

    if (totalMs == 0) return const SizedBox.shrink();

    // Build background segments with alternating colors
    final backgroundSegments = <Widget>[];
    final colors = [Style.progressForegroundColorSuccess, Colors.teal];
    final dimmedColors = [
      Style.progressForegroundColorSuccess.withValues(alpha: 0.3),
      Colors.teal.withValues(alpha: 0.3),
    ];
    var colorIndex = 0;

    for (final obstacle in widget.builtObstacles.values) {
      final proportion = obstacle.minDuration.inMilliseconds / totalMs;
      backgroundSegments.add(
        Expanded(
          flex: (proportion * 1000).round(),
          child: Container(
            height: 24,
            color: dimmedColors[colorIndex % dimmedColors.length],
          ),
        ),
      );
      colorIndex++;
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Container(
          height: 24,
          decoration: BoxDecoration(
            color: Style.progressBackgroundColor,
            borderRadius: BorderRadius.circular(4),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              // Background with alternating dimmed colors
              Row(children: backgroundSegments),
              // Foreground progress overlay
              if (isRunning)
                _AnimatedCourseProgress(
                  builtObstacles: widget.builtObstacles,
                  activity: activity,
                  colors: colors,
                  totalMs: totalMs,
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Animated foreground progress that fills across obstacle segments.
class _AnimatedCourseProgress extends StatelessWidget {
  const _AnimatedCourseProgress({
    required this.builtObstacles,
    required this.activity,
    required this.colors,
    required this.totalMs,
  });

  final Map<int, AgilityObstacle> builtObstacles;
  final AgilityActivity activity;
  final List<Color> colors;
  final int totalMs;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.timestamp();
    final state = context.state;

    // Estimate current progress within the current obstacle
    final elapsed = now.difference(state.updatedAt);
    final estimatedTicksPassed = elapsed.inMilliseconds / 100; // 100ms per tick
    final estimatedProgress =
        ((activity.progressTicks + estimatedTicksPassed) / activity.totalTicks)
            .clamp(0.0, 1.0);

    // Build filled segments
    final segments = <Widget>[];
    var colorIndex = 0;

    for (final entry in builtObstacles.entries) {
      final slotIndex = entry.key;
      final obstacle = entry.value;
      final proportion = obstacle.minDuration.inMilliseconds / totalMs;

      double fillProgress;
      if (slotIndex < activity.currentObstacleIndex) {
        // Completed obstacle - fully filled
        fillProgress = 1.0;
      } else if (slotIndex == activity.currentObstacleIndex) {
        // Current obstacle - use estimated progress
        fillProgress = estimatedProgress;
      } else {
        // Future obstacle - empty
        fillProgress = 0.0;
      }

      segments.add(
        Expanded(
          flex: (proportion * 1000).round(),
          child: _ObstacleSegmentFill(
            color: colors[colorIndex % colors.length],
            fillProgress: fillProgress,
          ),
        ),
      );
      colorIndex++;
    }

    return Row(children: segments);
  }
}

/// Filled portion of a single obstacle segment.
class _ObstacleSegmentFill extends StatelessWidget {
  const _ObstacleSegmentFill({required this.color, required this.fillProgress});

  final Color color;
  final double fillProgress;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final fillWidth = constraints.maxWidth * fillProgress.clamp(0.0, 1.0);
        return Align(
          alignment: Alignment.centerLeft,
          child: Container(height: 24, width: fillWidth, color: color),
        );
      },
    );
  }
}

/// Card showing a single obstacle slot in the course.
class _ObstacleSlotCard extends StatelessWidget {
  const _ObstacleSlotCard({
    required this.realm,
    required this.slot,
    required this.slotLevels,
    required this.obstacle,
  });

  final Realm realm;
  final int slot;
  final AgilityObstacleSlot slotLevels;
  final AgilityObstacle? obstacle;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final skillState = state.skillState(Skill.agility);
    final isUnlocked =
        skillState.skillLevel >= slotLevels.level &&
        skillState.abyssalLevel >= slotLevels.abyssalLevel;

    // Check if this obstacle is currently being run
    final activity = state.activeActivity;
    final isCurrentObstacle =
        obstacle != null &&
        activity is AgilityActivity &&
        activity.currentObstacleId == obstacle!.id;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: isUnlocked ? null : Style.thievingNpcUnlockedColor,
      shape: isCurrentObstacle
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: Style.progressForegroundColorSuccess,
                width: 2,
              ),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: obstacle != null
            ? _FilledSlotContent(
                realm: realm,
                slot: slot,
                obstacle: obstacle!,
                isUnlocked: isUnlocked,
              )
            : _EmptySlotContent(
                realm: realm,
                slot: slot,
                slotLevels: slotLevels,
                isUnlocked: isUnlocked,
              ),
      ),
    );
  }
}

/// Content for a slot with a built obstacle.
class _FilledSlotContent extends StatelessWidget {
  const _FilledSlotContent({
    required this.realm,
    required this.slot,
    required this.obstacle,
    required this.isUnlocked,
  });

  final Realm realm;
  final int slot;
  final AgilityObstacle obstacle;
  final bool isUnlocked;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final actionState = state.actionState(obstacle.id);
    final durationSec = obstacle.minDuration.inMilliseconds / 1000;

    // Check if this obstacle is currently being run
    final activity = state.activeActivity;
    final isCurrentObstacle =
        activity is AgilityActivity &&
        activity.currentObstacleId == obstacle.id;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header row
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (isCurrentObstacle) ...[
                        Icon(
                          Icons.directions_run,
                          size: 18,
                          color: Style.progressForegroundColorSuccess,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          'Slot ${slot + 1}: ${obstacle.name}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: isCurrentObstacle
                                ? Style.progressForegroundColorSuccess
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '${durationSec.toStringAsFixed(2)}s',
                    style: const TextStyle(color: Style.textColorSecondary),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.timer_outlined,
              size: 20,
              color: Style.textColorSecondary,
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Grants section
        const Text(
          'Grants per obstacle completion:',
          style: TextStyle(fontSize: 12, color: Style.textColorSecondary),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 16,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CachedImage(assetPath: Skill.agility.assetPath, size: 14),
                const SizedBox(width: 4),
                Text(
                  obstacle.placement.abyssalXp > 0
                      ? '${obstacle.placement.abyssalXp} Abyssal XP'
                      : '${obstacle.xp} Skill XP',
                ),
              ],
            ),
            ...obstacle.currencyRewards.map(
              (r) => Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CachedImage(assetPath: r.currency.assetPath, size: 14),
                  const SizedBox(width: 4),
                  Text('${r.amount} ${r.currency.abbreviation}'),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        _PassiveLines(modifiers: obstacle.modifiers),
        const SizedBox(height: 8),

        // Mastery progress
        MasteryProgressCell(masteryXp: actionState.masteryXp),
        const SizedBox(height: 12),

        // Action buttons
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: isUnlocked
                  ? () => _showObstacleSelectionDialog(context, slot)
                  : null,
              child: const Text('Change Obstacle'),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: isUnlocked
                  ? () => _destroyObstacle(context, slot)
                  : null,
              style: TextButton.styleFrom(foregroundColor: Style.errorColor),
              child: const Text('Destroy'),
            ),
          ],
        ),
      ],
    );
  }

  void _showObstacleSelectionDialog(BuildContext context, int slot) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) =>
          _ObstacleSelectionDialog(realm: realm, slot: slot),
    );
  }

  void _destroyObstacle(BuildContext context, int slot) {
    context.dispatch(DestroyAgilityObstacleAction(slot: slot, realm: realm));
  }
}

/// Content for an empty slot.
class _EmptySlotContent extends StatelessWidget {
  const _EmptySlotContent({
    required this.realm,
    required this.slot,
    required this.slotLevels,
    required this.isUnlocked,
  });

  final Realm realm;
  final int slot;
  final AgilityObstacleSlot slotLevels;
  final bool isUnlocked;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Slot ${slot + 1}: Empty',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: isUnlocked ? null : Style.textColorSecondary,
                ),
              ),
              if (!isUnlocked)
                Text(
                  slotLevels.abyssalLevel > 0
                      ? 'Requires Abyssal Level ${slotLevels.abyssalLevel}'
                      : 'Requires Level ${slotLevels.level}',
                  style: const TextStyle(color: Style.textColorSecondary),
                ),
            ],
          ),
        ),
        if (isUnlocked)
          ElevatedButton(
            onPressed: () => _showObstacleSelectionDialog(context, slot),
            child: const Text('Build Obstacle'),
          )
        else
          const Icon(Icons.lock, color: Style.textColorSecondary),
      ],
    );
  }

  void _showObstacleSelectionDialog(BuildContext context, int slot) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) =>
          _ObstacleSelectionDialog(realm: realm, slot: slot),
    );
  }
}

/// Dialog for selecting an obstacle to build in a slot.
class _ObstacleSelectionDialog extends StatelessWidget {
  const _ObstacleSelectionDialog({required this.realm, required this.slot});

  final Realm realm;
  final int slot;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final registries = state.registries;

    // The obstacles of this slot of the realm's course.
    final obstacles = registries.agility.obstaclesForSlot(slot, realm)
      ..sort((a, b) => a.name.compareTo(b.name));

    return AlertDialog(
      title: Text('Select Obstacle for Slot ${slot + 1}'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ...obstacles.map(
                (obstacle) =>
                    _ObstacleSelectionTile(obstacle: obstacle, slot: slot),
              ),
            ],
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

/// Tile for a single obstacle in the selection dialog.
class _ObstacleSelectionTile extends StatelessWidget {
  const _ObstacleSelectionTile({required this.obstacle, required this.slot});

  final AgilityObstacle obstacle;
  final int slot;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final actionState = state.actionState(obstacle.id);
    final durationSec = obstacle.minDuration.inMilliseconds / 1000;

    final costs = state.agilityObstacleBuildCosts(obstacle);
    final unmet = state.unmetAgilityRequirements(obstacle);
    final canBuild = unmet.isEmpty && state.canAffordAgilityBuild(costs);
    final buildCount = state.agility.buildCount(obstacle.id);

    // Calculate mastery percentage (0-100)
    final masteryPercent = actionState.masteryXp > 0
        ? (actionState.masteryLevel / 99 * 100).clamp(0, 100)
        : 0.0;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header: Name, duration, mastery
            Row(
              children: [
                Expanded(
                  child: Text(
                    obstacle.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
                const Icon(Icons.timer_outlined, size: 16),
                const SizedBox(width: 4),
                Text('${durationSec.toStringAsFixed(2)}s'),
                const SizedBox(width: 12),
                const CachedImage(
                  assetPath: 'assets/media/main/mastery_header.png',
                  size: 16,
                ),
                const SizedBox(width: 4),
                Text(
                  '${actionState.masteryLevel} '
                  '(${masteryPercent.toStringAsFixed(1)}%)',
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Each earlier build takes 4% off this obstacle's items.
            if (buildCount > 0)
              Text(
                'Built ${buildCount}x · items '
                '-${4 * buildCount.clamp(0, 10)}%',
                style: const TextStyle(color: Style.successColor, fontSize: 12),
              ),
            for (final requirement in unmet)
              Text(
                'Requires '
                '${describeRequirement(requirement, state.registries)}',
                style: const TextStyle(color: Style.errorColor, fontSize: 12),
              ),
            const SizedBox(height: 8),

            _BuildCosts(costs: costs),

            // Grants section
            const Text(
              'Grants per obstacle completion:',
              style: TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                _GrantChip(
                  assetPath: Skill.agility.assetPath,
                  value: '${obstacle.xp} Skill XP',
                ),
                ...obstacle.currencyRewards.map(
                  (r) => _GrantChip(
                    assetPath: r.currency.assetPath,
                    value: '${r.amount} ${r.currency.abbreviation}',
                  ),
                ),
              ],
            ),

            const SizedBox(height: 8),
            _PassiveLines(modifiers: obstacle.modifiers),

            const SizedBox(height: 12),

            // Build button
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton(
                onPressed: canBuild
                    ? () {
                        context.dispatch(
                          BuildAgilityObstacleAction(
                            slot: slot,
                            obstacleId: obstacle.id,
                          ),
                        );
                        Navigator.of(context).pop();
                      }
                    : null,
                child: const Text('Build'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What a build costs, each part colored by whether the player has it.
class _BuildCosts extends StatelessWidget {
  const _BuildCosts({required this.costs});

  final AgilityBuildCosts costs;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    if (costs.currencies.isEmpty && costs.items.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Cost:',
            style: TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              for (final MapEntry(key: currency, value: amount)
                  in costs.currencies.entries)
                _CostChip(
                  assetPath: currency.assetPath,
                  value: '${_formatNumber(amount)} ${currency.abbreviation}',
                  canAfford: state.currency(currency) >= amount,
                ),
              for (final MapEntry(key: itemId, value: quantity)
                  in costs.items.entries)
                _CostChip(
                  assetPath: state.registries.items.byId(itemId).media,
                  value:
                      '${_formatNumber(quantity)} '
                      '${state.registries.items.byId(itemId).name}',
                  canAfford: state.inventory.countById(itemId) >= quantity,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The passive modifiers an obstacle or pillar gives while active.
class _PassiveLines extends StatelessWidget {
  const _PassiveLines({required this.modifiers});

  final ModifierDataSet modifiers;

  @override
  Widget build(BuildContext context) {
    if (modifiers.modifiers.isEmpty) return const SizedBox.shrink();
    final registry = context.state.registries.modifierMetadata;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Global Active Passives:',
          style: TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
        ),
        const SizedBox(height: 4),
        for (final mod in modifiers.modifiers)
          for (final entry in mod.entries)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                _formatModifierEntry(registry, mod, entry),
                style: TextStyle(
                  color: entry.value >= 0
                      ? Style.successColor
                      : Style.errorColor,
                  fontSize: 12,
                ),
              ),
            ),
      ],
    );
  }
}

/// A passive pillar slot: the pillar built there and whether the course is
/// long enough for it to be active.
class _PillarSlotCard extends StatelessWidget {
  const _PillarSlotCard({
    required this.realm,
    required this.slot,
    required this.pillarSlot,
  });

  final Realm realm;
  final int slot;
  final AgilityPillarSlot pillarSlot;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final pillarId = state.agility.course(realm).pillars[slot];
    final pillar = pillarId == null
        ? null
        : state.registries.agility.pillarById(pillarId);
    final active = state.isAgilityPillarActive(slot, realm);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${pillarSlot.name}: ${pillar?.name ?? 'Empty'}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            if (pillar != null) ...[
              Text(
                active
                    ? 'Active'
                    : 'Inactive: needs ${pillarSlot.obstacleCount} '
                          'obstacles built in a row',
                style: TextStyle(
                  color: active ? Style.successColor : Style.errorColor,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 8),
              _PassiveLines(modifiers: pillar.modifiers),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => _PillarSelectionDialog(
                      realm: realm,
                      slot: slot,
                      pillarSlot: pillarSlot,
                    ),
                  ),
                  child: Text(pillar == null ? 'Build Pillar' : 'Change'),
                ),
                if (pillar != null)
                  TextButton(
                    onPressed: () => context.dispatch(
                      DestroyAgilityPillarAction(slot: slot, realm: realm),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: Style.errorColor,
                    ),
                    child: const Text('Destroy'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Picks the pillar to build in a pillar slot.
class _PillarSelectionDialog extends StatelessWidget {
  const _PillarSelectionDialog({
    required this.realm,
    required this.slot,
    required this.pillarSlot,
  });

  final Realm realm;
  final int slot;
  final AgilityPillarSlot pillarSlot;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final built = state.agility.course(realm).pillars[slot];
    return AlertDialog(
      title: Text('Select ${pillarSlot.name}'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final pillar in state.registries.agility.pillarsForSlot(
                slot,
                realm,
              ))
                Card(
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pillar.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 8),
                        _BuildCosts(
                          costs: state.agilityPillarBuildCosts(pillar),
                        ),
                        _PassiveLines(modifiers: pillar.modifiers),
                        Align(
                          alignment: Alignment.centerRight,
                          child: ElevatedButton(
                            onPressed:
                                pillar.id != built &&
                                    state.canAffordAgilityBuild(
                                      state.agilityPillarBuildCosts(pillar),
                                    )
                                ? () {
                                    context.dispatch(
                                      BuildAgilityPillarAction(
                                        pillarId: pillar.id,
                                      ),
                                    );
                                    Navigator.of(context).pop();
                                  }
                                : null,
                            child: Text(pillar.id == built ? 'Built' : 'Build'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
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

/// Small chip showing a cost with affordability coloring.
class _CostChip extends StatelessWidget {
  const _CostChip({
    required this.assetPath,
    required this.value,
    required this.canAfford,
  });

  final String? assetPath;
  final String value;
  final bool canAfford;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (assetPath != null)
          CachedImage(assetPath: assetPath, size: 14)
        else
          Icon(
            Icons.inventory_2,
            size: 14,
            color: canAfford ? null : Style.errorColor,
          ),
        const SizedBox(width: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 12,
            color: canAfford ? null : Style.errorColor,
          ),
        ),
      ],
    );
  }
}

/// Small chip showing a grant/reward.
class _GrantChip extends StatelessWidget {
  const _GrantChip({required this.assetPath, required this.value});

  final String assetPath;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CachedImage(assetPath: assetPath, size: 14),
        const SizedBox(width: 4),
        Text(value, style: const TextStyle(fontSize: 12)),
      ],
    );
  }
}

/// Formats a number with commas for readability.
String _formatNumber(int value) {
  if (value < 1000) return value.toString();
  final str = value.toString();
  final result = StringBuffer();
  final len = str.length;
  for (var i = 0; i < len; i++) {
    if (i > 0 && (len - i) % 3 == 0) {
      result.write(',');
    }
    result.write(str[i]);
  }
  return result.toString();
}

/// Dialog showing combined global modifiers from all built obstacles.
class _GlobalModifiersDialog extends StatelessWidget {
  const _GlobalModifiersDialog({required this.builtObstacles});

  final List<AgilityObstacle> builtObstacles;

  @override
  Widget build(BuildContext context) {
    final registry = context.state.registries.modifierMetadata;

    // Combine modifiers, keyed by (name, scope) to preserve scope info
    final combinedModifiers = <_ModifierKey, num>{};

    for (final obstacle in builtObstacles) {
      for (final mod in obstacle.modifiers.modifiers) {
        for (final entry in mod.entries) {
          final key = _ModifierKey(mod.name, entry.scope);
          combinedModifiers[key] = (combinedModifiers[key] ?? 0) + entry.value;
        }
      }
    }

    // Split into positive and negative
    final positiveModifiers = combinedModifiers.entries
        .where((e) => e.value >= 0)
        .toList();
    final negativeModifiers = combinedModifiers.entries
        .where((e) => e.value < 0)
        .toList();

    return AlertDialog(
      title: const Text('Active Course Modifiers'),
      content: SizedBox(
        width: 350,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (positiveModifiers.isNotEmpty) ...[
                const Text(
                  'Positive:',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Style.successColor,
                  ),
                ),
                ...positiveModifiers.map((e) {
                  final text = _formatWithScope(
                    registry,
                    e.key.name,
                    e.value,
                    e.key.scope,
                  );
                  return Padding(
                    padding: const EdgeInsets.only(left: 8, top: 4),
                    child: Text(
                      text,
                      style: const TextStyle(color: Style.successColor),
                    ),
                  );
                }),
                const SizedBox(height: 12),
              ],
              if (negativeModifiers.isNotEmpty) ...[
                const Text(
                  'Negative:',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Style.errorColor,
                  ),
                ),
                ...negativeModifiers.map((e) {
                  final text = _formatWithScope(
                    registry,
                    e.key.name,
                    e.value,
                    e.key.scope,
                  );
                  return Padding(
                    padding: const EdgeInsets.only(left: 8, top: 4),
                    child: Text(
                      text,
                      style: const TextStyle(color: Style.errorColor),
                    ),
                  );
                }),
              ],
              if (positiveModifiers.isEmpty && negativeModifiers.isEmpty)
                const Text(
                  'No modifiers active.',
                  style: TextStyle(color: Style.textColorSecondary),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  /// Formats a modifier with scope information extracted.
  String _formatWithScope(
    ModifierMetadataRegistry registry,
    String name,
    num value,
    ModifierScope? scope,
  ) {
    String? skillName;
    String? currencyName;

    if (scope != null) {
      skillName = scope.skillName;
      if (scope.currencyId != null) {
        currencyName = Currency.fromId(scope.currencyId!).name;
      }
    }

    return registry.formatDescription(
      name: name,
      value: value,
      skillName: skillName,
      currencyName: currencyName,
    );
  }
}

/// Key for combining modifiers by name and scope.
@immutable
class _ModifierKey {
  const _ModifierKey(this.name, this.scope);

  final String name;
  final ModifierScope? scope;

  @override
  bool operator ==(Object other) =>
      other is _ModifierKey && other.name == name && other.scope == scope;

  @override
  int get hashCode => Object.hash(name, scope);
}

/// Formats a single modifier entry for display.
///
/// Takes a modifier and one of its entries and formats it using the scope
/// information to produce a human-readable description.
String _formatModifierEntry(
  ModifierMetadataRegistry registry,
  ModifierData mod,
  ModifierEntry entry,
) {
  // Extract scope information
  String? skillName;
  String? currencyName;

  final scope = entry.scope;
  if (scope != null) {
    skillName = scope.skillName;
    if (scope.currencyId != null) {
      currencyName = Currency.fromId(scope.currencyId!).name;
    }
  }

  return registry.formatDescription(
    name: mod.name,
    value: entry.value,
    skillName: skillName,
    currencyName: currencyName,
  );
}
