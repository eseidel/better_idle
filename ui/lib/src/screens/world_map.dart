import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/logic/redux_actions.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/cached_image.dart';
import 'package:ui/src/widgets/context_extensions.dart';
import 'package:ui/src/widgets/cost_row.dart';
import 'package:ui/src/widgets/description_text.dart';
import 'package:ui/src/widgets/quick_equip_dialog.dart';
import 'package:ui/src/widgets/requirements.dart';
import 'package:ui/src/widgets/style.dart';
import 'package:ui/src/widgets/world_map_view.dart';

/// Cartography's world map: the hex map above, the tapped hex's details
/// and the survey control below.
///
/// One tap on a hex selects it; its panel offers surveying (which queues
/// it and starts surveying) and travel, so most moves are two taps.
class WorldMapTab extends StatefulWidget {
  const WorldMapTab({super.key});

  @override
  State<WorldMapTab> createState() => _WorldMapTabState();
}

class _WorldMapTabState extends State<WorldMapTab> {
  /// One view per map: each keeps its own bounds and saved position.
  final Map<MelvorId, GlobalKey<WorldMapViewState>> _mapKeys = {};

  /// The selected hex on each map is remembered, so its panel is still open
  /// after a trip to the bank.
  static String _selectedKey(WorldMap map) =>
      'worldMapSelected.${map.id.toJson()}';

  HexCoord? _selectedOn(WorldMap map) {
    final saved = uiPreferences.getString(_selectedKey(map))?.split(',');
    if (saved == null || saved.length != 2) return null;
    final (q, r) = (int.tryParse(saved[0]), int.tryParse(saved[1]));
    return q == null || r == null ? null : HexCoord(q, r);
  }

  void _setSelected(WorldMap map, HexCoord? coord) => setState(
    () => uiPreferences.setString(
      _selectedKey(map),
      coord == null ? '' : '${coord.q},${coord.r}',
    ),
  );

  void _toggleSelected(WorldMap map, HexCoord coord) =>
      _setSelected(map, coord == _selectedOn(map) ? null : coord);

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final map = state.activeWorldMap;
    if (map == null) return const Center(child: Text('No world map'));
    final progress = state.worldMapProgress(map);
    final survey = state.registries.cartography.survey!;
    final surveying = state.isActionActive(survey);
    final selectedCoord = _selectedOn(map);
    final selected = selectedCoord == null ? null : map.hexAt(selectedCoord);
    final mapKey = _mapKeys.putIfAbsent(map.id, GlobalKey.new);

    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: WorldMapView(
                  key: mapKey,
                  picture: WorldMapPicture(
                    progress: progress,
                    sightRange: state.sightRange,
                    queued: [
                      ...state.cartography.surveyQueue,
                      ?state.cartography.exploration?.goal,
                    ],
                    discovered: state.cartography.map(map.id).discoveredPoints,
                    marked: {
                      for (final poi in map.pointsOfInterest)
                        if (state.isPoiMarked(map, poi)) poi.id,
                    },
                    level: state.skillState(Skill.cartography).skillLevel,
                    surveying: surveying ? state.nextSurveyHex(progress) : null,
                  ),
                  selected: selected,
                  onTapHex: (hex) => _toggleSelected(map, hex.coord),
                ),
              ),
              Positioned(
                right: 8,
                top: 8,
                child: Column(
                  children: [
                    IconButton.filledTonal(
                      tooltip: 'Find me',
                      icon: const Icon(Icons.my_location),
                      onPressed: () =>
                          mapKey.currentState?.centerOn(progress.position),
                    ),
                    IconButton.filledTonal(
                      tooltip: 'Places',
                      icon: const Icon(Icons.list),
                      onPressed: () async {
                        final poi = await _showPlaces(context, state, map);
                        if (poi == null || !mounted) return;
                        _setSelected(map, poi.coord);
                        mapKey.currentState?.centerOn(poi.coord);
                      },
                    ),
                    // Here rather than floating, where it would cover the
                    // survey control.
                    IconButton.filledTonal(
                      tooltip: 'Quick Equip',
                      icon: const Icon(Icons.shield),
                      onPressed: () =>
                          showQuickEquipDialog(context, Skill.cartography),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (selected != null) ...[
                _HexDetails(
                  progress: progress,
                  hex: selected,
                  onUsedPortal: (journey) {
                    _setSelected(map, null);
                    _showJourney(context, journey);
                  },
                ),
                const SizedBox(height: 8),
              ],
              _SurveyControl(
                survey: survey,
                surveying: surveying,
                progress: progress,
                onShowGoal: (goal) {
                  _setSelected(map, goal.coord);
                  mapKey.currentState?.centerOn(goal.coord);
                },
              ),
              const SizedBox(height: 4),
              _MapProgress(progress: progress),
            ],
          ),
        ),
      ],
    );
  }
}

