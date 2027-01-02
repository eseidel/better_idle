import 'package:logic/logic.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui/src/screens/township.dart';
import 'package:ui/src/services/ui_preferences.dart';
import 'package:ui/src/widgets/cached_image.dart';

/// Something buildings give the town, to filter them by.
@immutable
class BuildingBenefit {
  BuildingBenefit._stat(TownshipStat stat, this._givenBy)
    : id = stat.name,
      label = stat.label,
      assetPath = stat.assetPath;

  BuildingBenefit._resource(TownshipResource resource)
    : id = resource.id.toJson(),
      label = resource.name,
      assetPath = resource.media,
      _givenBy = ((_, provides) => (provides.production[resource.id] ?? 0) > 0);

  /// Buildings that only change the town's rates, such as the Town Hall.
  BuildingBenefit._other()
    : id = 'other',
      label = 'Other',
      assetPath = null,
      _givenBy = ((building, _) =>
          building.modifiers.modifiers.isNotEmpty ||
          building.conditionalModifiers.isNotEmpty);

  /// What the choice is saved as.
  final String id;
  final String label;
  final String? assetPath;

  String get tooltip => assetPath == null
      ? 'Buildings with other effects'
      : 'Buildings that give ${label.toLowerCase()}';

  final bool Function(TownshipBuilding, BuildingBiomeData) _givenBy;

  /// Whether [building] gives this when built in [biomeId].
  bool isGivenBy(TownshipBuilding building, MelvorId biomeId) {
    final provides = building.dataForBiome(biomeId);
    return provides != null && _givenBy(building, provides);
  }

  /// Everything a building of [registry] gives.
  static List<BuildingBenefit> allIn(TownshipRegistry registry) => [
    for (final benefit in [
      BuildingBenefit._stat(
        TownshipStat.population,
        (_, provides) => provides.population > 0,
      ),
      BuildingBenefit._stat(
        TownshipStat.happiness,
        (_, provides) => provides.happiness > 0,
      ),
      BuildingBenefit._stat(
        TownshipStat.education,
        (_, provides) => provides.education > 0,
      ),
      BuildingBenefit._stat(
        TownshipStat.storage,
        (_, provides) => provides.storage > 0,
      ),
      BuildingBenefit._stat(
        TownshipStat.worship,
        (_, provides) => provides.worship > 0,
      ),
      BuildingBenefit._stat(
        TownshipStat.soulStorage,
        (_, provides) => provides.soulStorage > 0,
      ),
      BuildingBenefit._stat(
        TownshipStat.fortification,
        (_, provides) => provides.fortification > 0,
      ),
      for (final resource in registry.resources)
        BuildingBenefit._resource(resource),
      BuildingBenefit._other(),
    ])
      if (registry.biomes.any(
        (biome) => registry
            .buildingsForBiome(biome.id)
            .any((building) => benefit.isGivenBy(building, biome.id)),
      ))
        benefit,
  ];
}

/// Which buildings the Town tab shows, remembered between visits.
@immutable
class BuildingFilter {
  const BuildingFilter({this.affordableOnly = false, this.benefitId});

  /// The filter last [save]d.
  factory BuildingFilter.saved() {
    final benefitId = uiPreferences.getString(_benefitKey);
    return BuildingFilter(
      affordableOnly: uiPreferences.getBool(_affordableKey) ?? false,
      benefitId: benefitId == null || benefitId.isEmpty ? null : benefitId,
    );
  }

  static const _affordableKey = 'townshipAffordableOnly';
  static const _benefitKey = 'townshipBuildingBenefit';

  /// Hides buildings that can't be built or repaired now.
  final bool affordableOnly;

  /// The [BuildingBenefit.id] buildings must give, or null for any.
  final String? benefitId;

  void save() {
    uiPreferences
      ..setBool(_affordableKey, value: affordableOnly)
      ..setString(_benefitKey, benefitId ?? '');
  }
}

/// Picks the [BuildingFilter]: one tap each, and a second tap clears it.
class BuildingFilterChips extends StatelessWidget {
  const BuildingFilterChips({
    required this.benefits,
    required this.filter,
    required this.onChanged,
    super.key,
  });

  final List<BuildingBenefit> benefits;
  final BuildingFilter filter;
  final ValueChanged<BuildingFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    // A phone has room for the names of only a few: the rest are icons.
    final showNames = MediaQuery.sizeOf(context).width >= 900;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        FilterChip(
          label: const Text('Affordable'),
          selected: filter.affordableOnly,
          visualDensity: VisualDensity.compact,
          onSelected: (on) => onChanged(
            BuildingFilter(affordableOnly: on, benefitId: filter.benefitId),
          ),
        ),
        for (final benefit in benefits)
          _chip(
            benefit,
            showName:
                showNames ||
                benefit.assetPath == null ||
                benefit.id == filter.benefitId,
          ),
      ],
    );
  }

  Widget _chip(BuildingBenefit benefit, {required bool showName}) {
    final image = CachedImage(assetPath: benefit.assetPath, size: 18);
    return FilterChip(
      avatar: showName && benefit.assetPath != null ? image : null,
      label: showName
          ? Text(benefit.label)
          : Semantics(label: benefit.label, child: image),
      tooltip: benefit.tooltip,
      selected: benefit.id == filter.benefitId,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      onSelected: (on) => onChanged(
        BuildingFilter(
          affordableOnly: filter.affordableOnly,
          benefitId: on ? benefit.id : null,
        ),
      ),
    );
  }
}
