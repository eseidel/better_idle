import 'dart:math';

import 'package:collection/collection.dart';
import 'package:logic/src/data/archaeology.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/json.dart';
import 'package:meta/meta.dart';

/// The quality tiers a dig site map is upgraded through
/// (`DigSiteMap.tiers` in cartography.js).
enum MapTier {
  poor('Poor', upgradeActions: 0, refinementSlots: 1),
  fine('Fine', upgradeActions: 1920, refinementSlots: 2),
  excellent('Excellent', upgradeActions: 3840, refinementSlots: 3),
  perfect('Perfect', upgradeActions: 5760, refinementSlots: 6);

  const MapTier(
    this.label, {
    required this.upgradeActions,
    required this.refinementSlots,
  });

  final String label;

  /// Total upgrade actions a map needs to reach this tier.
  final int upgradeActions;

  /// How many refinements a map of this tier can hold.
  final int refinementSlots;

  /// The tier a map with [upgradeActions] has reached.
  static MapTier forUpgradeActions(int upgradeActions) =>
      values.lastWhere((t) => upgradeActions >= t.upgradeActions);

  /// The tier after this one, or null at [perfect].
  MapTier? get next => index + 1 < values.length ? values[index + 1] : null;
}

/// Numbers that shape a new map and each tier it gains
/// (`DigSiteMap.CHARGES_PER_TIER`, `ARTEFACT_VALUE_PER_TIER`,
/// `BASE_ARTEFACT_VALUES`).
abstract final class DigSiteMapRolls {
  /// Excavation charges a map gains when made and at each new tier.
  static const minCharges = 2000;
  static const maxCharges = 4000;

  /// How much each artefact value drops at each new tier.
  static const minValueDrop = 13;
  static const maxValueDrop = 23;

  /// Each artefact value of a new map.
  static const baseArtefactValue = 69;

  /// Rolls the charges for a new map or tier: 2000 to 4000, scaled by the
  /// mapUpgradeActions modifier ([chargeBonusPercent]).
  static int rollCharges(Random random, {int chargeBonusPercent = 0}) {
    final base = minCharges + random.nextInt(maxCharges - minCharges + 1);
    return max(0, (base * (1 + chargeBonusPercent / 100)).floor());
  }

  static int rollValueDrop(Random random) =>
      minValueDrop + random.nextInt(maxValueDrop - minValueDrop + 1);
}

/// A map of one dig site: made with Cartography, its charges spent by
/// Archaeology.
///
/// Lower artefact values make artefacts of that size likelier to be found;
/// upgrading the map's tier lowers them and adds charges, and refining it
/// adds a chosen modifier per slot.
@immutable
class DigSiteMap {
  const DigSiteMap({
    required this.charges,
    required this.artefactValues,
    this.upgradeActions = 0,
    this.refinements = const [],
  });

  /// A newly made map: a roll of charges and base artefact values.
  factory DigSiteMap.create(Random random, {int chargeBonusPercent = 0}) =>
      DigSiteMap(
        charges: DigSiteMapRolls.rollCharges(
          random,
          chargeBonusPercent: chargeBonusPercent,
        ),
        artefactValues: {
          for (final size in ArtefactSize.values)
            size: DigSiteMapRolls.baseArtefactValue,
        },
      );

  /// A map of [tier] with the average of its rolls: the free map that
  /// discovering a dig site gives (`DigSiteMap.createAverageMap`).
  factory DigSiteMap.average(MapTier tier) {
    final valueDrop =
        ((DigSiteMapRolls.minValueDrop + DigSiteMapRolls.maxValueDrop) *
                tier.index /
                2)
            .round();
    return DigSiteMap(
      charges:
          ((DigSiteMapRolls.minCharges + DigSiteMapRolls.maxCharges) *
                  (tier.index + 1) /
                  2)
              .round(),
      upgradeActions: tier.upgradeActions,
      artefactValues: {
        for (final size in ArtefactSize.values)
          size: DigSiteMapRolls.baseArtefactValue - valueDrop,
      },
    );
  }

  factory DigSiteMap.fromJson(Map<String, dynamic> json) {
    final values = (json['artefactValues'] as List<dynamic>).cast<int>();
    return DigSiteMap(
      charges: json['charges'] as int,
      upgradeActions: json['upgradeActions'] as int? ?? 0,
      artefactValues: {
        for (final size in ArtefactSize.values) size: values[size.index],
      },
      refinements:
          (json['refinements'] as List<dynamic>?)?.cast<int>() ?? const [],
    );
  }

  /// Excavations left before the map is used up.
  final int charges;

  /// Upgrade actions done on the map, which set its [tier].
  final int upgradeActions;

  /// Each artefact size's value on this map; at least 1.
  final Map<ArtefactSize, int> artefactValues;

  /// The refinement chosen in each filled slot, as an index into that
  /// slot's `CartographyRegistry.refinementChoices`.
  final List<int> refinements;

  MapTier get tier => MapTier.forUpgradeActions(upgradeActions);

  bool get atMaxTier => tier.next == null;

  /// Upgrade actions needed for the next tier (the current tier's at max).
  int get nextTierUpgradeActions => (tier.next ?? tier).upgradeActions;

