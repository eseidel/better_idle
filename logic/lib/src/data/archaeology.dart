import 'dart:math';

import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/item_costs.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/types/drop.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:meta/meta.dart';

/// How long one excavation takes (`Archaeology.baseInterval`).
const archaeologyExcavationDuration = Duration(seconds: 4);

/// The chance, in percent, that an excavation finding no artefact still
/// turns up Bones (`Archaeology.chanceForBones`).
const archaeologyBonesChance = 15;

/// The item an excavation that finds nothing may turn up.
const archaeologyBonesId = MelvorId('melvorD:Bones');

/// The item donating a duplicate generic artefact earns.
const museumTokenId = MelvorId('melvorAoD:Museum_Token');

/// The four artefact sizes. Each dig site has a drop table per size, and
/// each size is dug up by one tool.
enum ArtefactSize {
  tiny('tiny'),
  small('small'),
  medium('medium'),
  large('large');

  const ArtefactSize(this.jsonName);

  /// The size's key in Melvor's data and in saves.
  final String jsonName;

  static ArtefactSize fromJson(String name) =>
      values.firstWhere((s) => s.jsonName == name);

  /// The level of this size's tool: one per shop upgrade bought, plus
  /// museum and mastery-pool bonuses (`ArchaeologyTool.level`).
  int toolLevel(ModifierAccessors modifiers) => switch (this) {
    tiny => modifiers.sieveToolLevel,
    small => modifiers.trowelToolLevel,
    medium => modifiers.brushToolLevel,
    large => modifiers.shovelToolLevel,
  };
}

/// How rare an artefact is, read from its drop weight
/// (`ArtefactWeightRange` in archaeology.js).
enum ArtefactRarity {
  common(1500),
  uncommon(500),
  rare(18),
  veryRare(4),
  legendary(1);

  const ArtefactRarity(this.weight);

  /// The drop weight Melvor gives artefacts of this rarity.
  final int weight;

  /// The rarity of a drop with [weight]; weights between the named ones
  /// round down to the rarer side.
  static ArtefactRarity fromWeight(int weight) =>
      values.firstWhere((r) => weight >= r.weight, orElse: () => legendary);
}

/// One of the four excavation tools: the sieve, trowel, brush and shovel.
@immutable
class ArchaeologyTool {
  const ArchaeologyTool({
    required this.id,
    required this.name,
    required this.size,
    required this.media,
  });

  factory ArchaeologyTool.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return ArchaeologyTool(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      name: json['name'] as String,
      size: ArtefactSize.fromJson(json['artefactType'] as String),
      media: json['media'] as String,
    );
  }

  final MelvorId id;
  final String name;

  /// The size of artefact this tool digs up.
  final ArtefactSize size;
  final String media;
}

/// Items and currencies paid together, such as the cost of making a map.
@immutable
class ItemCurrencyCosts {
  const ItemCurrencyCosts({
    this.items = const {},
    this.currencies = CurrencyCosts.empty,
  });

  factory ItemCurrencyCosts.fromJson(
    Map<String, dynamic>? json, {
    required String namespace,
  }) {
    if (json == null) return empty;
    return ItemCurrencyCosts(
      items: parseItemQuantities(
        json['items'] as List<dynamic>?,
        namespace: namespace,
      ),
      currencies: CurrencyCosts.fromJson(json['currencies'] as List<dynamic>?),
    );
  }

  static const empty = ItemCurrencyCosts();

  final Map<MelvorId, int> items;
  final CurrencyCosts currencies;

  bool get isEmpty => items.isEmpty && currencies.isEmpty;

  /// These costs and [other] together.
  ItemCurrencyCosts operator +(ItemCurrencyCosts other) {
    if (other.isEmpty) return this;
    if (isEmpty) return other;
    final items = {...this.items};
    for (final MapEntry(:key, :value) in other.items.entries) {
      items[key] = (items[key] ?? 0) + value;
    }
    final amounts = <Currency, int>{
      for (final cost in currencies.costs) cost.currency: cost.amount,
    };
    for (final cost in other.currencies.costs) {
      amounts[cost.currency] = (amounts[cost.currency] ?? 0) + cost.amount;
    }
    return ItemCurrencyCosts(
      items: items,
      currencies: CurrencyCosts([
        for (final MapEntry(:key, :value) in amounts.entries)
          CurrencyStack(key, value),
      ]),
    );
  }

