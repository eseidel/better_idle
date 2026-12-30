import 'package:collection/collection.dart';
import 'package:logic/src/data/achievements.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/ancient_relics.dart';
import 'package:logic/src/data/attack_styles.dart';
import 'package:logic/src/data/cache.dart';
import 'package:logic/src/data/combat_effects/combat_effect_registry.dart';
import 'package:logic/src/data/combat_rules.dart';
import 'package:logic/src/data/combat_spells.dart';
import 'package:logic/src/data/corruption.dart';
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/data_packages.dart';
import 'package:logic/src/data/game_mode.dart';
import 'package:logic/src/data/item_costs.dart';
import 'package:logic/src/data/item_synergies.dart';
import 'package:logic/src/data/item_upgrades.dart';
import 'package:logic/src/data/level_cap_increases.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/modifier_items.dart';
import 'package:logic/src/data/pets.dart';
import 'package:logic/src/data/prayer.dart';
import 'package:logic/src/data/readables.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/registries.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/data/skill_products.dart';
import 'package:logic/src/data/skill_tree.dart';
import 'package:logic/src/data/slayer.dart';
import 'package:logic/src/data/summoning_synergy.dart';
import 'package:logic/src/data/township.dart';
import 'package:logic/src/golbin_raid/raid_data.dart';
import 'package:logic/src/json.dart';
import 'package:logic/src/types/drop.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/mastery.dart';
import 'package:logic/src/types/mastery_pool_bonus.dart';
import 'package:logic/src/types/mastery_unlock.dart';
import 'package:logic/src/types/modifier_metadata.dart';
import 'package:meta/meta.dart';

/// A skill data entry from a single data file, with its namespace preserved.
@immutable
class SkillDataEntry {
  const SkillDataEntry(this.namespace, this.data);

  final String namespace;
  final Map<String, dynamic> data;

  /// This entry with only the Melvor realm's objects in each of its lists.
  ///
  /// A skill's parser reads its entries through this until it reads each
  /// object's realm, abyssal level and abyssal XP, so the skill's Into the
  /// Abyss content stays out until it is supported (#296). That makes
  /// realm support a property of each parser, not of a shared list.
  SkillDataEntry get melvorRealmOnly => SkillDataEntry(namespace, {
    for (final MapEntry(:key, :value) in data.entries)
      key: value is List<dynamic>
          ? value.where(Realm.isMelvorJson).toList()
          : value,
  });
}

/// See [SkillDataEntry.melvorRealmOnly].
extension MelvorRealmOnlyEntries on List<SkillDataEntry>? {
  /// These entries with only the Melvor realm's objects.
  List<SkillDataEntry>? get melvorRealmOnly =>
      this?.map((entry) => entry.melvorRealmOnly).toList();
}

/// Parsed representation of the Melvor game data.
///
/// Combines data from multiple JSON files (demo + full game).
@immutable
class MelvorData {
  /// Creates a MelvorData from multiple parsed JSON data files.
  ///
  /// Later files override items from earlier files with the same name.
  /// Skill data from later files is merged with earlier files by skillID.
  ///
  /// [strings] is the language file (text key to text) that readable items
  /// take their words from; without it readable items have no text.
  MelvorData(
    List<Map<String, dynamic>> dataFiles, {
    Map<String, String> strings = const {},
  }) {
    final items = <Item>[];
    final skillDataById = <String, List<SkillDataEntry>>{};
    final combatAreas = <CombatArea>[];
    final dungeons = <Dungeon>[];
    final strongholds = <Stronghold>[];
    final slayerAreas = <SlayerArea>[];
    final slayerTaskCategories = <SlayerTaskCategory>[];
    final bankSortEntries = <DisplayOrderEntry>[];
    final equipmentSlots = <EquipmentSlotDef>[];
    final randomMonsterPools = <MelvorId, List<MelvorId>>{};
    final combatEvents = <CombatEvent>[];

    final namespaces = {for (final file in dataFiles) file['namespace']};
    _expansions = {
      for (final expansion in Expansion.values)
        if (namespaces.contains(expansion.namespace)) expansion,
    };

    // Step 1: Collect items and skill data entries (preserving namespace)
    for (final json in dataFiles) {
      final namespace = json['namespace'] as String;
      final data = json['data'] as Map<String, dynamic>?;
      if (data == null) continue;

      // Collect items
      final itemsJson = data['items'] as List<dynamic>? ?? [];
      for (final itemJson in itemsJson) {
        items.add(
          Item.fromJson(itemJson as Map<String, dynamic>, namespace: namespace),
        );
      }

      // Collect skill data entries
      final skillData = data['skillData'] as List<dynamic>? ?? [];
      for (final skill in skillData) {
        if (skill is! Map<String, dynamic>) continue;
        final skillId = skill['skillID'] as String?;
        final skillContent = skill['data'] as Map<String, dynamic>?;
        if (skillId == null || skillContent == null) continue;

        skillDataById
            .putIfAbsent(skillId, () => [])
            .add(SkillDataEntry(namespace, skillContent));
      }

      // Random monster pools (Into the Mist, the Spider Lair).
      for (final (:placeholder, :dataKey)
          in CombatRegistry.randomMonsterPoolKeys) {
        final poolJson = data[dataKey] as List<dynamic>? ?? const [];
        if (poolJson.isEmpty) continue;
        randomMonsterPools
            .putIfAbsent(placeholder, () => [])
            .addAll(
              poolJson.map(
                (id) => MelvorId.fromJsonWithNamespace(
                  id as String,
                  defaultNamespace: namespace,
                ),
              ),
            );
      }

      // Combat areas (not skill-based)
      combatAreas.addAll(parseCombatAreas(json, namespace: namespace));

      // Dungeons (not skill-based)
      dungeons.addAll(parseDungeons(json, namespace: namespace));

      // Strongholds (not skill-based)
      strongholds.addAll(parseStrongholds(json, namespace: namespace));

      // Combat events (Impending Darkness)
      for (final eventJson in data['combatEvents'] as List<dynamic>? ?? []) {
        combatEvents.add(
          CombatEvent.fromJson(
            eventJson as Map<String, dynamic>,
            namespace: namespace,
          ),
        );
      }

      // Slayer areas (not skill-based, at data root)
      slayerAreas.addAll(parseSlayerAreas(json, namespace: namespace));

      // Slayer task categories (at data root)
      slayerTaskCategories.addAll(
        parseSlayerTaskCategories(json, namespace: namespace),
      );

      // Collect bank sort order entries
      final sortOrder = data['bankSortOrder'] as List<dynamic>? ?? [];
      for (final entry in sortOrder) {
        bankSortEntries.add(
          DisplayOrderEntry.fromJson(
            entry as Map<String, dynamic>,
            namespace: namespace,
          ),
        );
      }

      // Collect equipment slots. Later packages patch them through
      // `modifications`, already applied by resolveDataPackages.
      final slotsJson = data['equipmentSlots'] as List<dynamic>? ?? [];
      for (final slotJson in slotsJson) {
        equipmentSlots.add(
          EquipmentSlotDef.fromJson(
            slotJson as Map<String, dynamic>,
            namespace: namespace,
          ),
        );
      }
    }

    _items = ItemRegistry(items);
    _equipmentSlots = EquipmentSlotRegistry(equipmentSlots);

    // Compute bank sort order
    final bankSortOrder = computeDisplayOrder(bankSortEntries);
    _bankSortIndex = buildDisplayOrderIndex(bankSortOrder);

    // Step 2: Parse each skill into specialized registries
    _woodcutting = parseWoodcutting(skillDataById['melvorD:Woodcutting']);
    _mining = parseMining(skillDataById['melvorD:Mining']);
    _firemaking = parseFiremaking(skillDataById['melvorD:Firemaking']);
    _cooking = parseCooking(skillDataById['melvorD:Cooking']);
    _fishing = parseFishing(skillDataById['melvorD:Fishing']);
    _smithing = parseSmithing(skillDataById['melvorD:Smithing']);
    _farming = parseFarming(
      skillDataById['melvorD:Farming'],
      productName: (id) => _items.byId(id).name,
      strings: strings,
    );
    _fletching = parseFletching(skillDataById['melvorD:Fletching']);
    _crafting = parseCrafting(skillDataById['melvorD:Crafting']);
    _herblore = parseHerblore(skillDataById['melvorD:Herblore']);
    _runecrafting = parseRunecrafting(skillDataById['melvorD:Runecrafting']);
    _thieving = parseThieving(skillDataById['melvorD:Thieving']);
    _agility = parseAgility(skillDataById['melvorD:Agility']);
    _summoning = parseSummoning(
      skillDataById['melvorD:Summoning'],
      items: _items,
    );
    _astrology = parseAstrology(skillDataById['melvorD:Astrology']);
    _altMagic = parseAltMagic(skillDataById['melvorD:Magic']);
    _archaeology = parseArchaeology(
      skillDataById['melvorAoD:Archaeology'],
      items: _items,
    );
    _harvesting = parseHarvesting([
      for (final entry
          in skillDataById['melvorItA:Harvesting'] ?? const <SkillDataEntry>[])
        (namespace: entry.namespace, data: entry.data),
    ]);

    // Spells come before monsters, whose magic max hit is their spell's.
    _spells = parseSpells(dataFiles);
    // Combat effects come before monsters, which hold their passives.
    _combatEffects = parseCombatEffects(dataFiles);

    // Parse combat (monsters, areas, dungeons)
    final monsters = <CombatAction>[];
    for (final json in dataFiles) {
      final namespace = json['namespace'] as String;
      monsters.addAll(
        parseCombatActions(
          json,
          namespace: namespace,
          spells: _spells,
          combatEffects: _combatEffects,
        ),
      );
    }
    // Melvor lists areas in their category's order, which the data packages
    // patch (melvorFull slots its dungeons between the demo's), not in the
    // order the files define them.
    final areaCategories = parseCombatAreaCategories(dataFiles);
    int byAreaOrder(MelvorId a, MelvorId b) =>
        areaCategories.orderOf(a).compareTo(areaCategories.orderOf(b));
    mergeSort(combatAreas, compare: (a, b) => byAreaOrder(a.id, b.id));
    mergeSort(dungeons, compare: (a, b) => byAreaOrder(a.id, b.id));
    mergeSort(strongholds, compare: (a, b) => byAreaOrder(a.id, b.id));
    mergeSort(slayerAreas, compare: (a, b) => byAreaOrder(a.id, b.id));
    _combatAreas = CombatAreaRegistry(combatAreas);
    _dungeons = DungeonRegistry(dungeons);
    _strongholds = StrongholdRegistry(strongholds);
    _combat = CombatRegistry(
      monsters: monsters,
      areas: _combatAreas,
      dungeons: _dungeons,
      strongholds: _strongholds,
      randomMonsterPools: randomMonsterPools,
      areaCategories: areaCategories,
      events: combatEvents,
    );

    // Build slayer registry
    _slayer = SlayerRegistry(
      taskCategories: SlayerTaskCategoryRegistry(slayerTaskCategories),
      areas: SlayerAreaRegistry(slayerAreas),
    );

    // Parse summoning synergies
    _summoningSynergies = parseSummoningSynergies(
      skillDataById['melvorD:Summoning'],
    );

    // Parse shop data (pass cooking categories for upgrade chain building)
    _shop = parseShop(dataFiles, cookingCategories: _cooking.categories);

    // Parse mastery bonuses for all skills
    _masteryBonuses = parseMasteryBonuses(skillDataById, _items);

    // Parse mastery unlocks (display-only descriptions) for all skills
    _masteryUnlocks = parseMasteryUnlocks(skillDataById);

    // Parse mastery pool bonuses (checkpoints) for all skills
    _masteryPoolBonuses = parseAllMasteryPoolBonuses(skillDataById);

    // Parse township data
    _township = parseTownship(skillDataById['melvorD:Township']);

    // Parse skill drops from all sources
    _drops = buildDropsRegistry(skillDataById, dataFiles);

    // Parse modifier metadata (display format definitions)
    _modifierMetadata = parseModifierMetadata(dataFiles);

    _cartography = parseCartography(
      skillDataById['melvorAoD:Cartography'],
      items: _items,
      digSites: _archaeology.digSites,
      metadata: _modifierMetadata,
    );

    // Parse item upgrades (including those generated for potions and food)
    _itemUpgrades = parseItemUpgrades(dataFiles, _items, _cooking);

    // Parse pets (at data root, not skill-based)
    _pets = parsePets(dataFiles);

    _prayers = parsePrayers(dataFiles);
    _corruption = CorruptionData.fromSkillData(
      skillDataById['melvorItA:Corruption'] ?? const [],
    );
    _attackStyles = parseAttackStyles(dataFiles);

    _gameModes = parseGameModes(dataFiles);
    _ancientRelics = parseAncientRelics(dataFiles);
    _levelCapIncreases = parseSkillLevelCapIncreases(dataFiles);
    _readables = parseReadables(items, strings, dataFiles: dataFiles);

    // Parse item synergies (at data root)
    _itemSynergies = parseItemSynergies(dataFiles);

    _realms = parseRealms(dataFiles);
    _damageTypes = parseDamageTypes(dataFiles);
    _skillTrees = parseSkillTrees([
      for (final MapEntry(key: id, value: entries) in skillDataById.entries)
        if (Skill.maybeFromId(MelvorId(id)) case final skill?)
          for (final entry in entries)
            (skill: skill, namespace: entry.namespace, data: entry.data),
    ]);
    _combatTriangleSets = parseCombatTriangleSets(dataFiles);
    _golbinRaid = parseGolbinRaid(
      dataFiles,
      items: _items,
      modifiers: _modifierMetadata,
    );
    _achievements = parseAchievements(
      dataFiles,
      names: (
        item: (id) => _items.maybeById(id)?.name ?? id.localId,
        monster: (id) => _combat.monsterById(id).name,
        gameMode: (id) => _gameModes.byId(id).name,
      ),
    );
  }