  /// Whether the map's tier has an empty refinement slot.
  bool get hasOpenRefinementSlot => refinements.length < tier.refinementSlots;

  DigSiteMap _copyWith({
    int? charges,
    int? upgradeActions,
    Map<ArtefactSize, int>? artefactValues,
    List<int>? refinements,
  }) => DigSiteMap(
    charges: charges ?? this.charges,
    upgradeActions: upgradeActions ?? this.upgradeActions,
    artefactValues: artefactValues ?? this.artefactValues,
    refinements: refinements ?? this.refinements,
  );

  /// The map with one fewer charge.
  DigSiteMap usingCharge() => _copyWith(charges: charges - 1);

  /// The map after one more upgrade action (`DigSiteMap.addUpgradeAction`).
  /// Reaching a new tier adds charges and lowers every artefact value.
  DigSiteMap upgraded(Random random, {int chargeBonusPercent = 0}) {
    if (atMaxTier) return this;
    final actions = upgradeActions + 1;
    if (actions < tier.next!.upgradeActions) {
      return _copyWith(upgradeActions: actions);
    }
    return _copyWith(
      charges:
          charges +
          DigSiteMapRolls.rollCharges(
            random,
            chargeBonusPercent: chargeBonusPercent,
          ),
      upgradeActions: actions,
      artefactValues: {
        for (final MapEntry(:key, :value) in artefactValues.entries)
          key: max(1, value - DigSiteMapRolls.rollValueDrop(random)),
      },
    );
  }

  /// The map with [choice] in its next refinement slot, plus the charges
  /// and artefact value changes the refinement makes at once
  /// (`selectRefinementOnClick`).
  DigSiteMap refined(
    int choice, {
    int addedCharges = 0,
    Map<ArtefactSize, int> valueChanges = const {},
  }) => _copyWith(
    charges: charges + addedCharges,
    artefactValues: {
      for (final MapEntry(:key, :value) in artefactValues.entries)
        key: max(1, value + (valueChanges[key] ?? 0)),
    },
    refinements: [...refinements, choice],
  );

  Map<String, dynamic> toJson() => {
    'charges': charges,
    if (upgradeActions > 0) 'upgradeActions': upgradeActions,
    'artefactValues': [
      for (final size in ArtefactSize.values) artefactValues[size],
    ],
    if (refinements.isNotEmpty) 'refinements': refinements,
  };

  @override
  bool operator ==(Object other) =>
      other is DigSiteMap &&
      other.charges == charges &&
      other.upgradeActions == upgradeActions &&
      ArtefactSize.values.every(
        (s) => other.artefactValues[s] == artefactValues[s],
      ) &&
      const ListEquality<int>().equals(other.refinements, refinements);

  @override
  int get hashCode => Object.hash(
    charges,
    upgradeActions,
    Object.hashAll(ArtefactSize.values.map((s) => artefactValues[s])),
    Object.hashAll(refinements),
  );
}

/// The player's maps and tool choice at one dig site.
@immutable
class DigSiteState {
  const DigSiteState({
    this.maps = const [],
    this.selectedMapIndex,
    this.selectedTools = const {},
    this.upgradeMapIndex,
  });

  factory DigSiteState.fromJson(Map<String, dynamic> json) {
    final maps = [
      for (final map in json['maps'] as List<dynamic>? ?? const [])
        DigSiteMap.fromJson(map as Map<String, dynamic>),
    ];
    int? index(String key) {
      final value = json[key] as int?;
      return value != null && value < maps.length ? value : null;
    }

    return DigSiteState(
      maps: maps,
      selectedMapIndex: index('selectedMapIndex'),
      upgradeMapIndex: index('upgradeMapIndex'),
      selectedTools: {
        for (final name in json['selectedTools'] as List<dynamic>? ?? const [])
          ArtefactSize.fromJson(name as String),
      },
    );
  }

  static const empty = DigSiteState();

  /// The site's maps, at most `1 + digSiteMapSlots`.
  final List<DigSiteMap> maps;

  /// The map excavations spend, or null when none is chosen.
  final int? selectedMapIndex;

  /// The tools excavations pick from. Remembered across sessions.
  final Set<ArtefactSize> selectedTools;

  /// The map Cartography upgrades when chosen apart from [selectedMapIndex]
  /// (Melvor's `selectedUpgradeIndex`); see [upgradeMap].
  final int? upgradeMapIndex;

  DigSiteMap? get selectedMap =>
      selectedMapIndex == null ? null : maps[selectedMapIndex!];

  /// Which map Cartography upgrades: the one chosen for upgrading, else the
  /// one being excavated, so a player with one map never has to pick.
  int? get effectiveUpgradeMapIndex => upgradeMapIndex ?? selectedMapIndex;

  /// The map Cartography upgrades, or null with none.
  DigSiteMap? get upgradeMap {
    final index = effectiveUpgradeMapIndex;
    return index == null ? null : maps[index];
  }

  bool get isEmpty => maps.isEmpty && selectedTools.isEmpty;

