import 'dart:math';

import 'package:logic/src/archaeology_state.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/state.dart';
import 'package:logic/src/state_update_builder.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:logic/src/types/modifier_names.dart';
import 'package:logic/src/types/modifier_provider.dart';
import 'package:logic/src/types/statistics.dart';

/// The most a map charge can be preserved, in percent
/// (`getChanceToPreserveMapCharge`).
const maxMapChargePreservationChance = 80;

/// [found] after doubleConsumablesArchaeology: a consumable (gear for the
/// Consumable slot) is doubled that many times; anything else is unchanged
/// (Melvor: `Archaeology.applyPrimaryProductMultipliers`).
ItemStack withConsumablesDoubled(ItemStack found, ModifierAccessors modifiers) {
  final doublings = modifiers.doubleConsumablesArchaeology;
  if (doublings <= 0 || !found.item.canEquipInSlot(EquipmentSlot.consumable)) {
    return found;
  }
  return ItemStack(found.item, count: found.count * pow(2, doublings).toInt());
}

/// The percent chance that excavating with [toolLevel] at an artefact
/// [value] finds an artefact (`DigSiteMap.getChanceForArtefact`).
double artefactChancePercent({required int toolLevel, required int value}) =>
    5 * (1 + (toolLevel + 1) / 4) / (value + 31) * 100;

/// Paying and receiving Melvor's mixed item and currency amounts.
extension ItemCurrencyPayments on GlobalState {
  /// Why [costs] can't be paid, or null if they can.
  String? cannotAffordReason(ItemCurrencyCosts costs) {
    for (final MapEntry(key: id, value: count) in costs.items.entries) {
      final item = registries.items.byId(id);
      final have = inventory.countOfItem(item);
      if (have < count) return 'Need $count ${item.name} (have $have)';
    }
    for (final cost in costs.currencies.costs) {
      if (currency(cost.currency) < cost.amount) {
        return 'Need ${cost.amount} ${cost.currency.name}';
      }
    }
    return null;
  }

  /// This state having paid [costs]. Currencies go through
  /// [GlobalState.addCurrency], so GP paid counts as GP spent (Melvor's
  /// `Currency.remove` records every removal).
  GlobalState paying(ItemCurrencyCosts costs) {
    var newInventory = inventory;
    for (final MapEntry(key: id, value: count) in costs.items.entries) {
      newInventory = newInventory.removing(
        ItemStack(registries.items.byId(id), count: count),
      );
    }
    var state = copyWith(inventory: newInventory);
    for (final cost in costs.currencies.costs) {
      state = state.addCurrency(cost.currency, -cost.amount);
    }
    return state;
  }

  /// This state having been given [rewards]; like Melvor's rewards, items
  /// go to the bank even past its space.
  GlobalState receiving(ItemCurrencyCosts rewards) {
    if (rewards.isEmpty) return this;
    var newInventory = inventory;
    for (final MapEntry(key: id, value: count) in rewards.items.entries) {
      newInventory = newInventory.adding(
        ItemStack(registries.items.byId(id), count: count),
      );
    }
    final newCurrencies = Map<Currency, int>.from(currencies);
    for (final cost in rewards.currencies.costs) {
      newCurrencies[cost.currency] =
          (newCurrencies[cost.currency] ?? 0) + cost.amount;
    }
    return copyWith(inventory: newInventory, currencies: newCurrencies);
  }
}

/// Archaeology's player actions: making and choosing maps, choosing tools,
/// and donating to the museum.
extension ArchaeologyActions on GlobalState {
  ModifierProvider _modifiersFor(DigSite site) => createActionModifierProvider(
    site,
    conditionContext: ConditionContext.empty,
    consumesOnType: null,
  );

  /// Whether [site]'s point of interest has been discovered on the world
  /// map (`ArchaeologyDigSite.isDiscovered`). A site with none, as without
  /// Cartography's maps, counts as found.
  bool isDigSiteDiscovered(DigSite site) {
    final found = registries.cartography.digSitePoi(site.id.localId);
    if (found == null) return true;
    return cartography
        .map(found.map.id)
        .discoveredPoints
        .contains(found.poi.id);
  }

  /// How many maps [site] can hold: one, plus the digSiteMapSlots modifier
  /// (mastery 99 adds one).
  ///
  /// Melvor's `createNewMapForDigSite` checks `maps.length > maxMaps`, which
  /// lets one map more through than it means to; this holds to the limit.
  int maxDigSiteMaps(DigSite site) =>
      1 + _modifiersFor(site).digSiteMapSlots(actionId: site.id.localId);