/// Lists the discovered places of [map] and returns the one tapped.
Future<PointOfInterest?> _showPlaces(
  BuildContext context,
  GlobalState state,
  WorldMap map,
) => showModalBottomSheet<PointOfInterest>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.6,
    maxChildSize: 0.9,
    builder: (context, controller) =>
        _Places(state: state, map: map, controller: controller),
  ),
);

/// The discovered places: those with a bonus first, since they are what a
/// player looks for, then dig sites, ports and the rest, each by name.
class _Places extends StatelessWidget {
  const _Places({
    required this.state,
    required this.map,
    required this.controller,
  });

  final GlobalState state;
  final WorldMap map;
  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    final here = state.standingOnPoi;
    int rank(PointOfInterest poi) {
      if (poi.activeModifiers.modifiers.isNotEmpty) return 0;
      if (poi.type == PoiType.digSite) return 1;
      return poi.fastTravelGroupId != null || poi.type == PoiType.portal
          ? 2
          : 3;
    }

    String? about(PointOfInterest poi) {
      if (poi.activeModifiers.modifiers.isNotEmpty) {
        return state.registries.modifierMetadata
            .describeModifiers(
              poi.activeModifiers,
              numberMultiplier: state.numberMultiplier,
            )
            .join(', ');
      }
      if (poi.type == PoiType.digSite) return 'Dig site';
      if (poi.type == PoiType.portal) return 'Portal';
      return poi.fastTravelGroupId == null ? null : 'Port';
    }

    final places =
        [
          for (final poi in map.pointsOfInterest)
            if (state.isPoiDiscovered(map, poi)) poi,
        ]..sort((a, b) {
          final byRank = rank(a).compareTo(rank(b));
          return byRank != 0 ? byRank : a.name.compareTo(b.name);
        });
    return ListView(
      controller: controller,
      children: [
        ListTile(
          title: Text('Places', style: Theme.of(context).textTheme.titleMedium),
          trailing: Text('${places.length} / ${map.pointsOfInterest.length}'),
        ),
        for (final poi in places)
          ListTile(
            leading: CachedImage(assetPath: poi.media, size: 40),
            title: Text(poi.name),
            subtitle: switch (about(poi)) {
              final text? => Text(text),
              null => null,
            },
            trailing: poi == here ? const Text('Here') : null,
            onTap: () => Navigator.of(context).pop(poi),
          ),
      ],
    );
  }
}

/// How far the map is surveyed, then mastered, and the next mastery bonus.
class _MapProgress extends StatelessWidget {
  const _MapProgress({required this.progress});

  final WorldMapProgress progress;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final map = progress.map;
    final total = map.hexes.length;
    final muted = TextStyle(color: Style.textColorMuted);
    if (!progress.isMapSurveyed) {
      return Text(
        'Surveyed ${progress.fullySurveyedCount} / $total hexes. '
        'Survey them all to start hex mastery.',
        style: muted,
      );
    }
    final mastered = progress.masteredCount;
    final earned = state.cartography.bonuses.masteryBonusesEarnedOn(map.id);
    final next = map.masteryBonuses.skip(earned).firstOrNull;
    final reward = next == null
        ? null
        : [
            ...state.registries.modifierMetadata.describeModifiers(
              next.modifiers,
              numberMultiplier: state.numberMultiplier,
            ),
            for (final MapEntry(key: id, value: count) in next.items.entries)
              '$count ${state.registries.items.byId(id).name}',
            for (final id in next.petIds)
              'the ${state.registries.pets.byId(id).name} pet',
          ].join(', ');
    return Text(
      'Mastered $mastered / $total hexes.'
      '${next == null ? '' : ' At ${next.masteredHexes}: $reward.'}',
      style: muted,
    );
  }
}

