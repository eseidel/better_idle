import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/screens/township_resources.dart';
import 'package:ui/src/services/display_settings.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/remembered_view.dart';
import 'package:ui/src/widgets/style.dart';

/// The town at a glance: what to build next, where each stat comes from,
/// each resource's production, how far each biome is built and the next
/// worship checkpoint. Melvor spreads these over tooltips and several
/// screens; here they are one scrolling page whose sections remember
/// whether they are open.
class TownshipSummaryView extends StatefulWidget {
  const TownshipSummaryView({required this.state, super.key});

  final GlobalState state;

  @override
  State<TownshipSummaryView> createState() => _TownshipSummaryViewState();
}

/// The sections of the summary, in order.
enum SummarySection {
  buildNext('Build next'),
  stats('Town stats'),
  resources('Resources'),
  biomes('Biomes'),
  worship('Worship and season');

  const SummarySection(this.title);

  final String title;
}

class _TownshipSummaryViewState extends State<TownshipSummaryView> {
  final _collapsed = CollapsedSections(
    preferenceKey: 'townshipSummaryCollapsed',
  );

  @override
  void dispose() {
    _collapsed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final report = TownshipReport.of(widget.state);
    return RememberedScroll(
      preferenceKey: 'townshipSummaryScroll',
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          for (final section in SummarySection.values)
            _Section(
              title: section.title,
              collapsed: _collapsed.isCollapsed(section.name),
              onToggle: () => setState(() => _collapsed.toggle(section.name)),
              child: switch (section) {
                SummarySection.buildNext => _BuildNext(
                  state: widget.state,
                  report: report,
                ),
                SummarySection.stats => _Stats(report: report),
                SummarySection.resources => _Resources(report: report),
                SummarySection.biomes => _Biomes(report: report),
                SummarySection.worship => _Worship(state: widget.state),
              },
            ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.collapsed,
    required this.onToggle,
    required this.child,
  });

  final String title;
  final bool collapsed;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Icon(collapsed ? Icons.expand_more : Icons.expand_less),
                ],
              ),
            ),
          ),
          if (!collapsed)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: child,
            ),
        ],
      ),
    );
  }
}

/// What one more copy of each building adds, best first, with a one-tap
/// build, and what repairing would restore.
class _BuildNext extends StatelessWidget {
  const _BuildNext({required this.state, required this.report});

  final GlobalState state;
  final TownshipReport report;

  @override
  Widget build(BuildContext context) {
    final township = state.township;
    final repair = report.population.repairGain.floor();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Citizens are your Township XP and taxes each update.',
          style: TextStyle(fontSize: 12, color: Style.textColorSecondary),
        ),
        if (repair > 0) ...[
          const SizedBox(height: 8),
          _AdviceRow(
            icon: Icons.build,
            text:
                'Repairing restores ${preciseNumberString(repair)} housing '
                'lost to damage.',
            action: state.canAffordAllTownshipRepairs()
                ? TextButton(
                    onPressed: () =>
                        context.dispatch(RepairAllTownshipBuildingsAction()),
                    child: const Text('Repair All'),
                  )
                : null,
          ),
        ],
        if (report.suggestions.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Nothing left to build that adds citizens.'),
          ),
        for (final suggestion in report.suggestions)
          _SuggestionRow(
            suggestion: suggestion,
            biomeName:
                township.registry.biomeById(suggestion.biomeId)?.name ?? '',
            name: township.registry.buildingDisplayName(
              suggestion.building,
              township.selectedDeity,
            ),
          ),
      ],
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({
    required this.suggestion,
    required this.name,
    required this.biomeName,
  });

  final BuildSuggestion suggestion;
  final String name;
  final String biomeName;

  @override
  Widget build(BuildContext context) {
    final happiness = suggestion.happinessGain;
    final gain = preciseNumberString(suggestion.populationGain);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          if (suggestion.building.media != null)
            CachedImage(assetPath: suggestion.building.media, size: 32)
          else
            const Icon(Icons.home, size: 32),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$name ($biomeName)'),
                Text(
                  [
                    '+$gain citizens',
                    if (happiness != 0) '${_signed(happiness)}% happiness',
                  ].join(', '),
                  style: const TextStyle(
                    fontSize: 12,
                    color: Style.successColor,
                  ),
                ),
              ],
            ),
          ),
          if (suggestion.affordable)
            ElevatedButton(
              onPressed: () => context.dispatch(
                BuildTownshipBuildingAction(
                  biomeId: suggestion.biomeId,
                  buildingId: suggestion.building.id,
                ),
              ),
              child: const Text('Build'),
            )
          else
            const Text(
              'Needs resources',
              style: TextStyle(fontSize: 12, color: Style.textColorSecondary),
            ),
        ],
      ),
    );
  }
}

