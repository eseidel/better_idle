import 'dart:math';

import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/modifier_metadata.dart';
import 'package:meta/meta.dart';

/// How long making one batch of paper takes
/// (`Cartography.BASE_PAPER_MAKING_INTERVAL`).
const paperMakingDuration = Duration(seconds: 5);

/// Turning logs into Paper, which dig site maps are made from
/// (`PaperMakingRecipe`, `Cartography.paperMakingAction`).
///
/// An ordinary recipe: it spends its logs unless preserved and gives
/// [baseQuantity] Paper, through the same completion as any artisan action.
/// Cartography has no per-action mastery, so neither does this.
@immutable
class PaperRecipe extends SkillAction {
  PaperRecipe({
    required super.id,
    required super.name,
    required super.xp,
    required super.unlockLevel,
    required this.productId,
    required this.baseQuantity,
    required Map<MelvorId, int> inputs,
  }) : super(
         skill: Skill.cartography,
         duration: paperMakingDuration,
         recipe: Recipe(inputs: inputs, outputs: {productId: baseQuantity}),
       );

  /// Parses a `paperRecipes` entry, naming it after the logs it uses.
  factory PaperRecipe.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
    required String Function(MelvorId itemId) itemName,
  }) {
    final inputs = <MelvorId, int>{
      for (final cost
          in (json['costs'] as Map<String, dynamic>)['items'] as List<dynamic>)
        MelvorId.fromJsonWithNamespace(
          (cost as Map<String, dynamic>)['id'] as String,
          defaultNamespace: namespace,
        ): cost['quantity'] as int,
    };
    final localId = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );
    return PaperRecipe(
      id: ActionId(Skill.cartography.id, localId),
      name: inputs.keys.map(itemName).join(', '),
      xp: json['baseExperience'] as int,
      unlockLevel: json['level'] as int,
      productId: MelvorId.fromJsonWithNamespace(
        json['productId'] as String,
        defaultNamespace: namespace,
      ),
      baseQuantity: json['baseQuantity'] as int,
      inputs: inputs,
    );
  }

  /// The item made: Paper.
  final MelvorId productId;

  /// How much one action makes before modifiers.
  final int baseQuantity;
}

/// How long one map upgrade action takes
/// (`Cartography.BASE_MAP_UPGRADE_INTERVAL`).
const mapUpgradeDuration = Duration(seconds: 5);

/// Upgrading one of [site]'s maps (`Cartography.mapUpgradeAction`): each
/// action costs the map's current tier's [DigSite.mapUpgradeCosts] and moves
/// it toward its next tier (see `DigSiteMap.upgraded`).
///
/// Its local id is the dig site's, as in Melvor, where the dig site itself is
/// Cartography's action, so per-site modifiers reach it. Which map is upgraded
/// is the site's `DigSiteState.upgradeMap`.
@immutable
class MapUpgradeAction extends SkillAction {
  MapUpgradeAction(this.site)
    : super(
        id: ActionId(Skill.cartography.id, site.id.localId),
        name: site.name,
        skill: Skill.cartography,
        duration: mapUpgradeDuration,
        xp: site.unlockLevel * 2, // getMapUpgradeBaseXP
        unlockLevel: 1,
      );

  /// The dig site whose maps this upgrades.
  final DigSite site;
}

/// How long surveying a hex once takes (`Cartography.BASE_SURVEY_INTERVAL`).
const surveyDuration = Duration(seconds: 5);

/// Surveying the world map, one hex per action (`Cartography.surveyAction`).
///
/// There is one survey action; which hex it surveys is decided as it
/// completes (`CartographyActions.nextSurveyHex`). Its XP depends on that
/// hex, so the base [xp] is unused.
@immutable
class SurveyAction extends SkillAction {
  SurveyAction()
    : super(
        id: ActionId(Skill.cartography.id, const MelvorId('melvorAoD:Survey')),
        name: 'Survey',
        skill: Skill.cartography,
        duration: surveyDuration,
        xp: 0,
        unlockLevel: 1,
      );
}