  /// These costs times [multiplier], rounded down, items to at least one
  /// (`Costs.addItemsAndCurrency`).
  ItemCurrencyCosts scaled(num multiplier) {
    if (multiplier == 1) return this;
    return ItemCurrencyCosts(
      items: {
        for (final MapEntry(:key, :value) in items.entries)
          key: max((value * multiplier).floor(), 1),
      },
      currencies: CurrencyCosts([
        for (final cost in currencies.costs)
          CurrencyStack(cost.currency, (cost.amount * multiplier).floor()),
      ]),
    );
  }
}

/// An Archaeology dig site: the action of excavating it.
///
/// Excavating needs a map of the site (made with Cartography, see
/// `DigSiteMap`) and at least one tool. Each excavation picks one of the
/// chosen tools at random and rolls for an artefact of that tool's size.
@immutable
class DigSite extends SkillAction {
  DigSite({
    required super.id,
    required super.name,
    required super.unlockLevel,
    required this.media,
    required this.artefacts,
    required this.mapCreationCost,
    required this.mapUpgradeCosts,
  }) : super(
         skill: Skill.archaeology,
         duration: archaeologyExcavationDuration,
         xp: artefactXpForLevel(unlockLevel),
       );

  factory DigSite.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final localId = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );
    final artefactsJson = json['artefacts'] as Map<String, dynamic>;
    return DigSite(
      id: ActionId(Skill.archaeology.id, localId),
      name: json['name'] as String,
      unlockLevel: json['level'] as int,
      media: json['media'] as String,
      artefacts: {
        for (final size in ArtefactSize.values)
          size: [
            for (final entry
                in (artefactsJson[size.jsonName] as List<dynamic>)
                    .cast<Map<String, dynamic>>())
              DropTableEntry.fromJson(entry),
          ],
      },
      mapCreationCost: ItemCurrencyCosts.fromJson(
        json['mapCreationCost'] as Map<String, dynamic>?,
        namespace: namespace,
      ),
      mapUpgradeCosts: [
        for (final cost
            in (json['mapUpgradeCost'] as List<dynamic>? ?? const [])
                .cast<Map<String, dynamic>>())
          ItemCurrencyCosts.fromJson(cost, namespace: namespace),
      ],
    );
  }

  /// Skill XP for an excavation that finds an artefact
  /// (`getArtefactSkillXPForDigSite`: 50 times the base).
  ///
  /// Melvor's base is fractional (0.12 per level); fifty times it is whole.
  static int artefactXpForLevel(int level) => max(50, 6 * level);

  /// Skill XP for an excavation that finds nothing
  /// (`getBaseSkillXPForDigSite`: `max(1, 0.12 * level)`), rounded because
  /// XP here is whole.
  static int noArtefactXpForLevel(int level) => max(1, (0.12 * level).round());

  final String media;

  /// The artefacts each size can turn up, weighted.
  final Map<ArtefactSize, List<DropTableEntry>> artefacts;

  /// What making a new map of this site costs.
  final ItemCurrencyCosts mapCreationCost;

  /// What one map upgrade action costs, by the map's current tier.
  final List<ItemCurrencyCosts> mapUpgradeCosts;

  /// Skill XP for an excavation here that finds nothing.
  int get noArtefactXp => noArtefactXpForLevel(unlockLevel);

  // Each size's weighted table, built once.
  late final DropTable? _tinyTable = _table(ArtefactSize.tiny);
  late final DropTable? _smallTable = _table(ArtefactSize.small);
  late final DropTable? _mediumTable = _table(ArtefactSize.medium);
  late final DropTable? _largeTable = _table(ArtefactSize.large);

  DropTable? _table(ArtefactSize size) {
    final entries = artefacts[size]!;
    return entries.isEmpty ? null : DropTable(entries);
  }

  /// The drop table for [size], or null when this site has none.
  DropTable? artefactTable(ArtefactSize size) => switch (size) {
    ArtefactSize.tiny => _tinyTable,
    ArtefactSize.small => _smallTable,
    ArtefactSize.medium => _mediumTable,
    ArtefactSize.large => _largeTable,
  };

  /// Every item an excavation here can find.
  Iterable<MelvorId> get artefactIds =>
      artefacts.values.expand((entries) => entries.map((e) => e.itemID));
}

