// cspell:words summoningMaxhit succesful smithed
import 'dart:math';

import 'package:equatable/equatable.dart';
import 'package:logic/src/data/combat.dart' show AttackType;
import 'package:logic/src/data/combat_effects/combat_effect.dart'
    show EffectApplicator;
import 'package:logic/src/data/currency.dart';
import 'package:logic/src/data/damage_type.dart';
import 'package:logic/src/data/item_costs.dart';
import 'package:logic/src/data/melvor_id.dart';
import 'package:logic/src/data/shop.dart' show ShopRequirement;
import 'package:logic/src/json.dart';
import 'package:logic/src/state.dart' show CombatType;
import 'package:logic/src/types/conditional_modifier.dart';
import 'package:logic/src/types/drop.dart';
import 'package:logic/src/types/equipment_slot.dart';
import 'package:logic/src/types/inventory.dart';
import 'package:logic/src/types/modifier.dart';
import 'package:meta/meta.dart';

/// Equipment stat modifiers that can be queried via
/// [EquipmentStats.getAsModifier].
enum EquipmentStatModifier {
  equipmentAttackSpeed('attackSpeed', 'Attack Speed'),
  flatStabAttackBonus('stabAttackBonus', 'Stab Bonus'),
  flatSlashAttackBonus('slashAttackBonus', 'Slash Bonus'),
  flatBlockAttackBonus('blockAttackBonus', 'Block Bonus'),
  flatMeleeStrengthBonus('meleeStrengthBonus', 'Melee Strength'),
  flatRangedStrengthBonus('rangedStrengthBonus', 'Ranged Strength'),
  flatRangedAttackBonus('rangedAttackBonus', 'Ranged Bonus'),
  flatMagicAttackBonus('magicAttackBonus', 'Magic Bonus'),
  equipmentMagicDamageBonus('magicDamageBonus', 'Magic Damage'),
  flatMeleeDefenceBonus('meleeDefenceBonus', 'Melee Defence'),
  flatRangedDefenceBonus('rangedDefenceBonus', 'Ranged Defence'),
  flatMagicDefenceBonus('magicDefenceBonus', 'Magic Defence'),
  flatResistance('damageReduction', 'Resistance');

  const EquipmentStatModifier(this.statKey, this.displayName);

  /// The JSON key used in Melvor equipment stats.
  final String statKey;

  /// Human-readable display name for this stat.
  final String displayName;

  static const Set<EquipmentStatModifier> _defensiveStats = {
    flatMeleeDefenceBonus,
    flatRangedDefenceBonus,
    flatMagicDefenceBonus,
    flatResistance,
  };

  /// Whether this is an offensive stat.
  bool get isOffensive => !_defensiveStats.contains(this);

  /// Lookup by modifier name string. Returns null if not an equipment stat.
  static EquipmentStatModifier? tryFromName(String name) => _byName[name];

  static final Map<String, EquipmentStatModifier> _byName = {
    for (final v in values) v.name: v,
  };
}

/// Combat stats provided by equipment items.
/// Parsed from the `equipmentStats` array in Melvor JSON.
///
/// Uses a map internally for simplicity. Stats are accessed via typed getters.
///
/// Resistance and a familiar's max hit are per damage type. Normal damage's
/// live in the plain map, under the keys the base game's data uses
/// (`damageReduction`, `summoningMaxhit`); other damage types' (Into the
/// Abyss's `resistance` and `summoningMaxhit` entries with a `damageType`)
/// are kept apart.
@immutable
class EquipmentStats extends Equatable {
  const EquipmentStats(this._values, [this._typed = const {}]);

  /// Parses equipment stats from JSON array.
  factory EquipmentStats.fromJson(
    List<dynamic>? json, {
    String namespace = 'melvorD',
  }) {
    if (json == null || json.isEmpty) return empty;

    final values = <String, int>{};
    final typed = <(String, DamageType), int>{};
    for (final stat in json.cast<Map<String, dynamic>>()) {
      var key = stat['key'] as String;
      final value = stat['value'] as num;
      final damageType = DamageType.fromJsonField(
        stat['damageType'],
        namespace: namespace,
      );
      // `resistance` to Normal damage is the base game's `damageReduction`.
      if (key == _resistanceKey && damageType == DamageType.normal) {
        key = EquipmentStatModifier.flatResistance.statKey;
      }
      // The data gives familiar max hits to a tenth of a hit point (5.9);
      // keep them in tenths so they stay whole.
      final parsed = key == _summoningMaxHitKey
          ? (value * 10).round()
          : value.toInt();
      if (damageType == DamageType.normal) {
        values[key] = parsed;
      } else {
        typed[(key, damageType)] = parsed;
      }
    }
    return EquipmentStats(values, typed);
  }

  /// The sum of every stat in [all].
  factory EquipmentStats.sum(Iterable<EquipmentStats> all) {
    final values = <String, int>{};
    final typed = <(String, DamageType), int>{};
    for (final stats in all) {
      for (final MapEntry(:key, :value) in stats._values.entries) {
        values[key] = (values[key] ?? 0) + value;
      }
      for (final MapEntry(:key, :value) in stats._typed.entries) {
        typed[key] = (typed[key] ?? 0) + value;
      }
    }
    return EquipmentStats(values, typed);
  }

  static const empty = EquipmentStats({});

  static const _summoningMaxHitKey = 'summoningMaxhit';
  static const _resistanceKey = 'resistance';

  final Map<String, int> _values;

  /// Stats for a damage type other than Normal, by key and damage type.
  final Map<(String, DamageType), int> _typed;