/// Parses one of Melvor's older `{key, value, skillID}` modifier entries,
/// as refinement choices still use, into a [ModifierData]: an alias such as
/// `decreasedTinyArtefactValue` becomes its modifier with the value negated.
ModifierData parseLegacyModifier(
  Map<String, dynamic> json, {
  required String namespace,
  required ModifierMetadataRegistry metadata,
}) {
  final key = json['key'] as String;
  final alias = metadata.resolveAlias(key);
  final value = json['value'] as num;
  return ModifierData.fromJson(alias?.modifierId ?? key, [
    {...json, 'value': (alias?.isNegative ?? false) ? -value : value},
  ], namespace: namespace);
}

/// Cartography's data.
@immutable
class CartographyRegistry {
  CartographyRegistry({
    required this.paperRecipes,
    Iterable<DigSite> digSites = const [],
    this.refinementSlotCosts = const [],
    this.refinementChoices = const [],
    this.worldMaps = const [],
    this.travelEvents = const [],
  }) : mapUpgrades = [for (final site in digSites) MapUpgradeAction(site)],
       survey = worldMaps.isEmpty ? null : SurveyAction();

  const CartographyRegistry.empty()
    : paperRecipes = const [],
      mapUpgrades = const [],
      survey = null,
      refinementSlotCosts = const [],
      refinementChoices = const [],
      worldMaps = const [],
      travelEvents = const [];

  /// Paper recipes in data order.
  final List<PaperRecipe> paperRecipes;

  /// The world maps, the first being where a new player starts.
  final List<WorldMap> worldMaps;

  /// What may happen on a journey, weighted.
  final List<TravelEvent> travelEvents;

  /// The world map with [id], or null.
  WorldMap? worldMapById(MelvorId id) {
    for (final map in worldMaps) {
      if (map.id == id) return map;
    }
    return null;
  }

  /// The point of interest with [id] on any map, or null.
  PointOfInterest? poiById(MelvorId id) {
    for (final map in worldMaps) {
      if (map.poiById(id) case final poi?) return poi;
    }
    return null;
  }

  /// The travel event with [id], or null.
  TravelEvent? travelEventById(MelvorId id) {
    for (final event in travelEvents) {
      if (event.id == id) return event;
    }
    return null;
  }

  /// The point of interest that reveals the dig site [digSiteId], and its
  /// map, if any.
  ({WorldMap map, PointOfInterest poi})? digSitePoi(MelvorId digSiteId) {
    for (final map in worldMaps) {
      if (map.poiForDigSite(digSiteId) case final poi?) {
        return (map: map, poi: poi);
      }
    }
    return null;
  }

  /// What a map's refinement in each slot costs, the last one repeating
  /// for any slot past it (`refinementSlotCosts`).
  final List<ItemCurrencyCosts> refinementSlotCosts;

  /// The modifiers a map can take in each refinement slot, one chosen per
  /// slot (`refinementModifiers`). Each choice is a single modifier.
  final List<List<ModifierData>> refinementChoices;

  /// The cost of refinement slot [slot] before the mapRefinementCost
  /// modifier (`getNextRefinementSlotCost`).
  ItemCurrencyCosts refinementSlotCost(int slot) =>
      refinementSlotCosts[min(slot, refinementSlotCosts.length - 1)];

  /// The modifiers of [refinements], a map's choice per slot.
  ModifierDataSet refinementModifiers(List<int> refinements) =>
      ModifierDataSet([
        for (final (slot, choice) in refinements.indexed)
          refinementChoices[slot][choice],
      ]);

  /// One map upgrade action per dig site, in dig site order.
  final List<MapUpgradeAction> mapUpgrades;

  /// The action upgrading maps of the dig site with local id [siteId].
  MapUpgradeAction? mapUpgradeFor(MelvorId siteId) {
    for (final action in mapUpgrades) {
      if (action.site.id.localId == siteId) return action;
    }
    return null;
  }

  /// Surveying the world map, when there is one.
  final SurveyAction? survey;

  /// Every Cartography action.
  List<SkillAction> get actions => [...paperRecipes, ...mapUpgrades, ?survey];
}
