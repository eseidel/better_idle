import 'package:logic/src/data/achievements.dart';
import 'package:logic/src/data/action_id.dart';
import 'package:logic/src/data/actions.dart';
import 'package:logic/src/data/ancient_relics.dart';
import 'package:logic/src/data/attack_styles.dart';
import 'package:logic/src/data/cache.dart';
import 'package:logic/src/data/combat_effects/combat_effect_registry.dart';
import 'package:logic/src/data/combat_rules.dart';
import 'package:logic/src/data/combat_spells.dart';
import 'package:logic/src/data/corruption.dart';
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/game_mode.dart';
import 'package:logic/src/data/item_synergies.dart';
import 'package:logic/src/data/item_upgrades.dart';
import 'package:logic/src/data/level_cap_increases.dart';
import 'package:logic/src/data/melvor_data.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/pets.dart';
import 'package:logic/src/data/prayer.dart';
import 'package:logic/src/data/readables.dart';
import 'package:logic/src/data/realm.dart';
import 'package:logic/src/data/shop.dart';
import 'package:logic/src/data/skill_tree.dart';
import 'package:logic/src/data/slayer.dart';
import 'package:logic/src/data/subcategories.dart';
import 'package:logic/src/data/summoning_synergy.dart';
import 'package:logic/src/data/township.dart';
import 'package:logic/src/data/xp.dart';
import 'package:logic/src/golbin_raid/raid_data.dart';
import 'package:logic/src/types/drop.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/mastery.dart';
import 'package:logic/src/types/mastery_pool_bonus.dart';
import 'package:logic/src/types/mastery_unlock.dart';
import 'package:logic/src/types/modifier_metadata.dart';
import 'package:logic/src/types/modifier_table.dart';
import 'package:logic/src/types/modifier_value_cache.dart';
import 'package:meta/meta.dart';

/// Compares two values by their index in a sort map.
/// Items in the map come before items not in it.
/// Items not in the map maintain stable relative ordering (returns 0).
int compareByIndex<K>(Map<K, int> sortIndex, K a, K b) {
  final indexA = sortIndex[a];
  final indexB = sortIndex[b];
  if (indexA == null && indexB == null) return 0;
  if (indexA == null) return 1;
  if (indexB == null) return -1;
  return indexA.compareTo(indexB);
}

@immutable
class Registries {
  Registries({
    required this.items,
    required this.drops,
    required this.equipmentSlots,
    required this.woodcutting,
    required this.mining,
    required this.firemaking,
    required this.fishing,
    required this.cooking,
    required this.smithing,
    required this.fletching,
    required this.crafting,
    required this.herblore,
    required this.runecrafting,
    required this.thieving,
    required this.agility,
    required this.farming,
    required this.summoning,
    required this.astrology,
    required this.altMagic,
    required this.archaeology,
    required this.cartography,
    required this.combat,
    required this.spells,
    required this.shop,
    required this.masteryBonuses,
    required this.masteryUnlocks,
    required this.masteryPoolBonuses,
    required this.summoningSynergies,
    required this.township,
    required this.modifierMetadata,
    required this.itemUpgrades,
    required this.slayer,
    required this.pets,
    required this.prayers,
    required this.corruption,
    required this.attackStyles,
    required this.gameModes,
    required this.itemSynergies,
    required this.combatEffects,
    required this.achievements,
    required this.readables,
    required this.golbinRaid,
    required Map<MelvorId, int> bankSortIndex,
    this.ancientRelics = const AncientRelicRegistry.empty(),
    this.levelCapIncreases = const SkillLevelCapIncreaseRegistry.empty(),
    this.expansions = const {},
    RealmRegistry? realms,
    DamageTypeRegistry? damageTypes,
    this.skillTrees = const SkillTreeRegistry.empty(),
    this.harvesting = const HarvestingRegistry.empty(),
    CombatTriangleSetRegistry? combatTriangleSets,
  }) : _bankSortIndex = bankSortIndex,
       realms = realms ?? RealmRegistry.base,
       damageTypes = damageTypes ?? DamageTypeRegistry.base,
       combatTriangleSets =
           combatTriangleSets ?? CombatTriangleSetRegistry.base,
       _testActions = null;