  int _forType(String normalKey, String typedKey, DamageType type) =>
      type == DamageType.normal
      ? _values[normalKey] ?? 0
      : _typed[(typedKey, type)] ?? 0;

  /// The max hit of a familiar's own attacks while the player deals [type]
  /// damage, with [numberMultiplier] internal hit points per displayed one
  /// (`EquipmentStats.getSummoningMaxHit`, each tablet's through
  /// Character.adjustSummoningMaxHit: round(value * numberMultiplier)).
  int summoningMaxHitFor(DamageType type, {required int numberMultiplier}) =>
      (_summoningMaxHitTenths(type) * numberMultiplier / 10).round();

  /// A familiar's max hit against [type] in tenths of a displayed hit
  /// point, as stored.
  int _summoningMaxHitTenths(DamageType type) =>
      _forType(_summoningMaxHitKey, _summoningMaxHitKey, type);

  /// Resistance to [type] damage, in percent (`getResistance`).
  int resistance(DamageType type) => _forType(
    EquipmentStatModifier.flatResistance.statKey,
    _resistanceKey,
    type,
  );

  /// Every non-zero resistance, by damage type.
  Map<DamageType, int> get resistances => {
    for (final type in DamageType.values)
      if (resistance(type) case final value when value != 0) type: value,
  };

  /// Gets an equipment stat value, or 0 if it isn't present.
  int valueOf(EquipmentStatModifier modifier) => valueOfKey(modifier.statKey);

  /// Gets the stat with Melvor JSON key [key], or 0 if it isn't present.
  int valueOfKey(String key) => _values[key] ?? 0;

  /// Gets the stat with Melvor JSON key [key] for [damageType]: a
  /// per-damage-type stat (`resistance`, `summoningMaxhit`) is read for that
  /// type, any other stat as [valueOfKey]
  /// (`DamageTypeEquipStatCompareCondition.getEquipStat`). A familiar's max
  /// hit reads in tenths of a displayed hit point, whatever the game mode.
  int valueOfKeyFor(String key, DamageType damageType) => switch (key) {
    _resistanceKey => resistance(damageType),
    _summoningMaxHitKey => _summoningMaxHitTenths(damageType),
    _ => valueOfKey(key),
  };

  /// Gets an equipment stat value by modifier.
  /// Returns null if this stat doesn't exist or is zero.
  int? getAsModifier(EquipmentStatModifier modifier) {
    final value = _values[modifier.statKey];
    if (value == null || value == 0) return null;
    return value;
  }

  /// These stats as entries of the modifier [modifier] names: one unscoped
  /// entry, or for resistance one entry per damage type scoped to it, so
  /// `flatResistance` asked for a damage type sees only the gear's
  /// resistance to that type.
  Iterable<ModifierEntry> modifierEntries(
    EquipmentStatModifier modifier,
  ) sync* {
    if (modifier == EquipmentStatModifier.flatResistance) {
      for (final MapEntry(key: type, :value) in resistances.entries) {
        yield ModifierEntry(
          value: value,
          scope: ModifierScope(damageTypeId: type.id),
        );
      }
      return;
    }
    final value = getAsModifier(modifier);
    if (value != null) yield ModifierEntry(value: value);
  }

  @override
  List<Object?> get props => [_values, _typed];
}

/// An entry in a drop table from the Melvor JSON data.
/// Used for weighted drops within a DropTable.
@immutable
class DropTableEntry extends Equatable {
  const DropTableEntry({
    required this.itemID,
    required this.minQuantity,
    required this.maxQuantity,
    required this.weight,
  });

  /// Creates a DropTableEntry from a JSON map (standard format).
  factory DropTableEntry.fromJson(Map<String, dynamic> json) {
    return DropTableEntry(
      itemID: MelvorId.fromJson(json['itemID'] as String),
      minQuantity: json['minQuantity'] as int,
      maxQuantity: json['maxQuantity'] as int,
      weight: json['weight'] as int,
    );
  }

  /// Creates a DropTableEntry from thieving loot table JSON format.
  factory DropTableEntry.fromThievingJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    return DropTableEntry(
      itemID: MelvorId.fromJsonWithNamespace(
        json['itemID'] as String,
        defaultNamespace: namespace,
      ),
      minQuantity: json['minQuantity'] as int? ?? 1,
      maxQuantity: json['maxQuantity'] as int? ?? 1,
      weight: json['weight'] as int,
    );
  }

  /// The fully qualified item ID (e.g., "melvorD:Normal_Logs").
  final MelvorId itemID;

  /// The minimum quantity that can drop.
  final int minQuantity;

  /// The maximum quantity that can drop.
  final int maxQuantity;

  /// The expected quantity that will drop.
  double get expectedCount => (minQuantity + maxQuantity) / 2.0;

  /// The weight of this entry in the drop table.
  final int weight;

  /// Creates the ItemStack when this entry is selected/rolled.
  ItemStack roll(ItemRegistry items, Random random) {
    final count = minQuantity == maxQuantity
        ? minQuantity
        : minQuantity + random.nextInt(maxQuantity - minQuantity + 1);
    final item = items.byId(itemID);
    return ItemStack(item, count: count);
  }

  @override
  List<Object?> get props => [itemID, minQuantity, maxQuantity, weight];
}