  /// Why a new map of [site] can't be made, or null if it can.
  String? cannotCreateDigSiteMapReason(DigSite site) {
    if (!registries.hasSkill(Skill.archaeology)) {
      return 'Archaeology needs Atlas of Discovery';
    }
    if (!isDigSiteDiscovered(site)) return '${site.name} is undiscovered';
    final maps = archaeology.digSite(site.id.localId).maps;
    if (maps.length >= maxDigSiteMaps(site)) return 'No room for another map';
    return cannotAffordReason(site.mapCreationCost);
  }

  /// Makes a new map of [site], paying its cost
  /// (`Cartography.createNewMapForDigSite`). The site's first map is
  /// selected for excavating.
  GlobalState createDigSiteMap(DigSite site, {required Random random}) {
    final reason = cannotCreateDigSiteMapReason(site);
    if (reason != null) throw StateError(reason);
    final map = DigSiteMap.create(
      random,
      chargeBonusPercent: _modifiersFor(site).mapUpgradeActions,
    );
    final id = site.id.localId;
    return paying(site.mapCreationCost).copyWith(
      archaeology: archaeology.withDigSite(
        id,
        archaeology.digSite(id).withMap(map),
      ),
    );
  }

  /// What filling [map]'s next refinement slot costs: that slot's cost,
  /// scaled by the mapRefinementCost modifier (`getNextRefinementSlotCost`).
  ItemCurrencyCosts nextRefinementCost(DigSite site, DigSiteMap map) {
    final base = registries.cartography.refinementSlotCost(
      map.refinements.length,
    );
    final percent = _modifiersFor(site).mapRefinementCost;
    return base.scaled(max(1 + percent / 100, 0));
  }

  /// Why the map at [mapIndex] of [site] can't take a refinement, or null
  /// if it can.
  String? cannotRefineMapReason(DigSite site, int mapIndex) {
    final map = archaeology.digSite(site.id.localId).maps[mapIndex];
    final slot = map.refinements.length;
    if (slot >= registries.cartography.refinementChoices.length) {
      return 'Every refinement slot is filled';
    }
    if (!map.hasOpenRefinementSlot) {
      final next = map.tier.next;
      return next == null
          ? 'Every refinement slot is filled'
          : 'Upgrade the map to ${next.label} for another refinement';
    }
    return cannotAffordReason(nextRefinementCost(site, map));
  }

  /// Refines the map at [mapIndex] of [site] with [choice] of its next
  /// slot's refinements, paying for the slot (`selectRefinementOnClick`).
  ///
  /// Extra charges and artefact value changes take effect on the map at
  /// once; every other refinement is a modifier while the map is excavated.
  /// Each refinement then spends an equipped consumable that consumes on
  /// one (Dividers; `Cartography.selectRefinementOnClick` emits
  /// CartographyMapRefinement); [random] rolls its preservation.
  GlobalState refineDigSiteMap(
    DigSite site,
    int mapIndex,
    int choice,
    Random random,
  ) {
    final reason = cannotRefineMapReason(site, mapIndex);
    if (reason != null) throw StateError(reason);
    final id = site.id.localId;
    final siteState = archaeology.digSite(id);
    final map = siteState.maps[mapIndex];
    final refinement = registries
        .cartography
        .refinementChoices[map.refinements.length][choice];
    final value = refinement.entries.single.value.toInt();
    final refined = map.refined(
      choice,
      addedCharges: refinement.name == 'flatDigSiteMapCharges' ? value : 0,
      valueChanges: {
        for (final size in ArtefactSize.values)
          if (refinement.name == '${size.jsonName}ArtefactValue') size: value,
      },
    );
    final paid = paying(nextRefinementCost(site, map)).copyWith(
      archaeology: archaeology.withDigSite(
        id,
        siteState.replacingMap(mapIndex, refined),
      ),
      statistics: statistics.addingGeneral(
        GeneralStat.mapRefinementsPurchased,
        1,
      ),
    );
    return (StateUpdateBuilder(paid)..consumeConsumable(
          ConsumesOnType.cartographyMapRefinement,
          modifiers: paid.createGlobalModifierProvider(
            conditionContext: ConditionContext.empty,
          ),
          random: random,
        ))
        .build();
  }