  factory Registries.test({
    List<Item> items = const [],
    List<Action> actions = const [],
    ShopRegistry? shop,
    MasteryBonusRegistry? masteryBonuses,
    MasteryUnlockRegistry? masteryUnlocks,
    MasteryPoolBonusRegistry? masteryPoolBonuses,
    SummoningSynergyRegistry? summoningSynergies,
    TownshipRegistry? township,
    AgilityRegistry? agility,
    AstrologyRegistry? astrology,
    SlayerRegistry? slayer,
    CombatRegistry? combat,
    SpellRegistry? spells,
    FarmingRegistry? farming,
    ItemUpgradeRegistry? itemUpgrades,
    GameModeRegistry? gameModes,
    AncientRelicRegistry? ancientRelics,
    SkillLevelCapIncreaseRegistry? levelCapIncreases,
    ItemSynergyRegistry? itemSynergies,
    PrayerRegistry? prayers,
    CorruptionData? corruption,
    AttackStyleRegistry? attackStyles,
    CombatEffectRegistry? combatEffects,
    AchievementRegistry? achievements,
    ReadableRegistry? readables,
    GolbinRaidRegistry? golbinRaid,
    ArchaeologyRegistry? archaeology,
    CartographyRegistry? cartography,
    Map<MelvorId, int>? bankSortIndex,
    Set<Expansion> expansions = const {},
    RealmRegistry? realms,
    DamageTypeRegistry? damageTypes,
    SkillTreeRegistry skillTrees = const SkillTreeRegistry.empty(),
    CombatTriangleSetRegistry? combatTriangleSets,
  }) {
    // For tests, we store actions in a separate list that overrides
    // the allActions getter. This allows tests to use generic SkillAction
    // instances without needing skill-specific subclasses. Farming crops are
    // folded in from the farming registry so fixtures see the same actions
    // production does without every farming test restating its crops.
    return Registries._test(
      items: ItemRegistry(items),
      drops: DropsRegistry(
        {},
        randomGems: const Drop(MelvorId('test:Gem'), rate: 0),
      ),
      equipmentSlots: const EquipmentSlotRegistry.empty(),
      shop: shop ?? ShopRegistry(const [], const []),
      masteryBonuses: masteryBonuses ?? MasteryBonusRegistry([]),
      masteryUnlocks: masteryUnlocks ?? MasteryUnlockRegistry(const []),
      masteryPoolBonuses:
          masteryPoolBonuses ?? MasteryPoolBonusRegistry(const []),
      summoningSynergies:
          summoningSynergies ?? const SummoningSynergyRegistry([]),
      township: township ?? const TownshipRegistry.empty(),
      agility:
          agility ??
          AgilityRegistry(
            obstacles: const [],
            courses: const [],
            pillars: const [],
          ),
      astrology: astrology ?? const AstrologyRegistry([]),
      modifierMetadata: const ModifierMetadataRegistry.empty(),
      slayer:
          slayer ??
          SlayerRegistry(
            taskCategories: SlayerTaskCategoryRegistry(const []),
            areas: SlayerAreaRegistry(const []),
          ),
      bankSortIndex: bankSortIndex ?? {},
      testActions: [
        ...actions,
        ...?farming?.crops,
        ...?archaeology?.digSites,
        ...?cartography?.actions,
      ],
      archaeology: archaeology,
      cartography: cartography,
      combat: combat,
      spells: spells,
      farming: farming,
      itemUpgrades: itemUpgrades,
      gameModes: gameModes,
      ancientRelics: ancientRelics,
      levelCapIncreases: levelCapIncreases,
      itemSynergies: itemSynergies,
      prayers: prayers,
      corruption: corruption,
      attackStyles: attackStyles,
      combatEffects: combatEffects,
      expansions: expansions,
      achievements: achievements,
      readables: readables,
      realms: realms,
      damageTypes: damageTypes,
      skillTrees: skillTrees,
      combatTriangleSets: combatTriangleSets,
      golbinRaid: golbinRaid,
    );
  }