/// Types of events that can trigger consumable consumption.
enum ConsumesOnType {
  playerAttack('PlayerAttack'),
  enemyAttack('EnemyAttack'),
  playerSummonAttack('PlayerSummonAttack'),
  fishingAction('FishingAction'),
  runeConsumption('RuneConsumption'),
  prayerPointConsumption('PrayerPointConsumption'),
  thievingAction('ThievingAction'),
  farmingPlantAction('FarmingPlantAction'),
  farmingHarvestAction('FarmingHarvestAction'),
  runecraftingAction('RunecraftingAction'),
  potionUsed('PotionUsed'),
  potionChargeUsed('PotionChargeUsed'),
  woodcuttingAction('WoodcuttingAction'),
  miningAction('MiningAction'),
  herbloreAction('HerbloreAction'),
  craftingAction('CraftingAction'),
  firemakingAction('FiremakingAction'),
  cookingAction('CookingAction'),
  smithingAction('SmithingAction'),
  fletchingAction('FletchingAction'),
  agilityAction('AgilityAction'),
  summoningAction('SummoningAction'),
  astrologyAction('AstrologyAction'),
  altMagicAction('AltMagicAction'),
  archaeologyAction('ArchaeologyAction'),
  cartographySurvey('CartographySurvey'),
  cartographyPaperMaking('CartographyPaperMaking'),
  cartographyMapUpgrade('CartographyMapUpgrade'),

  /// A refinement is bought for a dig site map (Cartography.refineMap).
  cartographyMapRefinement('CartographyMapRefinement'),
  harvestingAction('HarvestingAction'),
  bonfireLit('BonfireLit'),
  playerHitpointRegeneration('PlayerHitpointRegeneration'),
  foodEaten('FoodEaten'),
  monsterDrop('MonsterDrop'),

  /// A monster the player fought died (CombatManager.onEnemyDeath).
  monsterKilled('MonsterKilled'),

  /// A monster spawned to fight the player (CombatManager.spawnEnemy).
  monsterSpawned('MonsterSpawned'),

  /// A summoning tablet's charge is used, whether or not it is preserved
  /// (Player.removeSummonCharge).
  summonTabletUsed('SummonTabletUsed');

  const ConsumesOnType(this.jsonName);

  /// The JSON name used in Melvor data files.
  final String jsonName;

  /// A readable name, from [jsonName]: `FarmingPlantAction` is
  /// "Farming plant action".
  String get label {
    final words = jsonName
        .replaceAllMapped(RegExp('(?<=[a-z])([A-Z])'), (m) => ' ${m[1]}')
        .toLowerCase();
    return words[0].toUpperCase() + words.substring(1);
  }

  /// Whether this is a combat action type.
  bool get isCombat =>
      this == playerAttack || this == enemyAttack || this == playerSummonAttack;

  /// Lookup map for efficient fromJson conversion.
  static final Map<String, ConsumesOnType> _byJsonName = {
    for (final type in values) type.jsonName: type,
  };

  /// Parses a ConsumesOnType from JSON, returns null for unknown types.
  static ConsumesOnType? fromJson(String type) => _byJsonName[type];
}

/// One entry of a `consumesOn` or `consumesChargesOn` list: the game event
/// that spends a consumable, a potion charge, an item charge or a synergy's
/// tablet charges (Melvor's `GameEventMatcher`).
///
/// [type] picks the event; the other fields narrow it. An empty list or a
/// null field doesn't narrow.
@immutable
class ConsumesOn extends Equatable {
  const ConsumesOn({
    required this.type,
    this.attackTypes,
    this.successful,
    this.actionIds = const [],
    this.npcIds = const [],
    this.categoryIds = const [],
    this.subcategoryIds = const [],
    this.activePotionIds = const [],
    this.consumedItemIds = const [],
    this.realms = const [],
    this.commonDropObtained,
    this.nestGiven,
    this.smithedVersionExists,
    this.cookedVersionExists,
    this.actionGivesGems,
    this.herbSeed,
    this.artefactFound,
  });

  factory ConsumesOn.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    List<MelvorId> parseIds(String key) =>
        (json[key] as List<dynamic>?)
            ?.map(
              (id) => MelvorId.fromJsonWithNamespace(
                id as String,
                defaultNamespace: namespace,
              ),
            )
            .toList() ??
        const [];

    final attackTypes = (json['attackTypes'] as List<dynamic>?)
        ?.cast<String>()
        .map(CombatType.fromJson)
        .toList();