  /// The modifiers [site]'s excavated map gives while it is dug: its
  /// refinements (`Archaeology.addProvidedStats`).
  ModifierDataSet digSiteMapModifiers(DigSite site) {
    final map = archaeology.digSite(site.id.localId).selectedMap;
    if (map == null || map.refinements.isEmpty) {
      return const ModifierDataSet([]);
    }
    return registries.cartography.refinementModifiers(map.refinements);
  }

  /// Chooses the map at [index] for excavating [site].
  GlobalState selectDigSiteMap(DigSite site, int index) {
    final id = site.id.localId;
    return copyWith(
      archaeology: archaeology.withDigSite(
        id,
        archaeology.digSite(id).selectingMap(index),
      ),
    );
  }

  /// Chooses the map at [index] for Cartography to upgrade at [site].
  GlobalState selectDigSiteUpgradeMap(DigSite site, int index) {
    final id = site.id.localId;
    return copyWith(
      archaeology: archaeology.withDigSite(
        id,
        archaeology.digSite(id).selectingUpgradeMap(index),
      ),
    );
  }

  /// What one upgrade action on [map] of [site] costs: its tier's entry in
  /// [DigSite.mapUpgradeCosts], nothing past the last (`getMapUpgradeCosts`).
  Map<MelvorId, int> mapUpgradeInputs(DigSite site, DigSiteMap? map) {
    if (map == null) return const {};
    final costs = site.mapUpgradeCosts;
    final tier = map.tier.index;
    return tier < costs.length ? costs[tier].items : const {};
  }

  /// Why [action] can't upgrade a map right now, ignoring its item cost
  /// (checked with every action's inputs), or null if it can.
  String? cannotUpgradeMapReason(MapUpgradeAction action) {
    final site = action.site;
    if (!isDigSiteDiscovered(site)) return '${site.name} is undiscovered';
    final map = archaeology.digSite(site.id.localId).upgradeMap;
    if (map == null) return 'Needs a map of ${site.name}';
    if (map.atMaxTier) return 'The map is at its best tier';
    return null;
  }

  /// Turns [size]'s tool on or off for [site]. Turning off the last tool
  /// while excavating the site stops the excavation.
  GlobalState toggleArchaeologyTool(DigSite site, ArtefactSize size) {
    final id = site.id.localId;
    final updated = archaeology.digSite(id).togglingTool(size);
    final next = copyWith(archaeology: archaeology.withDigSite(id, updated));
    final excavatingHere = currentActionId == site.id;
    return excavatingHere && updated.selectedTools.isEmpty
        ? next.clearAction()
        : next;
  }

  /// Why [site] can't be excavated right now, or null if it can.
  String? cannotExcavateReason(DigSite site) {
    if (!isDigSiteDiscovered(site)) return '${site.name} is undiscovered';
    final siteState = archaeology.digSite(site.id.localId);
    final map = siteState.selectedMap;
    if (map == null || map.charges <= 0) return 'Needs a map of ${site.name}';
    if (siteState.selectedTools.isEmpty) return 'Choose at least one tool';
    return null;
  }

  /// The percent chance an excavation at [site] with [size]'s tool finds an
  /// artefact, on the site's selected map, or 0 without one.
  double artefactChance(DigSite site, ArtefactSize size) {
    final map = archaeology.digSite(site.id.localId).selectedMap;
    if (map == null) return 0;
    final modifiers = _modifiersFor(site);
    return artefactChancePercent(
      toolLevel: size.toolLevel(modifiers),
      value: effectiveArtefactValue(map, size, site, modifiers),
    );
  }

  /// The museum rewards earned so far.
  Iterable<MuseumReward> get earnedMuseumRewards =>
      registries.archaeology.rewardsEarnedWith(archaeology.donationCount);

  /// Whether [itemId] is an artefact the museum takes.
  bool isArtefact(MelvorId itemId) =>
      registries.archaeology.artefactIds.contains(itemId);

  /// Donates one [itemId] artefact to the museum (`donateItem`): it leaves
  /// the bank, counts toward museum rewards, and any reward newly reached
  /// is given.
  GlobalState donateArtefact(MelvorId itemId) {
    if (!isArtefact(itemId)) throw StateError('$itemId is not an artefact');
    if (archaeology.donatedArtefacts.contains(itemId)) {
      throw StateError('$itemId is already in the museum');
    }
    final item = registries.items.byId(itemId);
    if (inventory.countOfItem(item) <= 0) {
      throw StateError('No ${item.name} to donate');
    }
    return copyWith(
      inventory: inventory.removing(ItemStack(item, count: 1)),
    )._withDonations({itemId});
  }