class _AdviceRow extends StatelessWidget {
  const _AdviceRow({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: Colors.orange),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        ?action,
      ],
    );
  }
}

/// Each stat with what adds to and takes from it.
class _Stats extends StatelessWidget {
  const _Stats({required this.report});

  final TownshipReport report;

  @override
  Widget build(BuildContext context) {
    final stats = report.stats;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _StatBlock(
          title: 'Citizens',
          value: preciseNumberString(stats.effectivePopulation),
          breakdown: report.population,
        ),
        _StatBlock(
          title: 'Happiness',
          value: '${_signed(stats.happiness)}%',
          breakdown: report.happiness,
          suffix: '%',
        ),
        _StatBlock(
          title: 'Education',
          value: '${_signed(stats.education)}%',
          breakdown: report.education,
          suffix: '%',
        ),
        _StatBlock(
          title: 'Storage',
          value: preciseNumberString(stats.storage),
          breakdown: report.storage,
        ),
        const SizedBox(height: 8),
        Text(
          'Taxes: ${stats.taxRate}% of ${TownshipStats.gpPerCitizen} GP per '
          'citizen, ${preciseNumberString(stats.gpPerUpdate)} GP per update',
          style: const TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}

class _StatBlock extends StatelessWidget {
  const _StatBlock({
    required this.title,
    required this.value,
    required this.breakdown,
    this.suffix = '',
  });

  final String title;
  final String value;
  final StatBreakdown breakdown;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final worst = breakdown.worstSource;
    final repair = breakdown.repairGain;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
            ],
          ),
          for (final source in breakdown.sources)
            _SourceRow(source: source, suffix: suffix),
          if (repair.abs() >= 0.5)
            Text(
              'Damage costs ${_signed(-repair)}$suffix; repair to restore it.',
              style: const TextStyle(fontSize: 12, color: Colors.orange),
            ),
          if (worst != null)
            Text(
              'Lowest: ${worst.label}',
              style: const TextStyle(fontSize: 12, color: Style.errorColor),
            ),
        ],
      ),
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({required this.source, this.suffix = ''});

  final StatSource source;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final color = source.value < 0
        ? Style.errorColor
        : Style.textColorSecondary;
    return Padding(
      padding: const EdgeInsets.only(left: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              source.label,
              style: TextStyle(fontSize: 12, color: color),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            '${_signed(source.value)}$suffix',
            style: TextStyle(fontSize: 12, color: color),
          ),
        ],
      ),
    );
  }
}

/// Each resource: stock against its cap, rate, when it fills, and its
/// producers. Tapping one opens its manager.
class _Resources extends StatelessWidget {
  const _Resources({required this.report});

  final TownshipReport report;

  @override
  Widget build(BuildContext context) {
    if (report.resources.isEmpty) {
      return const Text('Build production buildings to gather resources.');
    }
    final resourceIds = [for (final r in report.resources) r.resource.id];
    return Column(
      children: [
        for (final resource in report.resources)
          Tooltip(
            message: 'Manage ${resource.resource.name}',
            child: InkWell(
              onTap: () => showTownshipResourceDialog(
                context,
                resource.resource.id,
                resourceIds: resourceIds,
              ),
              child: _ResourceBlock(resource: resource),
            ),
          ),
      ],
    );
  }
}