    return ConsumesOn(
      type: ConsumesOnType.fromJson(json['type'] as String),
      attackTypes: attackTypes,
      // 'succesful' is a typo in Melvor data that we must match.
      successful: json['succesful'] as bool?,
      actionIds: parseIds('actionIDs'),
      npcIds: parseIds('npcIDs'),
      // Mining's matcher names its categories `categories`.
      categoryIds: [...parseIds('categoryIDs'), ...parseIds('categories')],
      subcategoryIds: parseIds('subcategoryIDs'),
      activePotionIds: parseIds('activePotionIDs'),
      consumedItemIds: parseIds('consumedItemIDs'),
      realms: parseIds('realms'),
      commonDropObtained: json['commonDropObtained'] as bool?,
      nestGiven: json['nestGiven'] as bool?,
      smithedVersionExists: json['smithedVersionExists'] as bool?,
      cookedVersionExists: json['cookedVersionExists'] as bool?,
      actionGivesGems: json['actionGivesGems'] as bool?,
      herbSeed: json['herbSeed'] as bool?,
      artefactFound: json['artifactFound'] as bool?,
    );
  }

  /// The type of event that triggers consumption.
  /// Null if the type is unknown/unsupported.
  final ConsumesOnType? type;

  /// For PlayerAttack/EnemyAttack: which attack types trigger consumption.
  /// Null means all attack types.
  final List<CombatType>? attackTypes;

  /// For ThievingAction: whether only successful (or only failed) actions
  /// trigger consumption.
  final bool? successful;

  final List<MelvorId> actionIds;
  final List<MelvorId> npcIds;
  final List<MelvorId> categoryIds;
  final List<MelvorId> subcategoryIds;
  final List<MelvorId> activePotionIds;
  final List<MelvorId> consumedItemIds;

  /// The realms (`melvorD:Melvor`, ...) whose actions trigger consumption.
  final List<MelvorId> realms;

  final bool? commonDropObtained;
  final bool? nestGiven;
  final bool? smithedVersionExists;
  final bool? cookedVersionExists;
  final bool? actionGivesGems;

  /// For MonsterDrop: whether only herb seed drops (true) or only other
  /// drops (false) trigger consumption. Null means every drop.
  final bool? herbSeed;

  /// For ArchaeologyAction: whether only excavations that found an
  /// artefact (true) or only those that found nothing (false) trigger
  /// consumption (`ArchaeologyActionEventMatcher.artifactFound`). Null
  /// means every excavation.
  final bool? artefactFound;

  /// Whether an event of [trigger] type fires this entry.
  ///
  /// [attackType] is the combat type of a PlayerAttack/EnemyAttack event;
  /// [wasSuccessful] is whether a skill action succeeded (e.g. not stunned);
  /// [herbSeedDrop] is whether a MonsterDrop event dropped a herb seed
  /// (Melvor: `MonsterDropEventMatcher`); [foundArtefact] is whether an
  /// ArchaeologyAction event found an artefact.
  bool matches(
    ConsumesOnType trigger, {
    CombatType? attackType,
    bool wasSuccessful = true,
    bool herbSeedDrop = false,
    bool foundArtefact = false,
  }) {
    if (type != trigger) return false;
    if (successful != null && successful != wasSuccessful) return false;
    if (herbSeed != null && herbSeed != herbSeedDrop) return false;
    if (artefactFound != null && artefactFound != foundArtefact) return false;
    if (trigger == ConsumesOnType.playerAttack ||
        trigger == ConsumesOnType.enemyAttack) {
      // No filter on the entry means every attack type; an attack of unknown
      // type only matches an unfiltered entry.
      final filter = attackTypes;
      if (filter == null) return true;
      return attackType != null && filter.contains(attackType);
    }
    return true;
  }

  /// Whether this entry's static narrowing (actions, NPCs, categories,
  /// realms) admits a successful completion of the action [actionId] in
  /// [categoryId] and [realm]. Entries about a failed thieving attempt never
  /// admit it.
  bool admits({
    required MelvorId actionId,
    required MelvorId? categoryId,
    required MelvorId realm,
  }) =>
      successful != false &&
      _inScope(actionId: actionId, categoryId: categoryId, realm: realm);

  /// Whether completing the action [actionId] (in [categoryId] and [realm])
  /// with a [trigger] event fires this entry; [wasSuccessful] is whether the
  /// action succeeded (a failed pickpocket fires only failure entries).
  bool firesFor(
    ConsumesOnType trigger, {
    required bool wasSuccessful,
    required MelvorId actionId,
    required MelvorId? categoryId,
    required MelvorId realm,
    bool foundArtefact = false,
  }) =>
      matches(
        trigger,
        wasSuccessful: wasSuccessful,
        foundArtefact: foundArtefact,
      ) &&
      _inScope(actionId: actionId, categoryId: categoryId, realm: realm);

  bool _inScope({
    required MelvorId actionId,
    required MelvorId? categoryId,
    required MelvorId realm,
  }) {
    if (actionIds.isNotEmpty && !actionIds.contains(actionId)) return false;
    if (npcIds.isNotEmpty && !npcIds.contains(actionId)) return false;
    if (categoryIds.isNotEmpty && !categoryIds.contains(categoryId)) {
      return false;
    }
    if (realms.isNotEmpty && !realms.contains(realm)) return false;
    return true;
  }

  @override
  List<Object?> get props => [
    type,
    attackTypes,
    successful,
    actionIds,
    npcIds,
    categoryIds,
    subcategoryIds,
    activePotionIds,
    consumedItemIds,
    realms,
    commonDropObtained,
    nestGiven,
    smithedVersionExists,
    cookedVersionExists,
    actionGivesGems,
    herbSeed,
    artefactFound,
  ];
}

/// A bank item an equipped item may use up (`consumesItemOn`, item.js):
/// on each event [matchers] match, with [chance] percent, one [itemId]
/// leaves the bank (Player.consumeBankItem). The Crown of Rhaelyx spends
/// Charge Stones this way.
@immutable
class ConsumesItemOn extends Equatable {
  const ConsumesItemOn({
    required this.itemId,
    required this.chance,
    required this.matchers,
  });

  factory ConsumesItemOn.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) => ConsumesItemOn(
    itemId: MelvorId.fromJsonWithNamespace(
      json['itemID'] as String,
      defaultNamespace: namespace,
    ),
    chance: json['chance'] as num,
    matchers: [
      for (final matcher in json['matchers'] as List<dynamic>)
        ConsumesOn.fromJson(
          matcher as Map<String, dynamic>,
          namespace: namespace,
        ),
    ],
  );

  /// The bank item used up.
  final MelvorId itemId;

  /// Percent chance per matching event.
  final num chance;

  /// The events that may use it up.
  final List<ConsumesOn> matchers;

  /// Whether [event] may use up [itemId].
  bool firesOn(ConsumesOnType event) => matchers.any((m) => m.matches(event));

  @override
  List<Object?> get props => [itemId, chance, matchers];
}

/// An item loaded from the Melvor game data.
/// A special attack an item grants: the attack, and its chance when the
/// item overrides the attack's default (`overrideSpecialChances`).
typedef ItemSpecialAttack = ({MelvorId attackId, num? chance});