  /// Loads MelvorData from an existing cache instance.
  ///
  /// Only the base game is loaded unless [expansions] names some; their data
  /// is layered on in [Expansion] order whatever order the set iterates in.
  static Future<MelvorData> loadFromCache(
    Cache cache, {
    Set<Expansion> expansions = const {},
  }) async {
    final packages = [
      await cache.ensureDemoData(),
      await cache.ensureFullData(),
      for (final expansion in Expansion.values)
        if (expansions.contains(expansion))
          await cache.ensureExpansionData(expansion),
    ];
    final language = await cache.ensureLanguageData();
    return MelvorData(
      resolveDataPackages(packages),
      strings: {
        for (final entry in language.entries) entry.key: entry.value as String,
      },
    );
  }

  late final ItemRegistry _items;
  late final Set<Expansion> _expansions;
  late final EquipmentSlotRegistry _equipmentSlots;
  late final Map<MelvorId, int> _bankSortIndex;

  // Specialized skill registries (primary storage)
  late final WoodcuttingRegistry _woodcutting;
  late final MiningRegistry _mining;
  late final FiremakingRegistry _firemaking;
  late final CookingRegistry _cooking;
  late final FishingRegistry _fishing;
  late final SmithingRegistry _smithing;
  late final FarmingRegistry _farming;
  late final FletchingRegistry _fletching;
  late final CraftingRegistry _crafting;
  late final HerbloreRegistry _herblore;
  late final RunecraftingRegistry _runecrafting;
  late final ThievingRegistry _thieving;
  late final AgilityRegistry _agility;
  late final SummoningRegistry _summoning;
  late final AstrologyRegistry _astrology;
  late final AltMagicRegistry _altMagic;
  late final ArchaeologyRegistry _archaeology;
  late final CartographyRegistry _cartography;
  late final HarvestingRegistry _harvesting;
  late final CombatRegistry _combat;
  late final SpellRegistry _spells;

  // Other registries
  late final CombatAreaRegistry _combatAreas;
  late final DungeonRegistry _dungeons;
  late final StrongholdRegistry _strongholds;
  late final ShopRegistry _shop;
  late final MasteryBonusRegistry _masteryBonuses;
  late final MasteryUnlockRegistry _masteryUnlocks;
  late final MasteryPoolBonusRegistry _masteryPoolBonuses;
  late final SummoningSynergyRegistry _summoningSynergies;
  late final TownshipRegistry _township;
  late final DropsRegistry _drops;
  late final ModifierMetadataRegistry _modifierMetadata;
  late final ItemUpgradeRegistry _itemUpgrades;
  late final SlayerRegistry _slayer;
  late final PetRegistry _pets;
  late final PrayerRegistry _prayers;
  late final CorruptionData _corruption;
  late final AttackStyleRegistry _attackStyles;
  late final GameModeRegistry _gameModes;
  late final AncientRelicRegistry _ancientRelics;
  late final SkillLevelCapIncreaseRegistry _levelCapIncreases;
  late final ItemSynergyRegistry _itemSynergies;
  late final ReadableRegistry _readables;
  late final CombatEffectRegistry _combatEffects;
  late final AchievementRegistry _achievements;
  late final RealmRegistry _realms;
  late final DamageTypeRegistry _damageTypes;
  late final SkillTreeRegistry _skillTrees;
  late final CombatTriangleSetRegistry _combatTriangleSets;
  late final GolbinRaidRegistry _golbinRaid;

