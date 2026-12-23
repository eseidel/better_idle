import 'dart:math';

import 'package:logic/logic.dart';
import 'package:logic/testing.dart';
import 'package:test/test.dart';

import 'test_helper.dart';

late Registries aod;

DigSite site(String localId) =>
    aod.archaeology.byId(MelvorId('melvorAoD:$localId'))!;

Item item(String id) => aod.items.byId(MelvorId(id));

GlobalState stateWith({
  List<ItemStack> items = const [],
  ArchaeologyState archaeology = const ArchaeologyState.empty(),
  int archaeologyLevel = 1,
  Map<MelvorId, int> shopPurchases = const {},
}) => GlobalState.test(
  aod,
  inventory: Inventory.fromItems(aod.items, items),
  archaeology: archaeology,
  skillStates: {
    Skill.archaeology: SkillState(
      xp: startXpForLevel(archaeologyLevel),
      masteryPoolXp: 0,
    ),
  },
  shop: ShopState(purchaseCounts: shopPurchases),
).discoveringAllDigSites();

/// A state whose Old Village has one map and the sieve chosen.
GlobalState readyToDig({int charges = 3000, Set<ArtefactSize>? tools}) {
  const map = DigSiteMap(
    charges: 0,
    artefactValues: {
      ArtefactSize.tiny: 69,
      ArtefactSize.small: 69,
      ArtefactSize.medium: 69,
      ArtefactSize.large: 69,
    },
  );
  return stateWith(
    archaeology: ArchaeologyState(
      digSites: {
        const MelvorId('melvorAoD:OldVillage'): DigSiteState(
          maps: [
            DigSiteMap(charges: charges, artefactValues: map.artefactValues),
          ],
          selectedMapIndex: 0,
          selectedTools: tools ?? {ArtefactSize.tiny},
        ),
      },
    ),
  );
}