@immutable
class Item {
  const Item({
    required this.id,
    required this.name,
    required this.itemType,
    required this.sellsFor,
    this.sellsForCurrency = Currency.gp,
    this.category,
    this.type,
    this.description,
    this.baseHealing,
    this.compostValue,
    this.harvestBonus,
    this.disablesSeedRefund = false,
    this.compostAllCost,
    this.dropTable,
    this.keyItem,
    this.media,
    this.validSlots = const <EquipmentSlot>[],
    this.modifiers = const ModifierDataSet([]),
    this.enemyModifiers = const ModifierDataSet([]),
    this.conditionalModifiers = const <ConditionalModifier>[],
    this.equipmentStats = EquipmentStats.empty,
    this.attackType,
    this.damageType = DamageType.normal,
    this.occupiesSlots = const <EquipmentSlot>[],
    this.ammoTypeRequired,
    this.equipRequirements = const [],
    this.cantEquipWith = const [],
    this.potionCharges,
    this.potionTier,
    this.potionAction,
    this.consumesOn = const [],
    this.consumesChargesOn = const [],
    this.consumesItemOn,
    this.masteryTokenSkillId,
    this.ignoreCompletion = false,
    this.prayerPoints,
    this.soulPoints,
    this.providedRunes = const {},
    this.ammoType,
    this.golbinRaidExclusive = false,
    this.isGenericArtefact = false,
    this.specialAttacks = const [],
    this.combatEffects = const [],
    this.oilInterval,
  });

  /// Creates a simple test item with minimal required fields.
  /// Only for use in tests.
  @visibleForTesting
  Item.test(
    this.name, {
    required int gp,
    this.sellsForCurrency = Currency.gp,
    this.baseHealing,
    this.compostValue,
    this.harvestBonus,
    this.disablesSeedRefund = false,
    CurrencyStack? compostAllCost,
    this.attackType,
    this.damageType = DamageType.normal,
    this.occupiesSlots = const <EquipmentSlot>[],
    this.ammoTypeRequired,
    this.equipRequirements = const [],
    this.cantEquipWith = const [],
    this.potionCharges,
    this.potionTier,
    this.potionAction,
    this.consumesOn = const [],
    this.dropTable,
    this.keyItem,
    this.modifiers = const ModifierDataSet([]),
    this.enemyModifiers = const ModifierDataSet([]),
    this.ignoreCompletion = false,
    this.prayerPoints,
    this.soulPoints,
    this.providedRunes = const {},
    this.ammoType,
    this.golbinRaidExclusive = false,
    this.isGenericArtefact = false,
    this.specialAttacks = const [],
    this.combatEffects = const [],
    String? itemType,
  }) : compostAllCost =
           compostAllCost ??
           (compostValue == null
               ? null
               : const CurrencyStack(Currency.gp, 2000)),
       id = MelvorId('melvorD:${name.replaceAll(' ', '_')}'),
       itemType = itemType ?? (potionCharges != null ? 'Potion' : 'Item'),
       sellsFor = gp,
       category = null,
       type = null,
       description = null,
       media = null,
       validSlots = const <EquipmentSlot>[],
       conditionalModifiers = const <ConditionalModifier>[],
       equipmentStats = EquipmentStats.empty,
       consumesChargesOn = const [],
       consumesItemOn = null,
       masteryTokenSkillId = null,
       oilInterval = null;