  /// Internal constructor for test fixtures that stores actions directly.
  Registries._test({
    required this.items,
    required this.drops,
    required this.equipmentSlots,
    required this.shop,
    required this.masteryBonuses,
    required this.masteryUnlocks,
    required this.masteryPoolBonuses,
    required this.summoningSynergies,
    required this.township,
    required this.agility,
    required this.astrology,
    required this.modifierMetadata,
    required this.slayer,
    required Map<MelvorId, int> bankSortIndex,
    required List<Action> testActions,
    CombatRegistry? combat,
    SpellRegistry? spells,
    FarmingRegistry? farming,
    ItemUpgradeRegistry? itemUpgrades,
    GameModeRegistry? gameModes,
    AncientRelicRegistry? ancientRelics,
    SkillLevelCapIncreaseRegistry? levelCapIncreases,
    ItemSynergyRegistry? itemSynergies,
    PrayerRegistry? prayers,
    CorruptionData? corruption,
    AttackStyleRegistry? attackStyles,
    CombatEffectRegistry? combatEffects,
    this.expansions = const {},
    AchievementRegistry? achievements,
    ReadableRegistry? readables,
    RealmRegistry? realms,
    DamageTypeRegistry? damageTypes,
    this.skillTrees = const SkillTreeRegistry.empty(),
    CombatTriangleSetRegistry? combatTriangleSets,
    GolbinRaidRegistry? golbinRaid,
    ArchaeologyRegistry? archaeology,
    CartographyRegistry? cartography,
  }) : pets = const PetRegistry.empty(),
       harvesting = const HarvestingRegistry.empty(),
       realms = realms ?? RealmRegistry.base,
       damageTypes = damageTypes ?? DamageTypeRegistry.base,
       combatTriangleSets =
           combatTriangleSets ?? CombatTriangleSetRegistry.base,
       golbinRaid = golbinRaid ?? const GolbinRaidRegistry.empty(),
       archaeology = archaeology ?? ArchaeologyRegistry.empty(),
       cartography = cartography ?? const CartographyRegistry.empty(),
       achievements = achievements ?? const AchievementRegistry.empty(),
       prayers = prayers ?? const PrayerRegistry.empty(),
       corruption = corruption ?? CorruptionData.empty,
       attackStyles = attackStyles ?? const AttackStyleRegistry.empty(),
       gameModes = gameModes ?? const GameModeRegistry.empty(),
       ancientRelics = ancientRelics ?? const AncientRelicRegistry.empty(),
       levelCapIncreases =
           levelCapIncreases ?? const SkillLevelCapIncreaseRegistry.empty(),
       itemSynergies = itemSynergies ?? const ItemSynergyRegistry.empty(),
       readables = readables ?? const ReadableRegistry.empty(),
       combatEffects = combatEffects ?? CombatEffectRegistry.empty,
       _bankSortIndex = bankSortIndex,
       _testActions = testActions,
       woodcutting = const WoodcuttingRegistry([]),
       mining = const MiningRegistry([]),
       firemaking = const FiremakingRegistry([]),
       fishing = FishingRegistry(actions: const [], areas: const []),
       cooking = CookingRegistry(actions: const [], categories: const []),
       smithing = SmithingRegistry(actions: const [], categories: const []),
       fletching = FletchingRegistry(actions: const [], categories: const []),
       crafting = CraftingRegistry(actions: const [], categories: const []),
       herblore = HerbloreRegistry(actions: const [], categories: const []),
       runecrafting = RunecraftingRegistry.empty(),
       thieving = ThievingRegistry(actions: const [], areas: const []),
       farming =
           farming ??
           FarmingRegistry(
             crops: const [],
             categories: const [],
             plots: const [],
           ),
       summoning = SummoningRegistry(const []),
       altMagic = const AltMagicRegistry([]),
       spells = spells ?? SpellRegistry.empty(),
       itemUpgrades = itemUpgrades ?? ItemUpgradeRegistry.empty,
       combat =
           combat ??
           CombatRegistry(
             monsters: const [],
             areas: CombatAreaRegistry(const []),
             dungeons: DungeonRegistry(const []),
             strongholds: StrongholdRegistry(const []),
           );

