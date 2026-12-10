import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

late Registries aod;

PaperRecipe recipe(String localId) =>
    aod.actionById(
          ActionId(Skill.cartography.id, MelvorId('melvorAoD:$localId')),
        )
        as PaperRecipe;

void main() {
  setUpAll(() async {
    await loadTestRegistries();
    aod = await loadCachedRegistries(expansions: {Expansion.atlasOfDiscovery});
  });

  group('paper making', () {
    test('loads a recipe per log', () {
      final recipes = aod.cartography.paperRecipes;
      expect(recipes, hasLength(greaterThanOrEqualTo(11)));
      expect(aod.actionsForSkill(Skill.cartography), containsAll(recipes));
      expect(testRegistries.cartography.paperRecipes, isEmpty);

      // cartography.js BASE_PAPER_MAKING_INTERVAL and paperRecipes data.
      final willow = recipe('Paper_Willow_Logs');
      expect(willow.name, 'Willow Logs');
      expect(willow.maxDuration, const Duration(seconds: 5));
      expect(willow.xp, 4);
      expect(willow.unlockLevel, 1);
      expect(willow.recipe.inputs, {const MelvorId('melvorD:Willow_Logs'): 1});
      expect(willow.recipe.outputs, {const MelvorId('melvorAoD:Paper'): 4});
    });

    test('turns logs into paper and Cartography XP', () {
      // Cartography.paperMakingAction: baseQuantity Paper, baseExperience XP.
      final normal = recipe('Paper_Normal_Logs');
      final logs = aod.items.byId(const MelvorId('melvorD:Normal_Logs'));
      final paper = aod.items.byId(const MelvorId('melvorAoD:Paper'));
      final random = Random(1);
      final state = GlobalState.test(
        aod,
        inventory: Inventory.fromItems(aod.items, [ItemStack(logs, count: 3)]),
      ).startAction(normal, random: random);
      final builder = StateUpdateBuilder(state);
      // Long enough for every log, and then some.
      consumeTicks(builder, 5 * 50, random: random);
      final end = builder.build();

      expect(end.inventory.countOfItem(logs), 0);
      expect(end.inventory.countOfItem(paper), 6);
      expect(end.skillState(Skill.cartography).xp, 6);
      expect(end.activeActivity, isNull);
    });

    test('needs Atlas of Discovery', () {
      final base = GlobalState.test(testRegistries);
      expect(base.isSkillUnlocked(Skill.cartography), isFalse);
    });
  });

  group('map upgrades', () {
    const oldVillageId = MelvorId('melvorAoD:OldVillage');
    const paperId = MelvorId('melvorAoD:Paper');
    MapUpgradeAction upgrade() => aod.cartography.mapUpgradeFor(oldVillageId)!;

    DigSiteMap map({int upgradeActions = 0, int charges = 3000}) => DigSiteMap(
      charges: charges,
      upgradeActions: upgradeActions,
      artefactValues: {for (final size in ArtefactSize.values) size: 69},
    );

    GlobalState withMaps(List<DigSiteMap> maps, {int paper = 10}) =>
        GlobalState.test(
          aod,
          inventory: Inventory.fromItems(aod.items, [
            if (paper > 0) ItemStack(aod.items.byId(paperId), count: paper),
          ]),
          archaeology: ArchaeologyState(
            digSites: {
              oldVillageId: DigSiteState(maps: maps, selectedMapIndex: 0),
            },
          ),
        ).discoveringAllDigSites();

    GlobalState runOneAction(GlobalState state) {
      final random = Random(7);
      final builder = StateUpdateBuilder(
        state.startAction(upgrade(), random: random),
      );
      consumeTicks(builder, 50, random: random);
      return builder.build();
    }

    test('one per dig site, worth twice its level in XP', () {
      // cartography.js BASE_MAP_UPGRADE_INTERVAL, getMapUpgradeBaseXP.
      final upgrades = aod.cartography.mapUpgrades;
      expect(upgrades, hasLength(aod.archaeology.digSites.length));
      expect(aod.actionsForSkill(Skill.cartography), containsAll(upgrades));
      expect(upgrade().xp, 2);
      expect(upgrade().maxDuration, const Duration(seconds: 5));
      expect(testRegistries.cartography.mapUpgrades, isEmpty);
    });

    test('needs a map that can improve and its tier cost', () {
      expect(
        GlobalState.test(aod).cannotStartReason(upgrade()),
        'Old Village is undiscovered',
      );
      final state = GlobalState.test(aod).discoveringAllDigSites();
      expect(state.cannotStartReason(upgrade()), 'Needs a map of Old Village');
      // mapUpgradeCost: 1, 2, then 3 Paper by tier.
      expect(state.mapUpgradeInputs(upgrade().site, map()), {paperId: 1});
      expect(
        state.mapUpgradeInputs(upgrade().site, map(upgradeActions: 3840)),
        {paperId: 3},
      );
      expect(
        withMaps([map()], paper: 0).cannotStartReason(upgrade()),
        'Need 1 Paper (have 0)',
      );
      expect(
        withMaps([map(upgradeActions: 5760)]).cannotStartReason(upgrade()),
        'The map is at its best tier',
      );
    });

    test('an action spends paper and can lift the map a tier', () {
      final end = runOneAction(withMaps([map(upgradeActions: 1919)]));
      final upgraded = end.archaeology.digSite(oldVillageId).maps.single;
      expect(upgraded.tier, MapTier.fine);
      expect(upgraded.charges, greaterThanOrEqualTo(3000 + 2000));
      expect(
        upgraded.artefactValues.values,
        everyElement(lessThanOrEqualTo(69 - 13)),
      );
      expect(end.inventory.countById(paperId), 9);
      expect(end.skillState(Skill.cartography).xp, 2);
    });

    test('a map reaching its best tier hands over to the next map', () {
      final end = runOneAction(withMaps([map(upgradeActions: 5759), map()]));
      final site = end.archaeology.digSite(oldVillageId);
      expect(site.maps.first.tier, MapTier.perfect);
      expect(site.upgradeMapIndex, 1);
      expect(end.currentActionId, upgrade().id);
    });

    test('stops when the only map reaches its best tier', () {
      final end = runOneAction(withMaps([map(upgradeActions: 5759)]));
      expect(end.activeActivity, isNull);
    });

    test('the upgrade choice is saved and dropped with its map', () {
      final site = DigSiteState(
        maps: [map(), map()],
        selectedMapIndex: 0,
      ).selectingUpgradeMap(1);
      expect(site.upgradeMap, site.maps[1]);
      final loaded = DigSiteState.fromJson(site.toJson());
      expect(loaded.upgradeMapIndex, 1);

      final used = site.replacingMap(1, map(charges: 0));
      expect(used.upgradeMapIndex, isNull);
      // With no separate choice, upgrades go to the excavated map.
      expect(used.effectiveUpgradeMapIndex, 0);
    });
  });

  group('map refinements', () {
    const oldVillageId = MelvorId('melvorAoD:OldVillage');
    DigSite oldVillage() => aod.archaeology.byId(oldVillageId)!;

    DigSiteMap map({
      int upgradeActions = 0,
      List<int> refinements = const [],
    }) => DigSiteMap(
      charges: 3000,
      upgradeActions: upgradeActions,
      artefactValues: {for (final size in ArtefactSize.values) size: 69},
      refinements: refinements,
    );

    GlobalState withMap(
      DigSiteMap map, {
      int gp = 0,
      Equipment equipment = const Equipment.empty(),
    }) => GlobalState.test(
      aod,
      currencies: {Currency.gp: gp},
      equipment: equipment,
      archaeology: ArchaeologyState(
        digSites: {
          oldVillageId: DigSiteState(maps: [map], selectedMapIndex: 0),
        },
      ),
    ).discoveringAllDigSites();

    DigSiteMap mapOf(GlobalState state) =>
        state.archaeology.digSite(oldVillageId).maps.single;

    test('loads six slots of costs and choices', () {
      final data = aod.cartography;
      expect(data.refinementSlotCosts, hasLength(6));
      expect(
        data.refinementSlotCosts.first.currencies.costs.single.amount,
        1000,
      );
      expect(data.refinementChoices, hasLength(6));
      expect(data.refinementChoices.map((c) => c.length), [4, 4, 4, 2, 4, 3]);
      // decreasedTinyArtefactValue 5 is tinyArtefactValue -5.
      final tiny = data.refinementChoices[0][0];
      expect(tiny.name, 'tinyArtefactValue');
      expect(tiny.entries.single.value, -5);
      expect(data.refinementChoices[3][0].name, 'flatDigSiteMapCharges');
      expect(
        data.refinementChoices[1][0].entries.single.scope?.skillId,
        Skill.archaeology.id,
      );
    });

    test('a refinement pays its slot and lowers an artefact value', () {
      final site = oldVillage();
      expect(withMap(map()).cannotRefineMapReason(site, 0), 'Need 1000 gp');
      final refined = withMap(
        map(),
        gp: 1500,
      ).refineDigSiteMap(site, 0, 0, Random(0));
      expect(refined.currency(Currency.gp), 500);
      expect(mapOf(refined).refinements, [0]);
      expect(mapOf(refined).artefactValues[ArtefactSize.tiny], 64);
      expect(mapOf(refined).artefactValues[ArtefactSize.large], 69);
      // Counted for Township's map refinement goals.
      expect(
        refined.statistics.generalStat(GeneralStat.mapRefinementsPurchased),
        1,
      );
      // A Poor map has one slot.
      expect(
        refined.cannotRefineMapReason(site, 0),
        'Upgrade the map to Fine for another refinement',
      );
    });

    test('a refinement spends equipped Dividers, which cut its cost', () {
      // Dividers: mapRefinementCost -20, consumed on CartographyMapRefinement
      // (Cartography.selectRefinementOnClick emits mapRefinement).
      final dividers = aod.items.byId(const MelvorId('melvorAoD:Dividers'));
      final (equipment, _) = const Equipment.empty().equipStackedItem(
        dividers,
        EquipmentSlot.consumable,
        3,
      );
      final refined = withMap(
        map(),
        gp: 1000,
        equipment: equipment,
      ).refineDigSiteMap(oldVillage(), 0, 0, Random(0));
      expect(refined.currency(Currency.gp), 200);
      expect(refined.equipment.stackCountInSlot(EquipmentSlot.consumable), 2);
    });

    test('a charges refinement adds them at once', () {
      final site = oldVillage();
      final state = withMap(
        map(upgradeActions: 5760, refinements: [0, 0, 0]),
        gp: 5000000,
      );
      final refined = state.refineDigSiteMap(site, 0, 0, Random(0));
      expect(mapOf(refined).charges, 3000 + 2500);
      expect(refined.currency(Currency.gp), 0);
    });

    test("the excavated map's refinements are modifiers of its dig site", () {
      final site = oldVillage();
      // Slot 2, choice 1: increasedChanceToPreserveMapCharges 3.
      final state = withMap(map(upgradeActions: 1920, refinements: [0, 1]));
      final modifiers = state.createActionModifierProvider(
        site,
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      );
      expect(modifiers.mapChargePreservationChance(actionId: oldVillageId), 3);
      final other = aod.archaeology.digSites[1];
      expect(
        state
            .createActionModifierProvider(
              other,
              conditionContext: ConditionContext.empty,
              consumesOnType: null,
            )
            .mapChargePreservationChance(actionId: other.id.localId),
        0,
      );
    });

    test('refinements are saved with the map', () {
      final refined = map(refinements: [2]);
      expect(DigSiteMap.fromJson(refined.toJson()), refined);
      expect(map().toJson().containsKey('refinements'), isFalse);
    });
  });
}