  /// Creates a Registries instance from this MelvorData.
  Registries toRegistries() {
    return Registries(
      items: _items,
      drops: _drops,
      equipmentSlots: _equipmentSlots,
      woodcutting: _woodcutting,
      mining: _mining,
      firemaking: _firemaking,
      fishing: _fishing,
      cooking: _cooking,
      smithing: _smithing,
      fletching: _fletching,
      crafting: _crafting,
      herblore: _herblore,
      runecrafting: _runecrafting,
      thieving: _thieving,
      agility: _agility,
      farming: _farming,
      summoning: _summoning,
      astrology: _astrology,
      altMagic: _altMagic,
      archaeology: _archaeology,
      harvesting: _harvesting,
      cartography: _cartography,
      combat: _combat,
      spells: _spells,
      shop: _shop,
      masteryBonuses: _masteryBonuses,
      masteryUnlocks: _masteryUnlocks,
      masteryPoolBonuses: _masteryPoolBonuses,
      summoningSynergies: _summoningSynergies,
      township: _township,
      bankSortIndex: _bankSortIndex,
      modifierMetadata: _modifierMetadata,
      itemUpgrades: _itemUpgrades,
      slayer: _slayer,
      pets: _pets,
      prayers: _prayers,
      corruption: _corruption,
      attackStyles: _attackStyles,
      gameModes: _gameModes,
      ancientRelics: _ancientRelics,
      levelCapIncreases: _levelCapIncreases,
      itemSynergies: _itemSynergies,
      combatEffects: _combatEffects,
      expansions: _expansions,
      achievements: _achievements,
      readables: _readables,
      realms: _realms,
      damageTypes: _damageTypes,
      skillTrees: _skillTrees,
      combatTriangleSets: _combatTriangleSets,
      golbinRaid: _golbinRaid,
    );
  }
}

/// Parses all woodcutting data. Returns WoodcuttingRegistry.
///
/// As with Firemaking's products, a tree without its own `randomProducts`
/// list gets the defaults (Bird Nest), and the odds come from the skill's
/// table, so Throne of the Herald's Raven Nest drops only from its own trees.
WoodcuttingRegistry parseWoodcutting(List<SkillDataEntry>? entries) {
  if (entries == null) return const WoodcuttingRegistry([]);

  final randomProducts = parseSkillProductTable(
    entries,
    tableKey: 'randomProducts',
    defaultsKey: 'defaultRandomProducts',
  );
  final actions = <WoodcuttingTree>[
    for (final entry in entries)
      for (final json in entry.data['trees'] as List<dynamic>? ?? const [])
        WoodcuttingTree.fromJson(
          json as Map<String, dynamic>,
          namespace: entry.namespace,
          randomProducts: randomProducts,
        ),
  ];
  return WoodcuttingRegistry(actions).withCache();
}

/// Parses all mining data. Returns MiningRegistry.
MiningRegistry parseMining(List<SkillDataEntry>? entries) {
  if (entries == null) return const MiningRegistry([]);

  // Throne of the Herald's Pure Essence gives Runestone instead of gems.
  // Melvor names the rock in code (Mining.addRandomGemReward); the data
  // names only the item.
  MelvorId? runestoneId;
  for (final SkillDataEntry(:namespace, :data) in entries) {
    final id = data['runestoneItemID'] as String?;
    if (id != null) {
      runestoneId = MelvorId.fromJsonWithNamespace(
        id,
        defaultNamespace: namespace,
      );
    }
  }
  const pureEssence = MelvorId('melvorTotH:Pure_Essence');

  // The categories whose rocks find (abyssal) gem veins.
  Set<MelvorId> categoriesWith(String flag) => {
    for (final SkillDataEntry(:namespace, :data) in entries)
      for (final json in data['categories'] as List<dynamic>? ?? const [])
        if ((json as Map<String, dynamic>)[flag] == true)
          MelvorId.fromJsonWithNamespace(
            json['id'] as String,
            defaultNamespace: namespace,
          ),
  };
  final gemVeinCategories = categoriesWith('givesGemVeins');
  final abyssalGemVeinCategories = categoriesWith('givesAbyssalGemVeins');

  final actions = <MiningAction>[
    for (final entry in entries)
      for (final json in entry.data['rockData'] as List<dynamic>? ?? const [])
        MiningAction.fromJson(
          json as Map<String, dynamic>,
          namespace: entry.namespace,
          gemReplacementId:
              MelvorId.fromJsonWithNamespace(
                    json['id'] as String,
                    defaultNamespace: entry.namespace,
                  ) ==
                  pureEssence
              ? runestoneId
              : null,
          givesGemVeins: switch (json['category']) {
            final String category when (json['level'] as int) >= 100 =>
              gemVeinCategories.contains(
                MelvorId.fromJsonWithNamespace(
                  category,
                  defaultNamespace: entry.namespace,
                ),
              ),
            _ => false,
          },
          givesAbyssalGemVeins: switch (json['category']) {
            final String category => abyssalGemVeinCategories.contains(
              MelvorId.fromJsonWithNamespace(
                category,
                defaultNamespace: entry.namespace,
              ),
            ),
            _ => false,
          },
        ),
  ];
  return MiningRegistry(actions).withCache();
}