  /// Creates an Item from a JSON map.
  factory Item.fromJson(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    // Parse compost value if present.
    // JSON stores 2x the actual percent (e.g., 20 = 10%, 100 = 50%).
    final rawCompostValue = json['compostValue'] as int?;
    final compostValue = rawCompostValue != null ? rawCompostValue ~/ 2 : null;

    // The harvest bonus is a plain percent: Farming adds it to the
    // primary product quantity modifier (getBasePrimaryProductQuantityModifier
    // in farming2.js), so Weird Gloop's 20 is +20%.
    final harvestBonus = json['harvestBonus'] as int?;

    // Compost All costs 2,000 GP unless the compost says otherwise
    // (CompostItem in item.js).
    final compostAllCost = rawCompostValue == null
        ? null
        : switch (json['compostAllCost']) {
            final Map<String, dynamic> cost => CurrencyStack.fromJson(cost),
            _ => const CurrencyStack(Currency.gp, 2000),
          };

    // Parse drop table if present.
    final dropTableJson = json['dropTable'] as List<dynamic>?;
    DropTable? dropTable;
    if (dropTableJson != null && dropTableJson.isNotEmpty) {
      final entries = dropTableJson
          .map((e) => DropTableEntry.fromJson(e as Map<String, dynamic>))
          .toList();
      dropTable = DropTable(entries);
    }
    final keyItem = switch (json['keyItem']) {
      {'id': final String keyId, 'quantity': final int quantity} => (
        id: MelvorId.fromJsonWithNamespace(keyId, defaultNamespace: namespace),
        quantity: quantity,
      ),
      _ => null,
    };

    // Parse media path, stripping query params (e.g., "?2").
    final media = (json['media'] as String?)?.split('?').first;

    // Parse valid equipment slots from JSON slot names.
    final validSlotsJson = json['validSlots'] as List<dynamic>?;
    final validSlots =
        validSlotsJson
            ?.map((s) => EquipmentSlot.fromJson(s as String))
            .toList() ??
        const <EquipmentSlot>[];

    // Normalize ID to always have namespace (items in JSON may lack it).
    final id = MelvorId.fromJsonWithNamespace(
      json['id'] as String,
      defaultNamespace: namespace,
    );

    // Parse modifiers if present.
    final modifiersJson = json['modifiers'] as Map<String, dynamic>?;
    final modifiers = modifiersJson != null
        ? ModifierDataSet.fromJson(modifiersJson, namespace: namespace)
        : const ModifierDataSet([]);

    // Parse equipmentStats into EquipmentStats class.
    final equipmentStatsJson = json['equipmentStats'] as List<dynamic>?;
    final equipmentStats = EquipmentStats.fromJson(
      equipmentStatsJson,
      namespace: namespace,
    );

    // Parse equipment requirements (same format as shop requirements).
    final equipReqsJson = json['equipRequirements'] as List<dynamic>? ?? [];
    final equipRequirements = ShopRequirement.parseEntryRequirements(
      equipReqsJson,
      namespace: namespace,
    );

    // Parse potion-specific fields (only for Potion itemType).
    final isPotion = json['itemType'] == 'Potion';
    final potionAction = isPotion && json['action'] != null
        ? MelvorId.fromJsonWithNamespace(
            json['action'] as String,
            defaultNamespace: namespace,
          )
        : null;
    final potionCharges = isPotion ? json['charges'] as int? : null;
    final potionTier = isPotion ? json['tier'] as int? : null;

    // Parse consumesOn for consumable equipment.
    final consumesOn =
        maybeList<ConsumesOn>(
          json['consumesOn'],
          (e) => ConsumesOn.fromJson(e, namespace: namespace),
        ) ??
        const [];

    final consumesChargesOn =
        maybeList<ConsumesOn>(
          json['consumesChargesOn'],
          (e) => ConsumesOn.fromJson(e, namespace: namespace),
        ) ??
        const [];

    // Parse conditionalModifiers if present.
    final conditionalModifiers =
        maybeList<ConditionalModifier>(
          json['conditionalModifiers'],
          (e) => ConditionalModifier.fromJson(e, namespace: namespace),
        ) ??
        const <ConditionalModifier>[];

    return Item(
      id: id,
      name: json['name'] as String,
      itemType: json['itemType'] as String,
      sellsFor: json['sellsFor'] as int,
      sellsForCurrency: switch (json['sellsForCurrency']) {
        final String id => Currency.fromIdString(id),
        _ => Currency.gp,
      },
      category: json['category'] as String?,
      type: json['type'] as String?,
      baseHealing: json['healsFor'] as num?,
      compostValue: compostValue,
      harvestBonus: harvestBonus,
      disablesSeedRefund: json['disableSeedRefund'] as bool? ?? false,
      compostAllCost: compostAllCost,
      dropTable: dropTable,
      keyItem: keyItem,
      media: media,
      validSlots: validSlots,
      description: json['customDescription'] as String?,
      modifiers: modifiers,
      enemyModifiers: ModifierDataSet.fromJson(
        json['enemyModifiers'] as Map<String, dynamic>? ?? const {},
        namespace: namespace,
      ),
      conditionalModifiers: conditionalModifiers,
      equipmentStats: equipmentStats,
      attackType: json['attackType'] != null
          ? AttackType.fromJson(json['attackType'] as String)
          : null,
      damageType: DamageType.fromJsonField(
        json['damageType'],
        namespace: namespace,
      ),
      occupiesSlots:
          (json['occupiesSlots'] as List<dynamic>?)
              ?.map((s) => EquipmentSlot.fromJson(s as String))
              .toList() ??
          const <EquipmentSlot>[],
      ammoTypeRequired: json['ammoTypeRequired'] as String?,
      equipRequirements: equipRequirements,
      cantEquipWith: [
        for (final id in json['cantEquipWith'] as List<dynamic>? ?? const [])
          MelvorId.fromJsonWithNamespace(
            id as String,
            defaultNamespace: namespace,
          ),
      ],
      potionCharges: potionCharges,
      potionTier: potionTier,
      potionAction: potionAction,
      consumesOn: consumesOn,
      consumesChargesOn: consumesChargesOn,
      consumesItemOn: switch (json['consumesItemOn']) {
        final Map<String, dynamic> data => ConsumesItemOn.fromJson(
          data,
          namespace: namespace,
        ),
        _ => null,
      },
      masteryTokenSkillId: json['skill'] != null
          ? MelvorId.fromJsonWithNamespace(
              json['skill'] as String,
              defaultNamespace: namespace,
            )
          : null,
      ignoreCompletion: json['ignoreCompletion'] as bool? ?? false,
      isGenericArtefact: json['isGenericArtefact'] as bool? ?? false,
      prayerPoints: json['itemType'] == 'Bone'
          ? json['prayerPoints'] as int?
          : null,
      soulPoints: json['itemType'] == 'Soul'
          ? json['soulPoints'] as int?
          : null,
      providedRunes: parseItemQuantities(
        json['providedRunes'] as List<dynamic>?,
        namespace: namespace,
      ),
      ammoType: json['ammoType'] as String?,
      golbinRaidExclusive: json['golbinRaidExclusive'] as bool? ?? false,
      oilInterval: json['itemType'] == 'FiremakingOil'
          ? Duration(milliseconds: json['oilInterval'] as int)
          : null,
      specialAttacks: _specialAttacks(json, namespace: namespace),
      combatEffects: EffectApplicator.listFromJson(
        json['combatEffects'],
        namespace: namespace,
      ),
    );
  }

  static List<ItemSpecialAttack> _specialAttacks(
    Map<String, dynamic> json, {
    required String namespace,
  }) {
    final ids = json['specialAttacks'] as List<dynamic>? ?? const [];
    final overrides = json['overrideSpecialChances'] as List<dynamic>?;
    return [
      for (final (index, id) in ids.indexed)
        (
          attackId: MelvorId.fromJsonWithNamespace(
            id as String,
            defaultNamespace: namespace,
          ),
          chance: overrides?[index] as num?,
        ),
    ];
  }