  final ItemRegistry items;
  final DropsRegistry drops;
  final EquipmentSlotRegistry equipmentSlots;
  final ShopRegistry shop;
  final MasteryBonusRegistry masteryBonuses;
  final MasteryUnlockRegistry masteryUnlocks;
  final MasteryPoolBonusRegistry masteryPoolBonuses;
  final SummoningSynergyRegistry summoningSynergies;
  final TownshipRegistry township;
  final ModifierMetadataRegistry modifierMetadata;

  /// Golbin Raid's starting kit, item offers, crate and modifiers.
  final GolbinRaidRegistry golbinRaid;
  final ItemUpgradeRegistry itemUpgrades;
  final SlayerRegistry slayer;
  final Map<MelvorId, int> _bankSortIndex;

  // Skill registries
  final WoodcuttingRegistry woodcutting;
  final MiningRegistry mining;
  final FiremakingRegistry firemaking;
  final FishingRegistry fishing;
  final CookingRegistry cooking;
  final SmithingRegistry smithing;
  final FletchingRegistry fletching;
  final CraftingRegistry crafting;
  final HerbloreRegistry herblore;
  final RunecraftingRegistry runecrafting;
  final ThievingRegistry thieving;
  final AgilityRegistry agility;
  final FarmingRegistry farming;
  final SummoningRegistry summoning;
  final AstrologyRegistry astrology;
  final AltMagicRegistry altMagic;
  final ArchaeologyRegistry archaeology;
  final CartographyRegistry cartography;

  /// Harvesting's veins (Into the Abyss); empty without it.
  final HarvestingRegistry harvesting;
  final CombatRegistry combat;

  /// Combat spells: spellbooks, attack spells, curses and auras.
  final SpellRegistry spells;
  final PetRegistry pets;
  final PrayerRegistry prayers;

  /// Into the Abyss's Corruption skill: its corruptions and applicators.
  final CorruptionData corruption;

  /// What each attack style gives the player while selected.
  final AttackStyleRegistry attackStyles;
  final GameModeRegistry gameModes;

  /// Ancient Relics and each skill's relic sets (Ancient Relics mode).
  final AncientRelicRegistry ancientRelics;

  /// Level cap raises game modes hand out (Ancient Relics mode).
  final SkillLevelCapIncreaseRegistry levelCapIncreases;
  final ItemSynergyRegistry itemSynergies;
  final ReadableRegistry readables;

  /// Combat effects, effect groups and tables, and monster passives.
  final CombatEffectRegistry combatEffects;

  /// The expansions whose data these registries include.
  final Set<Expansion> expansions;

  /// The skills this game has: every base-game skill, plus those of the
  /// enabled [expansions] (Melvor registers an expansion's skills only when
  /// the player owns it).
  late final List<Skill> skills = [
    for (final skill in Skill.values)
      if (skill.expansion == null || expansions.contains(skill.expansion))
        skill,
  ];

  /// The [skills] with their own level, in display order.
  late final List<Skill> leveledSkills = skills
      .where((s) => s.hasLevel)
      .toList();

  /// The [skills] whose actions earn mastery, in display order.
  late final List<Skill> masterySkills = skills
      .where((s) => s.hasMastery)
      .toList();

  /// Whether [skill] exists in this game.
  bool hasSkill(Skill skill) =>
      skill.expansion == null || expansions.contains(skill.expansion);

  /// The realms the data defines and the skills with abyssal levels.
  final RealmRegistry realms;

  /// The damage types the data defines: what each resists and is immune to.
  final DamageTypeRegistry damageTypes;

  /// Every skill's skill trees (Into the Abyss).
  final SkillTreeRegistry skillTrees;

  /// The combat triangles the data defines, plus the normal one.
  final CombatTriangleSetRegistry combatTriangleSets;

  /// The highest abyssal level any skill can reach: 1, or 60 with Into the
  /// Abyss (`Skill.maxAbyssalLevelCap` in skill.js).
  int get abyssalLevelCap => expansions.contains(Expansion.intoTheAbyss)
      ? intoTheAbyssAbyssalLevelCap
      : 1;