  /// The artefacts in the bank that are donated one at a time (every
  /// non-generic one) and that the museum doesn't hold yet.
  List<MelvorId> get artefactsToDonate {
    final archaeologyData = registries.archaeology;
    return [
      for (final id in archaeologyData.artefactIds)
        if (!archaeologyData.genericArtefactIds.contains(id) &&
            !archaeology.donatedArtefacts.contains(id) &&
            inventory.countById(id) > 0)
          id,
    ];
  }

  /// The generic artefacts a bulk donation would give, and how many of
  /// each: every one in the bank, or all but one each if [keepOne].
  Map<MelvorId, int> genericArtefactsToDonate({bool keepOne = false}) {
    final result = <MelvorId, int>{};
    for (final id in registries.archaeology.genericArtefactIds) {
      final count = inventory.countById(id) - (keepOne ? 1 : 0);
      if (count > 0) result[id] = count;
    }
    return result;
  }

  /// Museum Tokens a bulk donation of [donations] earns: one per artefact,
  /// less one for each kind the museum doesn't hold yet
  /// (`getDonateGenericInfo`).
  int museumTokensFor(Map<MelvorId, int> donations) {
    var tokens = 0;
    for (final MapEntry(key: id, value: count) in donations.entries) {
      tokens += count;
      if (!archaeology.donatedArtefacts.contains(id)) tokens--;
    }
    return tokens;
  }

  /// Donates every generic artefact in the bank, all but one of each if
  /// [keepOne], for Museum Tokens (`donateAllGenericArtefacts`).
  GlobalState donateGenericArtefacts({bool keepOne = false}) {
    final donations = genericArtefactsToDonate(keepOne: keepOne);
    if (donations.isEmpty) return this;
    final tokens = museumTokensFor(donations);
    var newInventory = inventory;
    if (tokens > 0) {
      final token = registries.items.byId(museumTokenId);
      if (!newInventory.canAdd(token, capacity: inventoryCapacity)) {
        throw StateError('No bank space for Museum Tokens');
      }
      newInventory = newInventory.adding(ItemStack(token, count: tokens));
    }
    for (final MapEntry(key: id, value: count) in donations.entries) {
      newInventory = newInventory.removing(
        ItemStack(registries.items.byId(id), count: count),
      );
    }
    return copyWith(
      inventory: newInventory,
    )._withDonations(donations.keys.toSet());
  }

  /// This state with [itemIds] in the museum and the rewards they newly
  /// reach given (Melvor gives them as they are reached).
  GlobalState _withDonations(Set<MelvorId> itemIds) {
    final before = archaeology.donationCount;
    final donated = archaeology.donating(itemIds);
    var state = copyWith(archaeology: donated);
    for (final reward in registries.archaeology.museumRewards) {
      if (reward.museumCount <= before) continue;
      if (reward.museumCount > donated.donationCount) break;
      state = state._givingMuseumReward(reward);
    }
    return state;
  }

  GlobalState _givingMuseumReward(MuseumReward reward) {
    var newInventory = inventory;
    for (final MapEntry(key: id, value: count) in reward.items.entries) {
      final item = registries.items.byId(id);
      // Melvor sends what doesn't fit to the bank regardless; so do we.
      newInventory = newInventory.adding(ItemStack(item, count: count));
    }
    final newCurrencies = Map<Currency, int>.from(currencies);
    for (final stack in reward.currencies) {
      newCurrencies[stack.currency] =
          (newCurrencies[stack.currency] ?? 0) + stack.amount;
    }
    return copyWith(
      inventory: newInventory,
      currencies: newCurrencies,
      unlockedPets: reward.petIds.isEmpty
          ? null
          : {...unlockedPets, ...reward.petIds},
    );
  }
}

/// [site]'s [size] artefact value on [map] after the artefactValue
/// modifier, at least 1 (`Archaeology.getArtefactValue`).
int effectiveArtefactValue(
  DigSiteMap map,
  ArtefactSize size,
  DigSite site,
  ModifierAccessors modifiers,
) => max(
  1,
  map.artefactValues[size]! +
      modifiers.artefactValue(actionId: site.id.localId),
);