/// How long the surveying left on [route] takes.
String _surveyTime(GlobalState state, ExplorationRoute route) =>
    compactDurationFromTicks(
      route.surveysLeft *
          state.meanDurationWithModifiers(state.registries.cartography.survey!),
    );

/// Starts or stops auto-survey, saying why it can't when it can't.
/// While exploring it says where to and how long is left.
class _SurveyControl extends StatelessWidget {
  const _SurveyControl({
    required this.survey,
    required this.surveying,
    required this.progress,
    required this.onShowGoal,
  });

  final SurveyAction survey;
  final bool surveying;
  final WorldMapProgress progress;

  /// Called with the exploration's goal when the player taps its name.
  final void Function(MapHex goal) onShowGoal;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final reason = surveying ? null : state.cannotStartReason(survey);
    final exploration = state.cartography.exploration;
    if (exploration != null && reason == null) {
      final goal = progress.map.hexes[exploration.goal];
      final route = state.explorationRoute(progress, goal);
      return Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => onShowGoal(goal),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${surveying ? 'Exploring to' : 'Paused exploring to'} '
                    '${state.hexName(progress.map, goal)}',
                  ),
                  if (route != null)
                    Text(
                      '${_surveyTime(state, route)} left',
                      style: TextStyle(color: Style.textColorMuted),
                    ),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Stop exploring',
            icon: const Icon(Icons.close),
            onPressed: () => context.dispatch(StopExploringAction()),
          ),
          FilledButton(
            onPressed: () =>
                context.dispatch(ToggleActionAction(action: survey)),
            child: Text(surveying ? 'Pause' : 'Resume'),
          ),
        ],
      );
    }
    return Row(
      children: [
        Expanded(
          child: Text(
            reason ??
                (surveying
                    ? state.cartography.surveyQueue.isEmpty
                          ? 'Surveying outward from you…'
                          : 'Surveying the hexes you chose, then outward…'
                    : 'Survey hex after hex, outward from you.'),
            style: TextStyle(
              color: reason == null ? null : Style.textColorMuted,
            ),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: surveying || reason == null
              ? () => context.dispatch(ToggleActionAction(action: survey))
              : null,
          child: Text(surveying ? 'Stop' : 'Auto-survey'),
        ),
      ],
    );
  }
}

/// The selected hex: what is known of it and what can be done there.
class _HexDetails extends StatelessWidget {
  const _HexDetails({
    required this.progress,
    required this.hex,
    required this.onUsedPortal,
  });

  final WorldMapProgress progress;
  final MapHex hex;

  /// Called after a portal takes the player to another map, where this
  /// hex means nothing.
  final void Function(Journey journey) onUsedPortal;