  /// The highest level any skill can reach: 99, or 120 with Throne of the
  /// Herald (`Skill.maxLevelCap` in skill.js).
  int get skillLevelCap => expansions.contains(Expansion.throneOfTheHerald)
      ? throneOfTheHeraldSkillLevelCap
      : baseSkillLevelCap;

  /// Melvor's achievements (its Steam achievements).
  final AchievementRegistry achievements;

  // Convenience getters that delegate to specialized registries.
  List<FishingArea> get fishingAreas => fishing.areas;
  List<FarmingCrop> get farmingCrops => farming.crops;
  List<FarmingCategory> get farmingCategories => farming.categories;
  List<FarmingPlot> get farmingPlots => farming.plots;
  CombatAreaRegistry get combatAreas => combat.areas;
  DungeonRegistry get dungeons => combat.dungeons;
  StrongholdRegistry get strongholds => combat.strongholds;

  /// The combat or slayer area each monster is fought in outside dungeons
  /// and strongholds. A monster in several takes the last slayer area it
  /// appears in. Melvor: `Game.getMonsterArea`.
  late final Map<MelvorId, CombatZone> _monsterAreas = {
    for (final CombatZone area in [...combat.areas.all, ...slayer.areas.all])
      for (final monsterId in area.monsterIds) monsterId: area,
  };

  /// The area [monsterId] is fought in, or null if it has none (dungeon
  /// and stronghold monsters).
  CombatZone? monsterArea(MelvorId monsterId) => _monsterAreas[monsterId];

  // For test fixtures: stores generic actions directly instead of using
  // specialized registries. Null for production registries.
  final List<Action>? _testActions;

  /// Returns all actions across all skill registries.
  /// For test fixtures, returns the directly-stored test actions instead.
  late final List<Action> allActions =
      _testActions ??
      [
        ...woodcutting.actions,
        ...mining.actions,
        ...firemaking.actions,
        ...fishing.actions,
        ...cooking.actions,
        ...smithing.actions,
        ...fletching.actions,
        ...crafting.actions,
        ...herblore.actions,
        ...runecrafting.actions,
        ...thieving.actions,
        ...agility.obstacles,
        ...farming.crops,
        ...summoning.actions,
        ...astrology.actions,
        ...altMagic.actions,
        ...archaeology.digSites,
        ...cartography.actions,
        ...harvesting.veins,
        ...combat.monsters,
      ];

  /// Map from ActionId to Action for quick lookup.
  late final Map<ActionId, Action> _actionById = {
    for (final action in allActions) action.id: action,
  };

  /// Returns an action by its ActionId.
  ///
  /// Throws StateError if the action is not found.
  Action actionById(ActionId id) {
    final action = _actionById[id];
    if (action == null) {
      throw StateError('Missing action with id: $id');
    }
    return action;
  }

  /// Every subcategory of each skill action: those in the data plus the ones
  /// Melvor derives from the product (`getRecipeAutoSubcategory`).
  late final Map<ActionId, Set<MelvorId>> _subcategories = {
    for (final action in allActions)
      if (action is SkillAction)
        if (_withDerivedSubcategories(action) case final ids
            when ids.isNotEmpty)
          action.id: ids,
  };

  Set<MelvorId> _withDerivedSubcategories(SkillAction action) {
    final derived = switch (action) {
      CraftingAction(:final productId) => craftingSubcategory(
        items.maybeById(productId),
      ),
      FletchingAction(:final productId) => fletchingSubcategory(
        items.maybeById(productId),
      ),
      RunecraftingAction(:final productId) => runecraftingSubcategory(
        items.maybeById(productId),
      ),
      _ => null,
    };
    return derived == null
        ? action.subcategoryIds
        : {...action.subcategoryIds, derived};
  }

  /// The subcategories [id] is in, for modifiers scoped to one.
  Set<MelvorId> subcategoriesOf(ActionId id) => _subcategories[id] ?? const {};

  /// Modifier tables for the states played with these registries, reused
  /// while their sources are unchanged.
  late final ModifierTableCache modifierTables = ModifierTableCache(this);