class _ResourceBlock extends StatelessWidget {
  const _ResourceBlock({required this.resource});

  final ResourceBreakdown resource;

  @override
  Widget build(BuildContext context) {
    final hours = resource.hoursUntilFull;
    final full = switch (hours) {
      null => '',
      0 => 'Full',
      _ => 'Full in ${approximateDuration(_hours(hours))}',
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (resource.resource.media != null)
                CachedImage(assetPath: resource.resource.media, size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  resource.resource.name,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              Text(
                '${formatCount(resource.stored)} / '
                '${formatCount(resource.maxAmount)}',
              ),
              const SizedBox(width: 6),
              const Icon(
                townshipManageIcon,
                size: 16,
                color: Style.textColorSecondary,
              ),
            ],
          ),
          Text(
            [
              '+${formatCount(resource.perHour.round())}/hr',
              if (resource.bonusPercent != 0)
                '(${_signed(resource.bonusPercent)}% bonus)',
              if (full.isNotEmpty) full,
            ].join(' '),
            style: TextStyle(
              fontSize: 12,
              color: hours == 0 ? Colors.orange : Style.textColorSecondary,
            ),
          ),
          for (final producer in resource.producers)
            _SourceRow(source: producer),
        ],
      ),
    );
  }

  static Duration _hours(double hours) =>
      Duration(minutes: (hours * 60).ceil());
}

/// How far each biome is built, and why a locked one is locked.
class _Biomes extends StatelessWidget {
  const _Biomes({required this.report});

  final TownshipReport report;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final progress in report.biomes)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(progress.biome.name)),
                    Text(
                      progress.lockReason ??
                          '${progress.built} / ${progress.capacity}',
                      style: TextStyle(
                        fontSize: 12,
                        color: progress.lockReason == null
                            ? Style.textColorSecondary
                            : Style.unmetRequirementColor,
                      ),
                    ),
                  ],
                ),
                if (progress.lockReason == null)
                  LinearProgressIndicator(value: progress.fraction),
              ],
            ),
          ),
      ],
    );
  }
}

/// Worship, its next checkpoint, and the season.
class _Worship extends StatelessWidget {
  const _Worship({required this.state});

  final GlobalState state;

  @override
  Widget build(BuildContext context) {
    final township = state.township;
    final deity = township.selectedDeity;
    final percent = township.worshipPercent;
    final next = TownshipDeity.checkpointThresholds
        .where((threshold) => threshold > percent)
        .firstOrNull;
    final season = township.season;
    final registry = township.registry;
    final nextLines = deity == null || next == null
        ? const <String>[]
        : deity
              .describeModifiers((id) => registry.biomeById(id)?.name ?? '')
              .where((line) => line.startsWith('At ${next.toInt()}%'))
              .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${deity?.name ?? 'No deity'}: '
          '${percentValueToString(percent)} worship',
        ),
        if (next != null)
          Text(
            'Next checkpoint at ${next.toInt()}% '
            '(${township.worship} / ${TownshipState.maxWorship})',
            style: const TextStyle(fontSize: 12),
          ),
        for (final line in nextLines)
          Text(
            line,
            style: const TextStyle(fontSize: 12, color: Style.successColor),
          ),
        if (season != null) ...[
          const SizedBox(height: 8),
          Text(
            '${season.name}, '
            '${compactDurationFromTicks(township.seasonTicksRemaining)} left',
          ),
        ],
      ],
    );
  }
}

String _signed(double value) {
  final rounded = (value * 10).round() / 10;
  final text = rounded == rounded.roundToDouble()
      ? preciseNumberString(rounded.round().abs())
      : rounded.abs().toStringAsFixed(1);
  return rounded < 0 ? '-$text' : '+$text';
}