/// A reward for donating enough different artefacts to the museum.
@immutable
class MuseumReward {
  const MuseumReward({
    required this.id,
    required this.museumCount,
    this.items = const {},
    this.currencies = const [],
    this.modifiers = const ModifierDataSet([]),
    this.petIds = const [],
  });

  factory MuseumReward.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final modifiers = json['modifiers'] as Map<String, dynamic>?;
    return MuseumReward(
      id: MelvorId.fromJsonWithNamespace(
        json['id'] as String,
        defaultNamespace: namespace,
      ),
      museumCount: json['museumCount'] as int,
      items: parseItemQuantities(
        json['items'] as List<dynamic>?,
        namespace: namespace,
      ),
      currencies: parseCurrencyStacks(json['currencies'] as List<dynamic>?),
      modifiers: modifiers == null
          ? const ModifierDataSet([])
          : ModifierDataSet.fromJson(modifiers, namespace: namespace),
      petIds: [
        for (final id in json['pets'] as List<dynamic>? ?? const [])
          MelvorId.fromJsonWithNamespace(
            id as String,
            defaultNamespace: namespace,
          ),
      ],
    );
  }

  final MelvorId id;

  /// How many different artefacts must be donated to earn this.
  final int museumCount;

  /// Items given once, when earned.
  final Map<MelvorId, int> items;

  /// Currencies given once, when earned.
  final List<CurrencyStack> currencies;

  /// Permanent modifiers while earned.
  final ModifierDataSet modifiers;

  /// Pets unlocked when earned.
  final List<MelvorId> petIds;
}

/// Archaeology's dig sites, tools and museum.
@immutable
class ArchaeologyRegistry {
  ArchaeologyRegistry({
    required this.digSites,
    required this.tools,
    required List<MuseumReward> museumRewards,
    this.genericArtefactIds = const {},
  }) : museumRewards = [...museumRewards]
         ..sort((a, b) => a.museumCount.compareTo(b.museumCount));

  ArchaeologyRegistry.empty()
    : this(digSites: const [], tools: const [], museumRewards: const []);

  /// Dig sites in data order.
  final List<DigSite> digSites;

  final List<ArchaeologyTool> tools;

  /// Museum rewards from the fewest donations needed to the most.
  final List<MuseumReward> museumRewards;

  /// Artefacts the museum takes in bulk for Museum Tokens
  /// (`isGenericArtefact`). Every other artefact is donated one at a time.
  final Set<MelvorId> genericArtefactIds;

  late final Map<MelvorId, DigSite> _byId = {
    for (final site in digSites) site.id.localId: site,
  };

  /// Every artefact any dig site can turn up, the ones the museum takes.
  late final Set<MelvorId> artefactIds = {
    for (final site in digSites) ...site.artefactIds,
  };

  /// The dig site with local id [id], or null.
  DigSite? byId(MelvorId id) => _byId[id];

  /// The tool for [size].
  ArchaeologyTool? toolFor(ArtefactSize size) {
    for (final tool in tools) {
      if (tool.size == size) return tool;
    }
    return null;
  }

  /// The museum rewards earned with [donations] different artefacts.
  Iterable<MuseumReward> rewardsEarnedWith(int donations) =>
      museumRewards.takeWhile((r) => r.museumCount <= donations);

  /// The next museum reward not yet earned with [donations], or null.
  MuseumReward? nextRewardAfter(int donations) {
    for (final reward in museumRewards) {
      if (reward.museumCount > donations) return reward;
    }
    return null;
  }
}