  /// Modifier totals the providers of states played with these registries
  /// have worked out, shared while their fixed sources are unchanged.
  final ModifierValueCache modifierValues = ModifierValueCache();

  /// Map from Skill to every action that earns mastery in that skill,
  /// including the ones the player cannot perform directly (cached).
  late final Map<Skill, List<Masterable>> _masteryActionsForSkill = () {
    final map = <Skill, List<Masterable>>{};
    for (final action in allActions) {
      if (action is Masterable && action.hasMastery) {
        (map[action.skill] ??= []).add(action);
      }
    }
    return map;
  }();

  /// [_masteryActionsForSkill] split by realm, indexed by
  /// [_skillRealmIndex]. A flat list rather than a map keyed by a record:
  /// this is read on every completion and records hash slowly on the web.
  late final List<List<Masterable>?> _masteryActionsByRealm = () {
    final lists = List<List<Masterable>?>.filled(
      Skill.values.length * Realm.values.length,
      null,
    );
    for (final MapEntry(key: skill, value: actions)
        in _masteryActionsForSkill.entries) {
      for (final action in actions) {
        (lists[_skillRealmIndex(skill, action.placement.realm)] ??= []).add(
          action,
        );
      }
    }
    return lists;
  }();

  static int _skillRealmIndex(Skill skill, Realm realm) =>
      skill.index * Realm.values.length + realm.index;

  /// Map from Skill to the SkillActions the player can actively perform.
  late final Map<Skill, List<SkillAction>> _actionsForSkill = () {
    final map = <Skill, List<SkillAction>>{};
    for (final action in allActions) {
      if (action is SkillAction) {
        (map[action.skill] ??= []).add(action);
      }
    }
    return map;
  }();

  /// Returns the skill actions a player can select as their active action.
  ///
  /// Excludes background-only actions like farming crops. Use
  /// [masteryActionsForSkill] when you need every action that tracks mastery.
  List<SkillAction> actionsForSkill(Skill skill) {
    return _actionsForSkill[skill] ?? const [];
  }

  /// Returns every action that earns mastery for a given skill.
  ///
  /// This is a superset of [actionsForSkill]: it also includes actions that
  /// only run in the background, like farming crops, which earn mastery even
  /// though they are never the active action.
  ///
  /// Only [realm]'s actions: each realm's mastery is separate, sharing its
  /// own pool and entering the mastery XP formula on its own.
  List<Masterable> masteryActionsForSkill(
    Skill skill, {
    Realm realm = Realm.melvor,
  }) {
    return _masteryActionsByRealm[_skillRealmIndex(skill, realm)] ?? const [];
  }

  /// Every mastery action of [skill], in every realm.
  List<Masterable> allMasteryActionsForSkill(Skill skill) {
    return _masteryActionsForSkill[skill] ?? const [];
  }

  /// The realms in which [skill] has mastery actions, in [Realm] order.
  List<Realm> masteryRealmsForSkill(Skill skill) => [
    for (final realm in Realm.values)
      if (_masteryActionsByRealm[_skillRealmIndex(skill, realm)] != null) realm,
  ];

  /// Items the item log tracks, in registry order.
  late final List<Item> completionItems = items.all
      .where((item) => !item.ignoreCompletion)
      .toList();

  /// Monsters the monster log tracks, in registry order.
  late final List<CombatAction> completionMonsters = combat.monsters
      .where((monster) => !monster.ignoreCompletion)
      .toList();

  /// Comparator for sorting items according to bank sort order.
  int compareBankItems(Item a, Item b) =>
      compareByIndex(_bankSortIndex, a.id, b.id);
}

/// Loads registries from an existing cache instance.
///
/// Use this when you have a Cache instance that you want to reuse
/// (e.g., for both loading registries and caching images).
///
/// Only base-game data is loaded unless [expansions] names some.
Future<Registries> loadRegistriesFromCache(
  Cache cache, {
  Set<Expansion> expansions = const {},
}) async {
  final melvorData = await MelvorData.loadFromCache(
    cache,
    expansions: expansions,
  );
  return melvorData.toRegistries();
}