  DigSiteState _copyWith({
    List<DigSiteMap>? maps,
    int? Function()? selectedMapIndex,
    Set<ArtefactSize>? selectedTools,
    int? Function()? upgradeMapIndex,
  }) => DigSiteState(
    maps: maps ?? this.maps,
    selectedMapIndex: selectedMapIndex != null
        ? selectedMapIndex()
        : this.selectedMapIndex,
    selectedTools: selectedTools ?? this.selectedTools,
    upgradeMapIndex: upgradeMapIndex != null
        ? upgradeMapIndex()
        : this.upgradeMapIndex,
  );

  /// This state with [map] added; the first map is selected for use.
  DigSiteState withMap(DigSiteMap map) => _copyWith(
    maps: [...maps, map],
    selectedMapIndex: () => selectedMapIndex ?? maps.length,
  );

  /// This state with [index] the map excavations spend.
  DigSiteState selectingMap(int index) {
    RangeError.checkValidIndex(index, maps, 'index');
    return _copyWith(selectedMapIndex: () => index);
  }

  /// This state with [index] the map Cartography upgrades.
  DigSiteState selectingUpgradeMap(int index) {
    RangeError.checkValidIndex(index, maps, 'index');
    return _copyWith(upgradeMapIndex: () => index);
  }

  /// This state with [size]'s tool toggled.
  DigSiteState togglingTool(ArtefactSize size) => _copyWith(
    selectedTools: selectedTools.contains(size)
        ? ({...selectedTools}..remove(size))
        : {...selectedTools, size},
  );

  /// This state with the map at [index] replaced by [map]. A map with no
  /// charges left is discarded (`destroyDigSiteMap`): the excavation choice
  /// moves to the first map left and the upgrade choice is cleared.
  DigSiteState replacingMap(int index, DigSiteMap map) {
    if (map.charges > 0) return _copyWith(maps: [...maps]..[index] = map);
    final remaining = [...maps]..removeAt(index);
    int? shifted(int? chosen, {required int? whenRemoved}) {
      if (chosen == null || remaining.isEmpty) return null;
      if (chosen == index) return whenRemoved;
      return chosen > index ? chosen - 1 : chosen;
    }

    return _copyWith(
      maps: remaining,
      selectedMapIndex: () => shifted(selectedMapIndex, whenRemoved: 0),
      upgradeMapIndex: () => shifted(upgradeMapIndex, whenRemoved: null),
    );
  }

  Map<String, dynamic> toJson() => {
    if (maps.isNotEmpty) 'maps': [for (final map in maps) map.toJson()],
    if (selectedMapIndex != null) 'selectedMapIndex': selectedMapIndex,
    if (upgradeMapIndex != null) 'upgradeMapIndex': upgradeMapIndex,
    if (selectedTools.isNotEmpty)
      'selectedTools': [
        for (final size in ArtefactSize.values)
          if (selectedTools.contains(size)) size.jsonName,
      ],
  };
}

/// Archaeology's persistent state: maps and tools per dig site, and the
/// artefacts donated to the museum.
@immutable
class ArchaeologyState {
  const ArchaeologyState({
    this.digSites = const {},
    this.donatedArtefacts = const {},
  });

  const ArchaeologyState.empty() : this();

  factory ArchaeologyState.fromJson(Map<String, dynamic> json) {
    return ArchaeologyState(
      digSites:
          maybeMap(
            json['digSites'],
            toKey: MelvorId.fromJson,
            toValue: (value) =>
                DigSiteState.fromJson(value as Map<String, dynamic>),
          ) ??
          const {},
      donatedArtefacts: {
        for (final id in json['donatedArtefacts'] as List<dynamic>? ?? const [])
          MelvorId.fromJson(id as String),
      },
    );
  }

  static ArchaeologyState? maybeFromJson(dynamic json) => json == null
      ? null
      : ArchaeologyState.fromJson(json as Map<String, dynamic>);

  /// Per dig site (by local id), only for sites the player has touched.
  final Map<MelvorId, DigSiteState> digSites;

  /// Artefacts given to the museum; each counts once toward its rewards.
  final Set<MelvorId> donatedArtefacts;

  bool get isEmpty => digSites.isEmpty && donatedArtefacts.isEmpty;

  /// How many different artefacts the museum holds.
  int get donationCount => donatedArtefacts.length;

  DigSiteState digSite(MelvorId id) => digSites[id] ?? DigSiteState.empty;

  ArchaeologyState withDigSite(MelvorId id, DigSiteState site) =>
      ArchaeologyState(
        digSites: {...digSites, id: site},
        donatedArtefacts: donatedArtefacts,
      );

  ArchaeologyState donating(Iterable<MelvorId> artefacts) => ArchaeologyState(
    digSites: digSites,
    donatedArtefacts: {...donatedArtefacts, ...artefacts},
  );

  Map<String, dynamic> toJson() => {
    if (digSites.isNotEmpty)
      'digSites': {
        for (final MapEntry(:key, :value) in digSites.entries)
          if (!value.isEmpty) key.toJson(): value.toJson(),
      },
    if (donatedArtefacts.isNotEmpty)
      'donatedArtefacts': [for (final id in donatedArtefacts) id.toJson()],
  };
}