  /// The unique identifier for this item (e.g., "melvorD:Normal_Logs").
  final MelvorId id;

  /// The display name for this item (e.g., "Normal Logs").
  final String name;

  /// Runes this item supplies toward each combat spell cast while equipped,
  /// by rune id. A staff of air supplies air runes, for example.
  final Map<MelvorId, int> providedRunes;

  /// The kind of ammo this quiver item is (e.g. "Arrows", "Bolts"), matched
  /// against a ranged weapon's [ammoTypeRequired].
  final String? ammoType;

  /// Whether this item only exists inside Golbin Raid, unlocked for raid
  /// item choices by opening Golbin Crates.
  final bool golbinRaidExclusive;

  /// The type of item (e.g., "Item", "Food", "Weapon", "Equipment").
  final String itemType;

  /// How much of [sellsForCurrency] this item sells for.
  final int sellsFor;

  /// The currency this item sells for: GP, or Abyssal Pieces for most
  /// Into the Abyss items.
  final Currency sellsForCurrency;

  /// The category of this item (e.g., "Woodcutting", "Fishing").
  final String? category;

  /// The sub-type of this item (e.g., "Logs", "Raw Fish", "Food").
  final String? type;

  /// Custom description for this item.
  final String? description;

  /// Melvor's `healsFor`: the hit points this food heals in displayed
  /// units, before the game mode's number multiplier. Null if not food.
  final num? baseHealing;

  /// Hit points this food heals before modifiers, with [numberMultiplier]
  /// (`GlobalState.numberMultiplier`) internal hit points per displayed
  /// one (Player.getFoodHealing). Null if not food.
  int? healsFor(int numberMultiplier) {
    final base = baseHealing;
    return base == null ? null : (base * numberMultiplier).toInt();
  }

  /// The skill this mastery token is for. Null if not a mastery token.
  final MelvorId? masteryTokenSkillId;

  /// The compost value for farming (0-50). Null if not compost.
  final int? compostValue;

  /// Harvest bonus percentage for farming (e.g., 20 for +20%). Null if none.
  final int? harvestBonus;

  /// Whether a plot with this compost gives no seeds back on harvest
  /// (Into the Abyss's Abyssal Compost).
  final bool disablesSeedRefund;

  /// What composting every empty plot of a category with this compost costs.
  /// Null if this item is not compost.
  final CurrencyStack? compostAllCost;

  /// The drop table for openable items. Null if not openable.
  final DropTable? dropTable;

  /// The item, and how many of it, each opening uses up: the Locked
  /// Chest's key (Melvor: `OpenableItem.keyItem`). Null if opening needs
  /// nothing.
  final ({MelvorId id, int quantity})? keyItem;

  /// The asset path for this item's icon (e.g., "assets/media/bank/logs_normal.png").
  final String? media;

  /// The equipment slots this item can be equipped in.
  /// Empty list means the item cannot be equipped.
  final List<EquipmentSlot> validSlots;

  /// The modifiers this item provides when equipped.
  /// Empty set means no modifiers.
  final ModifierDataSet modifiers;

  /// Modifiers this gives the enemy the player fights (Melvor's
  /// `enemyModifiers`), such as lowering its resistance.
  final ModifierDataSet enemyModifiers;

  /// Conditional modifiers that apply only when certain conditions are met.
  /// For example, extra defense when fighting specific enemy types.
  final List<ConditionalModifier> conditionalModifiers;

  /// Combat stats provided by this equipment item.
  /// Contains attack bonuses, strength bonuses, defence bonuses, etc.
  final EquipmentStats equipmentStats;

  /// The attack type for weapon items (melee, ranged, magic).
  /// Null for non-weapon items.
  final AttackType? attackType;

  /// The damage a weapon deals, which becomes the player's damage type while
  /// it is equipped (`WeaponItem.damageType`). Normal for every other item.
  final DamageType damageType;

  /// Extra slots this item takes up when equipped (e.g. a two-handed weapon
  /// occupies the shield slot, a javelin the weapon slot).
  final List<EquipmentSlot> occupiesSlots;

  /// The ammo type this weapon fires (e.g. "Arrows", "Javelins"), if any.
  final String? ammoTypeRequired;

  /// Requirements that must be met to equip this item.
  /// Empty list means no requirements.
  final List<ShopRequirement> equipRequirements;

  /// Items this item can't be worn with, as its data lists them. The rule
  /// goes both ways (item.js), see [cantBeWornWith].
  final List<MelvorId> cantEquipWith;

  /// Whether this item and [other] can't be worn at once: either lists the
  /// other in its [cantEquipWith] (Melvor adds each item to the other's
  /// list as it loads).
  bool cantBeWornWith(Item other) =>
      cantEquipWith.contains(other.id) || other.cantEquipWith.contains(id);

  /// Number of charges per potion. Null for non-potion items.
  /// Each charge is consumed on a skill action before the potion is depleted.
  final int? potionCharges;

  /// Potion tier (0-3 for tiers I-IV). Null for non-potion items.
  final int? potionTier;

  /// The skill/action this potion applies to (e.g., "melvorD:Woodcutting").
  /// Null for non-potion items.
  final MelvorId? potionAction;

  /// Events that trigger consumption of this item when equipped.
  /// Empty list means the item is not consumed on use.
  final List<ConsumesOn> consumesOn;

  /// Events that use up one of this item's charges while it is equipped.
  /// Charges are tracked per item in `GlobalState.itemCharges` (see
  /// itemCharges.js in Melvor). Empty means the item has no charges.
  final List<ConsumesOn> consumesChargesOn;