  @override
  Widget build(BuildContext context) {
    final state = context.state;
    final map = progress.map;
    final poi = map.poiAt(hex.coord);
    final discovered = poi != null && state.isPoiDiscovered(map, poi);
    final fullySurveyed = progress.isFullySurveyed(hex);
    final marked = poi != null && state.isPoiMarked(map, poi);
    // What a marked point gives shows once its hex is surveyed.
    final showPoi = marked && (discovered || fullySurveyed);
    final title = showPoi && !discovered
        ? '${poi.name} (undiscovered)'
        : state.hexName(map, hex);
    final level = progress.level(hex);
    final maxLevel = progress.maxLevel(hex);
    final xp = progress.xp(hex);
    final nextXp = surveyXpForLevel[(level + 1).clamp(0, maxLevel)];
    final unmet = [
      for (final requirement in hex.requirements)
        if (!requirement.isMet(state)) requirement,
    ];
    final queued = state.cartography.surveyQueue.contains(hex.index);
    final surveyReason = state.cannotSurveyReason(progress, hex);
    final here = hex.coord == progress.position;
    final exploring = state.cartography.exploration?.goal == hex.index;
    final route = here || fullySurveyed || unmet.isNotEmpty || exploring
        ? null
        : state.explorationRoute(progress, hex);
    final exploreReason = here || fullySurveyed || unmet.isNotEmpty || exploring
        ? null
        : state.cannotExploreReason(progress, hex, route);
    final travelReason = state.cannotTravelReason(progress, hex);
    final path = here ? null : state.travelPath(progress, hex);
    final portalDestination =
        poi == null || state.cannotUsePortalReason(map, poi) != null
        ? null
        : state.registries.cartography.worldMapById(poi.destinationMapId!);
    final discoverReason = poi == null || !here
        ? null
        : state.cannotDiscoverReason(progress, poi);
    final metadata = state.registries.modifierMetadata;
    String describe(ModifierDataSet modifiers) => metadata
        .describeModifiers(modifiers, numberMultiplier: state.numberMultiplier)
        .join(', ');
    final muted = TextStyle(color: Style.textColorMuted);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (poi != null && discovered) ...[
              CachedImage(assetPath: poi.media, size: 56),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  if (poi != null && discovered && poi.description.isNotEmpty)
                    Text.rich(descriptionSpan(poi.description), style: muted),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Text('Survey $level / $maxLevel'),
            const SizedBox(width: 12),
            Expanded(
              child: LinearProgressIndicator(
                value: level >= maxLevel || nextXp == 0 ? 1 : xp / nextXp,
              ),
            ),
          ],
        ),
        if (showPoi && poi.activeModifiers.modifiers.isNotEmpty)
          Text('While here: ${describe(poi.activeModifiers)}'),
        if (showPoi && poi.discoveryModifierMoves > 0)
          Text(
            'On discovery, for ${poi.discoveryModifierMoves} moves: '
            '${describe(poi.discoveryModifiers)}',
            style: discovered ? muted : null,
          ),
        if (unmet.isNotEmpty)
          UnmetRequirements(requirements: unmet, registries: state.registries),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (route != null) ...[
              FilledButton(
                onPressed: exploreReason == null
                    ? () => context.dispatch(
                        ExploreAction(
                          hex: hex,
                          onJourney: (journey) =>
                              _showJourney(context, journey),
                        ),
                      )
                    : null,
                child: const Text('Explore'),
              ),
              Text('${_surveyTime(state, route)}, up to'),
              CostRow.fromItemCurrencyCosts(route.cost, state),
            ],
            // A hex out of reach is explored to, not surveyed.
            if (!progress.isMaxLevel(hex) &&
                (queued || fullySurveyed || surveyReason == null))
              OutlinedButton(
                onPressed: queued || unmet.isEmpty
                    ? () => context.dispatch(ToggleSurveyQueueAction(hex: hex))
                    : null,
                child: Text(queued ? 'Dequeue' : 'Survey'),
              ),
            if (!here && fullySurveyed) ...[
              FilledButton(
                onPressed: travelReason == null
                    ? () => context.dispatch(
                        TravelAction(
                          hex: hex,
                          onJourney: (journey) =>
                              _showJourney(context, journey),
                        ),
                      )
                    : null,
                child: const Text('Travel'),
              ),
              if (path != null)
                CostRow.fromItemCurrencyCosts(
                  state.travelCost(progress, path),
                  state,
                ),
            ],
            if (poi != null && portalDestination != null)
              FilledButton(
                onPressed: () => context.dispatch(
                  UsePortalAction(
                    map: map,
                    portal: poi,
                    onJourney: onUsedPortal,
                  ),
                ),
                child: Text('Go to ${portalDestination.name}'),
              ),
            if (poi != null && here && !discovered)
              FilledButton(
                onPressed: discoverReason == null
                    ? () => context.dispatch(
                        DiscoverPoiAction(map: map, poi: poi),
                      )
                    : null,
                child: const Text('Discover'),
              ),
          ],
        ),
        if (exploreReason ?? (fullySurveyed ? surveyReason : null)
            case final reason? when !progress.isMaxLevel(hex) && !queued)
          Text(reason, style: muted),
        if (discoverReason != null) Text(discoverReason, style: muted),
      ],
    );
  }
}

/// Tells the player what a journey met and found.
void _showJourney(BuildContext context, Journey journey) {
  final event = journey.event;
  final discovered = journey.discovered;
  if (event == null && discovered == null) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    String describe(ModifierDataSet modifiers) => context
        .state
        .registries
        .modifierMetadata
        .describeModifiers(
          modifiers,
          numberMultiplier: context.state.numberMultiplier,
        )
        .join(', ');
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(discovered == null ? 'On the way' : discovered.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (discovered != null) Text('You discovered ${discovered.name}.'),
            if (event != null) ...[
              if (discovered != null) const SizedBox(height: 12),
              Text(event.description),
              if (event.tempModifiers.modifiers.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Until your next journey: ${describe(event.tempModifiers)}',
                ),
              ],
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  });
}