void main() {
  setUpAll(() async {
    await loadTestRegistries();
    aod = await loadCachedRegistries(expansions: {Expansion.atlasOfDiscovery});
  });

  group('data', () {
    test('loads dig sites, tools and museum rewards', () {
      final archaeology = aod.archaeology;
      expect(archaeology.digSites, hasLength(18));
      expect(archaeology.tools.map((t) => t.size), ArtefactSize.values);
      expect(archaeology.museumRewards, hasLength(31));
      expect(archaeology.museumRewards.first.museumCount, 10);
      expect(archaeology.museumRewards.last.museumCount, 271);
      expect(archaeology.genericArtefactIds, hasLength(113));
      expect(
        archaeology.genericArtefactIds,
        contains(const MelvorId('melvorAoD:Boat_Figurehead')),
      );

      final oldVillage = site('OldVillage');
      expect(oldVillage.unlockLevel, 1);
      expect(oldVillage.maxDuration, const Duration(seconds: 4));
      expect(oldVillage.mapCreationCost.items, {
        const MelvorId('melvorAoD:Paper'): 100,
      });
      expect(oldVillage.mapUpgradeCosts, hasLength(3));
      expect(
        oldVillage.artefactTable(ArtefactSize.tiny)!.entries.first.itemID,
        const MelvorId('melvorAoD:Ancient_Wildberry_Seeds'),
      );
      expect(
        aod.actionsForSkill(Skill.archaeology),
        hasLength(archaeology.digSites.length),
      );
    });

    test('looks up tools, rewards and artefacts', () {
      final archaeology = aod.archaeology;
      expect(archaeology.toolFor(ArtefactSize.large)!.name, 'Shovel');
      expect(archaeology.nextRewardAfter(0)!.museumCount, 10);
      expect(archaeology.nextRewardAfter(10)!.museumCount, 20);
      expect(archaeology.nextRewardAfter(271), isNull);
      expect(site('OldVillage').mapCreationCost.isEmpty, isFalse);
      expect(ItemCurrencyCosts.empty.isEmpty, isTrue);
      final state = stateWith();
      expect(state.isArtefact(const MelvorId('melvorAoD:Torn_Map')), isTrue);
      expect(state.isArtefact(const MelvorId('melvorD:Normal_Logs')), isFalse);
    });

    test('base registries have no dig sites', () {
      expect(testRegistries.archaeology.digSites, isEmpty);
      expect(testRegistries.actionsForSkill(Skill.archaeology), isEmpty);
    });

    test('excavation XP scales with the site level', () {
      // archaeology.js getBaseSkillXPForDigSite: max(1, 0.12 * level), and
      // getArtefactSkillXPForDigSite: fifty times that.
      expect(DigSite.artefactXpForLevel(1), 50);
      expect(DigSite.artefactXpForLevel(65), 390);
      expect(DigSite.noArtefactXpForLevel(1), 1);
      expect(DigSite.noArtefactXpForLevel(65), 8);
      expect(site('RuinedCity').xp, 390);
    });

    test('rarity follows the drop weight', () {
      expect(ArtefactRarity.fromWeight(1500), ArtefactRarity.common);
      expect(ArtefactRarity.fromWeight(500), ArtefactRarity.uncommon);
      expect(ArtefactRarity.fromWeight(18), ArtefactRarity.rare);
      expect(ArtefactRarity.fromWeight(4), ArtefactRarity.veryRare);
      expect(ArtefactRarity.fromWeight(1), ArtefactRarity.legendary);
    });

    test('Archaeology mastery tokens are namespaced to the expansion', () {
      expect(
        const MasteryTokenDrop(skill: Skill.archaeology).itemId,
        const MelvorId('melvorAoD:Mastery_Token_Archaeology'),
      );
      expect(MasteryTokenDrop.skillHasMasteryToken(Skill.cartography), false);
    });
  });

  group('artefact chance', () {
    test('matches DigSiteMap.getChanceForArtefact', () {
      // 5 * (1 + (toolLevel + 1) / 4) / (value + 31) * 100
      expect(artefactChancePercent(toolLevel: 0, value: 69), 6.25);
      expect(artefactChancePercent(toolLevel: 3, value: 19), closeTo(20, 1e-9));
    });

    test('a better tool raises the chance', () {
      final state = readyToDig();
      final base = state.artefactChance(site('OldVillage'), ArtefactSize.tiny);
      expect(base, 6.25);
      final upgraded = readyToDig().copyWith(
        shop: ShopState(
          purchaseCounts: {const MelvorId('melvorAoD:IronSieve'): 1},
        ),
      );
      expect(
        upgraded.artefactChance(site('OldVillage'), ArtefactSize.tiny),
        greaterThan(base),
      );
    });
  });

  group('maps', () {
    test('tiers follow upgrade actions', () {
      expect(MapTier.forUpgradeActions(0), MapTier.poor);
      expect(MapTier.forUpgradeActions(1919), MapTier.poor);
      expect(MapTier.forUpgradeActions(1920), MapTier.fine);
      expect(MapTier.forUpgradeActions(9999), MapTier.perfect);
      expect(MapTier.perfect.next, isNull);
    });

    test('a new map rolls 2000-4000 charges and base values', () {
      final map = DigSiteMap.create(Random(1));
      expect(map.charges, inInclusiveRange(2000, 4000));
      expect(map.artefactValues.values, everyElement(69));
      expect(map.tier, MapTier.poor);
    });

    test('reaching a tier adds charges and lowers artefact values', () {
      final random = Random(2);
      final before = DigSiteMap(
        charges: 10,
        upgradeActions: 1919,
        artefactValues: {for (final s in ArtefactSize.values) s: 69},
      );
      final after = before.upgraded(random);
      expect(after.tier, MapTier.fine);
      expect(after.charges, inInclusiveRange(2010, 4010));
      for (final value in after.artefactValues.values) {
        expect(value, inInclusiveRange(69 - 23, 69 - 13));
      }
      // An action short of a tier changes only the count.
      final partial = DigSiteMap(
        charges: 10,
        artefactValues: before.artefactValues,
      ).upgraded(random);
      expect(partial.upgradeActions, 1);
      expect(partial.charges, 10);
      expect(after.atMaxTier, isFalse);
    });

    test('a used-up map is discarded and the selection moves', () {
      DigSiteMap mapWith(int charges) => DigSiteMap(
        charges: charges,
        artefactValues: {for (final s in ArtefactSize.values) s: 69},
      );
      final site = DigSiteState(
        maps: [mapWith(5), mapWith(1)],
        selectedMapIndex: 1,
      );
      final after = site.replacingMap(1, mapWith(1).usingCharge());
      expect(after.maps, [mapWith(5)]);
      expect(after.selectedMapIndex, 0);

      final last = DigSiteState(
        maps: [mapWith(1)],
        selectedMapIndex: 0,
      ).replacingMap(0, mapWith(0));
      expect(last.maps, isEmpty);
      expect(last.selectedMapIndex, isNull);
    });

    test('making a map spends paper and selects it', () {
      final oldVillage = site('OldVillage');
      final paper = item('melvorAoD:Paper');
      final poor = stateWith(items: [ItemStack(paper, count: 99)]);
      expect(
        poor.cannotCreateDigSiteMapReason(oldVillage),
        'Need 100 Paper (have 99)',
      );

      final rich = stateWith(items: [ItemStack(paper, count: 250)]);
      final made = rich.createDigSiteMap(oldVillage, random: Random(3));
      expect(made.inventory.countOfItem(paper), 150);
      final siteState = made.archaeology.digSite(oldVillage.id.localId);
      expect(siteState.maps, hasLength(1));
      expect(siteState.selectedMapIndex, 0);

      // One map per site until mastery 99 adds a slot.
      expect(made.maxDigSiteMaps(oldVillage), 1);
      expect(
        made.cannotCreateDigSiteMapReason(oldVillage),
        'No room for another map',
      );
    });

    test('choosing a map', () {
      final oldVillage = site('OldVillage');
      final state = readyToDig();
      expect(state.selectDigSiteMap(oldVillage, 0).archaeology, isNotNull);
      expect(() => state.selectDigSiteMap(oldVillage, 1), throwsRangeError);
    });

    test('maps need Atlas of Discovery', () {
      final base = GlobalState.test(testRegistries);
      expect(
        base.cannotCreateDigSiteMapReason(site('OldVillage')),
        'Archaeology needs Atlas of Discovery',
      );
    });
  });

  group('excavating', () {
    test('needs a map and a tool', () {
      final oldVillage = site('OldVillage');
      expect(
        stateWith().cannotStartReason(oldVillage),
        'Needs a map of Old Village',
      );
      expect(
        readyToDig(tools: {}).cannotStartReason(oldVillage),
        'Choose at least one tool',
      );
      expect(readyToDig().cannotStartReason(oldVillage), isNull);
    });

    test('spends charges and finds artefacts of the chosen size', () {
      final oldVillage = site('OldVillage');
      final random = Random(4);
      final start = readyToDig().startAction(oldVillage, random: random);
      final builder = StateUpdateBuilder(start);
      // 400 excavations of 40 ticks each.
      consumeTicks(builder, 400 * 40, random: random);
      final end = builder.build();

      final map = end.archaeology.digSite(oldVillage.id.localId).selectedMap!;
      expect(map.charges, lessThan(3000));
      expect(map.charges, greaterThanOrEqualTo(3000 - 400));
      expect(end.skillState(Skill.archaeology).xp, greaterThan(400));
      expect(end.actionState(oldVillage.id).masteryXp, greaterThan(0));

      final tinyIds = oldVillage.artefacts[ArtefactSize.tiny]!
          .map((e) => e.itemID)
          .toSet();
      final found = tinyIds.where((id) => end.inventory.countById(id) > 0);
      expect(found, isNotEmpty, reason: 'about 6% of 400 digs find one');
      final smallIds = oldVillage.artefacts[ArtefactSize.small]!.map(
        (e) => e.itemID,
      );
      expect(smallIds.where((id) => end.inventory.countById(id) > 0), isEmpty);
    });

    test('stops when the last map runs out', () {
      final oldVillage = site('OldVillage');
      final random = Random(5);
      final start = readyToDig(
        charges: 2,
      ).startAction(oldVillage, random: random);
      final builder = StateUpdateBuilder(start);
      consumeTicks(builder, 10 * 40, random: random);
      final end = builder.build();
      expect(end.archaeology.digSite(oldVillage.id.localId).maps, isEmpty);
      expect(end.activeActivity, isNull);
    });

    test('turning off the last tool stops the dig', () {
      final oldVillage = site('OldVillage');
      final digging = readyToDig().startAction(oldVillage, random: Random(6));
      expect(digging.currentActionId, oldVillage.id);
      final stopped = digging.toggleArchaeologyTool(
        oldVillage,
        ArtefactSize.tiny,
      );
      expect(stopped.activeActivity, isNull);
      expect(
        stopped.archaeology.digSite(oldVillage.id.localId).selectedTools,
        isEmpty,
      );
    });
  });

  group('museum', () {
    // Ten different non-generic artefacts.
    List<MelvorId> uniqueArtefacts(int count) => aod.archaeology.artefactIds
        .where((id) => !aod.archaeology.genericArtefactIds.contains(id))
        .take(count)
        .toList();

    test('donating the tenth artefact gives the first reward', () {
      final ids = uniqueArtefacts(10);
      var state = stateWith(
        items: [for (final id in ids) ItemStack(aod.items.byId(id), count: 1)],
      );
      final gpBefore = state.currency(Currency.gp);
      for (final id in ids.take(9)) {
        state = state.donateArtefact(id);
      }
      expect(state.currency(Currency.gp), gpBefore);
      state = state.donateArtefact(ids.last);
      expect(state.archaeology.donationCount, 10);
      // museumRewards "10": a Bank Slot Token and 10,000 GP.
      expect(state.currency(Currency.gp), gpBefore + 10000);
      expect(
        state.inventory.countById(const MelvorId('melvorF:Bank_Slot_Token')),
        1,
      );
      expect(state.inventory.countById(ids.first), 0);
      expect(() => state.donateArtefact(ids.first), throwsStateError);
    });

    test('lists the non-generic artefacts ready to donate', () {
      final ids = uniqueArtefacts(3);
      final generic = aod.archaeology.genericArtefactIds.first;
      final state = stateWith(
        items: [
          for (final id in [...ids, generic])
            ItemStack(aod.items.byId(id), count: 2),
        ],
      ).copyWith(archaeology: ArchaeologyState(donatedArtefacts: {ids.first}));
      expect(state.artefactsToDonate, ids.skip(1).toList());
    });

    test('museum reward modifiers apply once earned', () {
      final donated = aod.archaeology.artefactIds.take(50).toSet();
      final state = readyToDig().copyWith(
        archaeology: readyToDig().archaeology.donating(donated),
      );
      // museumRewards "50": +1 to every tool level.
      final modifiers = state.createActionModifierProvider(
        site('OldVillage'),
        conditionContext: ConditionContext.empty,
        consumesOnType: null,
      );
      expect(modifiers.sieveToolLevel, 1);
      expect(state.earnedMuseumRewards, hasLength(6));
    });

    test('generic artefacts are donated in bulk for tokens', () {
      final generic = aod.archaeology.genericArtefactIds.take(2).toList();
      final first = aod.items.byId(generic[0]);
      final second = aod.items.byId(generic[1]);
      final state = stateWith(
        items: [ItemStack(first, count: 3), ItemStack(second, count: 1)],
      ).copyWith(archaeology: ArchaeologyState(donatedArtefacts: {first.id}));

      expect(state.genericArtefactsToDonate(keepOne: true), {first.id: 2});
      // One token per artefact, less one for the kind new to the museum.
      final donations = state.genericArtefactsToDonate();
      expect(state.museumTokensFor(donations), 3);

      final after = state.donateGenericArtefacts();
      expect(after.inventory.countById(museumTokenId), 3);
      expect(after.inventory.countOfItem(first), 0);
      expect(after.inventory.countOfItem(second), 0);
      expect(after.archaeology.donatedArtefacts, {first.id, second.id});
    });
  });

  group('save', () {
    test('round-trips maps, tools and donations', () {
      final state = readyToDig().copyWith(
        archaeology: readyToDig().archaeology.donating({
          const MelvorId('melvorAoD:Boat_Figurehead'),
        }),
      );
      final json = state.archaeology.toJson();
      final loaded = ArchaeologyState.fromJson(json);
      final id = site('OldVillage').id.localId;
      expect(loaded.digSite(id).maps, state.archaeology.digSite(id).maps);
      expect(loaded.digSite(id).selectedMapIndex, 0);
      expect(loaded.digSite(id).selectedTools, {ArtefactSize.tiny});
      expect(loaded.donatedArtefacts, state.archaeology.donatedArtefacts);
    });

    test('a base-game save has no archaeology key', () {
      final json = GlobalState.test(testRegistries).toJson();
      expect(json.containsKey('archaeology'), isFalse);
    });
  });

  group('artefactFindChances', () {
    double tinySum(GlobalState state) => state
        .artefactFindChances(site('OldVillage'), ArtefactSize.tiny)
        .values
        .fold(0, (a, b) => a + b);

    test('splits the find chance by weight, and between chosen tools', () {
      final one = readyToDig();
      final chance = one.artefactChance(site('OldVillage'), ArtefactSize.tiny);
      expect(tinySum(one), closeTo(chance / 100, 1e-9));
      final chances = one.artefactFindChances(
        site('OldVillage'),
        ArtefactSize.tiny,
      );
      expect(
        chances[const MelvorId('melvorAoD:Ancient_Carrot_Seeds')],
        closeTo(chance / 100 * 4 / 2022, 1e-9),
      );
      // Each dig uses one of the chosen tools.
      final all = readyToDig(tools: ArtefactSize.values.toSet());
      expect(tinySum(all), closeTo(chance / 400, 1e-9));
      // None chosen means every tool, as excavating starts.
      expect(tinySum(readyToDig(tools: {})), closeTo(chance / 400, 1e-9));
      expect(tinySum(readyToDig(tools: {ArtefactSize.large})), 0);
    });

    test('matches what digging finds', () {
      final state = readyToDig(
        charges: 100000,
        tools: {ArtefactSize.tiny, ArtefactSize.large},
      );
      final random = Random(1);
      final builder = StateUpdateBuilder(state);
      const digs = 20000;
      for (var i = 0; i < digs; i++) {
        completeExcavation(builder, site('OldVillage'), random);
      }
      const seeds = MelvorId('melvorAoD:Ancient_Wildberry_Seeds');
      final expected = state.artefactFindChances(
        site('OldVillage'),
        ArtefactSize.tiny,
      )[seeds]!;
      expect(
        builder.build().inventory.countById(seeds) / digs,
        closeTo(expected, expected * 0.1),
      );
    });
  });

  test('a refinement can be tried before it is bought', () {
    final state = readyToDig();
    final map = state.archaeology
        .digSite(const MelvorId('melvorAoD:OldVillage'))
        .maps
        .single;
    final tried = state.refinedDigSiteMap(map, 0);
    expect(tried.artefactValues[ArtefactSize.tiny], 64);
    expect(
      state.artefactChanceOn(tried, site('OldVillage'), ArtefactSize.tiny),
      greaterThan(
        state.artefactChanceOn(map, site('OldVillage'), ArtefactSize.tiny),
      ),
    );
  });
}