  /// The bank item this item uses up while equipped, if any.
  final ConsumesItemOn? consumesItemOn;

  /// Whether this item is left out of the item log and completion (burnt
  /// food, event items, ...).
  final bool ignoreCompletion;

  /// Whether the museum takes this artefact in bulk for Museum Tokens
  /// rather than one at a time (Archaeology).
  final bool isGenericArtefact;

  /// Prayer points gained from burying one of these, before modifiers.
  /// Null for items that can't be buried.
  final int? prayerPoints;

  /// Special attacks this item gives when equipped, each with its chance
  /// if the item overrides the attack's default.
  final List<ItemSpecialAttack> specialAttacks;

  /// Effects this item may apply in combat while equipped (the item's
  /// `combatEffects`), such as the Poison Virulence Ring's poison.
  final List<EffectApplicator> combatEffects;

  /// Soul points gained from releasing one of these, before modifiers.
  /// Null for items that aren't souls.
  final int? soulPoints;

  /// How long one oiling with this Firemaking oil lasts while logs burn
  /// (`FiremakingOil.oilInterval`). Null for items that aren't oils.
  final Duration? oilInterval;

  /// Whether this item is a Firemaking oil, which coats burning logs to
  /// give its [modifiers] (Into the Abyss).
  bool get isFiremakingOil => oilInterval != null;

  /// Whether this item is a bone, which can be buried for prayer points.
  bool get isBone => prayerPoints != null;

  /// Whether this item is a soul, which can be released for soul points.
  bool get isSoul => soulPoints != null;

  /// Whether this item runs on charges (see [consumesChargesOn]).
  bool get usesCharges => consumesChargesOn.isNotEmpty;

  /// Whether this item can be consumed for healing.
  bool get isConsumable => baseHealing != null;

  /// Whether this item can be opened (has a drop table).
  bool get isOpenable => dropTable != null;

  /// Whether this item can be equipped (has valid slots).
  bool get isEquippable => validSlots.isNotEmpty;

  /// Whether this item is a summoning tablet (familiar).
  /// Tablets are equipped in summon slots and track charge counts.
  bool get isSummonTablet => type == 'Familiar';

  /// Whether this is a thrown weapon (javelins or throwing knives).
  bool get isThrowingWeapon =>
      ammoTypeRequired == 'Javelins' || ammoTypeRequired == 'ThrowingKnives';

  /// Whether this weapon can attack with [ammo] in the quiver: it needs no
  /// ammo, or [ammo] is the kind it fires (Player.attack).
  bool canFire(Item? ammo) =>
      ammoTypeRequired == null || ammo?.ammoType == ammoTypeRequired;

  /// Whether this weapon also takes the shield slot (Equipment.isWeapon2H).
  bool get isTwoHanded => occupiesSlots.contains(EquipmentSlot.shield);

  /// Whether this is a two-handed melee weapon.
  bool get isTwoHandedMelee => attackType == AttackType.melee && isTwoHanded;

  /// Whether this item is a potion.
  bool get isPotion => itemType == 'Potion';

  /// Whether this item is readable (e.g., Message in a Bottle).
  /// Reading certain items unlocks game content.
  bool get isReadable => itemType == 'Readable';

  /// Whether this item is claimed for its modifiers, like the Bank Slot
  /// Token (Melvor: `TokenItem`).
  bool get isToken => itemType == 'Token';

  /// Returns true if this item can be equipped in the given slot.
  bool canEquipInSlot(EquipmentSlot slot) => validSlots.contains(slot);

  /// Whether any of this item's modifiers are relevant to [skillId].
  ///
  /// Returns true if any modifier entry applies to the skill (including
  /// global/unscoped modifiers that apply to all skills).
  bool hasModifiersForSkill(MelvorId skillId) {
    for (final mod in modifiers.modifiers) {
      for (final entry in mod.entries) {
        if (entry.appliesToSkill(skillId)) return true;
      }
    }
    return false;
  }

  /// Opens this item once and returns the resulting drop.
  /// Throws if the item is not openable.
  ItemStack open(ItemRegistry items, Random random) {
    if (dropTable == null) {
      throw StateError('Item $name is not openable');
    }
    return dropTable!.roll(items, random);
  }

  // Items are immutable singletons from the registry, so identity by id is
  // sufficient and avoids the cost of Equatable's props list allocation
  // (Item had 20+ fields in props, used as map keys in Inventory).
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Item && id == other.id;

  @override
  int get hashCode => id.hashCode;
}

@immutable
class ItemRegistry {
  ItemRegistry(List<Item> items) : _all = items {
    _byName = {for (final item in _all) item.name: item};
    _byId = {for (final item in _all) item.id.toJson(): item};
  }

  final List<Item> _all;
  late final Map<String, Item> _byName;
  late final Map<String, Item> _byId;

  /// All registered items.
  List<Item> get all => _all;

  /// Returns the item by MelvorId, or throws a StateError if not found.
  Item byId(MelvorId id) {
    final item = _byId[id.toJson()];
    if (item == null) {
      throw StateError('Item not found: $id');
    }
    return item;
  }

  /// Returns the item by MelvorId, or null if not found.
  Item? maybeById(MelvorId id) => _byId[id.toJson()];

  /// Returns the item by name, or throws a StateError if not found.
  @visibleForTesting
  Item byName(String name) {
    final item = _byName[name];
    if (item == null) {
      throw StateError('Item not found: $name');
    }
    return item;
  }

  /// Returns the index of the item in the registry, or -1 if not found.
  int indexForItem(Item item) => _all.indexOf(item);
}