/// Parses all fishing data. Returns FishingRegistry.
FishingRegistry parseFishing(List<SkillDataEntry>? entries) {
  if (entries == null) {
    return FishingRegistry(actions: const [], areas: const []);
  }

  // First pass: parse areas.
  final areas = <FishingArea>[];
  for (final entry in entries) {
    final areasJson = entry.data['areas'] as List<dynamic>?;
    if (areasJson != null) {
      areas.addAll(
        areasJson.map(
          (json) => FishingArea.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }
  }

  // Helper to find area for fish.
  FishingArea areaForFish(MelvorId fishId) {
    for (final area in areas) {
      if (area.fishIDs.contains(fishId)) {
        return area;
      }
    }
    throw StateError('Fish $fishId has no area');
  }

  // Second pass: parse fish actions with area lookup.
  final actions = <FishingAction>[];
  for (final entry in entries) {
    final fish = entry.data['fish'] as List<dynamic>?;
    if (fish != null) {
      actions.addAll(
        fish.map((json) {
          final fishMap = json as Map<String, dynamic>;
          final productId = MelvorId.fromJsonWithNamespace(
            fishMap['productId'] as String,
            defaultNamespace: entry.namespace,
          );
          return FishingAction.fromJson(
            fishMap,
            namespace: entry.namespace,
            area: areaForFish(productId),
          );
        }),
      );
    }
  }

  FishingEasterEgg? easterEgg;
  for (final entry in entries) {
    if (entry.data['easterEgg'] case final Map<String, dynamic> json) {
      easterEgg = FishingEasterEgg.fromJson(json, namespace: entry.namespace);
    }
  }

  return FishingRegistry(actions: actions, areas: areas, easterEgg: easterEgg);
}

/// Parses fishing junk item IDs and builds a drop table.
DropTable? parseFishingJunk(List<SkillDataEntry>? entries) {
  if (entries == null) return null;

  final junkItemIDs = <MelvorId>[];
  for (final entry in entries) {
    final junkJson = entry.data['junkItemIDs'] as List<dynamic>?;
    if (junkJson != null) {
      junkItemIDs.addAll(
        junkJson.map(
          (id) => MelvorId.fromJsonWithNamespace(
            id as String,
            defaultNamespace: entry.namespace,
          ),
        ),
      );
    }
  }

  if (junkItemIDs.isEmpty) return null;

  // Build junk drop table (equal weight for all items).
  final junkEntries = junkItemIDs
      .map(
        (id) => DropTableEntry(
          itemID: id,
          minQuantity: 1,
          maxQuantity: 1,
          weight: 1,
        ),
      )
      .toList();
  return DropTable(junkEntries);
}

/// Parses fishing's special catch tables, one per realm.
Map<Realm, DropTable> parseFishingSpecial(List<SkillDataEntry>? entries) {
  if (entries == null) return const {};

  final specialItemsByRealm = <Realm, List<DropTableEntry>>{};
  for (final entry in entries) {
    final specialJson = entry.data['specialItems'] as List<dynamic>?;
    if (specialJson != null) {
      for (final special in specialJson) {
        final specialMap = special as Map<String, dynamic>;
        final realm = Realm.fromJsonField(
          specialMap['realmID'],
          namespace: entry.namespace,
        );
        final drops = specialMap['drops'] as List<dynamic>? ?? [];
        final tableEntries = drops
            .map(
              (drop) => DropTableEntry.fromThievingJson(
                drop as Map<String, dynamic>,
                namespace: entry.namespace,
              ),
            )
            .toList();
        specialItemsByRealm[realm] = tableEntries;
      }
    }
  }
  return {
    for (final MapEntry(:key, :value) in specialItemsByRealm.entries)
      if (value.isNotEmpty) key: DropTable(value),
  };
}

/// Parses all cooking data. Returns CookingRegistry.
CookingRegistry parseCooking(List<SkillDataEntry>? entries) {
  if (entries == null) {
    return CookingRegistry(actions: const [], categories: const []);
  }

  final actions = <CookingAction>[];
  final categories = <CookingCategory>[];

  for (final entry in entries) {
    final recipes = entry.data['recipes'] as List<dynamic>?;
    if (recipes != null) {
      actions.addAll(
        recipes.map(
          (json) => CookingAction.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }

    final cats = entry.data['categories'] as List<dynamic>?;
    if (cats != null) {
      categories.addAll(
        cats.map(
          (json) => CookingCategory.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }
  }
  return CookingRegistry(actions: actions, categories: categories);
}

/// Collects a skill's [tableKey] product table and [defaultsKey] product
/// list from every package in [entries] (see [SkillProductTable]).
SkillProductTable parseSkillProductTable(
  List<SkillDataEntry> entries, {
  required String tableKey,
  required String defaultsKey,
}) {
  final products = <MelvorId, SkillProductInfo>{};
  final defaults = <MelvorId>[];
  for (final SkillDataEntry(:namespace, :data) in entries) {
    MelvorId id(Object? json) => MelvorId.fromJsonWithNamespace(
      json! as String,
      defaultNamespace: namespace,
    );
    final table = data[tableKey] as List<dynamic>? ?? const [];
    for (final product in table.cast<Map<String, dynamic>>()) {
      products[id(product['itemID'])] = SkillProductInfo.fromJson(product);
    }
    final defaultIds = data[defaultsKey] as List<dynamic>? ?? const [];
    defaults.addAll(defaultIds.map(id));
  }
  return SkillProductTable(products: products, defaults: defaults);
}

/// Parses all firemaking data. Returns FiremakingRegistry.
///
/// Every package's product tables and defaults are gathered before any log
/// is built: as in Melvor, a log without its own product list uses the
/// defaults of every loaded package (Coal from the demo, Ash from the full
/// game, Charcoal from Throne of the Herald).
FiremakingRegistry parseFiremaking(List<SkillDataEntry>? entries) {
  if (entries == null) return const FiremakingRegistry([]);

  final primaryProducts = parseSkillProductTable(
    entries,
    tableKey: 'primaryProducts',
    defaultsKey: 'defaultPrimaryProducts',
  );
  final secondaryProducts = parseSkillProductTable(
    entries,
    tableKey: 'secondaryProducts',
    defaultsKey: 'defaultSecondaryProducts',
  );

  final actions = <FiremakingAction>[
    for (final entry in entries)
      for (final json in entry.data['logs'] as List<dynamic>? ?? const [])
        FiremakingAction.fromJson(
          json as Map<String, dynamic>,
          namespace: entry.namespace,
          primaryProducts: primaryProducts,
          secondaryProducts: secondaryProducts,
        ),
  ];
  return FiremakingRegistry(actions).withCache();
}

/// Parses all smithing data. Returns SmithingRegistry.
SmithingRegistry parseSmithing(List<SkillDataEntry>? entries) {
  if (entries == null) {
    return SmithingRegistry(actions: const [], categories: const []);
  }

  final actions = <SmithingAction>[];
  final categories = <SmithingCategory>[];

  for (final entry in entries) {
    final recipes = entry.data['recipes'] as List<dynamic>?;
    if (recipes != null) {
      actions.addAll(
        recipes.map(
          (json) => SmithingAction.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }

    final cats = entry.data['categories'] as List<dynamic>?;
    if (cats != null) {
      categories.addAll(
        cats.map(
          (json) => SmithingCategory.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }
  }

  return SmithingRegistry(actions: actions, categories: categories);
}

/// Parses all farming data. Returns FarmingRegistry.
///
/// Crops take their names from [productName] and the language file's
/// [strings]; the data gives them none.
FarmingRegistry parseFarming(
  List<SkillDataEntry>? entries, {
  required String Function(MelvorId productId) productName,
  Map<String, String> strings = const {},
}) {
  if (entries == null) {
    return FarmingRegistry(
      crops: const [],
      categories: const [],
      plots: const [],
    );
  }

  final crops = <FarmingCrop>[];
  final categories = <FarmingCategory>[];
  final plots = <FarmingPlot>[];

  // Categories are read first: a crop copies its category's mastery divider
  // at parse time, and nothing guarantees the two share a data entry.
  for (final entry in entries) {
    final cats = entry.data['categories'] as List<dynamic>?;
    if (cats != null) {
      categories.addAll(
        cats.map(
          (json) => FarmingCategory.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }

    final plotsJson = entry.data['plots'] as List<dynamic>?;
    if (plotsJson != null) {
      plots.addAll(
        plotsJson.map(
          (json) => FarmingPlot.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }
  }

  final dividers = {
    for (final category in categories) category.id: category.masteryXPDivider,
  };
  for (final entry in entries) {
    final recipes = entry.data['recipes'] as List<dynamic>?;
    if (recipes != null) {
      crops.addAll(
        recipes.map(
          (json) => FarmingCrop.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
            productName: productName,
            masteryXPDividers: dividers,
            strings: strings,
          ),
        ),
      );
    }
  }

  return FarmingRegistry(crops: crops, categories: categories, plots: plots);
}

/// Parses all fletching data. Returns FletchingRegistry.
FletchingRegistry parseFletching(List<SkillDataEntry>? entries) {
  if (entries == null) {
    return FletchingRegistry(actions: const [], categories: const []);
  }

  final actions = <FletchingAction>[];
  final categories = <FletchingCategory>[];

  for (final entry in entries) {
    final recipes = entry.data['recipes'] as List<dynamic>?;
    if (recipes != null) {
      actions.addAll(
        recipes.map(
          (json) => FletchingAction.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }

    final cats = entry.data['categories'] as List<dynamic>?;
    if (cats != null) {
      categories.addAll(
        cats.map(
          (json) => FletchingCategory.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }
  }

  return FletchingRegistry(actions: actions, categories: categories);
}

/// Parses all crafting data. Returns CraftingRegistry.
CraftingRegistry parseCrafting(List<SkillDataEntry>? entries) {
  if (entries == null) {
    return CraftingRegistry(actions: const [], categories: const []);
  }

  final actions = <CraftingAction>[];
  final categories = <CraftingCategory>[];

  for (final entry in entries) {
    final recipes = entry.data['recipes'] as List<dynamic>?;
    if (recipes != null) {
      actions.addAll(
        recipes.map(
          (json) => CraftingAction.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }

    final cats = entry.data['categories'] as List<dynamic>?;
    if (cats != null) {
      categories.addAll(
        cats.map(
          (json) => CraftingCategory.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }
  }

  return CraftingRegistry(actions: actions, categories: categories);
}

/// Parses all herblore data. Returns HerbloreRegistry.
HerbloreRegistry parseHerblore(List<SkillDataEntry>? entries) {
  if (entries == null) {
    return HerbloreRegistry(actions: const [], categories: const []);
  }

  final actions = <HerbloreAction>[];
  final categories = <HerbloreCategory>[];

  for (final entry in entries) {
    final recipes = entry.data['recipes'] as List<dynamic>?;
    if (recipes != null) {
      actions.addAll(
        recipes.map(
          (json) => HerbloreAction.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }

    final cats = entry.data['categories'] as List<dynamic>?;
    if (cats != null) {
      categories.addAll(
        cats.map(
          (json) => HerbloreCategory.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }
  }

  return HerbloreRegistry(actions: actions, categories: categories);
}

/// Parses all runecrafting data. Returns RunecraftingRegistry.
RunecraftingRegistry parseRunecrafting(List<SkillDataEntry>? entries) {
  if (entries == null) {
    return RunecraftingRegistry.empty();
  }

  final actions = <RunecraftingAction>[];
  final categories = <RunecraftingCategory>[];
  final runeItemIds = <MelvorId>{};
  final elementalRuneItemIds = <MelvorId>{};
  final comboRuneItemIds = <MelvorId>{};

  for (final entry in entries) {
    final recipes = entry.data['recipes'] as List<dynamic>?;
    if (recipes != null) {
      actions.addAll(
        recipes.map(
          (json) => RunecraftingAction.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }

    final cats = entry.data['categories'] as List<dynamic>?;
    if (cats != null) {
      categories.addAll(
        cats.map(
          (json) => RunecraftingCategory.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }

    // Collect rune item IDs (elemental + combination) for cost reduction.
    final elementalIds = entry.data['elementalRuneIDs'] as List<dynamic>?;
    if (elementalIds != null) {
      final parsed = elementalIds.map((id) => MelvorId.fromJson(id as String));
      runeItemIds.addAll(parsed);
      elementalRuneItemIds.addAll(parsed);
    }
    final comboIds = entry.data['comboRuneIDs'] as List<dynamic>?;
    if (comboIds != null) {
      final parsed = comboIds.map((id) => MelvorId.fromJson(id as String));
      runeItemIds.addAll(parsed);
      comboRuneItemIds.addAll(parsed);
    }
  }

  return RunecraftingRegistry(
    actions: actions,
    categories: categories,
    runeItemIds: runeItemIds,
    elementalRuneIds: elementalRuneItemIds,
    comboRuneIds: comboRuneItemIds,
  );
}

/// Parses all thieving data. Returns ThievingRegistry.
ThievingRegistry parseThieving(List<SkillDataEntry>? entries) {
  if (entries == null) {
    return ThievingRegistry(actions: const [], areas: const []);
  }

  // First pass: collect areas
  final areas = <ThievingArea>[];
  for (final entry in entries) {
    final areasJson = entry.data['areas'] as List<dynamic>?;
    if (areasJson != null) {
      areas.addAll(
        areasJson.map(
          (json) => ThievingArea.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }
  }

  // Helper to find area for NPC
  ThievingArea areaForNpc(MelvorId npcId) {
    for (final area in areas) {
      if (area.npcIds.contains(npcId)) {
        return area;
      }
    }
    throw StateError('Thieving NPC $npcId has no area');
  }

  final generalRares = [
    for (final SkillDataEntry(:namespace, :data) in entries)
      for (final json in data['generalRareItems'] as List<dynamic>? ?? [])
        ThievingGeneralRare.fromJson(
          json as Map<String, dynamic>,
          namespace: namespace,
        ),
  ];

  // Second pass: parse NPCs (need area lookup)
  final actions = <ThievingAction>[];
  for (final entry in entries) {
    final npcs = entry.data['npcs'] as List<dynamic>?;
    if (npcs != null) {
      actions.addAll(
        npcs.map((npcJson) {
          final npcMap = npcJson as Map<String, dynamic>;
          final npcId = MelvorId.fromJsonWithNamespace(
            npcMap['id'] as String,
            defaultNamespace: entry.namespace,
          );
          final realm = Realm.fromJsonField(
            npcMap['realm'],
            namespace: entry.namespace,
          );
          return ThievingAction.fromJson(
            npcMap,
            namespace: entry.namespace,
            area: areaForNpc(npcId),
            generalRareDrops: [
              for (final rare in generalRares)
                if (rare.appliesTo(npcId, realm)) rare.drop,
            ],
          );
        }),
      );
    }
  }

  ThievingEasterEgg? easterEgg;
  for (final entry in entries) {
    if (entry.data['easterEgg'] case final Map<String, dynamic> json) {
      easterEgg = ThievingEasterEgg.fromJson(json, namespace: entry.namespace);
    }
  }

  return ThievingRegistry(actions: actions, areas: areas, easterEgg: easterEgg);
}

List<CombatAction> parseCombatActions(
  Map<String, dynamic> json, {
  required String namespace,
  SpellRegistry? spells,
  CombatEffectRegistry? combatEffects,
}) {
  final data = json['data'] as Map<String, dynamic>?;
  if (data == null) {
    return [];
  }

  final monsters = data['monsters'] as List<dynamic>? ?? [];
  return monsters
      .map((monsterJson) => monsterJson as Map<String, dynamic>)
      .map(
        (monsterJson) => CombatAction.fromJson(
          monsterJson,
          namespace: namespace,
          spells: spells,
          combatEffects: combatEffects,
        ),
      )
      .toList();
}

/// Melvor's combat area categories (`combatAreaCategories`, as the data
/// packages patch them): each area's category, in listing order.
CombatAreaCategories parseCombatAreaCategories(
  List<Map<String, dynamic>> dataFiles,
) {
  final categoryOf = <MelvorId, MelvorId>{};
  for (final file in dataFiles) {
    final namespace = file['namespace'] as String;
    final data = file['data'] as Map<String, dynamic>?;
    final categories = data?['combatAreaCategories'] as List<dynamic>? ?? [];
    for (final category in categories.cast<Map<String, dynamic>>()) {
      final categoryId = MelvorId.fromJsonWithNamespace(
        category['id'] as String,
        defaultNamespace: namespace,
      );
      for (final id in (category['areas'] as List<dynamic>).cast<String>()) {
        categoryOf.putIfAbsent(MelvorId(id), () => categoryId);
      }
    }
  }
  return CombatAreaCategories(categoryOf);
}

List<CombatArea> parseCombatAreas(
  Map<String, dynamic> json, {
  required String namespace,
}) {
  final data = json['data'] as Map<String, dynamic>?;
  if (data == null) {
    return [];
  }

  final areas = data['combatAreas'] as List<dynamic>? ?? [];
  return areas
      .map((areaJson) => areaJson as Map<String, dynamic>)
      .map((areaJson) => CombatArea.fromJson(areaJson, namespace: namespace))
      .toList();
}

List<Dungeon> parseDungeons(
  Map<String, dynamic> json, {
  required String namespace,
}) {
  final data = json['data'] as Map<String, dynamic>?;
  if (data == null) {
    return [];
  }

  // Into the Abyss's depths are dungeons (`AbyssDepth extends Dungeon`).
  return [
    for (final key in ['dungeons', 'abyssDepths'])
      for (final dungeonJson in data[key] as List<dynamic>? ?? const [])
        Dungeon.fromJson(
          dungeonJson as Map<String, dynamic>,
          namespace: namespace,
        ),
  ];
}

List<Stronghold> parseStrongholds(
  Map<String, dynamic> json, {
  required String namespace,
}) {
  final data = json['data'] as Map<String, dynamic>?;
  if (data == null) {
    return [];
  }

  final strongholds = data['strongholds'] as List<dynamic>? ?? [];
  return strongholds
      .map((json) => json as Map<String, dynamic>)
      .map((json) => Stronghold.fromJson(json, namespace: namespace))
      .toList();
}

/// Parses all shop data from multiple data files.
ShopRegistry parseShop(
  List<Map<String, dynamic>> dataFiles, {
  List<CookingCategory>? cookingCategories,
}) {
  final purchases = <ShopPurchase>[];
  final categories = <ShopCategory>[];

  for (final json in dataFiles) {
    final namespace = json['namespace'] as String;
    final data = json['data'] as Map<String, dynamic>?;
    if (data == null) continue;

    // Parse shop purchases
    final purchasesJson = data['shopPurchases'] as List<dynamic>? ?? [];
    for (final purchaseJson in purchasesJson) {
      purchases.add(
        ShopPurchase.fromJson(
          purchaseJson as Map<String, dynamic>,
          namespace: namespace,
        ),
      );
    }

    // Parse shop categories
    final categoriesJson = data['shopCategories'] as List<dynamic>? ?? [];
    for (final categoryJson in categoriesJson) {
      categories.add(
        ShopCategory.fromJson(
          categoryJson as Map<String, dynamic>,
          namespace: namespace,
        ),
      );
    }
  }

  return ShopRegistry(
    purchases,
    categories,
    cookingCategories: cookingCategories,
  );
}

/// Builds a filter map for runecrafting mastery bonuses by examining each
/// recipe's product `itemType` and grouping categories accordingly.
///
/// The Melvor JSON `filter` field (e.g., "Rune", "Equipment") corresponds to
/// the product's `itemType`. "Equipment" matches both "Equipment" and "Weapon"
/// item types.
Map<String, Set<MelvorId>> _buildRunecraftingFilterMap(
  List<SkillDataEntry>? entries,
  ItemRegistry items,
) {
  if (entries == null) return const {};

  final filterToCategories = <String, Set<MelvorId>>{};

  for (final entry in entries) {
    final recipes = entry.data['recipes'] as List<dynamic>? ?? [];
    for (final recipe in recipes) {
      final json = recipe as Map<String, dynamic>;
      final categoryIdStr = json['categoryID'] as String?;
      if (categoryIdStr == null) continue;

      final productId = MelvorId.fromJsonWithNamespace(
        json['productID'] as String,
        defaultNamespace: entry.namespace,
      );
      final product = items.maybeById(productId);
      if (product == null) continue;

      final categoryId = MelvorId.fromJsonWithNamespace(
        categoryIdStr,
        defaultNamespace: entry.namespace,
      );

      // Map itemType to filter name. "Equipment" and "Weapon" both map to
      // the "Equipment" filter.
      final filter = switch (product.itemType) {
        'Equipment' || 'Weapon' => 'Equipment',
        _ => product.itemType,
      };
      (filterToCategories[filter] ??= {}).add(categoryId);
    }
  }

  return filterToCategories;
}

/// Parses mastery level bonuses for all skills.
MasteryBonusRegistry parseMasteryBonuses(
  Map<String, List<SkillDataEntry>> skillDataById,
  ItemRegistry items,
) {
  // Build filter maps from data for skills that use mastery bonus filters.
  final runecraftingFilterMap = _buildRunecraftingFilterMap(
    skillDataById['melvorD:Runecrafting'],
    items,
  );
  final filterMaps = <String, Map<String, Set<MelvorId>>>{
    'melvorD:Runecrafting': runecraftingFilterMap,
  };

  final skillBonuses = <SkillMasteryBonuses>[];

  for (final entry in skillDataById.entries) {
    final skillId = MelvorId.fromJson(entry.key);
    final filterMap = filterMaps[entry.key] ?? const {};
    final bonuses = <MasteryLevelBonus>[];

    // Collect bonuses from all data entries for this skill
    for (final dataEntry in entry.value) {
      bonuses.addAll(
        parseMasteryLevelBonuses(
          dataEntry.data,
          namespace: dataEntry.namespace,
          filterMap: filterMap,
        ),
      );
    }

    if (bonuses.isNotEmpty) {
      skillBonuses.add(SkillMasteryBonuses(skillId: skillId, bonuses: bonuses));
    }
  }

  return MasteryBonusRegistry(skillBonuses);
}

/// Parses mastery level unlocks (display-only descriptions) for all skills.
MasteryUnlockRegistry parseMasteryUnlocks(
  Map<String, List<SkillDataEntry>> skillDataById,
) {
  final skillUnlocks = <SkillMasteryUnlocks>[];

  for (final entry in skillDataById.entries) {
    final skillId = MelvorId.fromJson(entry.key);
    final unlocks = <MasteryLevelUnlock>[];

    // Collect unlocks from all data entries for this skill
    for (final dataEntry in entry.value) {
      unlocks.addAll(parseMasteryLevelUnlocks(dataEntry.data));
    }

    if (unlocks.isNotEmpty) {
      // Sort by level and remove duplicates
      unlocks.sort((a, b) => a.level.compareTo(b.level));
      skillUnlocks.add(SkillMasteryUnlocks(skillId: skillId, unlocks: unlocks));
    }
  }

  return MasteryUnlockRegistry(skillUnlocks);
}

/// Parses mastery pool bonuses (checkpoints) for all skills.
MasteryPoolBonusRegistry parseAllMasteryPoolBonuses(
  Map<String, List<SkillDataEntry>> skillDataById,
) {
  final skillBonuses = <SkillMasteryPoolBonuses>[];

  for (final entry in skillDataById.entries) {
    final skillId = MelvorId.fromJson(entry.key);
    final bonuses = <MasteryPoolBonus>[];

    // Collect bonuses from all data entries for this skill
    for (final dataEntry in entry.value) {
      bonuses.addAll(
        parseMasteryPoolBonuses(dataEntry.data, namespace: dataEntry.namespace),
      );
    }

    if (bonuses.isNotEmpty) {
      // Sort by percent ascending
      bonuses.sort((a, b) => a.percent.compareTo(b.percent));
      skillBonuses.add(
        SkillMasteryPoolBonuses(skillId: skillId, bonuses: bonuses),
      );
    }
  }

  return MasteryPoolBonusRegistry(skillBonuses);
}

/// Parses all agility data. Returns AgilityRegistry.
AgilityRegistry parseAgility(List<SkillDataEntry>? entries) {
  if (entries == null) {
    return AgilityRegistry(
      obstacles: const [],
      courses: const [],
      pillars: const [],
    );
  }

  List<T> parse<T>(
    String key,
    T Function(Map<String, dynamic> json, String namespace) fromJson,
  ) => [
    for (final entry in entries)
      for (final json in entry.data[key] as List<dynamic>? ?? const [])
        fromJson(json as Map<String, dynamic>, entry.namespace),
  ];

  // Courses first: an obstacle reads its levels from its course's slot, and
  // expansions add obstacles to the base game's course.
  final courses = parse(
    'courses',
    (json, namespace) => AgilityCourse.fromJson(json, namespace: namespace),
  );
  final coursesByRealm = {for (final course in courses) course.realm: course};
  return AgilityRegistry(
    obstacles: parse(
      'obstacles',
      (json, namespace) => AgilityObstacle.fromJson(
        json,
        namespace: namespace,
        courses: coursesByRealm,
      ),
    ),
    courses: courses,
    pillars: parse(
      'pillars',
      (json, namespace) => AgilityPillar.fromJson(json, namespace: namespace),
    ),
  );
}

/// Parses all summoning data. Returns SummoningRegistry.
SummoningRegistry parseSummoning(
  List<SkillDataEntry>? entries, {
  required ItemRegistry items,
}) {
  if (entries == null) return SummoningRegistry(const []);

  final actions = <SummoningAction>[];
  for (final entry in entries) {
    final recipes = entry.data['recipes'] as List<dynamic>?;
    if (recipes != null) {
      actions.addAll(
        recipes.map(
          (json) => SummoningAction.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
            itemById: items.byId,
          ),
        ),
      );
    }
  }
  return SummoningRegistry(actions);
}

/// Parses all astrology data. Returns AstrologyRegistry.
AstrologyRegistry parseAstrology(List<SkillDataEntry>? entries) {
  if (entries == null) return const AstrologyRegistry([]);

  final actions = <AstrologyAction>[];
  for (final entry in entries) {
    final recipes = entry.data['recipes'] as List<dynamic>?;
    if (recipes != null) {
      actions.addAll(
        recipes.map(
          (json) => AstrologyAction.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }
  }
  return AstrologyRegistry(actions).withCache();
}

/// Parses all alt magic data. Returns AltMagicRegistry.
AltMagicRegistry parseAltMagic(List<SkillDataEntry>? entries) {
  if (entries == null) return const AltMagicRegistry([]);

  final actions = <AltMagicAction>[];
  DropTable? randomShards;
  for (final entry in entries) {
    final shards = entry.data['randomShards'] as List<dynamic>?;
    if (shards != null && shards.isNotEmpty) {
      randomShards = DropTable([
        for (final shard in shards)
          DropTableEntry.fromJson(shard as Map<String, dynamic>),
      ]);
    }
    final altSpells = entry.data['altSpells'] as List<dynamic>?;
    if (altSpells != null) {
      actions.addAll(
        altSpells.map(
          (json) => AltMagicAction.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }
  }
  return AltMagicRegistry(actions, randomShards: randomShards).withCache();
}

/// One item of an `itemConversions` list (`toTownship` or `fromTownship`).
typedef _ItemConversion = ({
  MelvorId resourceId,
  MelvorId itemId,
  int baseCost,
  List<ShopRequirement> requirements,
});

Iterable<_ItemConversion> _parseItemConversions(
  Object? json,
  SkillDataEntry entry,
) sync* {
  for (final conversion in json as List<dynamic>? ?? const <dynamic>[]) {
    final conversionMap = conversion as Map<String, dynamic>;
    final resourceId = MelvorId.fromJsonWithNamespace(
      conversionMap['resourceID'] as String,
      defaultNamespace: entry.namespace,
    );
    for (final item in conversionMap['items'] as List<dynamic>? ?? const []) {
      final itemMap = item as Map<String, dynamic>;
      yield (
        resourceId: resourceId,
        itemId: MelvorId.fromJsonWithNamespace(
          itemMap['itemID'] as String,
          defaultNamespace: entry.namespace,
        ),
        baseCost: itemMap['baseCost'] as int? ?? 0,
        requirements: ShopRequirement.parseRequirements(
          itemMap['unlockRequirements'] as List<dynamic>?,
          namespace: entry.namespace,
        ),
      );
    }
  }
}

/// Parses all township data. Returns TownshipRegistry.
TownshipRegistry parseTownship(List<SkillDataEntry>? allEntries) {
  // Abyssal biomes, buildings and tasks carry their realm and abyssal tier.
  final entries = allEntries;
  if (entries == null) return const TownshipRegistry.empty();

  final buildings = <TownshipBuilding>[];
  final biomes = <TownshipBiome>[];
  final resources = <TownshipResource>[];
  final deities = <TownshipDeity>[];
  final trades = <TownshipTrade>[];
  final conversions = <TownshipConversion>[];
  final seasons = <TownshipSeason>[];
  final tasks = <TownshipTask>[];
  final casualTasks = <TownshipTask>[];
  final buildingDisplayOrderEntries = <DisplayOrderEntry>[];

  for (final entry in entries) {
    // Parse buildings
    final buildingsJson = entry.data['buildings'] as List<dynamic>?;
    if (buildingsJson != null) {
      buildings.addAll(
        buildingsJson.map(
          (json) => TownshipBuilding.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }

    // Parse building display order
    final displayOrderJson =
        entry.data['buildingDisplayOrder'] as List<dynamic>?;
    if (displayOrderJson != null) {
      buildingDisplayOrderEntries.addAll(
        displayOrderJson.map(
          (json) => DisplayOrderEntry.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }

    // Parse biomes
    final biomesJson = entry.data['biomes'] as List<dynamic>?;
    if (biomesJson != null) {
      biomes.addAll(
        biomesJson.map(
          (json) => TownshipBiome.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }

    // Parse resources
    final resourcesJson = entry.data['resources'] as List<dynamic>?;
    if (resourcesJson != null) {
      resources.addAll(
        resourcesJson.map(
          (json) => TownshipResource.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }

    // Parse deities (worships)
    final worshipsJson = entry.data['worships'] as List<dynamic>?;
    if (worshipsJson != null) {
      deities.addAll(
        worshipsJson.map(
          (json) => TownshipDeity.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }

    // Parse seasons
    final seasonsJson = entry.data['seasons'] as List<dynamic>?;
    if (seasonsJson != null) {
      seasons.addAll(
        seasonsJson.map(
          (json) => TownshipSeason.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }

    // Parse item conversions: fromTownship are the Trading Post's trades,
    // toTownship turn bank items into resources.
    final itemConversions =
        entry.data['itemConversions'] as Map<String, dynamic>?;
    if (itemConversions != null) {
      for (final (:resourceId, :itemId, :baseCost, :requirements)
          in _parseItemConversions(itemConversions['fromTownship'], entry)) {
        trades.add(
          TownshipTrade(
            itemId: itemId,
            resourceId: resourceId,
            baseCost: baseCost,
            requirements: requirements,
          ),
        );
      }
      for (final (:resourceId, :itemId, :baseCost, :requirements)
          in _parseItemConversions(itemConversions['toTownship'], entry)) {
        conversions.add(
          TownshipConversion(
            itemId: itemId,
            resourceId: resourceId,
            baseCost: baseCost,
            requirements: requirements,
          ),
        );
      }
    }

    // Parse tasks
    final tasksJson = entry.data['tasks'] as List<dynamic>?;
    if (tasksJson != null) {
      tasks.addAll(
        tasksJson.map(
          (json) => TownshipTask.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }

    // Parse casual tasks
    final casualTasksJson = entry.data['casualTasks'] as List<dynamic>?;
    if (casualTasksJson != null) {
      casualTasks.addAll(
        casualTasksJson.map(
          (json) => TownshipTask.casualFromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
        ),
      );
    }
  }

  // Compute building display order
  final buildingDisplayOrder = computeDisplayOrder(buildingDisplayOrderEntries);
  final buildingSortIndex = buildDisplayOrderIndex(buildingDisplayOrder);

  // Compute upgradesTo by inverting upgradesFrom links.
  final upgradesTo = <MelvorId, MelvorId>{};
  for (final building in buildings) {
    if (building.upgradesFrom != null) {
      upgradesTo[building.upgradesFrom!] = building.id;
    }
  }

  return TownshipRegistry(
    buildings: buildings,
    biomes: biomes,
    resources: resources,
    deities: deities,
    trades: trades,
    conversions: conversions,
    seasons: seasons,
    tasks: tasks,
    casualTasks: casualTasks,
    buildingSortIndex: buildingSortIndex,
    upgradesTo: upgradesTo,
  );
}

/// Parses the global randomGems drop table from data files.
/// Returns a DropTable if found, or null if not present.
DropTable? parseRandomGems(List<Map<String, dynamic>> dataFiles) =>
    parseDropTable(dataFiles, 'randomGems');

/// Parses the global random item table [key] (`randomGems`,
/// `randomSuperiorGems`, `randomAbyssalGems`, `randomFragments`,
/// `randomFiremakingOils`), or null when no loaded package has one.
DropTable? parseDropTable(List<Map<String, dynamic>> dataFiles, String key) {
  for (final json in dataFiles) {
    final data = json['data'] as Map<String, dynamic>?;
    if (data == null) continue;

    final randomGems = data[key] as List<dynamic>?;
    if (randomGems == null || randomGems.isEmpty) continue;

    final entries = randomGems
        .map((gem) => DropTableEntry.fromJson(gem as Map<String, dynamic>))
        .toList();
    return DropTable(entries);
  }
  return null;
}

/// Parses the jewelry a bird nest can turn into (woodcuttingJewelryChance):
/// the products of the crafting Necklaces and Rings recipes, except those the
/// woodcutting data bans (Melvor: `Woodcutting.postDataRegistration`).
/// Returns null when the data holds no jewelry.
DropTable? parseRandomJewelry(Map<String, List<SkillDataEntry>> skillDataById) {
  const jewelryCategories = {'melvorF:Necklaces', 'melvorF:Rings'};
  final banned = <MelvorId>{};
  for (final entry
      in skillDataById['melvorD:Woodcutting'] ?? const <SkillDataEntry>[]) {
    // cspell:disable-next-line
    final ids = entry.data['bannedJewleryIDs'] as List<dynamic>? ?? const [];
    for (final id in ids) {
      banned.add(
        MelvorId.fromJsonWithNamespace(
          id as String,
          defaultNamespace: entry.namespace,
        ),
      );
    }
  }

  final entries = <DropTableEntry>[];
  for (final entry
      in skillDataById['melvorD:Crafting'] ?? const <SkillDataEntry>[]) {
    final recipes = entry.data['recipes'] as List<dynamic>? ?? const [];
    for (final recipe in recipes.cast<Map<String, dynamic>>()) {
      final category = MelvorId.fromJsonWithNamespace(
        recipe['categoryID'] as String,
        defaultNamespace: entry.namespace,
      );
      if (!jewelryCategories.contains(category.toJson())) continue;
      final product = MelvorId.fromJsonWithNamespace(
        recipe['productID'] as String,
        defaultNamespace: entry.namespace,
      );
      if (banned.contains(product)) continue;
      entries.add(
        DropTableEntry(
          itemID: product,
          minQuantity: 1,
          maxQuantity: 1,
          weight: 1,
        ),
      );
    }
  }
  return entries.isEmpty ? null : DropTable(entries);
}

/// Parses all skill-level drops from multiple JSON sources.
/// Returns a map from Skill to list of Droppable items.
Map<Skill, List<Droppable>> parseSkillDrops(
  Map<String, List<SkillDataEntry>> skillDataById,
) {
  final result = <Skill, List<Droppable>>{};

  for (final entry in skillDataById.entries) {
    final skillIdString = entry.key;
    final dataEntries = entry.value;

    // Determine the Skill enum from the skill ID
    final skillId = MelvorId.fromJson(skillIdString);
    final skill = Skill.values.where((e) => e.id == skillId).firstOrNull;
    if (skill == null) {
      // Skip unknown skills (e.g., combat sub-skills without actions)
      continue;
    }

    final drops = <Droppable>[];

    for (final dataEntry in dataEntries) {
      final namespace = dataEntry.namespace;
      final data = dataEntry.data;

      // Parse rareDrops (e.g., Gold Topaz Ring, Circlet of Rhaelyx)
      // These have complex chance calculations based on level or mastery.
      final rareDropsJson = data['rareDrops'] as List<dynamic>?;
      if (rareDropsJson != null) {
        for (final rareDrop in rareDropsJson) {
          final rareDropMap = rareDrop as Map<String, dynamic>;
          final itemId = MelvorId.fromJsonWithNamespace(
            rareDropMap['itemID'] as String,
            defaultNamespace: namespace,
          );
          final quantity = rareDropMap['quantity'] as int? ?? 1;
          final gameModeIds = {
            for (final id
                in rareDropMap['gamemodes'] as List<dynamic>? ?? const [])
              MelvorId.fromJsonWithNamespace(
                id as String,
                defaultNamespace: namespace,
              ),
          };
          final altItemJson = rareDropMap['altItemID'] as String?;
          final altItemId = altItemJson == null
              ? null
              : MelvorId.fromJsonWithNamespace(
                  altItemJson,
                  defaultNamespace: namespace,
                );

          // Parse requirements (optional)
          MelvorId? requiredItemId;
          final requirements = rareDropMap['requirements'] as List<dynamic>?;
          if (requirements != null && requirements.isNotEmpty) {
            for (final req in requirements) {
              final reqMap = req as Map<String, dynamic>;
              if (reqMap['type'] == 'ItemFound') {
                requiredItemId = MelvorId.fromJsonWithNamespace(
                  reqMap['itemID'] as String,
                  defaultNamespace: namespace,
                );
                break;
              }
            }
          }

          final calculator = DropChanceCalculator.fromJson(
            rareDropMap['chance'] as Map<String, dynamic>,
          );

          final realmsJson = rareDropMap['realms'] as List<dynamic>? ?? [];
          drops.add(
            RareDrop(
              itemId: itemId,
              chance: calculator,
              count: quantity,
              requiredItemId: requiredItemId,
              altItemId: altItemId,
              realms: {
                for (final realm in realmsJson)
                  Realm.fromJsonField(realm, namespace: namespace),
              },
              gameModeIds: gameModeIds,
            ),
          );
        }
      }
    }

    if (drops.isNotEmpty) {
      result[skill] = drops;
    }
  }

  // Note: Mining gems are NOT added here as a skill-level drop.
  // They are handled separately in DropsRegistry.

  return result;
}

/// Builds a DropsRegistry from parsed skill drops data.
DropsRegistry buildDropsRegistry(
  Map<String, List<SkillDataEntry>> skillDataById,
  List<Map<String, dynamic>> dataFiles,
) {
  final randomGems = parseRandomGems(dataFiles);
  if (randomGems == null) {
    throw StateError('randomGems data missing from game data');
  }
  final skillDrops = parseSkillDrops(skillDataById);
  final randomJewelry = parseRandomJewelry(skillDataById);

  // Fishing junk and special drop tables (shared across all areas).
  final fishingEntries = skillDataById['melvorD:Fishing'];
  final fishingJunk = parseFishingJunk(fishingEntries);
  final fishingSpecial = parseFishingSpecial(fishingEntries);

  final superiorGems = parseDropTable(dataFiles, 'randomSuperiorGems');

  return DropsRegistry(
    skillDrops,
    randomGems: randomGems,
    randomSuperiorGems: superiorGems,
    randomJewelry: randomJewelry,
    randomAbyssalGems: parseDropTable(dataFiles, 'randomAbyssalGems'),
    randomFragments: parseDropTable(dataFiles, 'randomFragments'),
    randomFiremakingOils: parseDropTable(dataFiles, 'randomFiremakingOils'),
    fishingJunk: fishingJunk,
    fishingSpecialByRealm: fishingSpecial,
    modifierItems: ModifierItemScopes.fromData(dataFiles),
    astrologyRandomItemChances: parseAstrologyRandomItemChances(
      skillDataById['melvorD:Astrology'],
    ),
  );
}

/// Astrology's `baseRandomItemChances`: each stardust's chance, in percent,
/// to be found by a constellation that lists it.
Map<MelvorId, double> parseAstrologyRandomItemChances(
  List<SkillDataEntry>? entries,
) => {
  for (final SkillDataEntry(:namespace, :data) in entries ?? const [])
    for (final json
        in (data['baseRandomItemChances'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>())
      MelvorId.fromJsonWithNamespace(
        json['itemID'] as String,
        defaultNamespace: namespace,
      ): (json['chance'] as num)
          .toDouble(),
};

/// Parses modifier metadata (display format definitions) from data files.
ModifierMetadataRegistry parseModifierMetadata(
  List<Map<String, dynamic>> dataFiles,
) {
  final modifiers = <ModifierMetadata>[];

  for (final json in dataFiles) {
    final data = json['data'] as Map<String, dynamic>?;
    if (data == null) continue;

    final modifiersJson = data['modifiers'] as List<dynamic>?;
    if (modifiersJson == null) continue;

    for (final modifierJson in modifiersJson) {
      modifiers.add(
        ModifierMetadata.fromJson(modifierJson as Map<String, dynamic>),
      );
    }
  }

  return ModifierMetadataRegistry(modifiers);
}

/// Parses slayer areas from a data file.
List<SlayerArea> parseSlayerAreas(
  Map<String, dynamic> json, {
  required String namespace,
}) {
  final data = json['data'] as Map<String, dynamic>?;
  if (data == null) {
    return [];
  }

  return maybeList(
        data['slayerAreas'],
        (json) => SlayerArea.fromJson(json, namespace: namespace),
      ) ??
      [];
}

/// Parses slayer task categories from a data file.
List<SlayerTaskCategory> parseSlayerTaskCategories(
  Map<String, dynamic> json, {
  required String namespace,
}) {
  final data = json['data'] as Map<String, dynamic>?;
  if (data == null) {
    return [];
  }

  return maybeList(
        data['slayerTaskCategories'],
        (json) => SlayerTaskCategory.fromJson(json, namespace: namespace),
      ) ??
      [];
}

/// Parses every achievement (`steamAchievements`) from the data files.
AchievementRegistry parseAchievements(
  List<Map<String, dynamic>> dataFiles, {
  required AchievementNames names,
}) {
  final achievements = <Achievement>[];
  for (final json in dataFiles) {
    final namespace = json['namespace'] as String;
    final data = json['data'] as Map<String, dynamic>?;
    if (data == null) continue;
    for (final achievementJson
        in data['steamAchievements'] as List<dynamic>? ?? const []) {
      achievements.add(
        parseAchievement(
          achievementJson as Map<String, dynamic>,
          namespace: namespace,
          names: names,
        ),
      );
    }
  }
  return AchievementRegistry(achievements);
}

/// Parses every game mode from the data files.
GameModeRegistry parseGameModes(List<Map<String, dynamic>> dataFiles) {
  final modes = <GameMode>[];
  for (final json in dataFiles) {
    final namespace = json['namespace'] as String;
    final data = json['data'] as Map<String, dynamic>?;
    if (data == null) continue;
    final modesJson = data['gamemodes'] as List<dynamic>? ?? [];
    for (final modeJson in modesJson) {
      modes.add(
        GameMode.fromJson(
          modeJson as Map<String, dynamic>,
          namespace: namespace,
        ),
      );
    }
  }
  return GameModeRegistry(modes);
}

/// Parses every prayer from the data files.
PrayerRegistry parsePrayers(List<Map<String, dynamic>> dataFiles) {
  final prayers = <Prayer>[];
  for (final json in dataFiles) {
    final namespace = json['namespace'] as String;
    final data = json['data'] as Map<String, dynamic>?;
    if (data == null) continue;
    for (final prayerJson in data['prayers'] as List<dynamic>? ?? const []) {
      prayers.add(
        Prayer.fromJson(
          prayerJson as Map<String, dynamic>,
          namespace: namespace,
        ),
      );
    }
  }
  return PrayerRegistry(prayers);
}

/// Parses all pet data from multiple data files.
PetRegistry parsePets(List<Map<String, dynamic>> dataFiles) {
  final pets = <Pet>[];
  final skillPetIds = <MelvorId, List<MelvorId>>{};

  for (final json in dataFiles) {
    final namespace = json['namespace'] as String;
    final data = json['data'] as Map<String, dynamic>?;
    if (data == null) continue;

    for (final skillJson in data['skillData'] as List<dynamic>? ?? const []) {
      final skillMap = skillJson as Map<String, dynamic>;
      final petIds = (skillMap['data'] as Map<String, dynamic>)['pets'];
      if (petIds is! List<dynamic>) continue;
      final skillId = MelvorId.fromJsonWithNamespace(
        skillMap['skillID'] as String,
        defaultNamespace: namespace,
      );
      skillPetIds
          .putIfAbsent(skillId, () => [])
          .addAll(
            petIds.map(
              (id) => MelvorId.fromJsonWithNamespace(
                id as String,
                defaultNamespace: namespace,
              ),
            ),
          );
    }

    final petsJson = data['pets'] as List<dynamic>? ?? [];
    for (final petJson in petsJson) {
      pets.add(
        Pet.fromJson(petJson as Map<String, dynamic>, namespace: namespace),
      );
    }
  }

  return PetRegistry(pets, skillPetIds: skillPetIds);
}

/// Parses Cartography's paper recipes from every package that adds some,
/// with a map upgrade action for each of [digSites].
CartographyRegistry parseCartography(
  List<SkillDataEntry>? entries, {
  required ItemRegistry items,
  required List<DigSite> digSites,
  required ModifierMetadataRegistry metadata,
}) {
  if (entries == null) return const CartographyRegistry.empty();
  List<dynamic> list(SkillDataEntry entry, String key) =>
      entry.data[key] as List<dynamic>? ?? const [];
  return CartographyRegistry(
    digSites: digSites,
    worldMaps: [
      for (final entry in entries)
        ...parseWorldMaps(
          list(entry, 'worldMaps').cast<Map<String, dynamic>>(),
          list(entry, 'mapPortals').cast<Map<String, dynamic>>(),
          namespace: entry.namespace,
        ),
    ],
    travelEvents: [
      for (final entry in entries)
        for (final json in list(entry, 'travelEvents'))
          TravelEvent.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
    ],
    refinementSlotCosts: [
      for (final entry in entries)
        for (final json in list(entry, 'refinementSlotCosts'))
          ItemCurrencyCosts.fromJson(
            json as Map<String, dynamic>,
            namespace: entry.namespace,
          ),
    ],
    refinementChoices: [
      for (final entry in entries)
        for (final slot in list(entry, 'refinementModifiers'))
          [
            for (final json in slot as List<dynamic>)
              parseLegacyModifier(
                json as Map<String, dynamic>,
                namespace: entry.namespace,
                metadata: metadata,
              ),
          ],
    ],
    paperRecipes: [
      for (final entry in entries)
        for (final json
            in (entry.data['paperRecipes'] as List<dynamic>? ?? const [])
                .cast<Map<String, dynamic>>())
          PaperRecipe.fromJson(
            json,
            namespace: entry.namespace,
            itemName: (id) => items.byId(id).name,
          ),
    ],
  );
}

/// Parses Archaeology's dig sites, tools and museum rewards.
ArchaeologyRegistry parseArchaeology(
  List<SkillDataEntry>? entries, {
  required ItemRegistry items,
}) {
  if (entries == null) return ArchaeologyRegistry.empty();
  final digSites = <DigSite>[];
  final tools = <ArchaeologyTool>[];
  final rewards = <MuseumReward>[];
  for (final entry in entries) {
    List<Map<String, dynamic>> list(String key) =>
        (entry.data[key] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>();
    for (final json in list('digSites')) {
      digSites.add(DigSite.fromJson(json, namespace: entry.namespace));
    }
    for (final json in list('tools')) {
      tools.add(ArchaeologyTool.fromJson(json, namespace: entry.namespace));
    }
    for (final json in list('museumRewards')) {
      rewards.add(MuseumReward.fromJson(json, namespace: entry.namespace));
    }
  }
  return ArchaeologyRegistry(
    digSites: digSites,
    tools: tools,
    museumRewards: rewards,
    genericArtefactIds: {
      for (final item in items.all)
        if (item.isGenericArtefact) item.id,
    },
  );
}
